import Foundation
import WhoopProtocol

/// A made-up but believable band, for tests, size measurements and the app's demo. Never mixed with real data.
public enum Simulated {
    /// One day at one row per second, as a WHOOP 5.0 sends it: `sleep` is the part of the day spent asleep, and `ahead` how far the person's clock is ahead of UTC.
    public static func day(_ day: Int, seed: UInt64 = 1, sleep: Range<Int> = 79_200..<108_000, resting: Double = 54,
                           workout: Range<Int>? = 61_200..<64_200, extras: Bool = true, ahead: Int = 0) -> Streams {
        var g = Random(seed &+ UInt64(day) &* 7919)
        var s = Streams()
        let start = day * 86_400 - ahead
        var drift = 0.0, posture = (0.1, -0.3, 0.94), steps = 0, beatAt = 0.0, temp = 3350.0, still = 0.0
        for t in 0..<86_400 {
            // The night runs over midnight: 22:00 to 06:00 by default.
            let asleep = sleep.contains(t) || sleep.contains(t + 86_400)
            let into = Double((t + 86_400 - sleep.lowerBound) % 86_400) / Double(sleep.count)
            let busy = workout?.contains(t) ?? false
            // A walk of four minutes every hour, some brisker than others, with the pulse going up and coming down again.
            let walks = !asleep && !busy && t % 3_600 < 240, walked = asleep || busy ? 0 : walks ? min(1, Double(t % 3_600) / 60) : max(0, 1 - Double(t % 3_600 - 240) / 90)
            drift += (g.normal() * 0.35 - drift * 0.01)
            let cycle = asleep ? sin(into * 5 * 2 * .pi) * 2.5 : 0
            let base = busy ? 146 : asleep ? resting + 4 - 6 * sin(into * .pi) + cycle : resting + 14 + 7 * sin(Double(t) / 4_000) + (6 + 20 * abs(sin(Double(t / 3_600) * 2.4))) * walked
            let bpm = max(38, base + drift * (busy ? 2 : 1) + (busy ? 10 * sin(Double(t) / 180) : 0))
            let ts = start + t
            s.hr.append(HRSample(ts: ts, bpm: Int(bpm.rounded())))
            while beatAt < Double(t + 1) {
                // Breathing moves the beats, most of all in deep sleep.
                let breath = sin(beatAt * 2 * .pi / 4.1) * (asleep ? 42 : 14)
                let ms = 60_000 / bpm + breath + g.normal() * (asleep ? 22 : 12)
                s.rr.append(RRInterval(ts: ts, rrMs: Int(max(300, ms).rounded()), srcChannel: .whoop5Historical, transport: .whoopHistorical))
                beatAt += max(300, ms) / 1000
            }
            if g.unit() < (asleep ? 0.0009 : 0.03) { still = busy ? 0 : g.unit() * (asleep ? 20 : 45); if asleep { posture = (g.normal() * 0.5, g.normal() * 0.5, g.normal() * 0.6) } else { posture = (0.2 + g.normal() * 0.15, -0.3 + g.normal() * 0.15, 0.9 + g.normal() * 0.1) } }
            still = max(0, still - 1)
            let shake = busy ? 0.35 : still > 0 ? 0.05 : asleep ? 0.003 : 0.012
            let a = (posture.0 + g.normal() * shake, posture.1 + g.normal() * shake, posture.2 + g.normal() * shake)
            s.gravity.append(GravitySample(ts: ts, x: a.0, y: a.1, z: a.2, dynAccel: abs(g.normal()) * shake))
            temp += (asleep ? 3480 - temp : 3320 - temp) * 0.0006 + g.normal() * 0.8
            s.skinTemp.append(SkinTempSample(ts: ts, raw: Int(temp + g.normal() * 2)))
            // Between the walks the hand moves now and then, which the band counts as well.
            if busy || walks { steps += 2 } else if !asleep, still > 0, g.unit() < 0.03 { steps += 1 }
            s.steps.append(StepSample(ts: ts, counter: steps & 0xFFFF, activityClass: busy ? 2 : walks || still > 0 ? 1 : 0))
            s.sleepState.append(SleepStateSample(ts: ts, state: asleep ? 2 : 0, rawByte: asleep ? 0x21 : 0x01))
            if t % 600 == 0 { s.battery.append(BatterySample(ts: ts, soc: 80 - Double(t) / 6_000, mv: 3_950 - t / 700, charging: false)) }
            if extras {
                s.v18Aux.append(V18AuxSample(ts: ts, recordIndex: ts & 0xFFFFFF, rrCount: 1, hrQualityFlags: 3, heartRateAlt: Int(bpm),
                                             auxByte82: asleep ? 96 : 0, opticalBaselineA: 20_000 + Int(g.normal() * 60),
                                             opticalBaselineB: 18_000 + Int(g.normal() * 60), opticalAmpA: 400 + Int(g.normal() * 30),
                                             opticalAmpB: 380 + Int(g.normal() * 30)))
            }
        }
        return s
    }

    /// The same numbers every time, so a test that fails, fails again.
    public struct Random {
        private var s: UInt64
        public init(_ seed: UInt64) { s = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
        public mutating func next() -> UInt64 {
            s ^= s << 13; s ^= s >> 7; s ^= s << 17
            return s &* 0x2545_F491_4F6C_DD1D
        }
        public mutating func unit() -> Double { Double(next() >> 11) / 9_007_199_254_740_992 }
        public mutating func normal() -> Double {
            (-2 * log(max(unit(), 1e-12))).squareRoot() * cos(2 * .pi * unit())
        }
    }
}
