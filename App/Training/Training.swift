import ActivityKit
import CoreLocation
import Engine
import Observation
import UIKit
import Vault

/// `Link` has a Session too.
typealias Workout = Session

enum Sports {
    static let all: [(id: String, icon: String, isOutside: Bool)] = [("running", "figure.run", true), ("walking", "figure.walk", true), ("hiking", "figure.hiking", true), ("cycling", "figure.outdoor.cycle", true), ("strength", "figure.strengthtraining.traditional", false), ("hiit", "figure.highintensity.intervaltraining", false), ("yoga", "figure.yoga", false), ("pilates", "figure.pilates", false), ("swimming", "figure.pool.swim", false), ("rowing", "figure.rower", false), ("elliptical", "figure.elliptical", false), ("treadmill", "figure.run.square.stack", false), ("football", "figure.soccer", false), ("basketball", "figure.basketball", false), ("tennis", "figure.tennis", false), ("climbing", "figure.climbing", false), ("boxing", "figure.boxing", false), ("dancing", "figure.dance", false), ("skiing", "figure.skiing.downhill", true),
        ("trailRunning", "figure.run", true), ("trackAndField", "figure.track.and.field", false), ("stairs", "figure.stairs", false), ("stairStepper", "figure.stair.stepper", false), ("indoorCycling", "figure.indoor.cycle", false), ("mountainBiking", "figure.outdoor.cycle", true), ("handCycling", "figure.hand.cycling", true), ("functional", "figure.strengthtraining.functional", false), ("core", "figure.core.training", false), ("crossTraining", "figure.cross.training", false), ("stepTraining", "figure.step.training", false), ("jumpRope", "figure.jumprope", false), ("barre", "figure.barre", false), ("stretching", "figure.flexibility", false), ("taiChi", "figure.taichi", false), ("mobility", "figure.rolling", false), ("gymnastics", "figure.gymnastics", false), ("kickboxing", "figure.kickboxing", false), ("martialArts", "figure.martial.arts", false), ("wrestling", "figure.wrestling", false), ("fencing", "figure.fencing", false), ("openWater", "figure.open.water.swim", true), ("aquaFitness", "figure.water.fitness", false), ("waterPolo", "figure.waterpolo", false), ("surfing", "figure.surfing", false), ("sailing", "figure.sailing", true), ("kayaking", "figure.rower", true), ("paddling", "figure.surfing", true), ("snowboarding", "figure.snowboarding", true), ("crossCountry", "figure.skiing.crosscountry", true), ("skating", "figure.skating", true), ("iceHockey", "figure.hockey", false), ("curling", "figure.curling", false), ("americanFootball", "figure.american.football", false), ("australianFootball", "figure.australian.football", false), ("rugby", "figure.rugby", false), ("handball", "figure.handball", false), ("volleyball", "figure.volleyball", false), ("baseball", "figure.baseball", false), ("softball", "figure.softball", false), ("cricket", "figure.cricket", false), ("hockey", "figure.hockey", false), ("lacrosse", "figure.lacrosse", false), ("badminton", "figure.badminton", false), ("tableTennis", "figure.table.tennis", false), ("squash", "figure.squash", false), ("padel", "figure.racquetball", false), ("pickleball", "figure.pickleball", false), ("golf", "figure.golf", true), ("frisbee", "figure.disc.sports", false), ("bowling", "figure.bowling", false), ("archery", "figure.archery", false), ("riding", "figure.equestrian.sports", true), ("fishing", "figure.fishing", false), ("ballet", "figure.barre", false), ("couplesDance", "figure.socialdance", false),
        ("other", "figure.mixed.cardio", false)]
    static func isKnown(_ id: String) -> Bool { all.contains { $0.id == id } }
    static func icon(_ id: String) -> String { all.first { $0.id == id }?.icon ?? "figure.run" }
    /// Sports in which one thinks in speed. Everywhere else it is the time for a kilometer.
    static let fast: Set<String> = ["cycling", "mountainBiking", "handCycling", "skiing", "snowboarding", "skating", "sailing", "riding", "kayaking", "paddling"]
    static func isOutside(_ id: String) -> Bool { all.first { $0.id == id }?.isOutside ?? false }
    static func name(_ id: String) -> String {
        switch id {
        case "running": tr("Running"); case "walking": tr("Walking"); case "hiking": tr("Hiking"); case "cycling": tr("Cycling"); case "strength": tr("Strength"); case "hiit": "HIIT"; case "yoga": tr("Yoga"); case "pilates": tr("Pilates")
        case "swimming": tr("Swimming"); case "rowing": tr("Rowing"); case "elliptical": tr("Elliptical"); case "treadmill": tr("Treadmill"); case "football": tr("Football"); case "basketball": tr("Basketball"); case "tennis": tr("Tennis")
        case "climbing": tr("Climbing"); case "boxing": tr("Boxing"); case "dancing": tr("Dancing"); case "skiing": tr("Skiing"); case "other", "": tr("Workout")
        case "trailRunning": tr("Trail running"); case "trackAndField": tr("Track and field"); case "stairs": tr("Climbing stairs"); case "stairStepper": tr("Stair stepper"); case "indoorCycling": tr("Indoor cycling"); case "mountainBiking": tr("Mountain biking"); case "handCycling": tr("Hand cycling"); case "functional": tr("Functional training"); case "core": tr("Core training"); case "crossTraining": tr("Cross training"); case "stepTraining": tr("Step aerobics"); case "jumpRope": tr("Jump rope"); case "barre": tr("Barre"); case "stretching": tr("Stretching"); case "taiChi": tr("Tai chi"); case "mobility": tr("Mobility"); case "gymnastics": tr("Gymnastics"); case "kickboxing": tr("Kickboxing"); case "martialArts": tr("Martial arts"); case "wrestling": tr("Wrestling"); case "fencing": tr("Fencing"); case "openWater": tr("Open water swimming"); case "aquaFitness": tr("Aqua fitness"); case "waterPolo": tr("Water polo"); case "surfing": tr("Surfing"); case "sailing": tr("Sailing"); case "kayaking": tr("Kayaking"); case "paddling": tr("Stand-up paddling"); case "snowboarding": tr("Snowboarding"); case "crossCountry": tr("Cross-country skiing"); case "skating": tr("Skating"); case "iceHockey": tr("Ice hockey"); case "curling": tr("Curling"); case "americanFootball": tr("American football"); case "australianFootball": tr("Australian football"); case "rugby": tr("Rugby"); case "handball": tr("Handball"); case "volleyball": tr("Volleyball"); case "baseball": tr("Baseball"); case "softball": tr("Softball"); case "cricket": tr("Cricket"); case "hockey": tr("Field hockey"); case "lacrosse": tr("Lacrosse"); case "badminton": tr("Badminton"); case "tableTennis": tr("Table tennis"); case "squash": tr("Squash"); case "padel": tr("Padel"); case "pickleball": tr("Pickleball"); case "golf": tr("Golf"); case "frisbee": tr("Frisbee"); case "bowling": tr("Bowling"); case "archery": tr("Archery"); case "riding": tr("Horse riding"); case "fishing": tr("Fishing"); case "ballet": tr("Ballet"); case "couplesDance": tr("Couples dancing")
        default: id
        }
    }
}

enum Lifts {
    static let all = ["squat", "frontSquat", "deadlift", "romanianDeadlift", "benchPress", "inclineBench", "overheadPress", "row", "pullUp", "latPulldown", "dip", "pushUp", "curl", "hammerCurl", "tricepsExtension", "lateralRaise", "facePull", "legPress", "lunge", "legCurl", "legExtension", "calfRaise", "hipThrust", "plank"]
    static func name(_ id: String) -> String {
        switch id {
        case "squat": tr("Squat"); case "frontSquat": tr("Front squat"); case "deadlift": tr("Deadlift"); case "romanianDeadlift": tr("Romanian deadlift"); case "benchPress": tr("Bench press"); case "inclineBench": tr("Incline bench press"); case "overheadPress": tr("Overhead press"); case "row": tr("Bent-over row")
        case "pullUp": tr("Pull-up"); case "latPulldown": tr("Lat pulldown"); case "dip": tr("Dip"); case "pushUp": tr("Push-up"); case "curl": tr("Biceps curl"); case "hammerCurl": tr("Hammer curl"); case "tricepsExtension": tr("Triceps extension"); case "lateralRaise": tr("Lateral raise")
        case "facePull": tr("Face pull"); case "legPress": tr("Leg press"); case "lunge": tr("Lunge"); case "legCurl": tr("Leg curl"); case "legExtension": tr("Leg extension"); case "calfRaise": tr("Calf raise"); case "hipThrust": tr("Hip thrust"); case "plank": tr("Plank"); default: id
        }
    }
}

struct Intervals: Codable, Equatable {
    var isOn = false, work = 40, rest = 20, rounds = 10
    enum Phase: Equatable { case work(Int, left: Int), rest(Int, left: Int), over }
    func phase(_ t: Int) -> Phase {
        let length = max(work + rest, 1), round = t / length, part = t % length
        guard round < rounds else { return .over }
        return part < work ? .work(round + 1, left: work - part) : round == rounds - 1 ? .over : .rest(round + 1, left: length - part)
    }
}

/// The break after a set.
enum RestTimer {
    static let key = "restAfterSet", zoneKey = "buzzOnZone"
    static let off = 0, byPulse = -1
    static var wish: Int { UserDefaults.standard.object(forKey: key) as? Int ?? 90 }
    static func name(_ s: Int) -> String { s == off ? tr("Off") : s == byPulse ? tr("Until your heart rate drops") : LiveWorkoutPage.clock(s) }
}

/// The workout that is going on.
@MainActor @Observable final class Training: NSObject, CLLocationManagerDelegate {
    private(set) var session: Session?
    private(set) var live: LiveWorkout?
    private(set) var pausedAt: Int?
    private(set) var points: [Route.Point] = []
    private(set) var meters = 0.0
    private(set) var seconds = 0
    private(set) var isLocating = false
    private(set) var intervals = Intervals()
    /// The break after a set: when it ends, or the pulse that ends it.
    private(set) var restUntil: Date?
    private(set) var restPulse: Int?
    var sets: [LiftSet] { session?.sets ?? [] }
    /// The saved strength workout that is being done again.
    private(set) var plan: LiftPlan?
    var isPresented = false
    /// What the person could lift once before this workout.
    @ObservationIgnored var bests: [String: Double] = [:]
    /// On the scale up to 21, with the muscles in a strength workout. Its time counts only once it is over, or the strain would rise by itself during a break.
    var strain: Double? {
        guard let session, session.sport == Lifting.sport, !session.sets.isEmpty else { return live?.strain }
        return Scale.strain(Lifting.strain(live?.strain.map { $0 / 21 * 100 }, adding: Lifting.load(seconds: seconds, sets: session.sets, bests: bests)))
    }

    @ObservationIgnored private weak var strap: Strap?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var places: CLLocationManager?
    @ObservationIgnored private var activity: Activity<WorkoutAttributes>?
    @ObservationIgnored private var told = Date.distantPast
    @ObservationIgnored private var last = Intervals.Phase.over
    @ObservationIgnored private var zone = 0
    @ObservationIgnored private var newZone: (zone: Int, since: Int)?
    @ObservationIgnored private var restBegan = 0

    private static let draft = "workoutDraft"
    private static var now: Int { Int(Date.now.timeIntervalSince1970) }

    func start(_ sport: String, route: Bool, intervals: Intervals, plan: LiftPlan? = nil, person: Person, resting: Double, highest: Double?, strap: Strap) {
        guard session == nil else { return }
        self.plan = plan
        session = Session(sport: sport, start: Self.now, end: Self.now)
        live = LiveWorkout(person: person, sport: sport, resting: resting, highest: highest)
        points = []; meters = 0; seconds = 0; pausedAt = nil; self.intervals = intervals; self.strap = strap; last = .over; zone = 0; newZone = nil; restUntil = nil; restPulse = nil
        strap.pulsed = { [weak self] in self?.add($0) }
        strap.keepsLive = true
        if route { locate() }
        WorkoutControl.act = { [weak self] act in switch act { case .pause: self?.pause(); case .lap: self?.lap(); case .longer: self?.restLonger(); case .skip: self?.endRest(false) } }
        showOutside()
        clock = Task { [weak self] in while !Task.isCancelled { self?.tick(); try? await Task.sleep(for: .seconds(0.5)) } }
        isPresented = true
        keep()
    }

    // MARK: Lock Screen and Dynamic Island

    private static var refusal: String?
    /// Why nothing would show outside of the app.
    static var trouble: String? {
        let parts = Bundle.main.builtInPlugInsURL.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        if !parts.contains(where: { $0.pathExtension == "appex" }) { return tr("The Lock Screen and the Dynamic Island stay empty, because the app was installed without its extensions. Install it again and keep them.") }
        if !ActivityAuthorizationInfo().areActivitiesEnabled { return tr("Live Activities are turned off for Loop. Turn them on in the Settings app.") }
        return refusal.map { tr("iOS didn't show the workout on the Lock Screen: \($0)") }
    }

    /// iOS refuses this while the app isn't on screen, as after a double tap on the band. So it is tried again as soon as the app is opened.
    func showOutside() {
        guard let sport = session?.sport, activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(attributes: WorkoutAttributes(name: Sports.name(sport), icon: Sports.icon(sport), language: AppLanguage.current.locale.identifier), content: .init(state: state, staleDate: nil, relevanceScore: 100))
            Self.refusal = nil
        } catch ActivityAuthorizationError.visibility {} catch { Self.refusal = error.localizedDescription }
    }

    /// Takes away what a stopped app left on the Lock Screen, but not the workout that runs now.
    func tidyOutside() async {
        for a in Activity<WorkoutAttributes>.activities where a.id != activity?.id { await a.end(nil, dismissalPolicy: .immediate) }
    }

    func pause() {
        guard session != nil else { return }
        if let p = pausedAt { session?.paused += Self.now - p; pausedAt = nil } else { pausedAt = Self.now }
        keep(); tell(true)
    }
    func lap() { guard session != nil, pausedAt == nil else { return }; session?.laps.append(seconds); strap?.play(.lap); keep(); tell(true) }
    func add(_ s: LiftSet) { session?.sets.append(s); keep(); rest() }

    // MARK: The break

    private func rest() {
        let wish = RestTimer.wish
        guard wish != RestTimer.off, session != nil else { return }
        restBegan = Self.now
        if wish == RestTimer.byPulse, let live, let now = live.recent.suffix(60).max(), Double(now) > live.resting + 20 {
            // Halfway down from the set to the pulse at rest. After five minutes it ends in any case.
            restPulse = Int((Double(now) + live.resting) / 2); restUntil = .now + 300
        } else { restPulse = nil; restUntil = .now + Double(wish > 0 ? wish : 90) }
        tell(true)
    }
    func restLonger() { guard let r = restUntil else { return }; restUntil = r + 15; restPulse = nil; tell(true) }
    func endRest(_ buzzes: Bool = false) { guard restUntil != nil else { return }; restUntil = nil; restPulse = nil; if buzzes { strap?.play(.rest) }; tell(true) }
    private func checkRest() {
        guard let end = restUntil else { return }
        if .now >= end { endRest(true) } else if let goal = restPulse, let p = live?.pulse, p <= goal, Self.now - restBegan >= 30 { endRest(true) }
    }

    /// Tells of a higher or a lower zone, once the pulse has stayed there for ten seconds. It would buzz all the time at the edge otherwise.
    private func checkZone(_ bpm: Int) {
        guard UserDefaults.standard.bool(forKey: RestTimer.zoneKey), !intervals.isOn, let z = live?.zone(bpm) else { return }
        if z == zone { newZone = nil; return }
        guard let n = newZone, n.zone == z else { newZone = (z, Self.now); return }
        guard Self.now - n.since >= 10 else { return }
        if z > 0 || zone > 0 { strap?.play(z > zone ? .zoneUp : .zoneDown) }
        zone = z; newZone = nil
    }
    func removeSet(_ i: Int) { guard sets.indices.contains(i) else { return }; let s = sets[i]; session?.sets.remove(at: i); keep(); let began = session?.start
        Undo.shared.offer { [weak self] in guard let self, session?.start == began, session != nil else { return }; session?.sets.insert(s, at: min(i, sets.count)); keep() }
    }

    /// Ends it. What comes back still has to be saved.
    func finish() -> Session? {
        if pausedAt != nil { pause() }
        guard var s = session else { return nil }
        s.end = Self.now
        if let live { s.pulse = live.average; s.highest = live.peak > 0 ? live.peak : nil; s.kcal = live.kcal; s.strain = live.strain }
        if points.count > 1 { let r = Route(points: points); s.route = r.packed; s.meters = r.meters; s.climb = r.climb }
        close()
        return s
    }
    func close() {
        clock?.cancel(); clock = nil; session = nil; plan = nil; live = nil; isPresented = false
        strap?.pulsed = { _ in }; strap?.keepsLive = false; strap = nil; restUntil = nil; restPulse = nil
        places?.stopUpdatingLocation(); places = nil; isLocating = false
        WorkoutControl.act = { _ in }
        let a = activity; activity = nil
        Task { await a?.end(nil, dismissalPolicy: .immediate) }
        UserDefaults.standard.removeObject(forKey: Self.draft)
    }

    /// A workout the app was stopped in. The band has recorded it, so only its frame is needed.
    static func takeLeftOver() -> Session? {
        defer { UserDefaults.standard.removeObject(forKey: draft) }
        guard let s = UserDefaults.standard.data(forKey: draft).flatMap({ try? JSONDecoder().decode(Session.self, from: $0) }), s.end - s.start > 120 else { return nil }
        return s
    }
    private func keep() {
        guard var s = session else { return }
        s.end = Self.now
        if points.count > 1 { let r = Route(points: points); s.route = r.packed; s.meters = r.meters; s.climb = r.climb }
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: Self.draft)
    }

    private func add(_ bpm: Int) { if pausedAt == nil { live?.add(bpm, at: Self.now); checkZone(bpm) }; checkRest(); tick(); tell(false) }

    /// Runs with the clock on screen and with every heartbeat behind it.
    private func tick() {
        checkRest()
        guard let s = session, pausedAt == nil else { return }
        let now = Self.now - s.start - s.paused
        guard now != seconds else { return }
        seconds = now
        if now % 60 == 0 { keep() }
        guard intervals.isOn else { return }
        let phase = intervals.phase(now)
        func kind(_ p: Intervals.Phase) -> Int { switch p { case .work(let n, _): n * 2; case .rest(let n, _): n * 2 + 1; case .over: 0 } }
        if kind(phase) != kind(last) || now == 0 { switch phase { case .work: strap?.play(.work); case .rest: strap?.play(.pause); case .over: if last != .over { strap?.play(.finished) } } }
        last = phase
    }

    private var state: WorkoutAttributes.ContentState {
        let s = session, start = Date(timeIntervalSince1970: Double((s?.start ?? 0) + (s?.paused ?? 0)))
        return .init(start: start, pausedAt: pausedAt.map { Date(timeIntervalSince1970: Double($0)) }, pulse: live?.pulse, zone: live?.pulse.map { live?.zone($0) ?? 0 } ?? 0, kcal: live?.kcal.map { Int($0) }, meters: isLocating ? meters : nil, laps: s?.laps.count ?? 0, restUntil: restUntil)
    }
    private func tell(_ now: Bool) {
        guard let activity, now || Date.now.timeIntervalSince(told) > 5 else { return }
        told = .now
        let state = state
        Task { await activity.update(.init(state: state, staleDate: nil, relevanceScore: 100)) }
    }

    // MARK: The way

    private func locate() {
        let m = CLLocationManager()
        m.delegate = self; m.desiredAccuracy = kCLLocationAccuracyBest; m.activityType = .fitness; m.distanceFilter = 5; m.pausesLocationUpdatesAutomatically = false
        places = m; isLocating = true
        m.requestWhenInUseAuthorization()
    }
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in
            guard let m = places else { return }
            switch m.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: m.allowsBackgroundLocationUpdates = true; m.showsBackgroundLocationIndicator = true; m.startUpdatingLocation()
            case .denied, .restricted: isLocating = false
            default: break
            }
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations all: [CLLocation]) {
        let new = all.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy < 30 }.map { Route.Point(t: Int($0.timestamp.timeIntervalSince1970), lat: $0.coordinate.latitude, lon: $0.coordinate.longitude, alt: $0.altitude) }
        Task { @MainActor in
            guard let s = session, pausedAt == nil else { return }
            for p in new where p.t >= s.start && p.t > (points.last?.t ?? 0) {
                if let l = points.last { let d = Route.meters(l, p); guard d / Double(p.t - l.t) < 45 else { continue }; meters += d }
                points.append(p)
            }
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

extension Model {
    /// The time and pace of a distance in what the person's region uses.
    static func distance(_ meters: Double) -> String { Foundation.Measurement(value: meters, unit: UnitLength.meters).converted(to: Units.isImperial(Units.distance) ? .miles : .kilometers).value.digits(2) + (Units.isImperial(Units.distance) ? " mi" : " km") }
    /// Speed or pace, as fits the sport.
    static func tempo(_ sport: String, _ seconds: Int, _ meters: Double) -> String? {
        guard Sports.fast.contains(sport) else { return pace(seconds, meters) }
        guard meters > 100, seconds > 0 else { return nil }
        let isMiles = Units.isImperial(Units.distance)
        return (meters / Double(seconds) * 3.6 / (isMiles ? 1.609344 : 1)).digits(1) + (isMiles ? " mph" : " km/h")
    }
    static func pace(_ seconds: Int, _ meters: Double) -> String? {
        guard meters > 100 else { return nil }
        let p = Int(Double(seconds) / (meters / (Units.isImperial(Units.distance) ? 1_609.344 : 1_000)))
        return String(format: "%d:%02d", p / 60, p % 60) + (Units.isImperial(Units.distance) ? " /mi" : " /km")
    }
}
