import Foundation
import Network
import Vault

public enum HandoffTrouble: Error, Equatable { case unreachable, refused(String), confused }

/// One person's backup on the Mac.
public struct Shelf: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var made: Date
    public var days: Int, bytes: Int64
}

enum Ask: Codable {
    case hello, shelves
    /// Begins a backup.
    case offer(owner: String, name: String, Listing)
    /// Its content follows.
    case file(Listing.Item)
    case finish
    /// Begins restoring.
    case listing(owner: String)
    case fetch(owner: String, Listing.Item)
}

enum Answer: Codable {
    case hello(name: String), shelves([Shelf]), missing([Listing.Item]), listing(Listing)
    /// Its content follows.
    case file
    case done, failed(String)
}

/// Sends and receives whole messages over one connection. Each one is its length in four bytes, then its content.
final class Wire: @unchecked Sendable {
    private let connection: NWConnection
    private static let queue = DispatchQueue(label: "pulse.handoff"), limit = 64 << 20

    init(_ connection: NWConnection) { self.connection = connection }

    func open(timeout: Double) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            // Everything here runs on one queue, so this needs no lock.
            nonisolated(unsafe) var waiting: CheckedContinuation<Void, Error>? = done
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: waiting?.resume(); waiting = nil
                case .failed(let error): waiting?.resume(throwing: error); waiting = nil
                case .cancelled: waiting?.resume(throwing: CancellationError()); waiting = nil
                default: break // It may still be looking for the Mac.
                }
            }
            connection.start(queue: Self.queue)
            Self.queue.asyncAfter(deadline: .now() + timeout) { [connection] in if waiting != nil { connection.cancel() } }
        }
    }

    func close() { connection.cancel() }

    func send(_ data: Data) async throws {
        let length = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            connection.send(content: length + data, completion: .contentProcessed { if let error = $0 { done.resume(throwing: error) } else { done.resume() } })
        }
    }

    func receive() async throws -> Data {
        let length = try await read(4).reduce(0) { $0 << 8 | Int($1) }
        guard length <= Self.limit else { throw HandoffTrouble.confused }
        return length == 0 ? Data() : try await read(length)
    }

    private func read(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let data, data.count == count { done.resume(returning: data) } else { done.resume(throwing: error ?? NWError.posix(.ECONNRESET)) }
            }
        }
    }

    func send(_ message: some Encodable) async throws { try await send(JSONEncoder().encode(message)) }
    func receive<T: Decodable>(_ type: T.Type) async throws -> T { try JSONDecoder().decode(type, from: try await receive()) }
}
