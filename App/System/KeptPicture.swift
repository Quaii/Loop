import ImageIO
import SwiftUI

/// Pictures of people and apps on GitHub. Each is built into the app and there at once.
/// Once a day GitHub is asked whether it is still the same. Only a different one is loaded, and kept from then on.
@MainActor @Observable final class KeptPictures {
    static let shared = KeptPictures()

    private struct Known: Decodable { let url: URL, zoom: Double, tag: String }
    private struct Newer: Codable { var tag: String, instead: String }
    private let known: [String: Known]
    /// What the built-in picture was when a newer one was kept. After an update of the app that may be out of date.
    private var newer: [String: Newer]
    private var images: [String: UIImage] = [:]
    @ObservationIgnored private var asking: Set<String> = []
    private static let folder = URL.applicationSupportDirectory.appending(path: "Pictures", directoryHint: .isDirectory), key = "newerPictures", askedKey = "askedForPictures"

    private init() {
        known = Bundle.main.url(forResource: "pictures", withExtension: "json").flatMap { try? JSONDecoder().decode([String: Known].self, from: Data(contentsOf: $0)) } ?? [:]
        let saved = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Newer].self, from: $0) } ?? [:]
        let built = known
        newer = saved.filter { built[$0.key]?.tag == $0.value.instead }
        for name in newer.keys {
            if let i = UIImage(contentsOfFile: Self.file(name).path) { images[name] = i } else { newer[name] = nil }
        }
    }

    private static func file(_ name: String) -> URL { folder.appending(path: name + ".png") }
    /// Nil while the built-in one is still right.
    func image(_ name: String) -> UIImage? { images[name] }

    func check(_ name: String) async {
        guard let k = known[name], !asking.contains(name) else { return }
        var asked = UserDefaults.standard.dictionary(forKey: Self.askedKey) as? [String: Date] ?? [:]
        if let last = asked[name], abs(last.timeIntervalSinceNow) < 86_400 { return }
        asking.insert(name); defer { asking.remove(name) }
        var q = URLRequest(url: k.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        q.setValue(newer[name]?.tag ?? k.tag, forHTTPHeaderField: "If-None-Match")
        // Packed, the same picture has another tag.
        q.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        guard let (data, answer) = try? await URLSession.shared.data(for: q), let http = answer as? HTTPURLResponse else { return }
        asked = UserDefaults.standard.dictionary(forKey: Self.askedKey) as? [String: Date] ?? [:]
        asked[name] = .now; UserDefaults.standard.set(asked, forKey: Self.askedKey)
        guard http.statusCode == 200, let tag = http.value(forHTTPHeaderField: "ETag"), data.count < 8 << 20, let small = Self.small(data, k.zoom), let png = small.pngData() else { return }
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try png.write(to: Self.file(name), options: .atomic)
        } catch { return }
        newer[name] = Newer(tag: tag, instead: k.tag)
        UserDefaults.standard.set(try? JSONEncoder().encode(newer), forKey: Self.key)
        withAnimation(.fade) { images[name] = small }
    }

    /// The middle of it, no larger than it is shown.
    private static func small(_ data: Data, _ zoom: Double) -> UIImage? {
        let wish = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Int(192 / zoom)] as CFDictionary
        guard let s = CGImageSourceCreateWithData(data as CFData, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, wish) else { return nil }
        let side = Double(min(i.width, i.height)) * zoom
        return i.cropping(to: CGRect(x: (Double(i.width) - side) / 2, y: (Double(i.height) - side) / 2, width: side, height: side)).map { UIImage(cgImage: $0) }
    }
}

/// Such a picture in a circle. The name is that of a GitHub profile, or "app-" and the name of an app.
struct Face: View {
    let user: String, size: CGFloat
    var body: some View {
        Group { if let i = KeptPictures.shared.image(user) { Image(uiImage: i).resizable() } else { Image(user).resizable() } }
            .scaledToFill().frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
            .task { await KeptPictures.shared.check(user) }
    }
}
