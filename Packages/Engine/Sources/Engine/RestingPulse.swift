import Analytics
import WhoopProtocol

/// The resting heart rate of a night: the average during deep sleep. WHOOP leans on deep sleep too, so the two come close,
/// while the lowest five minutes read about 8 beats too low. Compared on 23 nights of one person in ryanbr/noop#2284.
enum RestingPulse {
    static let fewest = 300

    /// - Parameter nights: the stretches of the main night with their stages.
    static func of(_ nights: [SleepSession], _ hr: [HRSample]) -> Int? {
        func pulse(_ from: Int, _ to: Int) -> [Int] { hr.filter { $0.ts >= from && $0.ts < to && 25...220 ~= $0.bpm }.map(\.bpm) }
        let deep = nights.flatMap(\.stages).filter { $0.stage == "deep" }.flatMap { pulse($0.start, $0.end) }
        if deep.count >= fewest { return Int((Double(deep.reduce(0, +)) / Double(deep.count)).rounded()) }
        // Hardly any deep sleep: the calmer quarter of the night.
        var parts: [Int: (sum: Int, n: Int)] = [:]
        for n in nights { for h in hr where h.ts >= n.start && h.ts < n.end && 25...220 ~= h.bpm { parts[h.ts / 300, default: (0, 0)].sum += h.bpm; parts[h.ts / 300]!.n += 1 } }
        let means = parts.values.filter { $0.n >= 60 }.map { Double($0.sum) / Double($0.n) }.sorted()
        return means.isEmpty ? nil : Int(means[means.count / 4].rounded())
    }
}
