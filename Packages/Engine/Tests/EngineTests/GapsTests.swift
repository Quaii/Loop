import Analytics
import Vault
import WhoopProtocol
import XCTest
@testable import Engine

/// What came with version 0.21.
final class GapsTests: XCTestCase {
    private func day(_ d: Int, resting: Int, sleep: Double = 460) -> DayRecord {
        let k = Vault.key(d)
        return DayRecord(day: k, origin: .band, recipe: 1, daily: DailyMetric(day: k, totalSleepMin: sleep, efficiency: 0.9, deepMin: 80, remMin: 90, lightMin: 290, disturbances: 4, restingHr: resting, avgHrv: 60, recovery: 60, strain: 40, exerciseCount: 0, steps: 8_000))
    }

    func testThePaceFollowsTheLastWeeks() {
        let end = 20_000, on = Vault.key(end), p = Person()
        let same = (0..<182).map { day(end - $0, resting: 56) }
        XCTAssertEqual(Fitness.pace(same, on: on, person: p) ?? 0, 1, accuracy: 0.01)
        let better = (0..<182).map { day(end - $0, resting: $0 < 28 ? 52 : 56) }, worse = (0..<182).map { day(end - $0, resting: $0 < 28 ? 60 : 56) }
        XCTAssertLessThan(Fitness.pace(better, on: on, person: p) ?? 9, 1); XCTAssertGreaterThan(Fitness.pace(worse, on: on, person: p) ?? 0, 1)
        XCTAssertNil(Fitness.pace((0..<40).map { day(end - $0, resting: 56) }, on: on, person: p))
    }

    func testDrainAgainstEarlierCharges() {
        var b = BatteryOutlook()
        for h in 0..<72 { b.add(100 - Double(h) * 10 / 24, charging: false, at: h * 3_600) }
        XCTAssertEqual(b.rate ?? 0, 10, accuracy: 0.1); XCTAssertFalse(b.isHigh)
        b.add(100, charging: true, at: 73 * 3_600)
        XCTAssertNil(b.rate); XCTAssertEqual(b.usual ?? 0, 10, accuracy: 0.1)
        for h in 0..<48 { b.add(100 - Double(h) * 20 / 24, charging: false, at: (74 + h) * 3_600) }
        XCTAssertTrue(b.isHigh)
    }

    func testAMonthAgainstTheOneBefore() {
        let all = Dictionary(uniqueKeysWithValues: (0..<61).map { (Vault.key(20_000 - $0), day(20_000 - $0, resting: 50, sleep: $0 < 30 ? 480 : 450)) })
        let m = WeekReport(all, workouts: { _ in 1 }, ending: Vault.key(20_000), length: 30, before: 31)
        XCTAssertEqual(m.sleep.change, 30); XCTAssertEqual(m.workouts, .init(now: 30, before: 31)); XCTAssertEqual(m.first, Vault.key(19_971))
        XCTAssertNil(WeekReport(all, workouts: { _ in 1 }, ending: Vault.key(20_000), length: 12, before: 31).workouts.before)
    }

    func testReadingALabReport() {
        let found = LabReport.values(["Dr. Example, 12.03.2026", "Hämoglobin   14,8 g/dl   13,5 - 17,5", "HbA1c 5.4 % 4.0-6.0", "Ferritin 85 µg/l 30 – 400", "LDL-Cholesterin 96 mg/dl < 116", "HDL-Cholesterol 58 mg/dL > 40",
                                      "Cholesterin gesamt 182 mg/dl <200", "LDL/HDL ratio 1.7", "25-OH-Vitamin D 32.5 ng/mL 30-100", "Vitamin B12 412 pg/ml 197 - 771", "TSH 1,9 mIU/l 0,4 - 4,0", "Kreatinin i. Urin 90 mg/dl", "Transferrin 250 mg/dl", "ALT (GPT) 24 U/l < 50", "Colesterol LDL 101 mg/dL", "Ferritin 01.02.2026"])
        XCTAssertEqual(found, [
            .init(marker: "hemoglobin", value: 14.8, unit: "g/dL", low: 13.5, high: 17.5), .init(marker: "hba1c", value: 5.4, unit: "%", low: 4, high: 6), .init(marker: "ferritin", value: 85, unit: "µg/L", low: 30, high: 400),
            .init(marker: "ldl", value: 96, unit: "mg/dL", high: 116), .init(marker: "hdl", value: 58, unit: "mg/dL", low: 40), .init(marker: "cholesterol", value: 182, unit: "mg/dL", high: 200),
            .init(marker: "vitaminD", value: 32.5, unit: "ng/mL", low: 30, high: 100), .init(marker: "b12", value: 412, unit: "pg/mL", low: 197, high: 771), .init(marker: "tsh", value: 1.9, unit: "mU/L", low: 0.4, high: 4), .init(marker: "alt", value: 24, unit: "U/L", high: 50),
        ])
        XCTAssertEqual(LabReport.value("Ferritin 85 g/I 30 - 400")?.unit, "µg/L"); XCTAssertEqual(LabReport.value("TSH 1,9 mU/I 0,4 - 4,0")?.unit, "mU/L"); XCTAssertEqual(LabReport.value("GPT (ALT) 24 U/1 < 50")?.value, 24)
        XCTAssertNil(LabReport.value("Iron")); XCTAssertNil(LabReport.value("Glucose see page 2"))
    }
}
