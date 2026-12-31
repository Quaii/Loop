import Engine
import Handoff
import SwiftUI
import UniformTypeIdentifiers

/// Brings in files of other apps, and says how close the results are to WHOOP's.
struct HistoryPage: View {
    @Environment(Model.self) private var model

    var body: some View {
        let report = model.tuning.report
        SettingsForm(Text("Import")) {
            ImportCards()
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

/// Picks a backup of this app, asks for its password if it has one, and says how it went.
private struct RestoreRows: View {
    let name: LocalizedStringKey
    @Environment(Model.self) private var model
    @State private var words: String?
    @State private var word = ""
    @State private var waiting: URL?
    @State private var isAsking = false

    var body: some View {
        Group {
            if model.files.isWorking { HStack(spacing: 10) { ProgressView(); Text("One moment") } } else { Button(name, action: pick) }
            if let words { Text(words) }
        }
        #if DEBUG
        .task { if UserDefaults.standard.bool(forKey: "picksLoop") { try? await Task.sleep(for: .seconds(1)); pick() } }
        #endif
        .alert("This backup is locked", isPresented: $isAsking) {
            SecureField("Password", text: $word)
            Button("Open") { let w = word; word = ""; if let url = waiting { Task { await read(url, w) } } }
            Button("Cancel", role: .cancel) { word = ""; drop() }
        }
    }

    private func pick() {
        Task {
            // Backups from before version 0.17 end in .zip.
            guard let url = await FilePicker.pick([.loopBackup, .zip]) else { return }
            words = nil; drop(); waiting = url
            if model.files.isLocked(url), model.files.password == nil { word = ""; isAsking = true } else { await read(url, nil) }
        }
    }
    private func read(_ url: URL, _ password: String?) async {
        words = await model.restore(file: url, password: password)
        if words == tr("That isn't the right password.") { word = ""; isAsking = true } else { drop() }
    }
    /// The picker handed over a copy. Nobody needs it any more.
    private func drop() { if let waiting { try? FileManager.default.removeItem(at: waiting) }; waiting = nil }
}

/// Where copies of everything are kept.
struct BackupPage: View {
    @Environment(Model.self) private var model
    @State private var file: URL?
    @State private var isSaving = false
    /// Whether the file is the tables. They are no backup.
    @State private var isTable = false
    @State private var words: String?
    @State private var isLocking = false
    @State private var word = ""
    @State private var undoes = false
    @State private var isErasing = false
    @State private var isUndoing = false

    var body: some View {
        let files = model.files
        SettingsForm(Text("Backup")) {
            SettingsSection {
                LabeledContent("Last backup", value: files.last?.formatted(.relative(presentation: .named).locale(AppLanguage.current.locale)) ?? tr("Never"))
                Toggle("Lock with a password", isOn: Binding { files.password != nil } set: { on in if on { word = ""; isLocking = true } else { files.set(password: nil) } }).switchTint()
            } footer: { Text(files.password == nil ? "Without a password anyone who has the file can read it. This counts for saved files and the daily copies, not for the Mac." : "New files can only be opened with your password. If you forget it, nobody can open them again.") }
            SettingsSection {
                if !files.isWorking { Button("Save a file") { Task { words = nil; isTable = false; file = await model.makeFile(); isSaving = file != nil } } }
                RestoreRows(name: "Restore from a file")
                if let words = words ?? files.trouble { Text(words) }
            } footer: { Text("One file with everything: recordings, results, entries and settings. Restoring adds to what is here and deletes nothing.") }
            SettingsSection {
                Button("Export as a table") { Task { words = nil; isTable = true; file = await model.makeTables(); if file == nil { words = tr("The tables could not be written.") }; isSaving = file != nil } }.disabled(files.isWorking || model.days.isEmpty)
            } footer: { Text("Days, sleeps, workouts and journal as four tables for Excel, Numbers or another app, in the form of WHOOP's own export. They have no password and can't take the place of a backup.") }
            if let at = model.goesBack {
                SettingsSection {
                    Button("Undo the last restore") { undoes = true }.disabled(files.isWorking || isUndoing)
                        .confirmationDialog("Undo the last restore?", isPresented: $undoes, titleVisibility: .visible) { Button("Undo", role: .destructive) { isUndoing = true; Task { words = await model.undoRestore(); isUndoing = false } } } message: { Text("What the backup brought is removed again. What your band recorded and you entered since then stays.") }
                } footer: { Text("Restored \(at.formatted(.relative(presentation: .named).locale(AppLanguage.current.locale))). Possible for a week.") }
            }
            SettingsSection {
                if let folder = files.folder {
                    LabeledContent("Folder") { Text(verbatim: folder) }
                    Button("Pick another folder") { pickFolder() }.disabled(files.isWorking)
                    Button("Stop", role: .destructive) { files.stop() }
                } else { Button("Pick a folder") { pickFolder() }.disabled(files.isWorking) }
            } header: { Text("Every day by itself") } footer: { Text("For example a folder in iCloud Drive. The last three copies are kept.") }
            SettingsSection { PageLink { MacPage() } label: { LabeledContent("Mac") { Text(verbatim: model.keeper.mac?.name ?? tr("Off")) } } }
            SettingsSection {
                Button("Delete everything", role: .destructive) { isErasing = true }.disabled(files.isWorking)
                    .confirmationDialog("Delete everything?", isPresented: $isErasing, titleVisibility: .visible) {
                        Button("Save a backup first") { Task { words = nil; isTable = false; file = await model.makeFile(); isSaving = file != nil } }
                        Button("Delete everything", role: .destructive) { Task { await model.deleteEverything() } }
                    } message: { Text("All recordings, results, entries, settings and keys on this iPhone. The band no longer has them, so without a backup they are gone for good.") }
            } footer: { Text("Saved files, the copies on your Mac and what is in Apple Health stay.") }
        }
        .fileMover(isPresented: $isSaving, file: file) { if case .success = $0 { if !isTable { model.files.saved() }; words = tr("Saved") } }
        .alert("Password for your backups", isPresented: $isLocking) {
            SecureField("Password", text: $word)
            Button("Lock") { let w = word; word = ""; if w.count >= 6 { files.set(password: w) } else { words = tr("Take at least six characters.") } }
            Button("Cancel", role: .cancel) { word = "" }
        } message: { Text("Write it down. Without it the files can't be opened, not even by the app.") }
    }

    private func pickFolder() { Task { if let url = await FilePicker.pick([.folder], copies: false) { await model.chooseFolder(url) } } }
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
