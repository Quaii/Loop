import Engine
import Handoff
import SwiftUI
import UniformTypeIdentifiers

/// Brings in the export of the WHOOP app, and says how close the results are to it.
struct HistoryPage: View {
    @Environment(Model.self) private var model

    var body: some View {
        let report = model.tuning.report
        SettingsForm(Text("Import")) {
            HistoryImport()
            NoopImport()
            if !model.tuning.whoop.isEmpty {
                SettingsSection {
                    LabeledContent("Days imported from WHOOP") { Text(model.tuning.whoop.count, format: .number.locale(AppLanguage.current.locale)) }
                    if let c = report.recovery { row("Recovery", c) { tr("\(Self.number($0)) points") } }
                    if let c = report.performance { row("Sleep score", c) { tr("\(Self.number($0)) points") } }
                    if let c = report.need { row("Sleep need", c) { $0.hoursAndMinutes } }
                } header: { Text("How close to WHOOP") } footer: { Text("How far the formulas miss WHOOP's own scores on average, on nights they were not adjusted to. They start from WHOOP's measurements. With the app's own measurements the scores can differ more.") }
            }
        }
    }

    private func row(_ name: LocalizedStringKey, _ c: Closeness, _ text: (Double) -> String) -> some View { LabeledContent(name) { Text(text(min(c.before, c.after))).monospacedDigit() } }
    private static func number(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.current.locale)) }
}

/// The card that reads the export, also part of the introduction.
struct HistoryImport: View {
    @Environment(Model.self) private var model
    @State private var picking = false
    @State private var isWorking = false
    @State private var words: String?

    var body: some View {
        SettingsSection {
            if isWorking { HStack(spacing: 10) { ProgressView(); Text("Reading") } } else { Button("WHOOP export") { picking = true } }
            if let words { Text(words) }
        } footer: { Text("In the WHOOP app, open More, App Settings, Data Export. You get a ZIP file by email. The app reads it here on this iPhone.") }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .folder, .commaSeparatedText]) { result in
            guard case .success(let url) = result else { return }
            isWorking = true; words = nil
            Task {
                do { words = tr("Imported days: \(try await model.importWhoop(url))") }
                catch let e as WhoopExport.Trouble { words = e == .damaged ? tr("The file is damaged. Download it again.") : tr("This isn't a WHOOP export.") }
                catch { words = error.localizedDescription }
                isWorking = false
            }
        }
    }
}

/// The card that reads a backup of the NOOP app.
struct NoopImport: View {
    @Environment(Model.self) private var model
    @State private var picking = false
    @State private var part: Double?
    @State private var words: String?
    @State private var isDone = false

    var body: some View {
        SettingsSection {
            if let part { ProgressView(value: part) { Text("Reading") } } else { Button("NOOP backup") { picking = true } }
            if let words { Text(words) }
            if isDone { Text("Some names are different here: Charge is Recovery, Rest is Sleep and Effort is Strain. Strain goes up to 21, so 55 of 100 is 11.6 here.").font(.subheadline).foregroundStyle(Color.soft) }
        } footer: { Text("In NOOP, make a backup under Backup & Sync and save it to Files. Recordings, results, your changes, the journal, sets with weights and blood values come over, and the days are calculated anew here.") }
        // The files end in .noopbak, which iOS doesn't know.
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            part = 0; words = nil; isDone = false
            Task {
                do {
                    let taken = try await model.importNoop(url) { if part != nil { part = $0 } }
                    words = ([tr("Imported days: \(max(taken.results, taken.recorded))")] + [taken.answers > 0 ? tr("Journal answers: \(taken.answers)") : nil, taken.lifts > 0 ? tr("Strength workouts: \(taken.lifts)") : nil, taken.values > 0 ? tr("Blood values: \(taken.values)") : nil].compactMap { $0 }).joined(separator: "\n")
                    isDone = true
                }
                catch let e as NoopTrouble { words = e == .damaged ? tr("The file is damaged. Make a new backup.") : tr("This isn't a NOOP backup.") }
                catch { words = error.localizedDescription }
                part = nil
            }
        }
    }
}

/// Where copies of everything are kept.
struct BackupPage: View {
    @Environment(Model.self) private var model
    @State private var file: URL?
    @State private var isSaving = false
    @State private var picking = Pick.file
    @State private var isPicking = false
    @State private var words: String?
    private enum Pick { case folder, file }
    @State private var isLocking = false
    @State private var word = ""
    @State private var waiting: URL?
    @State private var isAsking = false
    @State private var undoes = false
    @State private var isUndoing = false

    var body: some View {
        let files = model.files
        SettingsForm(Text("Backup")) {
            SettingsSection {
                LabeledContent("Last backup", value: files.last?.formatted(.relative(presentation: .named).locale(AppLanguage.current.locale)) ?? tr("Never"))
                Toggle("Lock with a password", isOn: Binding { files.password != nil } set: { on in if on { word = ""; isLocking = true } else { files.set(password: nil) } }).switchTint()
            } footer: { Text(files.password == nil ? "Without a password anyone who has the file can read it. This counts for saved files and the daily copies, not for the Mac." : "New files can only be opened with your password. If you forget it, nobody can open them again.") }
            SettingsSection {
                if files.isWorking { HStack(spacing: 10) { ProgressView(); Text("One moment") } }
                else {
                    Button("Save a file") { Task { words = nil; file = await model.makeFile(); isSaving = file != nil } }
                    Button("Restore from a file") { words = nil; picking = .file; isPicking = true }
                }
                if let words = words ?? files.trouble { Text(words) }
            } footer: { Text("One file with everything: recordings, results, entries and settings. Restoring adds to what is here and deletes nothing.") }
            if let at = model.goesBack {
                SettingsSection {
                    Button("Undo the last restore") { undoes = true }.disabled(files.isWorking || isUndoing)
                        .confirmationDialog("Undo the last restore?", isPresented: $undoes, titleVisibility: .visible) { Button("Undo", role: .destructive) { isUndoing = true; Task { words = await model.undoRestore(); isUndoing = false } } } message: { Text("What the backup brought is removed again. What your band recorded and you entered since then stays.") }
                } footer: { Text("Restored \(at.formatted(.relative(presentation: .named).locale(AppLanguage.current.locale))). Possible for a week.") }
            }
            SettingsSection {
                if let folder = files.folder {
                    LabeledContent("Folder") { Text(verbatim: folder) }
                    Button("Pick another folder") { picking = .folder; isPicking = true }.disabled(files.isWorking)
                    Button("Stop", role: .destructive) { files.stop() }
                } else { Button("Pick a folder") { picking = .folder; isPicking = true }.disabled(files.isWorking) }
            } header: { Text("Every day by itself") } footer: { Text("For example a folder in iCloud Drive. The last three copies are kept.") }
            SettingsSection { PageLink { MacPage() } label: { LabeledContent("Mac") { Text(verbatim: model.keeper.mac?.name ?? tr("Off")) } } }
        }
        .fileMover(isPresented: $isSaving, file: file) { if case .success = $0 { model.files.saved(); words = tr("Saved") } }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: picking == .folder ? [.folder] : [.zip, .data]) { result in
            let what = picking
            guard case .success(let url) = result else { return }
            Task { if what == .folder { await model.chooseFolder(url) } else if files.isLocked(url), files.password == nil { waiting = url; word = ""; isAsking = true } else { words = await model.restore(file: url); if files.isLocked(url), words == tr("That isn't the right password.") { waiting = url; word = ""; isAsking = true } } }
        }
        .alert("Password for your backups", isPresented: $isLocking) {
            SecureField("Password", text: $word)
            Button("Lock") { let w = word; word = ""; if w.count >= 6 { files.set(password: w) } else { words = tr("Take at least six characters.") } }
            Button("Cancel", role: .cancel) { word = "" }
        } message: { Text("Write it down. Without it the files can't be opened, not even by the app.") }
        .alert("This backup is locked", isPresented: $isAsking) {
            SecureField("Password", text: $word)
            Button("Open") { let w = word; word = ""; if let url = waiting { Task { words = await model.restore(file: url, password: w) } } }
            Button("Cancel", role: .cancel) { word = "" }
        }
    }
}

/// The backup on the person's own Mac.
struct MacPage: View {
    @Environment(Model.self) private var model
    @State private var code = ""
    @State private var isPairing = false
    @State private var words: String?
    @State private var shelves: [Shelf] = []
    @State private var picked: Shelf?

    var body: some View {
        SettingsForm(Text("Backup on Mac")) { if let mac = model.keeper.mac { paired(mac) } else { pairing } }
    }

    @ViewBuilder private var pairing: some View {
        SettingsSection {
            TextField("Code from your Mac", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled().monospaced().submitLabel(.done).onSubmit(connect)
            if isPairing { HStack(spacing: 10) { ProgressView(); Text("Connecting") } } else { Button("Connect", action: connect).disabled(Pairing.clean(code) == nil) }
            if let words { Text(words).foregroundStyle(.red) }
        } footer: { Text("Open Loop on your Mac. It sits in the menu bar and shows a code. Scan it with the Camera app, or type it here. Both need to be on the same network. The way there is encrypted, and nothing goes over the internet.") }
    }

    private func connect() {
        guard let code = Pairing.clean(code) else { return }
        isPairing = true; words = nil
        Task {
            do { try await model.keeper.pair(Pairing(code: code, name: "Mac")) } catch { words = error.localizedDescription }
            isPairing = false
        }
    }

    @ViewBuilder private func paired(_ mac: Pairing) -> some View {
        let keeper = model.keeper
        SettingsSection {
            LabeledContent("Mac") { Text(verbatim: mac.name) }
            LabeledContent("Last backup", value: keeper.last?.formatted(.relative(presentation: .named).locale(AppLanguage.current.locale)) ?? tr("Never"))
            switch keeper.state {
            case .working(let part): ProgressView(value: part)
            case .failed(let why): Text(why).foregroundStyle(.red)
            case .done: Text("Done")
            case .idle: EmptyView()
            }
            Button("Back up now") { Task { await model.backUp() } }.disabled(keeper.isWorking)
        } footer: { Text("Also happens by itself a few times a day while the app is open and your Mac is near. Only what is new is sent.") }
        if !shelves.isEmpty {
            SettingsSection {
                ForEach(shelves) { shelf in
                    Button { picked = shelf } label: { LabeledContent { Text("\(shelf.days) days") } label: { Text(verbatim: shelf.name) } }.choiceRow().disabled(keeper.isWorking)
                }
            } header: { Text("Restore") } footer: { Text("Adds the backup to what is on this iPhone. Nothing is deleted.") }
            .confirmationDialog("Restore this backup?", isPresented: Binding { picked != nil } set: { if !$0 { picked = nil } }, titleVisibility: .visible, presenting: picked) { shelf in
                Button("Restore") { Task { await model.restore(shelf) } }
            }
        }
        SettingsSection { Button("Forget this Mac", role: .destructive) { keeper.forget() } } footer: { Text("The backup stays on the Mac.") }
            .task { shelves = (try? await keeper.shelves()) ?? [] }
    }
}
