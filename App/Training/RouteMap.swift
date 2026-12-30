import MapKit
import SwiftUI
import Vault

/// A route on a quiet map: no shops, no traffic, hardly any color, in the tint of the page, with edges that fade into it.
/// Without a network only the route is there.
struct RouteMap: View {
    let route: Route
    var height: CGFloat = 280
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    @Environment(\.lastMood) private var lastMood
    private var mood: Mood { scene.mood(lastMood == .dusk ? .sea : lastMood) ?? .grey }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.tones) private var tones
    @State private var picture: UIImage?
    @State private var line: [CGPoint] = []

    var body: some View {
        GeometryReader { space in
            let size = space.size
            ZStack {
                if let picture {
                    Image(uiImage: picture).resizable().saturation(0.12).contrast(scheme == .dark ? 0.85 : 0.75)
                        .overlay { Rectangle().fill(mood.colors.low).blendMode(.color).opacity(0.75) }
                        .overlay { mood.colors.hill.opacity(0.18) }
                        .mask { Edge().fill(.white).padding(10).blur(radius: 14) }.transition(.opacity)
                }
                let points = line.isEmpty ? Self.fitted(route, size) : line
                Way(points: points).stroke(Color(uiColor: .systemBackground).opacity(0.75), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                Way(points: points).stroke(tones(.strain), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                if let a = points.first, let b = points.last { dot(.white, tones(.strain)).position(a); dot(tones(.strain), .white).position(b) }
            }
            .task(id: "\(scheme)\(size.width)\(route.points.count)") { await draw(size) }
        }
        .frame(height: height).environment(\.layoutDirection, .leftToRight).accessibilityLabel("Map of the route")
    }

    private struct Edge: Shape { func path(in r: CGRect) -> Path { Path(roundedRect: r, cornerRadius: 34) } }
    private struct Way: Shape { let points: [CGPoint]; func path(in r: CGRect) -> Path { Path { p in if points.count > 1 { p.addLines(points) } } } }
    private func dot(_ fill: Color, _ edge: Color) -> some View { Circle().fill(fill).overlay { Circle().stroke(edge, lineWidth: 3) }.frame(width: 13, height: 13) }

    private static func region(_ r: Route) -> MKMapRect {
        let all = r.points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint(CLLocationCoordinate2D(latitude: $1.lat, longitude: $1.lon)), size: .init(width: 1, height: 1))) }
        let room = max(all.width, all.height) * 0.22 + 600
        return all.insetBy(dx: -room, dy: -room)
    }
    private static func fitted(_ r: Route, _ size: CGSize) -> [CGPoint] {
        guard r.points.count > 1, size.width > 0 else { return [] }
        let box = region(r), scale = min(size.width / box.width, size.height / box.height)
        return r.points.map { let p = MKMapPoint(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)); return CGPoint(x: size.width / 2 + (p.x - box.midX) * scale, y: size.height / 2 + (p.y - box.midY) * scale) }
    }

    private func draw(_ size: CGSize) async {
        guard size.width > 0, route.points.count > 1 else { return }
        let o = MKMapSnapshotter.Options(), look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll; look.showsTraffic = false
        o.preferredConfiguration = look; o.mapRect = Self.region(route); o.size = size
        o.traitCollection = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        guard let shot = try? await MKMapSnapshotter(options: o).start(), !Task.isCancelled else { return }
        line = route.points.map { shot.point(for: CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) }
        withAnimation(.fade) { picture = shot.image }
    }
}

/// Where somebody is right now and where they came from, while the workout goes on. The same quiet map, drawn anew only when the way leaves its middle, so it costs little battery.
struct LiveMap: View {
    let points: [Route.Point]
    @Environment(\.lastMood) private var lastMood
    @Environment(\.colorScheme) private var scheme
    @Environment(\.tones) private var tones
    @State private var shot: MKMapSnapshotter.Snapshot?
    @State private var box = MKMapRect.null
    @State private var isDrawing = false
    @State private var tried = Date.distantPast

    var body: some View {
        let mood = lastMood == .dusk ? Mood.sea : lastMood
        GeometryReader { space in
            let size = space.size, line = line(size)
            ZStack {
                if let shot {
                    Image(uiImage: shot.image).resizable().saturation(0.12).contrast(scheme == .dark ? 0.85 : 0.75)
                        .overlay { Rectangle().fill(mood.colors.low).blendMode(.color).opacity(0.75) }.overlay { mood.colors.hill.opacity(0.18) }
                }
                if points.isEmpty { Text("Looking for your position").font(.subheadline).foregroundStyle(Color.soft).lineLimit(1) }
                Path { p in if line.count > 1 { p.addLines(line) } }.stroke(Color(uiColor: .systemBackground).opacity(0.75), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                Path { p in if line.count > 1 { p.addLines(line) } }.stroke(tones(.strain), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                if let here = line.last { Circle().fill(tones(.strain)).overlay { Circle().stroke(.white, lineWidth: 3) }.frame(width: 17, height: 17).position(here) }
            }
            .frame(width: size.width, height: size.height)
            .task(id: "\(scheme)\(size.width) \(points.count)") { await look(size) }
            .onChange(of: scheme) { box = .null }
        }
        .frame(height: 220).environment(\.layoutDirection, .leftToRight).cardSurface().accessibilityElement().accessibilityLabel("Map of the route")
    }

    private func at(_ p: Route.Point) -> MKMapPoint { MKMapPoint(CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)) }
    private func line(_ size: CGSize) -> [CGPoint] {
        guard !box.isNull, size.width > 0 else { return [] }
        let scale = min(size.width / box.width, size.height / box.height)
        return points.map { p in if let shot { return shot.point(for: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)) }; let m = at(p); return CGPoint(x: size.width / 2 + (m.x - box.midX) * scale, y: size.height / 2 + (m.y - box.midY) * scale) }
    }

    private func look(_ size: CGSize) async {
        guard size.width > 0, let last = points.last, !isDrawing else { return }
        let isInside = !box.isNull && box.insetBy(dx: box.width * 0.12, dy: box.height * 0.12).contains(at(last))
        // Without a network it asks again only now and then.
        guard !isInside || shot == nil && Date.now.timeIntervalSince(tried) > 20 else { return }
        isDrawing = true; defer { isDrawing = false }
        // The whole way so far, with room to go on in every direction, in the shape of the card.
        let all = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: at($1), size: .init(width: 1, height: 1))) }, room = max(all.width, all.height) * 0.35 + 2_600
        var new = all.insetBy(dx: -room, dy: -room)
        let shape = size.width / size.height
        if new.width / new.height < shape { new = new.insetBy(dx: -(new.height * shape - new.width) / 2, dy: 0) } else { new = new.insetBy(dx: 0, dy: -(new.width / shape - new.height) / 2) }
        let o = MKMapSnapshotter.Options(), look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll; look.showsTraffic = false
        o.preferredConfiguration = look; o.mapRect = new; o.size = size; o.traitCollection = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        tried = .now
        let picture = try? await MKMapSnapshotter(options: o).start()
        shot = picture; box = new
    }
}
