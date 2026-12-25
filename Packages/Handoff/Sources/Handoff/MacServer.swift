import Foundation
import Network
import Observation
import Vault

/// Waits for paired iPhones on the local network and keeps their backups, one folder for each person.
@MainActor @Observable
public final class MacServer {
    public private(set) var isRunning = false
    public private(set) var problem: String?
    /// Something is being sent right now.
    public private(set) var isBusy = false
    public private(set) var shelves: [Shelf] = []
    public nonisolated let folder: URL
    @ObservationIgnored private(set) var port: NWEndpoint.Port?
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var name = "Mac"

    public init(folder: URL) { self.folder = folder; shelves = Self.look(folder) }

    public func start(_ pairing: Pairing) {
        stop()
        problem = nil; name = pairing.name
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let made = try NWListener(using: pairing.parameters)
            made.service = NWListener.Service(name: pairing.serviceName, type: Pairing.serviceType)
            made.newConnectionHandler = { [weak self] c in Task { @MainActor in await self?.serve(Wire(c)) } }
            made.stateUpdateHandler = { [weak self, weak made] state in
                Task { @MainActor in
                    guard let self, let made, made === self.listener else { return }
                    switch state {
                    case .ready: self.isRunning = true; self.problem = nil; self.port = made.port
                    case .failed(let error): self.isRunning = false; self.problem = error.localizedDescription
                    case .waiting(let error): self.problem = error.localizedDescription
                    default: break
                    }
                }
            }
            listener = made
            made.start(queue: .main)
        } catch { problem = error.localizedDescription }
    }

    public func stop() { listener?.cancel(); listener = nil; isRunning = false; port = nil }

    private func serve(_ w: Wire) async {
        // Keeps the Mac awake until the iPhone is done.
        let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Backup")
        defer { w.close(); isBusy = false; ProcessInfo.processInfo.endActivity(awake) }
        guard (try? await w.open(timeout: 15)) != nil else { return }
        let place = folder, name = name
        await Task.detached {
            var open: (URL, Listing, [Listing.Item])?
            while let q = try? await w.receive(Ask.self) {
                var content: Data?
                if case .file = q { guard let d = try? await w.receive() else { break }; content = d }
                do {
                    switch q {
                    case .hello: try await w.send(Answer.hello(name: name))
                    case .shelves: try await w.send(Answer.shelves(Self.look(place)))
                    case let .offer(owner, person, here):
                        let to = try Self.shelf(owner, place), missing = try Backup.missing(here, in: to)
                        try Data(person.prefix(60).utf8).write(to: to.appendingPathComponent("name.txt"))
                        open = (to, here, [])
                        await MainActor.run { self.isBusy = true }
                        try await w.send(Answer.missing(missing))
                    case let .file(i):
                        guard let o = open, let content, o.1.items.contains(i) else { throw HandoffTrouble.confused }
                        try Backup.put(content, as: i, in: o.0)
                        open!.2.append(i)
                        // What arrived counts even if the iPhone leaves now.
                        if open!.2.count % 50 == 0 { try Backup.finish(o.1, arrived: open!.2, in: o.0) }
                        try await w.send(Answer.done)
                    case .finish:
                        guard let o = open else { throw HandoffTrouble.confused }
                        try Backup.finish(o.1, arrived: o.2, in: o.0)
                        open = nil
                        let all = Self.look(place)
                        await MainActor.run { self.isBusy = false; self.shelves = all }
                        try await w.send(Answer.done)
                    case let .listing(owner): try await w.send(Answer.listing(try Backup.list(Self.shelf(owner, place))))
                    case let .fetch(owner, i):
                        guard Backup.isPlain(i.path) else { throw HandoffTrouble.confused }
                        let d = try Data(contentsOf: Self.shelf(owner, place).appendingPathComponent(i.path))
                        try await w.send(Answer.file); try await w.send(d)
                    }
                } catch { guard (try? await w.send(Answer.failed(error.localizedDescription))) != nil else { break } }
            }
            // Cut off in the middle: the files that came are whole, so the next backup need not send them again.
            if let o = open, !o.2.isEmpty { try? Backup.finish(Listing(made: (try? Backup.list(o.0).made) ?? o.1.made, items: o.1.items), arrived: o.2, in: o.0) }
        }.value
    }

    /// The name comes from the other side, so it may only be a plain one.
    private nonisolated static func shelf(_ owner: String, _ folder: URL) throws -> URL {
        guard (8...40).contains(owner.count), owner.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { throw HandoffTrouble.confused }
        return folder.appendingPathComponent(owner)
    }

    private nonisolated static func look(_ folder: URL) -> [Shelf] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).compactMap { u in
            guard let l = try? Backup.list(u) else { return nil }
            let days = Set(l.items.filter { $0.path.hasPrefix("recordings/") }.map { $0.path.split(separator: "/").last!.prefix(10) })
            return Shelf(id: u.lastPathComponent, name: (try? String(contentsOf: u.appendingPathComponent("name.txt"), encoding: .utf8)) ?? "iPhone", made: l.made, days: days.count, bytes: l.items.reduce(0) { $0 + $1.size })
        }.sorted { $0.made > $1.made }
    }
}
