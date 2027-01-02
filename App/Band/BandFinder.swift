import Link
import SwiftUI

/// What has to be done before a band lets itself be paired.
struct PairingSteps: View {
    var body: some View {
        NumberedRow(number: 1, text: "Close the WHOOP app")
        NumberedRow(number: 2, text: "Forget the band in Bluetooth")
        // While it thinks that it is being worn, it doesn't go into pairing mode.
        NumberedRow(number: 3, text: "Take it off, hold it upright")
        NumberedRow(number: 4, text: "Tap it until it blinks blue")
    }
}

/// Looks for the band by itself, shows which one it is and connects it. Used by the introduction and the band's own page.
struct BandFinder: View {
    var height: CGFloat = 190
    @Environment(Model.self) private var model
    /// Until a band is found, the pictures of both kinds take turns.
    @State private var turn = 1

    private var strap: Strap { model.strap }
    private var hasBluetooth: Bool { strap.state != .off && strap.state != .denied }
    private var isConnected: Bool { strap.paired != nil && strap.state == .connected }
    /// The kind that is near, once it is known.
    private var family: String? { strap.paired?.family ?? (Set(strap.found.map(\.family)).count == 1 ? strap.found[0].family.rawValue : nil) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ZStack {
                BandWaves(isSearching: !isConnected).frame(width: height * 1.8, height: height * 1.8).opacity(strap.state == .searching || strap.state == .connecting || isConnected ? 1 : 0)
                let shown = family ?? BandPicture.families[turn], needsLight = hasBluetooth && !isConnected && (strap.found.isEmpty || strap.state == .refused)
                BandPicture(isPairing: needsLight, family: shown, height: height).id("\(shown)\(needsLight)").transition(.swap)
            }
            .frame(maxWidth: .infinity).frame(height: height * 1.35)
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                Text(text).foregroundStyle(Color.soft)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4).id(title).transition(.opacity)
            details
        }
        .animation(.move, value: strap.state).animation(.move, value: strap.found).animation(.move, value: strap.mustChoose).animation(.fade, value: turn)
        .animation(.move, value: strap.paired?.facts.locked).haptic(.success, trigger: isConnected)
        .task(id: strap.state) { if strap.state == .none, strap.paired == nil { strap.search() } }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(3.5)); if family == nil { turn = 1 - turn } } }
        .onChange(of: isConnected, initial: true) { strap.setLive(isConnected) }
        .onAppear { strap.setPatient(true) }
        .onDisappear { strap.setPatient(false); strap.setLive(false); strap.stopSearching() }
    }

    @ViewBuilder private var details: some View {
        if !hasBluetooth { EmptyView() }
        else if let band = strap.paired, strap.state != .refused {
            SettingsSection {
                LabeledContent("Band") { Text(verbatim: band.name) }
                LabeledContent("Battery") { if let level = band.facts.battery { BatteryLevel(level: Int(level.rounded())) } else { Text(verbatim: "–") } }
                LabeledContent("Heart rate") { if let beat = strap.beat { Text("\(beat) bpm").monospacedDigit().contentTransition(.numericText()) } else { Text(verbatim: "–") } }
                Button("Not my band") { strap.searchForAnother() }.choiceRow()
            }
        } else if strap.mustChoose {
            SettingsSection { ForEach(strap.found) { FoundRow(band: $0) } }
        } else if strap.state == .searching || strap.state == .refused || strap.state == .none {
            SettingsSection { PairingSteps() }
            if strap.state == .refused { SettingsSection { ShareLink(item: strap.report) { Text("Share the connection log") }.choiceRow() } footer: { Text("Has no name, no serial number and nothing about your body.") } }
        }
    }

    private var title: String {
        switch strap.state {
        case .off: return tr("Bluetooth is off")
        case .denied: return tr("No Bluetooth")
        case .refused: return strap.isStale ? tr("Forget the old pairing") : tr("Tap it until it blinks blue")
        default: break
        }
        if isConnected, strap.paired?.facts.locked == true { return tr("This band won't work with Loop") }
        if let band = strap.paired { return isConnected ? tr("\(BandPage.kind(band)) connected") : tr("\(BandPage.kind(band)) found") }
        return strap.mustChoose ? tr("Which one is yours?") : strap.isHeld ? tr("Another app has it") : tr("Looking for your band")
    }

    private var text: String {
        switch strap.state {
        case .off: return tr("Turn it on in Control Center. Loop then looks for your band by itself.")
        case .denied: return strap.trouble ?? ""
        case .refused: return strap.isStale ? strap.trouble ?? "" : tr("It is there but isn't in pairing mode yet. While it thinks it is being worn, it refuses to pair. So take it off and hold it upright for a moment.")
        default: break
        }
        if isConnected, let facts = strap.paired?.facts {
            if facts.locked { return tr("Its firmware keeps the recordings from other apps, so sleep, recovery and strain would stay empty. Only the live heart rate may work. You can still look around and import your WHOOP history.") }
            if let warning = facts.warning { return warning }
        }
        if strap.paired != nil { return isConnected ? tr("From now on it sends everything by itself.") : tr("Keep it close. Tap Pair if your iPhone asks.") }
        return strap.mustChoose ? tr("There are several bands around you. The closest is on top.")
            : strap.isHeld ? tr("Your band is still connected to WHOOP, NOOP or a similar app. Close that app and it goes on here by itself.") : tr("The app sees by itself which one you have and connects it.")
    }
}

extension Facts {
    /// Said while the band still sends everything but its firmware can stop that.
    var warning: String? {
        guard !locked, canLock else { return nil }
        guard let passEnds, passEnds > .now else { return tr("It works now, but its firmware can keep the recordings from other apps later.") }
        return tr("It sends its recordings until \(passEnds.formatted(.inApp.day().month(.wide))). After that it only goes on once the WHOOP app has been connected to it again.")
    }
}
