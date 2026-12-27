import Engine
import SwiftUI

/// Everything that can be set, one line each with what is set now. The details are one tap away.
struct SettingsPage: View {
    @Environment(Model.self) private var model
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system
    @AppStorage(Theme.key) private var theme = Theme.system
    @AppStorage(CoachService.key) private var service = CoachService.none
    @AppStorage("introduced") private var introduced = false
    @State private var opensBand = false
    @AppStorage(AppLock.key) private var locks = false
    @AppStorage(OwnName.key) private var name = ""

    var body: some View {
        SettingsForm(Text("Settings")) {
            VStack(spacing: 14) {
                BandButton { opensBand = true } label: { BandCard(isRed: $0) }.buttonStyle(CardPress())
                SettingsSection {
                    row("Profile", "person.fill", .sleep, name.isEmpty ? nil : Text(verbatim: name)) { ProfilePage() }
                    row("Alarm", "alarm.fill", .stress, Text(verbatim: model.alarm.next()?.formatted(.inApp.weekday(.abbreviated).hour().minute()) ?? tr("Off"))) { AlarmPage() }
                    row("Notifications", "bell.fill", .heart) { NoticesPage() }
                    row("Coach", "sparkles", .strain, Text(verbatim: service.name)) { CoachSettings() }
                }
                SettingsSection {
                    row("Appearance", "circle.lefthalf.filled", nil, Text(theme.name)) { LookPage() }
                    HStack(spacing: 14) { RowIcon("globe", .strain); RowPicker("Language", selection: Binding { language } set: { AppLanguage.choose($0) }) { ForEach(AppLanguage.allCases) { Text($0.name).tag($0) } } }
                }
                SettingsSection {
                    row("Backup", "externaldrive.fill", .health, Text(verbatim: model.files.folder ?? model.keeper.mac?.name ?? tr("Off"))) { BackupPage() }
                    row("Import", "square.and.arrow.down.fill", .sleep, model.tuning.whoop.isEmpty ? nil : Text("\(model.tuning.whoop.count) days")) { HistoryPage() }
                    HStack(spacing: 14) { RowIcon("lock.fill", .stress); Toggle("Ask for Face ID or code", isOn: $locks).lineLimit(1).minimumScaleFactor(0.75).switchTint() }
                        .onChange(of: locks) { if locks { Task { if !AppLock.isPossible { locks = false } else if !(await AppLock.ask(tr("Lock Loop"))) { locks = false } } } }
                    if AppleHealth.isPossible { row("Apple Health", "heart.fill", .heart, Text(model.appleHealth.isOn ? "On" : "Off")) { HealthLinkPage() } }
                }
                #if targetEnvironment(simulator)
                // Only to try the app without a band. On an iPhone it isn't there.
                SettingsSection { HStack(spacing: 14) { RowIcon("eye.fill", .steps); Toggle("Sample", isOn: Binding { model.showsSample } set: { on in Task { if on { await model.showSample() } else { await model.showOwn() } } }).switchTint() } }
                #endif
                SettingsSection {
                    Button { Task { await model.showOwn() }; UserDefaults.standard.removeObject(forKey: OnboardingView.key); UserDefaults.standard.removeObject(forKey: TourView.key); introduced = false } label: { HStack(spacing: 14) { RowIcon("hand.wave.fill", .stress); Text("Show the introduction") } }.choiceRow()
                    row("Credits", "info.circle.fill", nil) { CreditsPage() }
                }
            }
        }
        .navigationDestination(isPresented: $opensBand) { BandPage() }
    }

    private func row(_ name: LocalizedStringKey, _ icon: String, _ tone: Tone?, _ value: Text? = nil, @ViewBuilder page: () -> some View) -> some View {
        PageLink(destination: page) {
            HStack(spacing: 14) {
                RowIcon(icon, tone)
                Text(name).layoutPriority(1)
                Spacer(minLength: 8)
                value.foregroundStyle(Color.soft)
            }
            .lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

/// The icon at the beginning of a row, in the color of what it stands for.
struct RowIcon: View {
    let name: String, tone: Tone?
    @Environment(\.tones) private var tones
    init(_ name: String, _ tone: Tone? = nil) { self.name = name; self.tone = tone }
    var body: some View { Image(systemName: name).font(.system(size: 18)).foregroundStyle(tone.map { AnyShapeStyle(tones($0)) } ?? AnyShapeStyle(Color.soft)).frame(width: 26).accessibilityHidden(true) }
}

/// How the app looks: light or dark, what lies behind the pages, and the cards of Home.
struct LookPage: View {
    @AppStorage(Haptics.key) private var haptics = true
    @AppStorage(Color.colorfulKey) private var colorful = true

    var body: some View {
        SettingsForm(Text("Appearance")) {
            SettingsSection { ThemePicker() }
            SettingsSection("Background") { ScenePicker() }
            HomeIconPicker()
            SettingsSection {
                Toggle("Colorful values", isOn: $colorful).switchTint()
                Toggle("Haptics", isOn: $haptics).switchTint()
            }
        }
    }
}

struct NoticesPage: View {
    @Environment(Model.self) private var model
    @AppStorage(Notices.key) private var notices = false
    @AppStorage(Notices.unusualKey) private var unusual = false
    @AppStorage(Notices.batteryKey) private var battery = false
    @AppStorage(Notices.bedKey) private var bed = false

    var body: some View {
        SettingsForm(Text("Notifications")) {
            SettingsSection {
                Toggle("Morning message", isOn: $notices).switchTint().onChange(of: notices) { ask($notices) }
                Toggle("Time for bed", isOn: $bed).switchTint().onChange(of: bed) { ask($bed) }
                Toggle("Band battery low", isOn: $battery).switchTint().onChange(of: battery) { ask($battery) }
                Toggle("Unusual values", isOn: $unusual).switchTint().onChange(of: unusual) { ask($unusual) }
            } footer: { Text("The battery message also comes in the evening when the band won't last through the night. Unusual values come up when several point the way they often do before an illness. This is not a medical check.") }
        }
    }

    private func ask(_ wish: Binding<Bool>) { Task { if wish.wrappedValue { wish.wrappedValue = await Notices.ask() }; model.planMessages() } }
}

private struct HealthLinkPage: View {
    @Environment(Model.self) private var model
    var body: some View {
        SettingsForm(Text("Apple Health")) {
            SettingsSection {
                Toggle("Apple Health", isOn: Binding { model.appleHealth.isOn } set: { on in if on { Task { await model.connectAppleHealth() } } else { model.appleHealth.turnOff() } }).switchTint()
                if let t = model.appleHealth.trouble { Text(verbatim: t) }
            } footer: { Text("Writes heart rate, sleep, workouts and weight, and reads your weight, your cycle and workouts from other apps.") }
        }
    }
}

/// The band with its picture, on top of the settings.
private struct BandCard: View {
    let isRed: Bool
    @Environment(Model.self) private var model

    var body: some View {
        let band = model.strap.paired
        HStack(spacing: 13) {
            BandPicture(hasPack: model.strap.state == .connected && band?.facts.hasPack() == true, family: band?.family ?? BandPicture.families[1], height: 58).frame(width: 60)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: isRed ? tr("Bluetooth is off") : band?.name ?? tr("Connect a band")).font(.headline).foregroundStyle(isRed ? AnyShapeStyle(Color.softRed) : AnyShapeStyle(.primary)).contentTransition(.opacity)
                if band == nil { Text(verbatim: "WHOOP 4.0, 5.0, MG").font(.subheadline).foregroundStyle(Color.soft) }
                else {
                    SyncLine(isShort: true).font(.subheadline).foregroundStyle(Color.soft)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            if let level = band?.facts.battery { BatteryRing(level: Int(level.rounded())) }
            CardChevron()
        }
        .padding(.horizontal, 13).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
    }
}

/// The people whose work the app is built on. A tap opens their project.
private struct CreditsPage: View {
    private struct Maker: Identifiable { let user: String, project: String, part: LocalizedStringKey; var id: String { user } }
    private static let first = Maker(user: "ryanbr", project: "noop", part: "Where it all began")
    private static let others = [
        Maker(user: "DX23876", project: "noop_forge", part: "Protocol and calculations"), Maker(user: "b-nnett", project: "goose", part: "How the WHOOP 5.0 and MG speak"),
        Maker(user: "johnmiddleton12", project: "my-whoop", part: "How the WHOOP 4.0 speaks"), Maker(user: "OpenStrap", project: "edge", part: "Reading the ECG"), Maker(user: "majcheradam", project: "whoop-formulas", part: "Formulas of the scores"), Maker(user: "kbank918", project: "BioLog", part: "Strain and regularity"),
    ]
    private static let text = Bundle.main.url(forResource: "NOTICE", withExtension: nil).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        SettingsForm(Text("Credits")) {
            VStack(spacing: 14) {
                link(Self.first) {
                    VStack(spacing: 4) {
                        Face(user: Self.first.user, size: 84).padding(.bottom, 8)
                        Text(verbatim: "NOOP").font(.title2.weight(.bold))
                        Text(verbatim: "@\(Self.first.user)").font(.subheadline).foregroundStyle(Color.soft)
                        Text(Self.first.part).font(.subheadline)
                    }
                    .padding(.vertical, 22).frame(maxWidth: .infinity).cardSurface()
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                    ForEach(Self.others) { m in
                        link(m) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .top) { Face(user: m.user, size: 46); Spacer(); Image(systemName: "arrow.up.forward").font(.caption.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true) }.padding(.bottom, 8)
                                Text(verbatim: m.project).font(.headline)
                                Text(verbatim: "@\(m.user)").font(.footnote).foregroundStyle(Color.soft)
                                Text(m.part).font(.footnote).padding(.top, 3)
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
                        }
                    }
                    Link(destination: URL(string: "https://open-meteo.com")!) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .top) { Image(systemName: "cloud.sun.fill").font(.title3).foregroundStyle(Color.soft).frame(width: 46, height: 46).background(Color.primary.opacity(0.08), in: .circle); Spacer(); Image(systemName: "arrow.up.forward").font(.caption.weight(.bold)).foregroundStyle(.tertiary) }.accessibilityHidden(true).padding(.bottom, 8)
                            Text(verbatim: "Open-Meteo").font(.headline)
                            Text(verbatim: "CC BY 4.0").font(.footnote).foregroundStyle(Color.soft)
                            Text("Weather").font(.footnote).padding(.top, 3)
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
                    }
                    .buttonStyle(CardPress())
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            SettingsSection {
                PageLink { SettingsForm(Text("Licenses")) { Text(verbatim: Self.text).font(.footnote.monospaced()).foregroundStyle(Color.soft).textSelection(.enabled).environment(\.layoutDirection, .leftToRight) } } label: { Text("Licenses") }
            } footer: { Text("Loop is not made by WHOOP and has no connection to it. It is not a medical device.") }
        }
    }

    private func link(_ m: Maker, @ViewBuilder _ label: () -> some View) -> some View {
        Link(destination: URL(string: "https://github.com/\(m.user)/\(m.project)")!, label: label).buttonStyle(CardPress()).accessibilityElement(children: .combine)
    }

    /// The picture from the person's GitHub profile. Without a connection it is the first letter.
    private struct Face: View {
        let user: String, size: CGFloat
        var body: some View {
            AsyncImage(url: URL(string: "https://github.com/\(user).png?size=\(Int(size * 3))"), transaction: Transaction(animation: .fade)) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else { Text(verbatim: user.prefix(1).uppercased()).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(Color.soft).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.08)) }
            }
            .frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
        }
    }
}

struct AlarmPage: View {
    @Environment(Model.self) private var model
    @AppStorage(Notices.bedKey) private var remindsOfBed = false
    @State private var bedtime = Bedtime.saved

    var body: some View {
        let isAuto = bedtime.isAutomatic, tonight = model.tonight(Calendar.current.startOfDay(for: .now))?.bed
        let isNew = model.strap.paired.map { $0.family != "whoop4" } ?? false
        SettingsForm(Text("Alarm")) {
            SettingsSection {
                Toggle("Wake me with the band", isOn: bind(\.isOn)).switchTint()
                if model.alarm.isOn {
                    Toggle("Notify me on the iPhone too", isOn: bind(\.alsoPhone)).switchTint()
                        .onChange(of: model.alarm.alsoPhone, initial: true) { if model.alarm.alsoPhone { Task { _ = await Notices.ask() } } }
                }
            } footer: {
                if isNew { Text("On a WHOOP 5.0 or MG this is experimental: only a few people have seen it work. Don't rely on it alone.") }
                else { Text("The band vibrates at this time. It has to have been near your iPhone since the last alarm. Set another alarm for anything important.") }
            }
            if model.alarm.isOn {
                SettingsSection("Days") {
                    ForEach(Self.week, id: \.self) { day in
                        HStack(spacing: 14) {
                            Text(verbatim: Self.name(day)).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer(minLength: 0)
                            if model.alarm.days.contains(day) { DatePicker(Self.name(day), selection: time(day), displayedComponents: .hourAndMinute).labelsHidden().padding(.vertical, -4) }
                            Toggle(Self.name(day), isOn: Binding { model.alarm.days.contains(day) } set: { on in change { if on { $0.days.insert(day) } else if $0.days.count > 1 { $0.days.remove(day) } } }).labelsHidden().switchTint()
                        }
                    }
                }
            }
            SettingsSection {
                Toggle("Another time for one day", isOn: Binding { model.alarm.onceAhead() != nil } set: { on in change { $0.once = on ? Self.tomorrow($0) : nil } }).switchTint()
                if let once = model.alarm.onceAhead() {
                    DatePicker("Alarm", selection: Binding { once } set: { d in change { $0.once = max(d, .now + 60) } }, in: Date.now...(Calendar.current.date(byAdding: .day, value: 6, to: .now) ?? .now), displayedComponents: [.date, .hourAndMinute]).lineLimit(1)
                }
            } footer: { Text("It takes the place of the usual alarm on that day and then switches itself off.") }
            if model.alarm.isActive() {
                SettingsSection {
                    RowPicker("Wake me earlier", selection: bind(\.early)) { Text("Never").tag(Int?.none); ForEach([15, 30, 45], id: \.self) { Text("Up to \($0) min").tag(Int?.some($0)) } }
                    Toggle("Off when I'm already up", isOn: Binding { model.alarm.offWhenUp == true } set: { v in change { $0.offWhenUp = v ? true : nil } }).switchTint()
                    Toggle("Again if I fall back asleep", isOn: Binding { model.alarm.again == true } set: { v in change { $0.again = v ? true : nil } }).switchTint()
                    RowPicker("iPhone rings later", selection: bind(\.secondTry)) { Text("Never").tag(Int?.none); ForEach([5, 10, 15, 20], id: \.self) { Text("After \($0) min").tag(Int?.some($0)) } }
                        .onChange(of: model.alarm.secondTry) { if model.alarm.secondTry != nil { Task { await SecondTry.ask(); SecondTry.set(model.alarm) } } }
                } footer: { SecondTry.ringsAloud ? Text("Earlier only when you have slept enough, and your set time still counts. The iPhone rings like its own alarm, also when it is silent. Earlier and off need the band near your iPhone.") : Text("Earlier only when you have slept enough, and your set time still counts. Before iOS 26 the iPhone can only send a message, which stays quiet when it is silent. Earlier and off need the band near your iPhone.") }
            }
            SettingsSection {
                Toggle("Time for bed", isOn: $remindsOfBed).switchTint().onChange(of: remindsOfBed) { Task { if remindsOfBed { remindsOfBed = await Notices.ask() }; model.planMessages() } }
                if remindsOfBed {
                    RowPicker("Bedtime", selection: $bedtime.isAutomatic) { Text("By sleep need").tag(true); Text("Own time").tag(false) }
                    if isAuto { if let tonight { LabeledContent("Tonight") { Text(verbatim: tonight.formatted(.inApp.hour().minute())) } } }
                    else { DatePicker("In bed by", selection: Binding { Calendar.current.date(bySettingHour: bedtime.minutes / 60, minute: bedtime.minutes % 60, second: 0, of: .now) ?? .now } set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); bedtime.minutes = (c.hour ?? 22) * 60 + (c.minute ?? 30) }, displayedComponents: .hourAndMinute) }
                    RowPicker("Reminder", selection: $bedtime.lead) { Text("On time").tag(0); ForEach([15, 30, 45, 60, 90], id: \.self) { Text("\($0) min before").tag($0) } }
                }
            } header: { Text("Evening") } footer: { Text("By sleep need, it is worked out each day from your strain, your missing sleep and when you get up.") }
            .onChange(of: bedtime) { bedtime.save(); model.planMessages() }
        }
    }

    /// Tomorrow at the usual time, to be changed from there.
    private static func tomorrow(_ a: WakeAlarm) -> Date {
        let d = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now, t = a.time(on: Calendar.current.component(.weekday, from: d))
        return Calendar.current.date(bySettingHour: t / 60, minute: t % 60, second: 0, of: d) ?? d
    }

    private static var week: [Int] { (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 } }
    private static func name(_ day: Int) -> String {
        var c = Calendar.current; c.locale = AppLanguage.current.locale
        return c.standaloneWeekdaySymbols[day - 1]
    }
    private func time(_ day: Int) -> Binding<Date> {
        Binding { let t = model.alarm.time(on: day); return Calendar.current.date(bySettingHour: t / 60, minute: t % 60, second: 0, of: .now) ?? .now } set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            change { $0.set((c.hour ?? 7) * 60 + (c.minute ?? 0), on: day) }
        }
    }
    private func change(_ what: (inout WakeAlarm) -> Void) { var a = model.alarm; what(&a); a.skipped = nil; model.set(a) }
    private func bind<T>(_ path: WritableKeyPath<WakeAlarm, T>) -> Binding<T> { Binding { model.alarm[keyPath: path] } set: { v in change { $0[keyPath: path] = v } } }
}
