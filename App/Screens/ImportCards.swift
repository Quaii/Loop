import Engine
import SwiftUI
import UniformTypeIdentifiers

extension FileOrigin {
    static let main: [FileOrigin] = [.loop, .noop, .whoop], others: [FileOrigin] = [.forge, .aura, .zhoop, .atria, .edge]

    var name: String {
        switch self { case .loop: "Loop"; case .noop: "NOOP"; case .whoop: "WHOOP"; case .forge: "Forge"; case .aura: "Aura"; case .zhoop: "Zhoop"; case .atria: "Atria"; case .edge: "Edge" }
    }
    /// Where the file comes from and what is in it.
    fileprivate var how: String {
        switch self {
        case .loop: tr("A .loop file you saved before, also from another iPhone. It adds to what is here and deletes nothing.")
        case .whoop: tr("In the WHOOP app, open More, App Settings, Data Export. You get a ZIP file by email. The app reads it here on this iPhone.")
        case .noop: tr("In NOOP, make a backup under Backup & Sync and save it to Files. Recordings, results, your changes, the journal, sets with weights and blood values come over, and the days are calculated anew here.")
        case .forge, .aura, .zhoop: tr("In \(name), save a backup to Files. Recordings, results, your changes, the journal, sets with weights and blood values come over.")
        case .atria: tr("In Atria, tap the export symbol on the page of the band and save the ZIP to Files. Days, nights, workouts and sets come over, the recorded heart rate doesn't.")
        case .edge: tr("In Edge, export the full database as a .db file. Results, nights, workouts, sets, the journal and lab results come over. Recordings don't, Edge only keeps them for a few days.")
        }
    }
}

/// Takes in a file of any of the apps, also part of the introduction. Picking an app only says how to get the file: which one it really is, the file tells.
struct ImportCards: View {
    private enum Stage: Equatable { case waiting, reading(Double?), done(FileOrigin, [String]), failed(String) }

    @Environment(Model.self) private var model
    @State private var from = FileOrigin.loop
    @State private var stage = Stage.waiting
    @State private var locked: URL?
    @State private var isAsking = false
    @State private var word = ""

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) { ForEach(FileOrigin.main, id: \.self) { o in tile(o) } }
            VStack(alignment: .leading, spacing: 14) {
                Text("Other apps").font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft).accessibilityAddTraits(.isHeader)
                HStack(alignment: .top, spacing: 4) { ForEach(FileOrigin.others, id: \.self) { o in small(o) } }
            }
            .padding(16).cardSurface()
            state.frame(maxWidth: .infinity, alignment: .leading).padding(18).cardSurface()
            Text("Loop sees by itself which app a file is from.").font(.footnote).foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .disabled(isReading)
        .alert("This backup is locked", isPresented: $isAsking) {
            SecureField("Password", text: $word)
            Button("Open") { let w = word; word = ""; if let url = locked { Task { await open(url, w) } } }
            Button("Cancel", role: .cancel) { word = ""; drop(); stage = .waiting }
        }
        #if DEBUG
        // To look at it: -importsFrom edge, -importStage reading|done|failed
        .task {
            let d = UserDefaults.standard
            if let o = d.string(forKey: "importsFrom").flatMap(FileOrigin.init) { from = o }
            switch d.string(forKey: "importStage") {
            case "reading": stage = .reading(0.4)
            case "done": stage = .done(from, [tr("Imported days: \(214)"), tr("Journal answers: \(96)"), tr("Strength workouts: \(18)")])
            case "failed": stage = .failed(tr("This file isn't from any of these apps."))
            default: break
            }
            if let p = d.string(forKey: "importFile") { await read(URL(fileURLWithPath: p)) }
            if d.bool(forKey: "picksImport") { try? await Task.sleep(for: .seconds(1)); pick() }
        }
        #endif
    }

    private var isReading: Bool { if case .reading = stage { true } else { false } }

    private func choose(_ o: FileOrigin) { withAnimation(.quick) { from = o; stage = .waiting } }

    private func tile(_ o: FileOrigin) -> some View {
        let isPicked = from == o
        return Button { choose(o) } label: {
            VStack(spacing: 12) {
                AppFace(origin: o, size: 62)
                Text(verbatim: o.name).font(.headline).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(isPicked ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.primary))
            }
            .frame(maxWidth: .infinity).frame(height: 132)
            .background { if isPicked { RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.primary) } else { Color.clear.cardSurface() } }
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(CardPress()).accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func small(_ o: FileOrigin) -> some View {
        let isPicked = from == o
        return Button { choose(o) } label: {
            VStack(spacing: 7) {
                AppFace(origin: o, size: 44).padding(3).overlay { if isPicked { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
                Text(verbatim: o.name).font(.caption.weight(isPicked ? .semibold : .medium)).foregroundStyle(isPicked ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.soft)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(CardPress()).accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    @ViewBuilder private var state: some View {
        switch stage {
        case .waiting: ask(from.how)
        case .failed(let why): ask(why)
        case .reading(let part):
            HStack(spacing: 14) {
                AppFace(origin: from, size: 44)
                VStack(alignment: .leading, spacing: 9) {
                    Text("Reading").font(.headline)
                    if let part { ProgressView(value: part).tint(.primary) } else { ProgressView().controlSize(.small) }
                }
            }
        case .done(let o, let lines):
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    AppFace(origin: o, size: 44)
                    Text("From \(o.name)").font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green).accessibilityLabel("Done")
                }
                VStack(alignment: .leading, spacing: 6) { ForEach(lines, id: \.self) { Text(verbatim: $0) } }
                if o == .noop { Text("Some names are different here: Charge is Recovery, Rest is Sleep and Effort is Strain. Strain goes up to 21, so 55 of 100 is 11.6 here.").font(.footnote).foregroundStyle(Color.soft) }
                Button("Choose another file", action: pick).font(.subheadline.weight(.semibold)).tint(.primary)
            }
        }
    }

    private func ask(_ words: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(verbatim: words).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            MainButton("Choose a file", act: pick)
        }
    }

    private func pick() {
        Task {
            // WHOOP's export may be an unpacked folder, and those can't be handed over as a copy.
            let isWhoop = from == .whoop
            guard let url = await FilePicker.pick(isWhoop ? [.data, .folder] : [.data], copies: !isWhoop) else { return }
            await read(url, isCopy: !isWhoop)
        }
    }

    private func read(_ url: URL, isCopy: Bool = false) async {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        withAnimation(.quick) { stage = .reading(nil) }
        let origin = await Task.detached { FileOrigin.of(url) }.value
        guard let origin else { if isCopy { try? FileManager.default.removeItem(at: url) }; return fail(tr("This file isn't from any of these apps.")) }
        withAnimation(.quick) { from = origin }
        if origin == .loop {
            // The password may be asked for after this, so a file that isn't a copy yet becomes one.
            var file = url
            if !isCopy {
                file = FileManager.default.temporaryDirectory.appending(path: "import-\(UUID().uuidString).loop")
                do { try FileManager.default.copyItem(at: url, to: file) } catch { return fail(error.localizedDescription) }
            }
            drop(); locked = file
            if model.files.isLocked(file), model.files.password == nil { word = ""; isAsking = true } else { await open(file, nil) }
            return
        }
        defer { if isCopy { try? FileManager.default.removeItem(at: url) } }
        do {
            let taken = try await model.importFile(url) { if isReading { stage = .reading($0) } }
            from = taken.origin
            let more = [taken.answers > 0 ? tr("Journal answers: \(taken.answers)") : nil, taken.lifts > 0 ? tr("Strength workouts: \(taken.lifts)") : nil, taken.values > 0 ? tr("Blood values: \(taken.values)") : nil].compactMap { $0 }
            withAnimation(.quick) { stage = .done(taken.origin, [tr("Imported days: \(max(taken.results, taken.recorded))")] + more) }
        }
        catch let e as WhoopExport.Trouble { fail(e == .damaged ? tr("The file is damaged. Download it again.") : tr("This isn't a WHOOP export.")) }
        catch let e as NoopTrouble {
            switch e {
            case .damaged: fail(tr("The file is damaged. Make a new backup."))
            case .locked: fail(tr("This copy is locked. In Edge, export the database again without a passphrase."))
            case .onlyTables: fail(tr("These are only tables. In Edge, export the full database instead."))
            case .notABackup: fail(tr("There is nothing in this file that Loop can use."))
            }
        }
        catch { fail(error.localizedDescription) }
    }

    private func open(_ url: URL, _ password: String?) async {
        stage = .reading(nil)
        let words = await model.restore(file: url, password: password)
        if words == tr("That isn't the right password.") { word = ""; isAsking = true; return }
        drop()
        if words == tr("Everything is back.") { withAnimation(.quick) { stage = .done(.loop, [words]) } } else { fail(words) }
    }
    private func fail(_ why: String) { withAnimation(.quick) { stage = .failed(why) } }
    private func drop() { if let locked { try? FileManager.default.removeItem(at: locked) }; locked = nil }
}

/// The app's picture in a circle.
private struct AppFace: View {
    let origin: FileOrigin, size: CGFloat
    var body: some View {
        switch origin {
        case .loop: Image("PictureAppIcon").resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
        case .whoop: BandPicture(family: BandPicture.families[1], height: size * 0.78).frame(width: size, height: size).background(Color(white: 0.5).opacity(0.22), in: .circle)
        // OpenStrap doesn't want its logo in other apps, so this is the picture of its profile, as on the credits.
        case .edge: Face(user: "OpenStrap", size: size)
        default: Image("app-\(origin.rawValue)").resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
        }
    }
}
