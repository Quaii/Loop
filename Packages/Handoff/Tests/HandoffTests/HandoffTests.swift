import Network
import Vault
import WhoopProtocol
import XCTest
@testable import Handoff

final class HandoffTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("handoff-\(UUID().uuidString)")
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    @MainActor func testAPhoneIsBackedUpAndAnotherOneGetsItBack() async throws {
        let mac = MacServer(folder: dir.appendingPathComponent("mac")), code = Pairing(code: Pairing.makeCode(), name: "Desk")
        mac.start(code)
        defer { mac.stop() }
        for _ in 0..<100 where mac.port == nil { try await Task.sleep(for: .milliseconds(50)) }
        var link = MacLink(code)
        link.endpoint = .hostPort(host: "127.0.0.1", port: try XCTUnwrap(mac.port))
        let name = try await link.hello()
        XCTAssertEqual(name, "Desk")

        let phone = dir.appendingPathComponent("phone"), vault = try Vault(folder: phone), day = Vault.day(Int(Date().timeIntervalSince1970)) - 5
        for d in 0..<3 { try await vault.add(Simulated.day(day + d, extras: false), from: "A") }
        try FileManager.default.createDirectory(at: phone.appendingPathComponent("settings"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: phone.appendingPathComponent("settings/person.json"))
        let first = try await link.backUp(phone, owner: "11111111-aaaa", name: "Mia")
        XCTAssertEqual(first.copied, 4); XCTAssertEqual(first.failed, [])
        // Packed days replace their logs, and only they are sent.
        _ = try await vault.tidy()
        let second = try await link.backUp(phone, owner: "11111111-aaaa", name: "Mia")
        XCTAssertEqual(second.copied, 3)
        let third = try await link.backUp(phone, owner: "11111111-aaaa", name: "Mia")
        XCTAssertEqual(third.copied, 0)
        let all = try await link.shelves()
        XCTAssertEqual(all.map(\.name), ["Mia"]); XCTAssertEqual(all[0].days, 3)

        let new = dir.appendingPathComponent("new"), other = try Vault(folder: new)
        let back = try await link.restore("11111111-aaaa", into: other, try Results(folder: new))
        XCTAssertEqual(back.failed, []); XCTAssertEqual(back.copied, 4)
        let a = await vault.read("A", from: day * 86_400, to: (day + 3) * 86_400), b = await other.read("A", from: day * 86_400, to: (day + 3) * 86_400)
        XCTAssertEqual(a, b); XCTAssertEqual(b.hr.count, 3 * 86_400)
        XCTAssertTrue(FileManager.default.fileExists(atPath: new.appendingPathComponent("settings/person.json").path))

        // Somebody with another code gets nothing.
        var stranger = MacLink(Pairing(code: Pairing.makeCode(), name: "?"))
        stranger.endpoint = link.endpoint
        do { _ = try await stranger.hello(); XCTFail("let in") } catch { XCTAssertEqual(error as? HandoffTrouble, .unreachable) }
        do { _ = try await link.backUp(phone, owner: "../../x", name: ""); XCTFail("accepted") } catch { guard case .refused = error as? HandoffTrouble else { return XCTFail("\(error)") } }
    }

    func testPathsStayInsideTheBackup() {
        for p in ["results/2026-01.json", "recordings/4A0123/2026/2026-01-02.day", "settings/person.json"] { XCTAssertTrue(Backup.isPlain(p)) }
        for p in ["results/../../x", "/etc/passwd", "backup.json", "results//x", "other/x", "results/.x"] { XCTAssertFalse(Backup.isPlain(p)) }
        XCTAssertEqual(Pairing(link: Pairing(code: "ABCDEFGHJKLMNPQR", name: "A & B").link)?.name, "A & B")
    }
}
