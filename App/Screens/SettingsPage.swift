import Engine
import SwiftUI

struct SettingsPage: View {
    @Environment(Model.self) private var model
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system
    @AppStorage(Haptics.key) private var haptics = true
    @AppStorage(Color.colorfulKey) private var colorful = true
    @AppStorage(Notices.key) private var notices = false
    @AppStorage(Notices.unusualKey) private var unusual = false
    @AppStorage(Notices.batteryKey) private var battery = false
    @AppStorage(Notices.bedKey) private var bed = false
    @AppStorage("introduced") private var introduced = false
    @AppStorage(OwnName.key) private var name = ""

    var body: some View {
        SettingsForm(Text("Settings")) {
            VStack(spacing: 10) {
                NavigationLink { BandPage() } label: { BandCard() }
                TilePair {
                    NavigationLink { AlarmPage() } label: { SettingsTile("Alarm", "alarm", Text(model.alarm.next()?.formatted(.inApp.weekday(.abbreviated).hour().minute()) ?? tr("Off"))) }
                } other: {
                    NavigationLink { ProfilePage() } label: { SettingsTile("Profile", "person", name.isEmpty ? Text("For the calculations") : Text(verbatim: name)) }
                }
                TilePair {
                    NavigationLink { BackupPage() } label: { SettingsTile("Backup", "externaldrive", Text(model.files.folder ?? model.keeper.mac?.name ?? tr("Off"))) }
                } other: {
                    NavigationLink { HistoryPage() } label: { SettingsTile("Import", "square.and.arrow.down", model.tuning.whoop.isEmpty ? Text("WHOOP or NOOP") : Text("\(model.tuning.whoop.count) days")) }
                }
            }
            .buttonStyle(CardPress())
            SettingsSection {
                Toggle("Morning message", isOn: $notices).switchTint()
                    .onChange(of: notices) { ask($notices) }
                Toggle("Unusual values", isOn: $unusual).switchTint().onChange(of: unusual) { ask($unusual) }
                Toggle("Time for bed", isOn: $bed).switchTint().onChange(of: bed) { ask($bed) }
                Toggle("Band battery low", isOn: $battery).switchTint().onChange(of: battery) { ask($battery) }
            } header: { Text("Notifications") } footer: { Text("Unusual values come up when several point the way they often do before an illness. This is not a medical check.") }
            if AppleHealth.isPossible {
                SettingsSection {
                    Toggle("Apple Health", isOn: Binding { model.appleHealth.isOn } set: { on in if on { Task { await model.connectAppleHealth() } } else { model.appleHealth.turnOff() } }).switchTint()
                    if let t = model.appleHealth.trouble { Text(verbatim: t) }
                } footer: { Text("Writes heart rate, sleep, workouts and weight, and reads your weight, your cycle and workouts from other apps.") }
            }
            SettingsSection("Appearance") {
                PageLink { OwnHomePage() } label: { Text("Your Home") }
                Toggle("Colorful values", isOn: $colorful).switchTint()
                RowPicker("App language", selection: Binding { language } set: { AppLanguage.choose($0) }) { ForEach(AppLanguage.allCases) { Text($0.name).tag($0) } }
                Toggle("Haptics", isOn: $haptics).switchTint()
            }
            SettingsSection {
                Toggle("Sample", isOn: Binding { model.showsSample } set: { on in Task { if on { await model.showSample() } else { await model.showOwn() } } }).switchTint()
            } footer: { Text("Made-up days and a made-up band, to look around with. Your own data stays as it is and goes on being recorded.") }
            SettingsSection {
                Button("Show the introduction") { Task { await model.showOwn() }; UserDefaults.standard.removeObject(forKey: OnboardingView.key); introduced = false }.choiceRow()
                PageLink { CreditsPage() } label: { Text("Credits") }
            }
        }
    }

    private func ask(_ wish: Binding<Bool>) { Task { if wish.wrappedValue { wish.wrappedValue = await Notices.ask() }; model.planMessages() } }
}

/// The band with its picture, on top of the settings.
private struct BandCard: View {
    @Environment(Model.self) private var model

    var body: some View {
        let band = model.strap.paired
        HStack(spacing: 13) {
            BandPicture(family: band?.family ?? BandPicture.families[1], height: 58).frame(width: 60)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: band?.name ?? tr("Connect a band")).font(.headline)
                if band == nil { Text(verbatim: "WHOOP 4.0, 5.0, MG").font(.subheadline).foregroundStyle(.secondary) }
                else {
                    SyncLine(isShort: true).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            if let level = band?.facts.battery { HStack(spacing: 6) { BatteryBar(level: Int(level.rounded()), height: 14); BatteryLevel(level: Int(level.rounded())).font(.subheadline.weight(.medium)) } }
            CardChevron()
        }
        .padding(.horizontal, 13).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
    }
}

/// What this app is built on. The licences ask for these lines in every copy.
private struct CreditsPage: View {
    private static let text = Bundle.main.url(forResource: "NOTICE", withExtension: nil).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        SettingsForm(Text("Credits")) {
            SettingsSection {
                Text("Pulse is not made by WHOOP and has no connection to it. It is not a medical device.")
            }
            Text(verbatim: Self.text).font(.footnote.monospaced()).foregroundStyle(.secondary).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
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
                    Toggle("Message on the iPhone too", isOn: bind(\.alsoPhone)).switchTint()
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
            if model.alarm.isOn {
                SettingsSection {
                    RowPicker("Wake me earlier", selection: bind(\.early)) { Text("Never").tag(Int?.none); ForEach([15, 30, 45], id: \.self) { Text("Up to \($0) min").tag(Int?.some($0)) } }
                    Toggle("Off when I'm already up", isOn: Binding { model.alarm.offWhenUp == true } set: { v in change { $0.offWhenUp = v ? true : nil } }).switchTint()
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
