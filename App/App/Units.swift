import Foundation

/// What values are shown in. Everything is kept in metric units, so changing this changes nothing that was measured.
enum Units: String, CaseIterable, Identifiable {
    case automatic, metric, imperial
    var id: Self { self }
    static let body = "bodyUnits", distance = "distanceUnits", warmth = "warmthUnits"

    // Asking for the region is slow, and long lists would do it for every row.
    private static let region = Locale.current.measurementSystem
    /// Without a choice, the way the person's region does it.
    static func isImperial(_ key: String) -> Bool {
        switch UserDefaults.standard.string(forKey: key).flatMap(Units.init) ?? .automatic { case .automatic: region == .us || key == distance && region == .uk; case .metric: false; case .imperial: true }
    }

    /// A list steps in what it shows, inches or pounds too, so that no value comes twice or is left out.
    enum Scale {
        case height, length, weight
        func shown(_ v: Double, _ isImperial: Bool) -> Int { Int((isImperial ? self == .weight ? v * 2.20462 : v / 2.54 : v).rounded()) }
        func kept(_ n: Int, _ isImperial: Bool) -> Double { isImperial ? self == .weight ? Double(n) / 2.20462 : Double(n) * 2.54 : Double(n) }
        func all(_ range: ClosedRange<Double>, _ isImperial: Bool) -> ClosedRange<Int> { shown(range.lowerBound, isImperial)...shown(range.upperBound, isImperial) }
        func text(_ n: Int, _ isImperial: Bool) -> String {
            switch self {
            case .height: isImperial ? "\(n / 12)′ \(n % 12)″" : "\(n) cm"
            case .length: isImperial ? "\(n)″" : "\(n) cm"
            case .weight: isImperial ? "\(n) lb" : "\(n) kg"
            }
        }
    }
    static func warmth(_ celsius: Double) -> String { isImperial(warmth) ? "\((celsius * 1.8 + 32).digits(0))°" : "\(celsius.digits(0))°" }
}
