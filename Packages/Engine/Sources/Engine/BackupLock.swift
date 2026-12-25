import CommonCrypto
import CryptoKit
import Foundation

/// Locks a backup file with a password. Without the password nobody can open it, the app included.
///
/// The key comes from the password through PBKDF2 with 600,000 rounds. The file is cut into pieces that are each sealed with AES-GCM.
/// Every piece knows its number and whether it is the last, so none can be left out, moved or cut off unnoticed.
public enum BackupLock {
    public enum Trouble: Error { case wrongPassword, damaged }
    private static let mark = Data("PULSELOCK1".utf8), saltSize = 16, piece = 4 << 20, rounds: UInt32 = 600_000

    public static func isLocked(_ url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        return (try? h.read(upToCount: mark.count)) == mark
    }

    public static func lock(_ from: URL, to: URL, password: String) throws {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }, key = try key(password, salt)
        guard FileManager.default.createFile(atPath: to.path, contents: mark + salt) else { throw CocoaError(.fileWriteUnknown) }
        let i = try FileHandle(forReadingFrom: from), o = try FileHandle(forWritingTo: to)
        defer { try? i.close(); try? o.close() }
        try o.seekToEnd()
        var n = 0, now = try i.read(upToCount: piece) ?? Data()
        while true {
            let isLast = try autoreleasepool {
                let next = try i.read(upToCount: piece) ?? Data(), isLast = next.isEmpty
                guard let sealed = try AES.GCM.seal(now, using: key, authenticating: about(n, isLast)).combined else { throw Trouble.damaged }
                try o.write(contentsOf: number(sealed.count) + sealed)
                now = next; n += 1
                return isLast
            }
            if isLast { break }
        }
        try o.synchronize()
    }

    public static func unlock(_ from: URL, to: URL, password: String) throws {
        let i = try FileHandle(forReadingFrom: from)
        defer { try? i.close() }
        guard try i.read(upToCount: mark.count) == mark, let salt = try i.read(upToCount: saltSize), salt.count == saltSize else { throw Trouble.damaged }
        let key = try key(password, salt), size = try i.seekToEnd()
        try i.seek(toOffset: UInt64(mark.count + saltSize))
        guard FileManager.default.createFile(atPath: to.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let o = try FileHandle(forWritingTo: to)
        defer { try? o.close() }
        var n = 0
        while true {
            let isLast = try autoreleasepool {
                guard let head = try i.read(upToCount: 4), head.count == 4 else { throw Trouble.damaged }
                let count = head.reduce(0) { $0 << 8 | Int($1) }
                guard count >= 28, count <= piece + 28, let sealed = try i.read(upToCount: count), sealed.count == count, let box = try? AES.GCM.SealedBox(combined: sealed) else { throw Trouble.damaged }
                let isLast = try i.offset() == size
                // If already the first piece doesn't open, it is most likely the password.
                guard let open = try? AES.GCM.open(box, using: key, authenticating: about(n, isLast)) else { throw n == 0 ? Trouble.wrongPassword : Trouble.damaged }
                try o.write(contentsOf: open); n += 1
                return isLast
            }
            if isLast { break }
        }
    }

    private static func number(_ n: Int) -> Data { Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: n >> $0) }) }
    private static func about(_ n: Int, _ isLast: Bool) -> Data { number(n) + Data([isLast ? 1 : 0]) }
    private static func key(_ password: String, _ salt: Data) throws -> SymmetricKey {
        // The same letters can be written in two ways, depending on the keyboard.
        let word = Array(password.precomposedStringWithCanonicalMapping.utf8).map { CChar(bitPattern: $0) }
        var out = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { s in CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), word, word.count, s.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, 32) }
        guard status == kCCSuccess else { throw Trouble.damaged }
        return SymmetricKey(data: out)
    }
}
