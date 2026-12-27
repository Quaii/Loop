import Engine
import Foundation
import Handoff
import Observation
import UIKit

/// The backup on the person's Mac.
@MainActor @Observable final class Keeper {
    enum State: Equatable { case idle, working(Double), done, failed(String) }

    private(set) var mac: Pairing?
    private(set) var state = State.idle
    private(set) var last = UserDefaults.standard.object(forKey: "lastBackup") as? Date
    /// A link that was opened and still needs the person's yes, because any QR code could open it.
    var offered: Pairing?

    /// Often enough to lose at most a few hours, seldom enough to cost nothing.
    private static let rhythm = 6.0 * 3_600

    init() { mac = Keychain.load("mac").flatMap { try? JSONDecoder().decode(Pairing.self, from: $0) } }

    func pair(_ new: Pairing) async throws {
        var new = new
        do { new.name = try await MacLink(new).hello() } catch { throw Trouble(error) }
        guard let d = try? JSONEncoder().encode(new), Keychain.save(d, as: "mac") else { throw Trouble(text: tr("The code couldn't be saved on this iPhone.")) }
        mac = new
    }

    func forget() { Keychain.remove("mac"); mac = nil; state = .idle }

    func backUpIfDue(_ health: Health) async {
        guard mac != nil, last.map({ Date.now.timeIntervalSince($0) > Self.rhythm }) ?? true else { return }
        await backUp(health, quietly: true)
    }

    /// - Parameter quietly: without a message when the Mac just isn't there.
    func backUp(_ health: Health, quietly: Bool = false) async {
        guard let mac, !isWorking else { return }
        state = .working(0)
        do {
            _ = try await MacLink(mac).backUp(health.folder, owner: try await health.owner(), name: UIDevice.current.name) { p in Task { @MainActor in if self.isWorking { self.state = .working(p) } } }
            last = .now
            UserDefaults.standard.set(last, forKey: "lastBackup")
            state = .done
        } catch { state = quietly && error as? HandoffTrouble == .unreachable ? .idle : .failed(Trouble(error).text) }
    }

    func shelves() async throws -> [Shelf] {
        guard let mac else { return [] }
        do { return try await MacLink(mac).shelves() } catch { throw Trouble(error) }
    }

    func restore(_ shelf: Shelf, into health: Health) async {
        guard let mac, !isWorking else { return }
        state = .working(0)
        do {
            try await health.keepCopy()
            let r = try await MacLink(mac).restore(shelf.id, into: health.vault, health.results) { p in Task { @MainActor in if self.isWorking { self.state = .working(p) } } }
            await health.readAgain()
            state = r.failed.isEmpty ? .done : .failed(tr("Damaged files on the Mac: \(r.failed.count). Everything else is back."))
        } catch { state = .failed(Trouble(error).text) }
    }

    var isWorking: Bool { if case .working = state { true } else { false } }

    struct Trouble: LocalizedError {
        let text: String
        init(text: String) { self.text = text }
        init(_ error: Error) {
            text = switch error as? HandoffTrouble {
            case .unreachable: tr("Your Mac can't be reached. Open Loop on it and use the same network.")
            case .refused(let why): tr("Your Mac says: \(why)")
            case .confused: tr("The Mac gave an answer the app doesn't know. Use the same version on both.")
            case nil: error.localizedDescription
            }
        }
        var errorDescription: String? { text }
    }
}
