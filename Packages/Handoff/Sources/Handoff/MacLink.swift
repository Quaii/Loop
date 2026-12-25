import Foundation
import Network
import Vault

/// The iPhone's side: keeps the backup on the Mac up to date and gets it back.
public struct MacLink: Sendable {
    public let mac: Pairing
    var endpoint: NWEndpoint?

    public init(_ mac: Pairing) { self.mac = mac }

    /// The Mac's name, if it answers.
    public func hello() async throws -> String {
        try await talk { w in
            guard case .hello(let name) = try await w.ask(.hello) else { throw HandoffTrouble.confused }
            return name
        }
    }

    public func shelves() async throws -> [Shelf] {
        try await talk { w in
            guard case .shelves(let all) = try await w.ask(.shelves) else { throw HandoffTrouble.confused }
            return all
        }
    }

    /// Sends what the Mac doesn't have yet. An interrupted backup goes on where it stopped.
    public func backUp(_ folder: URL, owner: String, name: String, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Backup.Report {
        let here = try Listing.of(folder)
        return try await talk { w in
            guard case .missing(let items) = try await w.ask(.offer(owner: owner, name: name, here)) else { throw HandoffTrouble.confused }
            var r = Backup.Report()
            for (n, i) in items.enumerated() {
                // Written to or packed since the listing. The next backup takes it.
                guard let d = try? Data(contentsOf: folder.appendingPathComponent(i.path)), hex(fingerprint(d)) == i.sha256 else { r.failed.append(i.path); continue }
                guard case .done = try await w.ask(.file(i), d) else { throw HandoffTrouble.confused }
                r.copied += 1; r.bytes += i.size
                progress(Double(n + 1) / Double(items.count))
            }
            guard case .done = try await w.ask(.finish) else { throw HandoffTrouble.confused }
            return r
        }
    }

    /// Joins a backup from the Mac into what is here.
    public func restore(_ owner: String, into vault: Vault, _ results: Results, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Backup.Report {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: copy) }
        var failed: [String] = []
        failed = try await talk { w in
            guard case .listing(let list) = try await w.ask(.listing(owner: owner)) else { throw HandoffTrouble.confused }
            var lost: [String] = []
            for (n, i) in list.items.enumerated() {
                switch try await w.ask(.fetch(owner: owner, i)) {
                case .file: do { try Backup.put(try await w.receive(), as: i, in: copy) } catch is Damaged { lost.append(i.path) }
                default: throw HandoffTrouble.confused
                }
                progress(Double(n + 1) / Double(list.items.count))
            }
            try Backup.save(Listing(made: list.made, items: list.items.filter { !lost.contains($0.path) }), in: copy)
            return lost
        }
        var r = try await Backup.restore(from: copy, into: vault, results)
        r.failed += failed
        return r
    }

    private func talk<T: Sendable>(_ what: (Wire) async throws -> T) async throws -> T {
        let w = Wire(NWConnection(to: endpoint ?? .service(name: mac.serviceName, type: Pairing.serviceType, domain: "local.", interface: nil), using: mac.parameters))
        defer { w.close() }
        do { try await w.open(timeout: 12) } catch { throw HandoffTrouble.unreachable }
        do { return try await what(w) } catch is NWError { throw HandoffTrouble.unreachable } catch is DecodingError { throw HandoffTrouble.confused }
    }
}

private extension Wire {
    func ask(_ q: Ask, _ content: Data? = nil) async throws -> Answer {
        try await send(q)
        if let content { try await send(content) }
        let a = try await receive(Answer.self)
        if case .failed(let why) = a { throw HandoffTrouble.refused(why) }
        return a
    }
}
