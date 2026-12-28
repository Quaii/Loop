import Foundation
@testable import Vault
import WhoopProtocol

// Measures what a day costs on disk and how long the usual operations take. Run with: swift run vault-bench
func mb(_ n: Int) -> String { String(format: "%.0f KB", Double(n) / 1000) }
func time<T>(_ what: String, _ f: () async throws -> T) async rethrows -> T {
    let t = Date(); let r = try await f()
    print(what.padding(toLength: 46, withPad: " ", startingAt: 0), String(format: "%.0f ms", -t.timeIntervalSinceNow * 1000)); return r
}
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vault-bench-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: dir) }
let today = 20_811, s = Simulated.day(today)
print("rows per day:", Part.allCases.map { $0.count(in: s) }.reduce(0, +))
for p in Part.allCases where p.count(in: s) > 0 { print("  \(p)".padding(toLength: 16, withPad: " ", startingAt: 0), mb(try Recording.blocks(s, .tight, [p]).count)) }
let full = try Recording.sealed(Recording.finished(s)), small = try Recording.sealed(Recording.thinned(s))
print("finished day", mb(full.count), " after \(Vault.thinAfterDays) days", mb(small.count))
let year = 180 * full.count + 185 * small.count, later = 365 * small.count
print(String(format: "first year %.0f MB, every further year %.0f MB, five years %.0f MB", Double(year) / 1e6, Double(later) / 1e6, Double(year + 4 * later) / 1e6))
let v = try Vault(folder: dir)
let chunks = stride(from: 0, to: 86_400, by: 100).map { Merging.slice(s, from: today * 86_400 + $0, to: today * 86_400 + $0 + 99) }
try await time("saving a whole day in \(chunks.count) stretches") { for c in chunks { try await v.add(c, from: "band") } }
_ = await time("reading that day back while still a log") { await v.read("band", from: today * 86_400, to: today * 86_400 + 86_399) }
_ = try await time("packing it") { try await v.tidy(now: (today + 3) * 86_400) }
_ = await time("reading the finished day") { await v.read("band", from: today * 86_400, to: today * 86_400 + 86_399) }
_ = await time("reading only its heart rate") { await v.read("band", from: today * 86_400, to: today * 86_400 + 86_399, [.heart]) }

// Five years on disk: looking after them must not cost more every year. What a pass reads is counted by the system.
func read() -> UInt64 { var i = rusage_info_v4(); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }; return i.ri_billed_energy + i.ri_instructions }
let old = dir.appendingPathComponent("years"), last = today + 3, bytes = [true: small, false: full]
var total = 0
for back in 2..<(5 * 365) {
    let d = last - back, isOld = back >= Vault.thinAfterDays, k = Vault.key(d), f = old.appendingPathComponent("recordings/band/\(k.prefix(4))/\(k).day")
    try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
    try bytes[isOld]!.write(to: f); total += bytes[isOld]!.count
}
print("five years on disk:", total / 1_000_000, "MB")
let years = try Vault(folder: old)
func pass(_ what: String, _ v: Vault, _ day: Int) async throws { let a = read(); try await time(what) { _ = try await v.tidy(now: day * 86_400 + 40_000, limit: 3, looks: 12) }; print("   work of the processor: \((read() - a) / 1_000_000) million steps") }
try await pass("five years, first look", years, last)
try await pass("five years, next sync", years, last)
for _ in 0..<200 { _ = try await years.tidy(now: last * 86_400 + 40_000, limit: 3, looks: 12) }
try await pass("five years, all looked at", years, last)
try await pass("five years, the day after", years, last + 1)
try await pass("five years, app started anew", Vault(folder: old), last + 1)
