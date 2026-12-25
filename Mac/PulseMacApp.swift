import CoreImage.CIFilterBuiltins
import Handoff
import ServiceManagement
import SwiftUI

/// Lives in the menu bar and keeps the backup of the iPhone.
@main struct PulseMacApp: App {
    @State private var desk = Desk()
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system

    var body: some Scene {
        MenuBarExtra("Pulse", systemImage: desk.server.isBusy ? "arrow.triangle.2.circlepath" : "waveform.path.ecg") {
            DeskView().id(language).environment(desk).environment(\.locale, language.locale).environment(\.layoutDirection, language.layoutDirection)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor @Observable final class Desk {
    let server: MacServer
    private(set) var pairing: Pairing
    @ObservationIgnored private var awake: NSObjectProtocol?

    init() {
        let name = Host.current().localizedName ?? "Mac"
        server = MacServer(folder: URL.applicationSupportDirectory.appending(path: "Pulse/Backups", directoryHint: .isDirectory))
        pairing = Keychain.load("pairing").flatMap { try? JSONDecoder().decode(Pairing.self, from: $0) } ?? Pairing(code: Pairing.makeCode(), name: name)
        pairing.name = name
        // macOS slows apps down that have no window, and then the iPhone wouldn't find this one.
        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Waiting for the iPhone")
        keep()
    }

    /// Locks out every iPhone that used the old code. The backups stay.
    func makeNewCode() { pairing.code = Pairing.makeCode(); keep() }

    private func keep() {
        if let d = try? JSONEncoder().encode(pairing) { Keychain.save(d, as: "pairing") }
        server.start(pairing)
    }
}

private struct DeskView: View {
    @Environment(Desk.self) private var desk
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system
    @State private var showsCode = false
    @State private var starts = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(status).font(.headline).lineLimit(1)
            if let problem = desk.server.problem { Text(problem).font(.callout).foregroundStyle(.red) }
            ForEach(desk.server.shelves) { shelf in
                VStack(alignment: .leading, spacing: 2) {
                    Text(shelf.name).fontWeight(.medium)
                    Text(verbatim: "\(tr("\(shelf.days) days")), \(shelf.bytes.formatted(.byteCount(style: .file).locale(language.locale)))").foregroundStyle(.secondary)
                    Text("Last backup \(shelf.made.formatted(.relative(presentation: .named).locale(language.locale)))").foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            if showsCode || desk.server.shelves.isEmpty { code }
            Divider()
            if !desk.server.shelves.isEmpty { Button(showsCode ? "Hide the code" : "Connect an iPhone") { showsCode.toggle() } }
            Button("Show backups in Finder") { NSWorkspace.shared.open(desk.server.folder) }
            Toggle("Open at login", isOn: $starts).toggleStyle(.checkbox)
                .onChange(of: starts) { do { if starts { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { starts = SMAppService.mainApp.status == .enabled } }
            Picker("Language", selection: Binding { language } set: { AppLanguage.choose($0) }) { ForEach(AppLanguage.allCases) { Text($0.name).tag($0) } }
            Button("Quit Pulse") { NSApp.terminate(nil) }
        }
        .buttonStyle(.plain).padding(16).frame(width: 280, alignment: .leading)
    }

    private var status: String { desk.server.isBusy ? tr("Receiving a backup") : desk.server.isRunning ? tr("Ready for your iPhone") : tr("Starting") }

    private var code: some View {
        VStack(spacing: 10) {
            if let image = Self.qr(desk.pairing.link.absoluteString) {
                Image(decorative: image, scale: 1).interpolation(.none).resizable().frame(width: 180, height: 180).padding(10).background(.white, in: .rect(cornerRadius: 12))
                    .accessibilityElement().accessibilityLabel("QR code to connect your iPhone")
            }
            Text(desk.pairing.spaced).font(.body.monospaced()).textSelection(.enabled)
            Text("Scan this with the Camera app on your iPhone, or type the code there in Settings, under Backup on Mac. Both need to be on the same network.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("New code") { desk.makeNewCode() }
        }
        .frame(maxWidth: .infinity)
    }

    private static func qr(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
