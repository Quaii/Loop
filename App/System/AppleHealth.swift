import CoreLocation
import CryptoKit
import Engine
import HealthKit
import Observation
import Vault

/// Writes what the band measured into Apple Health, and reads what other apps know. Only when the person has switched it on.
@MainActor @Observable final class AppleHealth {
    static let key = "appleHealth"
    private(set) var isOn = UserDefaults.standard.bool(forKey: AppleHealth.key)
    private(set) var isWorking = false
    private(set) var trouble: String?
    private(set) var last = UserDefaults.standard.object(forKey: "appleHealthLast") as? Date
    static var isPossible: Bool { HKHealthStore.isHealthDataAvailable() }

    @ObservationIgnored private let store = HKHealthStore()
    private static let mark = "PulseDay", bpm = HKUnit.count().unitDivided(by: .minute())
    private static func quantity(_ id: HKQuantityTypeIdentifier) -> HKQuantityType { HKQuantityType(id) }
    private static let written: [HKSampleType] = [quantity(.heartRate), quantity(.restingHeartRate), quantity(.heartRateVariabilitySDNN), quantity(.respiratoryRate), quantity(.oxygenSaturation), quantity(.activeEnergyBurned), quantity(.bodyMass), HKCategoryType(.sleepAnalysis), .workoutType(), HKSeriesType.workoutRoute()]
    private static let read: [HKSampleType] = [quantity(.bodyMass), HKCategoryType(.menstrualFlow), .workoutType()]

    func turnOn(_ health: Health) async {
        trouble = nil
        do { try await store.requestAuthorization(toShare: Set(Self.written), read: Set(Self.read)) }
        catch { trouble = tr("Apple Health isn't available. It depends on how the app was installed."); return }
        isOn = true; UserDefaults.standard.set(true, forKey: Self.key)
        await sync(health)
    }
    func turnOff() { isOn = false; UserDefaults.standard.set(false, forKey: Self.key) }

    /// - Returns: whether something new came in.
    @discardableResult func sync(_ health: Health) async -> Bool {
        guard isOn, !isWorking, Self.isPossible else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let isNew = try await take(health)
            try await give(health)
            trouble = nil; last = .now; UserDefaults.standard.set(last, forKey: "appleHealthLast")
            return isNew
        } catch let e as HKError where e.code == .errorDatabaseInaccessible { return false } catch { trouble = error.localizedDescription; return false }
    }

    private func may(_ t: HKSampleType) -> Bool { store.authorizationStatus(for: t) == .sharingAuthorized }

    // MARK: Out

    private func give(_ health: Health) async throws {
        let now = Date.now, today = Model.key(now), first = Model.key(Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now)
        var done = UserDefaults.standard.dictionary(forKey: "appleHealthDays") as? [String: String] ?? [:]
        let entries = await health.notebook.all()
        for r in await health.days() where r.origin == .band && r.day >= first && !r.isRunning() {
            let isOver = r.day < today
            // What a day looked like when it was written. It is only written again when it changed.
            let look = Self.look(r, isOver)
            guard done[r.day] != look else { continue }
            try await write(r, isOver, entries, health)
            done[r.day] = look
            UserDefaults.standard.set(done.filter { $0.key >= first }, forKey: "appleHealthDays")
        }
        let told = Set(UserDefaults.standard.stringArray(forKey: "appleHealthWeights") ?? []), weights = entries.filter { e in if case .weight = e.content { e.source == nil && !told.contains(e.id.uuidString) } else { false } }
        if !weights.isEmpty, may(Self.quantity(.bodyMass)) {
            try await store.save(weights.compactMap { e in if case .weight(let kg, _) = e.content { HKQuantitySample(type: Self.quantity(.bodyMass), quantity: .init(unit: .gramUnit(with: .kilo), doubleValue: kg), start: e.at.moment, end: e.at.moment) } else { nil } })
            UserDefaults.standard.set(Array(told) + weights.map(\.id.uuidString), forKey: "appleHealthWeights")
        }
    }

    /// Everything of a day that is written, in short.
    private static func look(_ r: DayRecord, _ isOver: Bool) -> String {
        func n(_ v: Double?) -> String { v.map { String(Int(($0 * 100).rounded())) } ?? "-" }
        let d = r.daily
        var parts = ["\(isOver)", r.night.map { "\($0)" } ?? "", "\(d.restingHr ?? 0)", n(d.avgSdnn), n(d.respRateBpm), n(d.spo2Pct)]
        parts += NightCourse(r)?.pieces.map { "\($0.start)-\($0.end)-\($0.stage)" } ?? []
        parts += NightCourse.naps(r).map { "\($0.time)" }
        parts += r.workouts.map { "\($0.startTs)-\($0.endTs)-\($0.sport)-\(n($0.energyKcal))" }
        // The heart rate itself is only written for a day that is over. When it was corrected, these change with it.
        if isOver { parts += [n(d.activeKcalEst), "\(d.energyCoverageSeconds ?? 0)"] }
        return SHA256.hash(data: Data(parts.joined(separator: "|").utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// What was written before stays until the new values are saved, so nothing is lost when saving fails.
    private func write(_ r: DayRecord, _ isOver: Bool, _ entries: [Entry], _ health: Health) async throws {
        var new: [HKObject] = []
        do { try await write(r, isOver, entries, health, &new) } catch {
            if !new.isEmpty { try? await store.delete(new) }
            throw error
        }
        try await forget(r.day, except: new)
    }

    /// Deletes what was written about a day before.
    private func forget(_ day: String, except new: [HKObject]) async throws {
        let mine = HKQuery.predicateForObjects(withMetadataKey: Self.mark, allowedValues: [day])
        let old = new.isEmpty ? mine : NSCompoundPredicate(andPredicateWithSubpredicates: [mine, NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(with: Set(new.map(\.uuid))))])
        for t in Self.written where may(t) && t != HKSeriesType.workoutRoute() {
            do { _ = try await store.deleteObjects(of: t, predicate: old) } catch let e as HKError where e.code == .errorNoData {}
        }
    }

    private func write(_ r: DayRecord, _ isOver: Bool, _ entries: [Entry], _ health: Health, _ new: inout [HKObject]) async throws {
        let mark = [Self.mark: r.day]
        var all: [HKSample] = []
        func add(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ v: Double?, _ from: Date, _ to: Date) {
            guard let v, may(Self.quantity(id)) else { return }
            all.append(HKQuantitySample(type: Self.quantity(id), quantity: .init(unit: unit, doubleValue: v), start: from, end: to, metadata: mark))
        }
        if let n = r.night {
            let from = n.lowerBound.moment, to = n.upperBound.moment
            add(.restingHeartRate, Self.bpm, r.daily.restingHr.map(Double.init), from, to)
            add(.heartRateVariabilitySDNN, .secondUnit(with: .milli), r.daily.avgSdnn, from, to)
            add(.respiratoryRate, Self.bpm, r.daily.respRateBpm, from, to)
            add(.oxygenSaturation, .percent(), r.daily.spo2Pct.map { $0 / 100 }, from, to)
        }
        if may(HKCategoryType(.sleepAnalysis)), let night = NightCourse(r) {
            for p in night.pieces where p.end > p.start {
                let v: HKCategoryValueSleepAnalysis = switch p.stage { case .wake: .awake; case .rem: .asleepREM; case .light: .asleepCore; case .deep: .asleepDeep }
                all.append(HKCategorySample(type: HKCategoryType(.sleepAnalysis), value: v.rawValue, start: p.start.moment, end: p.end.moment, metadata: mark))
            }
            for nap in NightCourse.naps(r) { all.append(HKCategorySample(type: HKCategoryType(.sleepAnalysis), value: HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, start: nap.time.lowerBound.moment, end: nap.time.upperBound.moment, metadata: mark)) }
        }
        if isOver, let day = Vault.day(key: r.day) {
            // Not always 24 hours: twice a year the clock is changed.
            let start = day * 86_400 - Health.offset(day * 86_400), end = (day + 1) * 86_400 - Health.offset((day + 1) * 86_400)
            for p in await health.pulse(from: start, to: end - 1) { add(.heartRate, Self.bpm, p.bpm, p.start.moment, (p.start + 299).moment) }
        }
        if !all.isEmpty { try await store.save(all); new += all }
        guard may(.workoutType()) else { return }
        for w in r.workouts where w.endTs > w.startTs && w.endTs.moment < .now {
            let c = HKWorkoutConfiguration()
            c.activityType = Self.kinds[w.sport] ?? .other
            let b = HKWorkoutBuilder(healthStore: store, configuration: c, device: nil)
            try await b.beginCollection(at: w.startTs.moment)
            if let k = w.energyKcal, may(Self.quantity(.activeEnergyBurned)) { let energy = HKQuantitySample(type: Self.quantity(.activeEnergyBurned), quantity: .init(unit: .kilocalorie(), doubleValue: k), start: w.startTs.moment, end: w.endTs.moment, metadata: mark); try await b.addSamples([energy]); new.append(energy) }
            try await b.addMetadata(mark)
            try await b.endCollection(at: w.endTs.moment)
            guard let made = try await b.finishWorkout() else { continue }
            new.append(made)
            guard may(HKSeriesType.workoutRoute()) else { continue }
            let session = entries.lazy.compactMap { e -> Workout? in if case .workout(let s) = e.content, s.start < w.endTs, w.startTs < s.end { s } else { nil } }.first
            if let route = session?.route.flatMap(Route.init(packed:)), route.points.count > 1 {
                let b = HKWorkoutRouteBuilder(healthStore: store, device: nil)
                try await b.insertRouteData(route.points.map { CLLocation(coordinate: .init(latitude: $0.lat, longitude: $0.lon), altitude: $0.alt, horizontalAccuracy: 10, verticalAccuracy: 10, timestamp: $0.t.moment) })
                try await b.finishRoute(with: made, metadata: mark)
            }
        }
    }

    // MARK: In

    /// Only what is new since the last time, so something deleted here doesn't come back.
    private func take(_ health: Health) async throws -> Bool {
        let anchor = UserDefaults.standard.data(forKey: "appleHealthAnchor").flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
        let foreign = NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: .default()))
        let found = try await HKAnchoredObjectQueryDescriptor(predicates: Self.read.map { .sample(type: $0, predicate: foreign) }, anchor: anchor).result(for: store)
        let known = await health.notebook.all()
        let new = found.addedSamples.compactMap { s -> Entry? in
            let at = Int(s.startDate.timeIntervalSince1970), content: Entry.Content
            if let w = s as? HKWorkout {
                // One that Loop has recorded itself is not taken a second time.
                let end = Int(w.endDate.timeIntervalSince1970)
                guard end > at, !known.contains(where: { if case .workout(let o) = $0.content { o.start < end && at < o.end } else { false } }) else { return nil }
                var made = Workout(sport: Sports.all.first { Self.kinds[$0.id] == w.workoutActivityType }?.id ?? "other", start: at, end: end)
                made.kcal = w.statistics(for: Self.quantity(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
                content = .workout(made)
            } else if let q = s as? HKQuantitySample { content = .weight(kg: q.quantity.doubleValue(for: .gramUnit(with: .kilo)), fat: nil) }
            else if let c = s as? HKCategorySample, let flow = [1: 2, 2: 1, 3: 2, 4: 3][c.value] { content = .bleeding(flow) }
            else { return nil }
            return Entry(content, at: at, id: s.uuid, source: "health")
        }
        if !new.isEmpty { try await health.notebook.put(new); try await health.noticed(new) }
        UserDefaults.standard.set(try? NSKeyedArchiver.archivedData(withRootObject: found.newAnchor, requiringSecureCoding: true), forKey: "appleHealthAnchor")
        return !new.isEmpty
    }

    private static let kinds: [String: HKWorkoutActivityType] = ["running": .running, "walking": .walking, "hiking": .hiking, "cycling": .cycling, "strength": .traditionalStrengthTraining, "hiit": .highIntensityIntervalTraining, "yoga": .yoga, "pilates": .pilates, "swimming": .swimming, "rowing": .rowing, "elliptical": .elliptical, "football": .soccer, "basketball": .basketball, "tennis": .tennis, "climbing": .climbing, "boxing": .boxing, "dancing": .cardioDance, "skiing": .downhillSkiing,
        "trailRunning": .running, "trackAndField": .trackAndField, "stairs": .stairs, "stairStepper": .stairClimbing, "indoorCycling": .cycling, "mountainBiking": .cycling, "handCycling": .handCycling, "functional": .functionalStrengthTraining, "core": .coreTraining, "crossTraining": .crossTraining, "stepTraining": .stepTraining, "jumpRope": .jumpRope, "barre": .barre, "stretching": .flexibility, "taiChi": .taiChi, "mobility": .flexibility, "gymnastics": .gymnastics, "kickboxing": .kickboxing, "martialArts": .martialArts, "wrestling": .wrestling, "fencing": .fencing, "openWater": .swimming, "aquaFitness": .waterFitness, "waterPolo": .waterPolo, "surfing": .surfingSports, "sailing": .sailing, "kayaking": .paddleSports, "paddling": .paddleSports, "snowboarding": .snowboarding, "crossCountry": .crossCountrySkiing, "skating": .skatingSports, "iceHockey": .hockey, "curling": .curling, "americanFootball": .americanFootball, "australianFootball": .australianFootball, "rugby": .rugby, "handball": .handball, "volleyball": .volleyball, "baseball": .baseball, "softball": .softball, "cricket": .cricket, "hockey": .hockey, "lacrosse": .lacrosse, "badminton": .badminton, "tableTennis": .tableTennis, "squash": .squash, "padel": .racquetball, "pickleball": .pickleball, "golf": .golf, "frisbee": .discSports, "bowling": .bowling, "archery": .archery, "riding": .equestrianSports, "fishing": .fishing, "ballet": .barre, "couplesDance": .socialDance]
}
