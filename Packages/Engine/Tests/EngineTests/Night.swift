import Analytics
import Vault
import WhoopProtocol

enum TwoDays {
    static func night(_ d: Int) -> Streams {
        var a = Simulated.day(d - 1); let b = Simulated.day(d)
        a.hr += b.hr; a.rr += b.rr; a.gravity += b.gravity; a.skinTemp += b.skinTemp; a.steps += b.steps; a.sleepState += b.sleepState
        a.battery += b.battery; a.v18Aux += b.v18Aux
        return a
    }

    /// Minutes in each stage of all sleeps.
    static func stages(_ s: Streams) -> [String: Int] {
        SleepStager.detectSleep(hr: s.hr, rr: s.rr, gravity: s.gravity, bandSleepState: s.sleepState.map { ($0.ts, $0.state) }, method: .v3)
            .flatMap(\.stages).reduce(into: [:]) { $0[$1.stage, default: 0] += ($1.end - $1.start) / 60 }
    }
}
