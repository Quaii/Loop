import Analytics
import BackgroundTasks
import Engine
import Foundation
import Handoff
import Link
import Observation
import SwiftUI
import UIKit
import Vault
import WidgetKit

/// What the screens show, and what happens behind them. The person's own data and the sample data lie in two folders.
/// Whatever the band sends goes into the own folder, also while the sample is on show.
@MainActor @Observable final class Model {
    enum Source: Equatable { case opening, own, sample }

    private(set) var source = Source.opening
    /// Results by the start of their day.
    private(set) var days: [Date: DayRecord] = [:] { didSet { daysStamp += 1 } }
    /// Another number whenever a day has changed.
    @ObservationIgnored private(set) var daysStamp = 0
    private(set) var problem: String?
    /// Everything was deleted. Nothing is done any more until the app starts anew.
    private(set) var isErased = false
    @ObservationIgnored private var isErasing = false
    var shownHealth: Health? { shown }
    private(set) var isCalculating = false
    private(set) var person = Person()
    private(set) var tuning = Tuning()
    /// Days on which both the phone and a WHOOP 4.0 have counted.
    private(set) var learned = 0
    private(set) var wishes = Wishes()
    /// What the person entered, the newest first.
    private(set) var entries: [Entry] = [] { didSet { tellLog() } }
    private(set) var alarm = WakeAlarm.saved ?? WakeAlarm()
    /// Recordings from before the band was connected here. The person says whose they are.
    private(set) var older: Health.Older?
    /// When a backup was restored that can still be undone.
    private(set) var goesBack: Date?
    /// A night that was tapped on Home. The bar goes to Sleep and the page there shows the day. Two views answer to it, so neither may take it back:
    /// the other one would find nothing, and the tap would be lost.
    struct Visit: Equatable { let day: Date, at = Date.now }
    private(set) var visit: Visit?
    func openSleep(_ day: Date) { visit = Visit(day: day) }
    /// The coach was asked for from Home or from outside of the app.
    var opensCoach = false
    /// Whether the sample is on show, or about to be.
    private(set) var showsSample = Model.startsWithSample
    /// The sample is only for the simulator. An iPhone that still has it from an earlier version goes back to its own days.
    private static var startsWithSample: Bool {
        #if targetEnvironment(simulator)
        UserDefaults.standard.bool(forKey: sampleKey)
        #else
        false
        #endif
    }
    /// The band the screens are about. The person's own goes on by itself while the sample is on show.
    var strap: Strap { showsSample ? sampleStrap : ownStrap }
    private let ownStrap = Strap(), sampleStrap = SampleStrap()
    let keeper = Keeper()
    let files = FileKeeper()
    let training = Training()
    let appleHealth = AppleHealth()
    let coach = Coach()
    static let shared = Model()

    @ObservationIgnored private var own: Health?
    @ObservationIgnored private var shown: Health?
    @ObservationIgnored private var again = false
    @ObservationIgnored private var calls: Calls?
    /// How long the battery of the person's own band will last.
    private(set) var outlook = UserDefaults.standard.data(forKey: "batteryOutlook").flatMap { try? JSONDecoder().decode(BatteryOutlook.self, from: $0) } ?? BatteryOutlook()
    /// When the battery will be nearly empty. The one of the sample is made up.
    var batteryEnds: Date? { showsSample ? Calendar.current.date(byAdding: .hour, value: 74, to: .now) : outlook.empty.map { $0.date } }

    static let refresh = "local.pulse.app.refresh"
    private static let sampleKey = "showsSample"
    private static func folder(_ name: String) -> URL { URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory) }

    /// Runs before any screen exists, because iOS also starts the app unseen for the band.
    init() {
        do { own = try Health(folder: Self.folder("Health")) } catch { problem = error.localizedDescription }
        let own = own
        ownStrap.take = { chunk, band in
            guard let own else { throw CocoaError(.fileWriteUnknown) }
            try? await own.note()
            try await own.take(chunk.streams, unread: chunk.unread, from: band, chunk.family, connected: Int(Date.now.timeIntervalSince1970))
        }
        ownStrap.arrived = { [weak self] in self?.calculate() }
        ownStrap.tapped = { [weak self] in self?.tapped(own) }
        ownStrap.changedFacts = { [weak self] in self?.ownStrap.setRhythm(); if let f = self?.ownStrap.paired?.facts { self?.watchBattery(f.battery.map { Double($0) }, f.charging == true); Notices.battery(f.battery.map { Double($0) }, charging: f.charging == true) } }
        calls = Calls { [weak self] in self?.ownStrap.play(.call) } quiet: { [weak self] in self?.ownStrap.stopBuzz() }
        WorkoutControl.begin = { [weak self] in
            guard let self else { return }
            await start()
            guard training.session == nil else { training.isPresented = true; return }
            let sport = UserDefaults.standard.string(forKey: "lastSport") ?? "running"
            startWorkout(sport, route: Sports.isOutside(sport) && UserDefaults.standard.object(forKey: "recordsRoute") as? Bool ?? true)
        }
        WorkoutControl.coach = { [weak self] in self?.opensCoach = true }
        WorkoutControl.snooze = { [weak self] in self?.snooze(); if let a = WakeAlarm.saved { Cards.alarm(a) } }
        WorkoutControl.stopAlarm = { [weak self] in self?.stopAlarm() }
        WakeMessages.shared.begin()
        own?.forgetCopy(); goesBack = own?.goesBack
        ownStrap.start(alarm: WakeAlarm.saved.map { $0.next() }, wake: WakeAlarm.saved?.wake)
    }

    func start() async {
        guard source == .opening, shown == nil else { return }
        // Before anything that takes time, because a new workout may begin while the data is read. One may even run already, begun from the band.
        let left = training.session == nil ? Training.takeLeftOver() : nil
        if showsSample { await showSample() } else { await showOwn() }
        await training.tidyOutside(); Cards.tidy()
        if let left { await save(left) }
        await takeWaiting()
        // Something may have been left over when the app was stopped.
        calculate()
        Cards.always(self)
    }

    func showOwn() async {
        UserDefaults.standard.set(false, forKey: Self.sampleKey)
        showsSample = false
        shown = own
        try? await own?.note()
        await read()
        source = .own
    }

    /// Made anew each time, so that it always ends today.
    func showSample() async {
        UserDefaults.standard.set(true, forKey: Self.sampleKey)
        showsSample = true
        source = .opening
        problem = nil
        do { shown = try await Task.detached(priority: .userInitiated) { try await Sample.make(in: Self.folder("Sample")) }.value } catch { problem = error.localizedDescription }
        await read()
        source = .sample
    }

    private func read() async {
        if let own { person = await own.person; tuning = await own.tuning }
        entries = await shown?.notebook.all() ?? []
        wishes = await shown?.wishes ?? Wishes()
        let results = await shown?.days() ?? []
        days = Dictionary(results.compactMap { r in Self.date(r.day).map { ($0, r) } }, uniquingKeysWith: { $1 })
        // What was missing may have come.
        let known = Array(missing.keys.map(\.day)); missing = [:]
        for d in Set(known + [Calendar.current.startOfDay(for: .now)]) { await lookForMissing(d) }
    }

    /// The phone may have come to another time zone. Then the days have to be read anew, because they are kept by when they begin here.
    func noteZone() async {
        guard let own, source != .opening else { return }
        let before = await own.zones
        try? await own.note()
        guard await own.zones != before else { return }
        await read(); calculate()
    }

    // MARK: What is missing

    private struct Gap: Hashable { let day: Date, isNight: Bool }
    /// Why days and nights have no results, for those that were looked at.
    private var missing: [Gap: Missing?] = [:]

    /// Has to be called for a day that is shown. Nothing is looked up for days that have everything.
    func lookForMissing(_ day: Date) async {
        guard let shown, day <= .now, days[day]?.origin ?? .band == .band else { return }
        let r = days[day]
        for isNight in [false, true] where missing[Gap(day: day, isNight: isNight)] == nil && (isNight ? r?.night == nil : r == nil) {
            let found = await shown.missing(on: Self.key(day), night: isNight, synced: strap.lastSync)
            if source == .own || showsSample { missing[Gap(day: day, isNight: isNight)] = .some(found) }
        }
    }

    func whyMissing(_ day: Date, night: Bool = false) -> Missing? { (night ? days[day]?.night == nil : days[day] == nil) ? missing[Gap(day: day, isNight: night)] ?? nil : nil }

    /// What stands on a page in place of the results of a day.
    func emptyDay(_ day: Date) -> String {
        switch whyMissing(day) { case .onItsWay?: tr("Not arrived yet"); case .notWorn?: tr("Band not worn"); case .flat?: tr("The battery was empty"); case nil: tr("No results for this day.") }
    }

    // MARK: Calculating

    /// Works out what is new. One at a time; a wish that comes in between runs right after.
    func calculate() {
        guard !isErasing else { return }
        guard !isCalculating else { again = true; return }
        guard let own else { return }
        isCalculating = true
        // iOS would otherwise stop the app a few seconds after the band's last word.
        let time = UIApplication.shared.beginBackgroundTask()
        Task {
            repeat {
                again = false
                do { try await work(own) } catch { problem = error.localizedDescription }
            } while again
            await read()
            isCalculating = false
            older = await own.older()
            renewAlarm()
            await watchAlarm(own)
            ownStrap.setRhythm()
            await tell(own)
            await watchSitting(own)
            Cards.always(self)
            await feedWidgets(own)
            if await appleHealth.sync(own) { await read(); await weigh() }
            if UIApplication.shared.applicationState == .active { await keeper.backUpIfDue(own); await files.copyIfDue(own) }
            UIApplication.shared.endBackgroundTask(time)
        }
    }

    /// Every day that is new. On screen a few at a time, so that after an import they appear one after the other. In the background iOS ends an
    /// app that calculates without a break, so there it goes day by day and rests as long as each one took. What is left waits for the next time.
    private func work(_ own: Health) async throws {
        while !isErasing {
            let isHidden = UIApplication.shared.applicationState == .background, start = ContinuousClock.now
            try await own.update(most: isHidden ? 1 : 12)
            guard await own.hasMore else { return }
            guard isHidden else { await read(); continue }
            let took = max(.now - start, .milliseconds(200))
            // Enough has to be left for the next day and for what comes after the calculation.
            guard UIApplication.shared.applicationState != .background || .seconds(min(UIApplication.shared.backgroundTimeRemaining, 3_600)) > took * 2 + .seconds(10) else { return }
            try await Task.sleep(for: took)
        }
    }

    /// iOS gives the app a moment now and then, best at night.
    func background() async {
        guard !isErasing else { return }
        Self.planBackground()
        guard let own else { return }
        try? await own.note()
        ownStrap.syncIfDue()
        // iOS gives half a minute. The rest is done the next time, or as soon as the app is opened.
        _ = try? await own.update(most: 2)
        renewAlarm()
        await watchAlarm(own)
        await tell(own)
        await watchSitting(own)
        await feedWidgets(own)
        await appleHealth.sync(own)
        await keeper.backUpIfDue(own)
        await files.copyIfDue(own)
        await watchSilence(own)
    }

    /// Whether the band has said nothing for long. While it is near or Bluetooth is off, there is nothing to say about it.
    private func watchSilence(_ own: Health) async {
        guard ownStrap.paired != nil else { return }
        for _ in 0..<10 where ownStrap.state != .connected && ownStrap.state != .off { try? await Task.sleep(for: .milliseconds(500)) }
        let last = [await own.lastRecord(), ownStrap.lastSync].compactMap { $0 }.max()
        Notices.quiet(since: last, isNear: ownStrap.state == .connected || ownStrap.state == .off || ownStrap.state == .none)
    }

    private func watchBattery(_ level: Double?, _ charging: Bool) {
        guard let level else { return }
        let old = outlook
        outlook.add(level, charging: charging, at: Int(Date.now.timeIntervalSince1970))
        if old != outlook { UserDefaults.standard.set(try? JSONEncoder().encode(outlook), forKey: "batteryOutlook") }
    }

    /// The alarm that is due changes by itself: one for a single day passes, and one that was left out comes back.
    private func renewAlarm() {
        guard let saved = WakeAlarm.saved else { return }
        let a = saved.tidied(), left = (1...7).filter { a.isSkipped($0) }.map(String.init).joined(), plan = left + "/" + (a.once.map { "\($0.timeIntervalSince1970)" } ?? "") + (a.isSnoozed() ? "/later" : "")
        if a != saved { a.save(); alarm = a }
        ownStrap.setNextAlarm(a)
        guard UserDefaults.standard.string(forKey: "alarmPlan") ?? "/" != plan else { return }
        UserDefaults.standard.set(plan, forKey: "alarmPlan")
        Notices.wake(a); SecondTry.set(a)
    }

    /// Vibrates again for somebody who sleeps on after the alarm. Three times at most, ten minutes apart, and only when the band has just said so.
    private func wakeAgain(_ own: Health) async {
        guard let a = WakeAlarm.saved, a.again == true, !a.isSnoozed(), let rang = a.rang(), Date.now.timeIntervalSince(rang) > 420, let r = await own.results.day(Self.key(.now)), r.stillAsleep == true, let night = r.night, Date.now.timeIntervalSince1970 - Double(night.upperBound) < 900 else { return }
        let key = "wokenAgain", before = (UserDefaults.standard.array(forKey: key) as? [Date] ?? []).filter { $0 > rang }
        guard before.count < 3, before.last.map({ Date.now.timeIntervalSince($0) > 540 }) ?? true else { return }
        UserDefaults.standard.set(before + [.now], forKey: key); ownStrap.play(.wake)
    }

    /// Wakes earlier when enough was slept, and leaves the alarm out for somebody who is up.
    private func watchAlarm(_ own: Health) async {
        await wakeAgain(own)
        guard var a = WakeAlarm.saved, a.isActive(), let at = a.next(), at.timeIntervalSinceNow < 3 * 3_600, let r = await own.results.day(Self.key(.now)), let night = r.night, let asleep = r.daily.totalSleepMin else { return }
        let up = Date.now.timeIntervalSince1970 - Double(night.upperBound)
        let share = await own.wishes.sleepShare ?? 1
        if a.offWhenUp == true, r.stillAsleep != true, up > 1_200, asleep > 180 {
            a.skipped = at; set(a)
        } else if a.later != at, let early = a.early, at.timeIntervalSinceNow <= Double(early) * 60, let need = r.needHours, asleep >= need * 60 * share, r.stillAsleep == true, UserDefaults.standard.object(forKey: "wokenEarly") as? Date != at {
            // The alarm itself stays, in case the person sleeps on.
            UserDefaults.standard.set(at, forKey: "wokenEarly"); ownStrap.play(.wake)
        }
    }

    /// What was tapped in Control Center meanwhile.
    private func takeWaiting() async {
        for w in Waiting.all.sorted(by: { $0.at < $1.at }) {
            do {
                // One mood a day, so the new one takes the place of the old.
                if w.what.mood != nil, let own { try await own.notebook.remove(Set(await own.notebook.all().filter { e in if case .mood = e.content { Calendar.current.isDate(e.date, inSameDayAs: w.at) } else { false } }.map(\.id))) }
                try await own?.notebook.put([Entry(w.what.mood.map { .mood($0) } ?? (w.what == .water ? .water(ml: 250) : .caffeine(mg: 95)), at: Int(w.at.timeIntervalSince1970))]); w.remove()
            } catch { problem = error.localizedDescription }
        }
        entries = await shown?.notebook.all() ?? []
    }

    /// What the widget for logging shows.
    private func tellLog() {
        guard !showsSample, source != .opening else { return }
        var s = LogState(day: Calendar.current.startOfDay(for: .now), language: AppLanguage.current.locale.identifier)
        for e in entries.prefix(while: { $0.date >= s.day }) where Calendar.current.isDateInToday(e.date) {
            switch e.content { case .water(let ml): s.water += ml; case .caffeine(let mg): s.caffeine += mg; case .mood(let m): s.mood = s.mood ?? m; default: break }
        }
        if s != LogState.saved, s.save() { WidgetCenter.shared.reloadTimelines(ofKind: "log") }
    }

    /// The messages that are due, always about the person's own days.
    private func once(_ e: VibrationEvent, _ day: String) {
        let key = "vibrated \(e.rawValue)"
        guard Vibrations.shared.pattern(e) != nil, UserDefaults.standard.string(forKey: key) != day else { return }
        UserDefaults.standard.set(day, forKey: key); ownStrap.play(e)
    }

    private func tell(_ own: Health) async {
        let start = Calendar.current.startOfDay(for: .now), wishes = await own.wishes
        if let a = WakeAlarm.saved { Cards.alarm(a) }
        Notices.atAnyHour = wishes.pause(on: Self.key(start)) == .nights
        guard let today = await own.results.day(Self.key(start)) else { if !Bedtime.saved.isAutomatic { Notices.bed(nil) }; Cards.bed(nil); return }
        await Notices.morning(today)
        let from = Self.key(Calendar.current.date(byAdding: .day, value: -28, to: start) ?? start)
        let earlier = await own.days().filter { $0.day >= from && $0.day < today.day }.sorted { $0.day < $1.day }
        // Somebody who said that they are ill knows it already.
        if wishes.pause(on: today.day) != .ill { Notices.unusual(today, before: earlier, cycle: await own.cycle()); await slowly(own, today) }
        let bed = tonight(today, earlier, start)?.bed
        Notices.bed(bed); Cards.bed(bed)
        // Once a day, and only while it is still news.
        if let bed, (0..<2_700).contains(Date.now.timeIntervalSince(bed)), today.stillAsleep != true { once(.bed, today.day) }
        Notices.evening(outlook.empty?.date, until: alarm.next().flatMap { $0.timeIntervalSinceNow < 86_400 && $0.timeIntervalSinceNow > 21_600 ? $0 : nil }, charging: ownStrap.paired?.facts.charging == true)
    }

    private func slowly(_ own: Health, _ today: DayRecord) async {
        guard UserDefaults.standard.bool(forKey: Notices.unusualKey), Notices.isOver(today, now: .now) else { return }
        let all = await own.days(), ill = await own.wishes.illDays(all.map(\.day))
        if let change = SlowChange(until: today.day, all, ill: ill, cycle: await own.cycle()) { Notices.slow(change) }
    }

    /// Buzzes for somebody who has sat for too long, in the hours they chose.
    private func watchSitting(_ own: Health) async {
        guard SitReminder.isOn(), ownStrap.state == .connected, training.session == nil, let since = await own.sitting(), SitReminder.isDue(since: since) else { return }
        ownStrap.play(.sit)
    }

    /// Deletes all that is on this iPhone. The band is let go first, so that nothing new arrives meanwhile.
    func deleteEverything() async {
        guard !isErasing, let own else { return }
        do { try Wipe.ask() } catch { problem = error.localizedDescription; return }
        isErasing = true
        if training.session != nil { _ = training.finish() }; ownStrap.unpair(); files.stop(); Cards.endAll()
        while isCalculating || files.isWorking || keeper.isWorking { try? await Task.sleep(for: .milliseconds(200)) }
        await own.erase()
        Wipe.clear()
        withAnimation(.fade) { isErased = true }
    }

    private func feedWidgets(_ own: Health) async {
        guard let r = await own.days().filter({ !$0.isRunning() && $0.daily.recovery != nil }).max(by: { $0.day < $1.day }) else { return }
        var s = Snapshot()
        s.day = Self.date(r.day) ?? .now; s.sleep = Score.sleep.value(r); s.recovery = Score.recovery.value(r); s.strain = Score.strain.value(r)
        s.asleep = r.daily.totalSleepMin; s.variability = r.daily.avgHrv; s.resting = r.daily.restingHr; s.language = AppLanguage.current.locale.identifier
        if r.day == Self.key(.now) { let start = Calendar.current.startOfDay(for: .now), earlier = await own.days().filter { $0.day < r.day }.sorted { $0.day < $1.day }.suffix(28); let t = tonight(r, Array(earlier), start); s.bed = t?.bed; s.need = t?.aimHours }
        if let n = NightCourse(r), n.pieces.count > 1 { s.night = n.pieces.map { [$0.start, $0.end, NightCourse.Stage.allCases.firstIndex(of: $0.stage) ?? 0] } }
        let start = Calendar.current.startOfDay(for: .now), from = start.recorded
        // In halves of an hour, so that the widgets aren't drawn anew for every heartbeat.
        s.pulseDay = start; s.pulse = Dictionary(grouping: await own.pulse(from: from, to: Int(Date.now.timeIntervalSince1970) / 1_800 * 1_800 - 1)) { ($0.start - from) / 1_800 }.map { [$0.key, Int(($0.value.reduce(0) { $0 + $1.bpm } / Double($0.value.count)).rounded())] }.sorted { $0[0] < $1[0] }
        s.workouts = await own.results.day(Self.key(start))?.workouts.map { [$0.startTs, $0.endTs] }
        if s != Snapshot.saved, s.save() { WidgetCenter.shared.reloadAllTimelines() }
    }

    func connectAppleHealth() async { if let own { await appleHealth.turnOn(own); await read() } }

    func planMessages() { Task { if let own { await tell(own) } } }

    // MARK: Entries

    /// Into what is on show, so everything can also be tried in the sample.
    func put(_ new: [Entry]) async { await put(new, in: shown); await weigh() }
    func put(_ content: Entry.Content, at: Date = .now) async { await put([Entry(content, at: at.recorded)]) }
    /// The calculations go by the newest weight that was entered.
    private func weigh() async {
        guard !showsSample, let kg = entries.lazy.compactMap({ e in if case .weight(let kg, _) = e.content { kg } else { nil } }).first, abs(kg - person.weightKg) >= 0.1 else { return }
        var p = person; p.weightKg = kg
        await set(p)
    }
    func remove(_ ids: Set<UUID>) async {
        do { try await shown?.notebook.remove(ids) } catch { problem = error.localizedDescription }
        entries = await shown?.notebook.all() ?? []
    }
    func set(_ w: Wishes) async {
        let before = wishes.pauses ?? [], share = wishes.sleepShare
        wishes = w
        do { try await shown?.set(w) } catch { problem = error.localizedDescription }
        // An illness changes what is usual, so the days after it are worked out again.
        if before != w.pauses ?? [], !showsSample { calculate() }
        // The reminder and the widgets know the bedtime too.
        if share != w.sleepShare, let own { await tell(own); await feedWidgets(own) }
    }

    /// Keeps a workout, and tells the calculation about it, so that the band's recording of it is counted as one.
    func save(_ s: Workout) async {
        await put([Entry(.workout(s), at: s.start)])
        let time = s.start..<max(s.end, s.start + 1)
        guard time.count >= 60 else { return }
        isCalculating = true
        do { try await shown?.correct(Self.key(s.start.date)) { c in c.added.append(.init(time: time)); c.removed.removeAll { $0.overlaps(time) }; c.names.append(.init(time: time, name: s.sport)) } } catch { problem = error.localizedDescription }
        isCalculating = false
        await read()
        if again { again = false; calculate() }
    }

    private func put(_ new: [Entry], in health: Health?) async {
        do { try await health?.notebook.put(new) } catch { problem = error.localizedDescription }
        entries = await shown?.notebook.all() ?? []
    }

    /// Lets the alarm that rings right now come again a little later.
    @discardableResult func snooze() -> Bool {
        guard var a = WakeAlarm.saved, let minutes = a.snooze, a.isRinging(), !a.isSnoozed() else { return false }
        a.later = .now + Double(minutes) * 60
        ownStrap.stopBuzz()
        set(a)
        return true
    }

    /// Ends the vibration of the alarm that rings right now. The next one stays as it is.
    func stopAlarm() { ownStrap.stopBuzz(); Cards.stopAlarm() }

    private func tapped(_ own: Health?) {
        if snooze() { return }
        // Whoever taps a band that is vibrating wants it to stop, and nothing else.
        if ownStrap.isAlarmOn { stopAlarm(); return }
        let now = Int(Date.now.timeIntervalSince1970)
        func keep(_ c: Entry.Content) { Task { await put([Entry(c, at: now)], in: own); ownStrap.play(.logged) } }
        switch DoubleTap.current {
        case .nothing: break
        case .water: keep(.water(ml: 250))
        case .caffeine: keep(.caffeine(mg: 95))
        case .moment: keep(.note(tr("Marked on the band")))
        case .phone: DoubleTap.ring()
        case .workout: if training.session == nil { startWorkout(UserDefaults.standard.string(forKey: "lastSport") ?? "running") } else { Task { await endWorkout() } }; ownStrap.play(.workout)
        case .lap: training.lap()
        }
    }

    static func planBackground() {
        IconActions.tell()
        let r = BGAppRefreshTaskRequest(identifier: refresh)
        r.earliestBeginDate = .now + 2 * 3_600
        try? BGTaskScheduler.shared.submit(r)
    }

    // MARK: The person's wishes

    func set(_ p: Person) async {
        do { try await own?.set(p) } catch { problem = error.localizedDescription }
        person = p
        calculate()
    }

    func set(_ a: WakeAlarm) {
        alarm = a
        a.save()
        UserDefaults.standard.removeObject(forKey: "alarmPlan")
        ownStrap.setNextAlarm(a)
        Notices.wake(a)
        SecondTry.set(a)
        Cards.alarm(a)
    }

    /// Takes over a file of another app. The results of recordings come after it, day by day.
    func importFile(_ url: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> Health.Taken {
        guard let own else { return Health.Taken() }
        let taken = try await own.importFile(url) { part in Task { @MainActor in progress(part) } }
        await showOwn()
        calculate()
        return taken
    }

    /// The person is back in the app.
    func wake() { ownStrap.wake(); Cards.always(self); training.showOutside(); planMessages(); calculate(); Task { await countSteps(); if source != .opening { await takeWaiting() }; if let own { await watchSilence(own) } } }

    /// Lets the phone's own step count teach what the motion of a WHOOP 4.0 is worth.
    func countSteps() async {
        guard let own, PhoneSteps.isOn else { return }
        let days = await PhoneSteps.lastDays()
        guard !days.isEmpty else { return }
        learned = (try? await own.learnSteps(days)) ?? 0
        let now = await own.person
        if now != person { person = now; calculate() }
    }

    /// Changes a day by hand. In the sample as well, to try it out.
    func correct(_ record: DayRecord, _ change: (inout Correction) -> Void) async {
        isCalculating = true
        do { try await shown?.correct(record.day, change) } catch { problem = error.localizedDescription }
        isCalculating = false
        await read()
        if again { again = false; calculate() }
    }

    func correction(_ record: DayRecord) async -> Correction { await shown?.corrections[record.day] ?? Correction() }

    func makeFile() async -> URL? { if let own { await files.make(own) } else { nil } }
    /// Everything on the screens as four tables in one ZIP.
    func makeTables() async -> URL? {
        let all = days.values.sorted { $0.day < $1.day }, notes = entries
        var trained: [String: [WorkoutRow]] = [:]
        for d in Set(days.keys).union(ownSessions.map { Calendar.current.startOfDay(for: $0.start.date) }) {
            let w = workouts(on: d); if !w.isEmpty { trained[Self.key(d)] = w }
        }
        let workouts = trained
        return await Task.detached(priority: .userInitiated) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(Tables.name())
            do { try Tables(all, workouts: workouts, entries: notes).write(to: url); return url } catch { return nil }
        }.value
    }
    func chooseFolder(_ url: URL) async { if let own { await files.choose(url, own) } }
    func restore(file url: URL, password: String? = nil) async -> String {
        guard let own else { return "" }
        let words = await files.restore(url, into: own, password: password)
        OwnPhoto.shared.read(); coach.read()
        goesBack = own.goesBack
        await showOwn()
        calculate()
        return words
    }

    /// Takes a restored backup back out.
    func undoRestore() async -> String {
        guard let own else { return "" }
        // Nothing may be written while the folders change places.
        while isCalculating { try? await Task.sleep(for: .milliseconds(100)) }
        isCalculating = true
        var words = tr("Everything is as it was before.")
        do { try await own.goBack() } catch { words = error.localizedDescription }
        isCalculating = false; again = false
        goesBack = own.goesBack
        OwnPhoto.shared.read(); coach.read()
        await showOwn()
        calculate()
        return words
    }

    func settle(_ o: Health.Older, keep: Bool) async {
        do { try await own?.settle(o, keep: keep) } catch { problem = error.localizedDescription }
        older = await own?.older()
        calculate()
    }

    /// Where the band is worn. What was learned about its steps begins anew.
    func set(place: Person.Place) async {
        do { try await own?.set(place: place) } catch { problem = error.localizedDescription }
        if let own { person = await own.person }
        learned = 0; calculate(); await countSteps()
    }

    func wear(_ night: Range<Int>) async -> Wear? { await shown?.wear(from: night.lowerBound, to: night.upperBound) }
    func lastRecord() async -> Date? { await shown?.lastRecord() }

    func backUp() async { if let own { await keeper.backUp(own) } }

    func restore(_ shelf: Shelf) async {
        guard let own else { return }
        await keeper.restore(shelf, into: own)
        goesBack = own.goesBack
        OwnPhoto.shared.read(); coach.read()
        await showOwn()
        calculate()
    }

    // MARK: For the charts

    /// The pulse of a whole day.
    func pulse(on day: Date) async -> [PulsePoint] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        return await shown?.pulse(from: day.recorded, to: end.recorded - 1) ?? []
    }

    func pulse(in span: ClosedRange<Date>) async -> [PulsePoint] {
        let from = span.lowerBound.recorded, to = span.upperBound.recorded
        return await shown?.pulse(from: from, to: to, step: max(15, (to - from) / 120)) ?? []
    }

    private func before(_ day: Date) -> [DayRecord] {
        let from = Calendar.current.date(byAdding: .day, value: -28, to: day) ?? day, ill = illDays
        return days.filter { from <= $0.key && $0.key < day && !ill.contains($0.value.day) }.sorted { $0.key < $1.key }.map(\.value)
    }

    /// Where a value of the night usually lies.
    func range(_ v: Vital, before day: Date) -> ClosedRange<Double>? { v.usual(Cycle.alike(before(day), on: Self.key(day), cycle)) }

    /// From the periods the person entered. Nil when they don't keep track of it.
    var cycle: Cycle? { wishes.tracksCycle ? Cycle(bleeding: entries.compactMap { e in if case .bleeding = e.content { Self.key(e.date) } else { nil } }) : nil }

    /// Only for today, and only once the night before is over.
    func tonight(_ day: Date) -> Tonight? {
        guard Calendar.current.isDateInToday(day), let today = days[day] else { return nil }
        return tonight(today, before(day), day)
    }

    private func tonight(_ today: DayRecord, _ earlier: [DayRecord], _ day: Date) -> Tonight? {
        guard !today.isRunning(), today.daily.totalSleepMin != nil else { return nil }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        let wakes = (earlier + [today]).compactMap { r in r.night.map { n in let end = n.upperBound.date; return Int(end.timeIntervalSince(Calendar.current.startOfDay(for: end))) } }
        let alarm = alarm.next(after: max(.now, today.night.map { Date(timeIntervalSince1970: Double($0.upperBound)) } ?? .now))
        guard let wake = alarm.flatMap({ Calendar.current.isDate($0, inSameDayAs: tomorrow) ? $0 : nil }) ?? Tonight.usualWake(wakes).map({ tomorrow.addingTimeInterval(Double($0)) }) else { return nil }
        return Tonight(today: today, before: earlier, formulas: formulas, wake: wake, share: wishes.sleepShare ?? 1)
    }

    /// What is usual for the person: the average of the four weeks before a day. Nil until there are five days.
    func usual(before day: Date, _ value: (DayRecord) -> Double?) -> Double? {
        let from = Calendar.current.date(byAdding: .day, value: -28, to: day) ?? day
        let values = days.filter { from <= $0.key && $0.key < day }.compactMap { value($0.value) }
        return values.count < 5 ? nil : values.reduce(0, +) / Double(values.count)
    }

    static func date(_ key: String) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2])).map(Calendar.current.startOfDay)
    }

    static func key(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
