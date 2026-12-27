import Vault
import XCTest
@testable import Engine

final class FormulasTests: XCTestCase {
    private let f = Formulas()

    /// The worked examples in whoop-formulas' own description. If these fail, the formulas were carried over wrongly.
    func testTheirWorkedExamples() {
        // Both medians 50 ms, variability 0.15, performance 80 %, consistency 60 %.
        let d = 0.15 * (29.0 / 28).squareRoot(), low = 50 * exp(-d), high = 50 * exp(d)
        let steady: [Double] = (0..<11).flatMap { _ -> [Double] in [low, high] } + [50.0] + [low, high, low, 50, high, low, high]
        for (hrv, expected) in [(55.0, 80.0), (50, 67), (45, 54)] {
            XCTAssertEqual(f.recovery(hrv: hrv, before: steady, performance: 80, consistency: 60)!, expected, accuracy: 0.6)
        }
        XCTAssertEqual(f.performance(asleep: 420, need: 480, consistency: 60, efficiency: 90), 80, accuracy: 0.6)
        // BioLog's curve: 45 minutes at 69 % of the range.
        XCTAssertEqual(Formulas.strain(minutes: .init(repeating: 150, count: 45), resting: 60, highest: 190), 12.9, accuracy: 0.1)
        XCTAssertEqual(Formulas.strain(minutes: .init(repeating: 75, count: 900), resting: 60, highest: 190), 0)
        // Their base is 465, here it is WHOOP's average of 456.
        XCTAssertEqual(f.need(strain: 14, debt: 40, naps: 0) + 9, 545, accuracy: 1.5)
    }

    func testTooFewNightsGiveNoRecovery() {
        XCTAssertNil(f.recovery(hrv: 50, before: [50, 51, 49], performance: 80, consistency: nil))
        XCTAssertNotNil(f.recovery(hrv: 50, before: [50, 51, 49, 50], performance: 80, consistency: nil))
    }

    func testRestlessHoursAreLessConsistent() {
        let night = 100 * 86_400..<100 * 86_400 + 28_800
        func moved(_ by: Int, _ days: Int) -> Range<Int> { night.lowerBound - days * 86_400 + by..<night.upperBound - days * 86_400 + by }
        XCTAssertEqual(Formulas.consistency(tonight: night, before: [1: moved(0, 1), 2: moved(0, 2)])!, 89.8, accuracy: 0.1)
        // An hour later is an hour more and an hour less in common: 1 - 2/24 of the clock.
        XCTAssertEqual(Formulas.consistency(tonight: night, before: [1: moved(3_600, 1), 3: moved(3_600, 3)])!, 73.0, accuracy: 0.1)
        XCTAssertNil(Formulas.consistency(tonight: night, before: [1: moved(0, 1)]))
    }

    /// Someone whose WHOOP works with other constants: the fit has to find its way there, and must leave a perfect match alone.
    func testAPersonsOwnExportBringsTheScoresCloser() {
        var other = Formulas()
        other.recovery[0] += 0.5; other.recovery[1] *= 1.3; other.recovery[7] *= 1.4; other.need[0] = 495; other.performance[5] += 4
        let (own, report) = Formulas.fitted(to: history(other, noise: 1))
        for (name, c) in [("recovery", report.recovery), ("performance", report.performance), ("need", report.need)] {
            print(name, c!.nights, "nights, missed by", c!.before, "before and", c!.after, "after")
            XCTAssertTrue(c!.usesOwn, name)
            XCTAssertLessThan(c!.after, c!.before * 0.6, name)
        }
        XCTAssertEqual(own.need[0], 495, accuracy: 8)
        XCTAssertEqual(own.need[4], other.need[4], accuracy: 0.02)
        XCTAssertNil(Formulas.fitted(to: Array(history(other, noise: 1).prefix(20))).1.recovery)
    }

    private func history(_ f: Formulas, noise: Double) -> [WhoopDay] {
        var g = SystemRandomFixed(7), hrv: [Double] = [], out: [WhoopDay] = []
        for i in 0..<240 {
            var d = WhoopDay(day: Vault.key(20_000 + i))
            d.hrv = 55 * exp(g.normal() * 0.14); d.asleep = 430 + g.normal() * 45; d.efficiency = 91 + g.normal() * 3; d.consistency = 68 + g.normal() * 10
            d.strain = min(20, max(4, 11 + g.normal() * 3.5))
            let last = out.last
            d.debt = last.map { f.debt(needed: $0.need!, slept: $0.asleep!) } ?? 0
            d.need = f.need(strain: last?.strain, debt: d.debt!, naps: 0)
            d.performance = f.performance(asleep: d.asleep!, need: d.need!, consistency: d.consistency, efficiency: d.efficiency!) + g.normal() * noise * 0.5
            d.recovery = f.recovery(hrv: d.hrv!, before: hrv, performance: d.performance!, consistency: d.consistency).map { min(99, max(1, $0 + g.normal() * noise)) }
            hrv.append(d.hrv!); out.append(d)
        }
        return out
    }
}

/// The same numbers on every run.
struct SystemRandomFixed {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func unit() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
    }
    mutating func normal() -> Double { (-2 * log(max(unit(), 1e-12))).squareRoot() * cos(2 * .pi * unit()) }
}
