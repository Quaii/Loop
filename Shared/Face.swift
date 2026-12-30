import AppIntents
import SwiftUI

/// A face from sad to happy, 1 to 5. The app and its widgets draw the same one.
struct FaceDrawing: View {
    let mood: Int, ink: Color
    var body: some View {
        Canvas { c, s in
            let w = s.width
            for x in [0.36, 0.64] { c.fill(Path(ellipseIn: CGRect(x: w * x - w * 0.045, y: w * 0.37, width: w * 0.09, height: w * 0.11)), with: .color(ink)) }
            let bend = CGFloat(mood - 3) * 0.1, y = 0.65 - bend * 0.45
            c.stroke(Path { $0.move(to: .init(x: w * 0.32, y: w * y)); $0.addQuadCurve(to: .init(x: w * 0.68, y: w * y), control: .init(x: w * 0.5, y: w * (y + bend * 1.7))) }, with: .color(ink), style: StrokeStyle(lineWidth: w * 0.06, lineCap: .round))
        }
    }
}

/// What was entered today, for the widget to log with.
struct LogState: Codable, Equatable {
    var day = Date.distantPast, water = 0.0, caffeine = 0.0, mood: Int?, language: String?
    static var saved: LogState? { SharedFolder.url.flatMap { try? Data(contentsOf: $0.appending(path: "log.json")) }.flatMap { try? JSONDecoder().decode(LogState.self, from: $0) } }
    func save() -> Bool {
        guard let url = SharedFolder.url, let d = try? JSONEncoder().encode(self) else { return false }
        return (try? d.write(to: url.appending(path: "log.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
    /// With what was tapped since the app last ran.
    static func now(_ date: Date = .now) -> LogState {
        let c = Calendar.current, old = saved
        var s = old.flatMap { c.isDate($0.day, inSameDayAs: date) ? $0 : nil } ?? LogState(day: date, language: old?.language)
        for w in Waiting.all.sorted(by: { $0.at < $1.at }) where c.isDate(w.at, inSameDayAs: date) {
            switch w.what { case .water: s.water += 250; case .coffee: s.caffeine += 95; default: s.mood = w.what.mood }
        }
        return s
    }
}

struct QuickMoodIntent: AppIntent {
    static var title: LocalizedStringResource = "Mood"
    static var isDiscoverable = false
    @Parameter(title: "Mood") var mood: Int
    init() {}
    init(_ mood: Int) { self.mood = mood }
    func perform() async throws -> some IntentResult { if let w = Waiting.What(mood: mood) { try Waiting.add(w) }; return .result() }
}
