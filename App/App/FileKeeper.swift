import Engine
import Foundation
import Observation
import Vault

/// The backup as a file: saved by hand, or once a day into a folder the person picked, such as one in iCloud Drive.
@MainActor @Observable final class FileKeeper {
    private(set) var isWorking = false
    private(set) var last = UserDefaults.standard.object(forKey: "lastFileBackup") as? Date
    private(set) var folder: String? = UserDefaults.standard.string(forKey: "backupFolderName")
    private(set) var trouble: String?

    /// Set when the backups are locked. It never leaves the Keychain of this iPhone.
    private(set) var password: String? = Keychain.load("backupPassword").flatMap { String(data: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 }
    func set(password p: String?) { password = p; Keychain.save(Data((p ?? "").utf8), as: "backupPassword") }
    func isLocked(_ url: URL) -> Bool {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        return BackupLock.isLocked(url)
    }

    private static let bookmark = "backupFolder"
    private nonisolated static let prefix = "Loop auto ", formerPrefix = "Pulse auto ", kept = 3
    /// What a backup of this app ends in, with a password or without. The app tells them apart by what is inside. Before 0.19 they were called .loopbackup, before 0.17 .zip and .pulsebackup.
    private nonisolated static let ending = "loop", endings = [ending, "loopbackup", "zip", "pulsebackup"]
    /// The date in the name of a copy this app made by itself, also under the name the app had before. Nil for any other file.
    private nonisolated static func moment(_ file: URL) -> String? {
        let name = file.deletingPathExtension().lastPathComponent
        return [prefix, formerPrefix].first { name.hasPrefix($0) }.map { String(name.dropFirst($0.count)) }
    }

    /// Makes a file ready to be saved somewhere.
    func make(_ health: Health) async -> URL? {
        guard !isWorking else { return nil }
        isWorking = true; trouble = nil
        defer { isWorking = false }
        do { let folder = health.folder, password = password; return try await Task.detached(priority: .userInitiated) { try Self.write(folder, name: BackupFile.name(), password) }.value } catch { trouble = error.localizedDescription; return nil }
    }

    func saved() { last = .now; UserDefaults.standard.set(last, forKey: "lastFileBackup") }

    func choose(_ url: URL, _ health: Health) async {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        do {
            UserDefaults.standard.set(try url.bookmarkData(), forKey: Self.bookmark)
            folder = url.lastPathComponent
            UserDefaults.standard.set(folder, forKey: "backupFolderName")
        } catch { trouble = error.localizedDescription; return }
        await copy(health)
    }

    func stop() { folder = nil; trouble = nil; for k in [Self.bookmark, "backupFolderName"] { UserDefaults.standard.removeObject(forKey: k) } }

    func copyIfDue(_ health: Health) async {
        guard folder != nil, last.map({ Date.now.timeIntervalSince($0) > 20 * 3_600 }) ?? true else { return }
        await copy(health)
    }

    private func copy(_ health: Health) async {
        guard !isWorking, let mark = UserDefaults.standard.data(forKey: Self.bookmark) else { return }
        isWorking = true; trouble = nil
        defer { isWorking = false }
        do {
            var isOld = false
            let target = try URL(resolvingBookmarkData: mark, bookmarkDataIsStale: &isOld), source = health.folder, password = password
            try await Task.detached(priority: .utility) {
                let isOpen = target.startAccessingSecurityScopedResource()
                defer { if isOpen { target.stopAccessingSecurityScopedResource() } }
                let given = Self.prefix + BackupFile.name().dropFirst("Loop ".count), file = try Self.write(source, name: given, password), name = file.lastPathComponent
                defer { try? FileManager.default.removeItem(at: file) }
                let to = target.appending(path: name)
                if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }
                try FileManager.default.copyItem(at: file, to: to)
                // Only copies this app made by itself are ever deleted, and only once the new one is there.
                let old = try FileManager.default.contentsOfDirectory(at: target, includingPropertiesForKeys: nil).filter { Self.moment($0) != nil && Self.endings.contains($0.pathExtension) }
                for u in old.sorted(by: { Self.moment($0) ?? "" > Self.moment($1) ?? "" }).dropFirst(Self.kept) { try? FileManager.default.removeItem(at: u) }
            }.value
            if isOld { UserDefaults.standard.set(try? target.bookmarkData(), forKey: Self.bookmark) }
            saved()
        } catch { trouble = tr("The folder can't be reached. Pick it again.") }
    }

    func restore(_ url: URL, into health: Health, password given: String? = nil) async -> String {
        isWorking = true; trouble = nil
        defer { isWorking = false }
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        do {
            var file = url
            let open = FileManager.default.temporaryDirectory.appending(path: "open-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: open) }
            if BackupLock.isLocked(url) {
                guard let word = given ?? password else { return tr("This backup needs its password.") }
                try await Task.detached(priority: .userInitiated) { try BackupLock.unlock(url, to: open, password: word) }.value
                file = open
            }
            let r = try await health.restore(file: file)
            return r.failed.isEmpty ? tr("Everything is back.") : tr("Damaged files in the backup: \(r.failed.count). Everything else is back.")
        } catch BackupLock.Trouble.wrongPassword { return tr("That isn't the right password.") } catch BackupLock.Trouble.damaged { return tr("The file is damaged. Download it again.") } catch BackupFile.Trouble.notABackup { return tr("This isn't a Loop backup.") } catch { return error.localizedDescription }
    }

    private nonisolated static func write(_ folder: URL, name: String, _ password: String?) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "backup-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appending(path: name)
        try BackupFile.write(from: folder, to: file)
        guard let password else { return file }
        // The open one is gone before anything is handed on.
        defer { try? FileManager.default.removeItem(at: file) }
        let safe = dir.appending(path: "locked").appendingPathComponent(name)
        try FileManager.default.createDirectory(at: safe.deletingLastPathComponent(), withIntermediateDirectories: true)
        try BackupLock.lock(file, to: safe, password: password)
        return safe
    }
}
