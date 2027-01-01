import Engine
import Link
import SwiftUI
import Vault

/// How the band is doing: the one thing that matters first, and what that was read from below it.
struct BandHealthPage: View {
    @Environment(Model.self) private var model
    @State private var night: Wear?
    @State private var last: Date?
    @State private var isKnown = false

    private var record: DayRecord? { model.days[Calendar.current.startOfDay(for: .now)].flatMap { $0.isRunning() ? nil : $0 } }

    var body: some View {
        let strap = model.strap, facts = strap.paired?.facts ?? Facts(), isNear = strap.state == .connected
        let state = BandState.of(hasTrouble: strap.paired == nil || strap.trouble != nil, isNear: isNear, battery: facts.battery, isCharging: facts.charging == true, lastSync: strap.lastSync, lastRecord: model.showsSample ? .now : last, isWorn: facts.worn, night: night)
        SettingsForm(Text("How is my band doing?")) {
            if isKnown {
                VStack(spacing: 8) {
                    Image(systemName: icon(state)).font(.system(size: 40)).foregroundStyle(state == .good ? AnyShapeStyle(Tones.good) : AnyShapeStyle(Color.soft)).padding(.bottom, 4).accessibilityHidden(true)
                    Text(verbatim: title(state)).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(verbatim: help(state)).font(.subheadline).foregroundStyle(Color.soft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 14).padding(.horizontal, 10).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    tile("Last night", "moon.fill", night.map { "\(Int(($0.recorded * 100).rounded())) %" } ?? "–", tr("recorded"), night?.recorded)
                    tile("Skin contact", "waveform.path.ecg", night.flatMap { $0.beats > 0 ? "\(Int(($0.beats * 100).rounded())) %" : nil } ?? "–", tr("with clean heartbeats"), night?.beats)
                    tile("Battery", "battery.75percent", facts.battery.map { "\(Int($0.rounded())) %" } ?? "–", facts.charging == true ? tr("Charging") : model.batteryEnds.map { tr("until \($0.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated)))") } ?? "", facts.battery.map { $0 / 100 }, isWide: true)
                    tile("Connection", "antenna.radiowaves.left.and.right", isNear ? tr("Connected") : tr("Out of reach"), strap.lastSync.map { $0.formatted(.relative(presentation: .named).locale(AppLanguage.current.locale)) } ?? tr("Not synced yet"), nil)
                }
                drain.padding(.top, -20)
                SettingsSection { ShareLink(item: strap.report) { Text("Share the connection log") }.choiceRow() } footer: { Text("Has no name, no serial number and nothing about your body.") }
            }
        }
        .task(id: strap.lastSync) {
            if let n = record?.night { night = await model.wear(n) } else { night = nil }
            last = await model.lastRecord()
            withAnimation(.fade) { isKnown = true }
        }
    }

    /// What a day costs, against earlier charges.
    @ViewBuilder private var drain: some View {
        let o = model.outlook, now = model.showsSample ? 13.0 : o.rate, usual = model.showsSample ? 12.0 : o.usual
        if let now {
            VStack(spacing: 10) {
                Tile("Battery use", "bolt.fill") { Headline(value: "\(now.digits(0)) %", caption: usual.map { tr("a day, usually \($0.digits(0)) %") } ?? tr("a day"), isWide: true, font: .title2) }
                if !model.showsSample, o.isHigh { Note("That is clearly more than in earlier charges. Live heart rate and frequent syncing use the most.") }
            }
        }
    }

    private func tile(_ name: LocalizedStringKey, _ icon: String, _ value: String, _ caption: String, _ part: Double?, isWide: Bool = false) -> some View {
        Tile(name, icon) {
            // The battery has its day beside the number. That way its card is as high as the one of the connection, which has no bar, and nothing stays empty.
            Headline(value: value, caption: caption, isWide: isWide, font: .title2)
            if let part { Gauge(part: part, color: part > 0.8 ? Tones.good : part > 0.2 ? Color.soft : Tones.bad, height: 6).padding(.top, 4) }
        }
    }

    private func icon(_ s: BandState) -> String {
        switch s { case .good: "checkmark.circle.fill"; case .trouble: "exclamationmark.triangle.fill"; case .flat, .low: "battery.25percent"; case .away: "antenna.radiowaves.left.and.right.slash"; case .behind: "arrow.triangle.2.circlepath"; case .notWorn: "moon.zzz.fill"; case .gaps, .fewBeats: "waveform.path.ecg" }
    }
    private func title(_ s: BandState) -> String {
        switch s {
        case .good: tr("Everything is fine"); case .trouble: model.strap.paired == nil ? tr("No band is connected.") : tr("The connection has a problem"); case .flat: tr("The battery is probably empty"); case .low: tr("Charge your band"); case .away: tr("The band is out of reach")
        case .behind: tr("Still catching up"); case .notWorn: tr("Hardly worn last night"); case .gaps: tr("Last night has gaps"); case .fewBeats: tr("The band sits too loosely")
        }
    }
    private func help(_ s: BandState) -> String {
        switch s {
        case .good: tr("It records without gaps and syncs by itself.")
        case .trouble: model.strap.trouble ?? tr("Connect one on the page before.")
        case .flat: tr("It was nearly empty when it was last heard. Charge it, then it connects by itself.")
        case .low: tr("At less than 15 percent it may not last through the night.")
        case .away: tr("It keeps recording for days on its own and sends everything once it is near your iPhone again.")
        case .behind: tr("The band has older recordings that it is still sending. Keep it near your iPhone.")
        case .notWorn: tr("Less than half of the night was recorded, so its values say little.")
        case .gaps: tr("Parts of the night are missing. This happens when the band slips or the battery is low.")
        case .fewBeats: tr("There were few clean heartbeats. Wear it a little tighter, a finger above the wrist bone.")
        }
    }
}

/// Older recordings of a band that was connected for the first time, with the question whose they are.
struct OlderRows: View {
    let older: Health.Older
    @Environment(Model.self) private var model
    @State private var deletes = false
    @State private var isBusy = false

    var body: some View {
        SettingsSection {
            LabeledContent("Older recordings") { Text("\(older.days) days") }
            if isBusy { HStack(spacing: 10) { ProgressView(); Text("One moment") } }
            else {
                Button("They are mine, keep them") { settle(true) }
                Button("Delete them", role: .destructive) { deletes = true }.foregroundStyle(.red)
                    .confirmationDialog("Delete the older recordings?", isPresented: $deletes, titleVisibility: .visible) { Button("Delete", role: .destructive) { settle(false) } } message: { Text("The band has already handed them over, so they can't be fetched again.") }
            }
        } footer: { Text("They were on the band before you connected it. Until you decide, they don't count.") }
    }
    private func settle(_ keep: Bool) { isBusy = true; Task { await model.settle(older, keep: keep); isBusy = false } }
}

/// Asks once, as soon as the band has sent everything. Later it can still be answered on the page of the band.
struct OlderQuestion: ViewModifier {
    @Environment(Model.self) private var model
    @AppStorage("askedAboutOlder") private var asked = ""
    @State private var isAsking = false

    func body(content: Content) -> some View {
        let older = model.older, isSyncing = { if case .running = model.strap.sync { true } else { false } }()
        content
            .onChange(of: isSyncing ? nil : older, initial: true) { if let older, !isSyncing, !model.showsSample, asked != older.band { asked = older.band; isAsking = true } }
            .alert("Are the older recordings yours?", isPresented: $isAsking, presenting: older) { o in
                Button("Keep them") { Task { await model.settle(o, keep: true) } }
                Button("Decide later", role: .cancel) {}
            } message: { Text("Your band already had \($0.days) days on it. If somebody else wore it before you, you can delete them on the page of the band.") }
    }
}
