import Engine
import Foundation
import Observation

/// A rhythm the band plays. Its motor knows one buzz of fixed strength, so what makes one pattern different from another is when the buzzes come.
struct Vibration: Codable, Identifiable, Equatable {
    var id: String, name: String
    /// When each buzz starts, in seconds from the first.
    var taps: [Double]

    /// The most buzzes and the longest time one pattern may have.
    static let most = 12, longest = 8.0
    /// How long the band needs for one buzz and the silence after it. Closer ones run into each other.
    static let beat = 0.5

    /// What is sent: buzzes close to each other go in one command, which the band repeats evenly by itself. Single ones over the air would stumble.
    struct Command: Equatable { var at: Double, times: Int }
    var commands: [Command] {
        var out: [Command] = [], last = 0.0
        for t in taps.sorted().prefix(Self.most) {
            if let c = out.last, t - last <= 0.7, c.times < 8 { out[out.count - 1].times += 1 }
            else { out.append(Command(at: max(t, out.last.map { $0.at + Double($0.times) * Self.beat + 0.3 } ?? 0), times: 1)) }
            last = t
        }
        return out
    }
    /// Every buzz as it is really felt.
    var beats: [Double] { commands.flatMap { c in (0..<c.times).map { c.at + Double($0) * Self.beat } } }

    private static func row(_ n: Int) -> [Double] { (0..<n).map { Double($0) * beat } }
    static var given: [Vibration] {
        [.init(id: "1", name: tr("Once"), taps: row(1)), .init(id: "2", name: tr("Twice"), taps: row(2)), .init(id: "3", name: tr("Three times"), taps: row(3)), .init(id: "4", name: tr("Four times"), taps: row(4)), .init(id: "5", name: tr("Five times"), taps: row(5)),
         .init(id: "heart", name: tr("Heartbeat"), taps: [0, 0.5, 1.8, 2.3]), .init(id: "knock", name: tr("Knocking"), taps: [0, 0.5, 1, 2.3, 2.8]), .init(id: "slow", name: tr("Slow"), taps: [0, 1.3, 2.6])]
    }
}

/// Everything the band vibrates for.
enum VibrationEvent: String, CaseIterable, Identifiable {
    case zoneUp, zoneDown, work, pause, finished, rest, lap, call, wake, logged, workout, bed, sit
    var id: Self { self }
    static let training = [zoneUp, zoneDown, work, pause, finished, rest, lap], intervals = [work, pause, finished, rest]
    /// Those with a rhythm to pick. The others are signs with a meaning of their own, which would be lost if they could sound alike.
    static let picked = [wake, call, bed, sit]

    /// The pattern as long as the person hasn't picked another. Nil is silent.
    var usual: String? {
        switch self { case .zoneUp, .work, .workout: "2"; case .zoneDown, .pause, .lap, .logged: "1"; case .finished: "4"; case .rest, .call: "3"; case .wake: "5"; case .bed, .sit: nil }
    }
    static let intervalsKey = "buzzOnIntervals"
    /// Somebody who counts on being woken must not turn it off by accident.
    var canBeOff: Bool { self != .wake }
}

/// The person's own patterns, and which one is played for what.
@MainActor @Observable final class Vibrations {
    static let shared = Vibrations()
    static let off = "off"
    private(set) var own: [Vibration] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(own), forKey: "ownVibrations") } }
    private var picked: [String: String] { didSet { UserDefaults.standard.set(picked, forKey: "pickedVibrations") } }

    private init() {
        own = UserDefaults.standard.data(forKey: "ownVibrations").flatMap { try? JSONDecoder().decode([Vibration].self, from: $0) } ?? []
        picked = UserDefaults.standard.dictionary(forKey: "pickedVibrations") as? [String: String] ?? [:]
    }

    var all: [Vibration] { Vibration.given + own }

    /// The id of the pattern for this, or `off`. A pattern that was deleted gives way to the usual one.
    func choice(_ e: VibrationEvent) -> String {
        guard VibrationEvent.picked.contains(e) else {
            return VibrationEvent.intervals.contains(e) && UserDefaults.standard.object(forKey: VibrationEvent.intervalsKey) as? Bool == false ? Self.off : e.usual ?? Self.off
        }
        let id = picked[e.rawValue] ?? e.usual ?? Self.off
        return id == Self.off || all.contains { $0.id == id } ? id : e.usual ?? Self.off
    }
    func pattern(_ e: VibrationEvent) -> Vibration? { let id = choice(e); return all.first { $0.id == id } }
    func set(_ e: VibrationEvent, _ id: String) { picked[e.rawValue] = id }

    func keep(_ v: Vibration) { if let i = own.firstIndex(where: { $0.id == v.id }) { own[i] = v } else { own.append(v) } }
    func delete(_ v: Vibration) { own.removeAll { $0.id == v.id } }
}

/// The hours in which the band stays still. The alarm and what belongs to a workout come through.
enum Quiet {
    static let key = "quietHours", fromKey = "quietFrom", toKey = "quietTo", usualFrom = 1_320, usualTo = 420
    static func holds(_ e: VibrationEvent, now: Date = .now) -> Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: key), e != .wake, !VibrationEvent.training.contains(e) else { return false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return QuietHours(from: d.object(forKey: fromKey) as? Int ?? usualFrom, to: d.object(forKey: toKey) as? Int ?? usualTo).contains((c.hour ?? 0) * 60 + (c.minute ?? 0))
    }
}
