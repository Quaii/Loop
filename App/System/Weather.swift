import Foundation
import Observation

/// The weather of one city, for the sky behind the pages. It comes from Open-Meteo, which needs no account, and only learns
/// roughly where that city is. Nothing is asked before a city was picked.
@MainActor @Observable final class Weather {
    static let shared = Weather()

    struct City: Codable, Equatable, Identifiable {
        let id: Int, name: String, latitude: Double, longitude: Double
        var admin1: String?, country: String?
        var place: String { [admin1 == name ? nil : admin1, country].compactMap { $0 }.joined(separator: ", ") }
    }
    struct Now: Codable, Equatable {
        var celsius: Double, code: Int, clouds: Double
        var sunrise: Date, sunset: Date, at: Date
    }

    private(set) var city = Weather.read(City.self, "weatherCity")
    private(set) var now = Weather.read(Now.self, "weatherNow")
    @ObservationIgnored private var isAsking = false

    /// Half a day is the most that weather is worth showing for.
    var current: Now? { now.flatMap { Date.now.timeIntervalSince($0.at) < 6 * 3_600 ? $0 : nil } }

    func pick(_ c: City?) {
        city = c; now = nil
        Self.write(c, "weatherCity"); Self.write(Now?.none, "weatherNow")
        Task { await refresh() }
    }

    /// At most twice an hour, and only while somebody looks.
    func refresh() async {
        guard let city, !isAsking, now.map({ Date.now.timeIntervalSince($0.at) > 1_800 }) ?? true else { return }
        isAsking = true
        defer { isAsking = false }
        struct Answer: Decodable {
            struct Current: Decodable { let temperature_2m: Double, weather_code: Int, cloud_cover: Double }
            struct Daily: Decodable { let sunrise: [Double], sunset: [Double] }
            let current: Current, daily: Daily
        }
        // One digit is about ten kilometers, which is enough for the sky.
        func rough(_ v: Double) -> String { String(format: "%.1f", v) }
        guard let a: Answer = try? await Self.ask("https://api.open-meteo.com/v1/forecast", ["latitude": rough(city.latitude), "longitude": rough(city.longitude), "current": "temperature_2m,weather_code,cloud_cover", "daily": "sunrise,sunset", "timezone": "auto", "timeformat": "unixtime", "forecast_days": "1"]),
              let rise = a.daily.sunrise.first, let set = a.daily.sunset.first, self.city == city else { return }
        now = Now(celsius: a.current.temperature_2m, code: a.current.weather_code, clouds: a.current.cloud_cover / 100, sunrise: Date(timeIntervalSince1970: rise), sunset: Date(timeIntervalSince1970: set), at: .now)
        Self.write(now, "weatherNow")
    }

    static func search(_ name: String) async throws -> [City] {
        struct Answer: Decodable { let results: [City]? }
        let a: Answer = try await ask("https://geocoding-api.open-meteo.com/v1/search", ["name": name, "count": "12", "format": "json", "language": AppLanguage.current.locale.language.languageCode?.identifier ?? "en"])
        return a.results ?? []
    }

    private static func ask<T: Decodable>(_ address: String, _ query: [String: String]) async throws -> T {
        var c = URLComponents(string: address)!
        c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var r = URLRequest(url: c.url!, timeoutInterval: 12)
        r.httpShouldHandleCookies = false
        let (data, answer) = try await URLSession.shared.data(for: r)
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
    private static func read<T: Decodable>(_ t: T.Type, _ key: String) -> T? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(t, from: $0) } }
    private static func write(_ v: (some Encodable)?, _ key: String) { UserDefaults.standard.set(v.flatMap { try? JSONEncoder().encode($0) }, forKey: key) }
}

/// What the sky looks like at a moment.
struct Sky: Equatable {
    enum Fall { case none, drizzle, rain, snow, storm }
    enum Light { case day, low, night }
    var light = Light.day, fall = Fall.none, clouds = 0.15, isFoggy = false
    /// How far the sun has come on its way, from 0 to 1.
    var course = 0.5

    init(_ w: Weather.Now?, at t: Date = .now) {
        // Without weather it is a clear sky by the clock.
        let start = Calendar.current.startOfDay(for: t)
        var rise = w?.sunrise ?? start.addingTimeInterval(6.5 * 3_600), set = w?.sunset ?? start.addingTimeInterval(19.5 * 3_600)
        // Yesterday's times are close enough for this morning.
        while t.timeIntervalSince(rise) > 86_400 - 7_200 { rise += 86_400; set += 86_400 }
        course = min(max(t.timeIntervalSince(rise) / max(set.timeIntervalSince(rise), 1), 0), 1)
        light = min(abs(t.timeIntervalSince(rise)), abs(t.timeIntervalSince(set))) < 2_400 ? .low : t > rise && t < set ? .day : .night
        guard let w else { return }
        clouds = w.clouds
        switch w.code {
        case 45, 48: isFoggy = true
        case 51...57: fall = .drizzle
        case 61...67, 80...82: fall = .rain
        case 71...77, 85, 86: fall = .snow
        case 95...99: fall = .storm
        default: break
        }
        if fall != .none { clouds = max(clouds, 0.7) }
    }

    /// An SF Symbol for it.
    var icon: String {
        switch fall { case .drizzle: return "cloud.drizzle.fill"; case .rain: return "cloud.rain.fill"; case .snow: return "cloud.snow.fill"; case .storm: return "cloud.bolt.rain.fill"; case .none: break }
        if isFoggy { return "cloud.fog.fill" }
        return clouds > 0.75 ? "cloud.fill" : clouds > 0.3 ? light == .night ? "cloud.moon.fill" : "cloud.sun.fill" : light == .night ? "moon.stars.fill" : "sun.max.fill"
    }
}
