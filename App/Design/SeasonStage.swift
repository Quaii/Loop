#if os(iOS)
import CoreMotion
import UIKit

/// Lies on a card and holds what has landed on it. It is part of the card, so it scrolls along to the point.
final class Ledge: UIView {
    static let step = 3.0, corner = 22.0
    var isOpen = false
    var look: Season.Look? { didSet { if look != oldValue { clear(); setNeedsLayout() } } }
    /// How high the snow lies in each column, as it is to be and as it is drawn. The drawn one follows, so that nothing jumps.
    private(set) var snow: [Double] = [], drawn: [Double] = []
    var things: [Thing] = []
    /// What ran over the edges and hasn't dropped yet.
    var spill = (left: 0.0, right: 0.0)
    var lastY: Double?, lastSpeed = 0.0
    private let body = CAShapeLayer(), shade = CAShapeLayer()
    private var width = 0.0, needsPath = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for l in [shade, body] { l.actions = ["path": NSNull()]; layer.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError() }
    /// On white cards the snow needs more shade below it to stand out.
    private func paint() {
        let isLight = traitCollection.userInterfaceStyle == .light
        body.fillColor = isLight ? UIColor(red: 0.96, green: 0.98, blue: 1, alpha: 1).cgColor : UIColor(red: 0.97, green: 0.985, blue: 1, alpha: 1).cgColor
        shade.fillColor = isLight ? UIColor(red: 0.70, green: 0.81, blue: 0.92, alpha: 1).cgColor : UIColor(red: 0.62, green: 0.73, blue: 0.87, alpha: 1).cgColor
        thick = isLight ? 1.9 : 1.3
    }
    private var thick = 1.3
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { SeasonStage.shared.ledges.add(self) } else { lastY = nil } }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = Double(bounds.width)
        guard w > 60, look != nil, abs(w - width) > 0.5 || snow.isEmpty && things.isEmpty else { return }
        clear(); width = w; seed()
    }
    private func clear() { snow = []; drawn = []; things.forEach { $0.layer.removeFromSuperlayer() }; things = []; body.path = nil; shade.path = nil; spill = (0, 0) }

    /// Something already lies there when a page opens.
    private func seed() {
        switch look {
        case .winter:
            let a = Double.random(in: 0...6), b = Double.random(in: 0...6), full = Double.random(in: 2.5...6)
            snow = (0..<Int(width / Self.step) + 1).map { i in let x = Double(i) * Self.step; return min(cap(x), full * (0.75 + 0.3 * sin(x / 31 + a) + 0.2 * sin(x / 13 + b))) }
            drawn = snow; draw()
        case .fall: for _ in 0..<Int.random(in: 1...max(1, Int(width / 70))) { rest(Thing(.leaf), at: .random(in: 16...width - 16)) }
        case .halloween: if Double.random(in: 0...1) < (width > 220 ? 0.6 : 0.35) { rest(Thing(.pumpkin), at: .random(in: 26...width - 26)) }
        case nil: break
        }
    }

    // MARK: Where the surface is

    /// How far the round corners lie below the top edge.
    func edge(_ x: Double) -> Double { let d = min(x, width - x); guard d < Self.corner else { return 0 }; let q = Self.corner - max(d, 0); return Self.corner - (Self.corner * Self.corner - q * q).squareRoot() }
    func cap(_ x: Double) -> Double { max(0, min(16, (min(x, width - x) - 6) * 0.6)) }
    func top(_ x: Double) -> Double {
        let i = Int(x / Self.step)
        return edge(x) - (drawn.indices.contains(i) ? drawn[i] : 0)
    }
    var isWide: Bool { width > 60 }

    // MARK: Snow

    var amount: Double { snow.reduce(0, +) * Self.step }
    func add(_ area: Double, at x: Double) {
        guard !snow.isEmpty else { return }
        let middle = x / Self.step, spread = 3.6
        for i in max(0, Int(middle) - 10)...min(snow.count - 1, max(0, Int(middle) + 10)) { let d = (Double(i) - middle) / spread; snow[i] += area / (Self.step * spread * 2.507) * exp(-d * d / 2) }
    }
    /// Takes snow away between two places and says how much came off where.
    func take(from a: Double, to b: Double, part: Double) -> [(x: Double, area: Double)] {
        guard !snow.isEmpty else { return [] }
        var out: [(Double, Double)] = []
        for i in snow.indices {
            let x = Double(i) * Self.step
            guard x >= a, x <= b, snow[i] > 0.2 else { continue }
            // Soft at both ends, so that no cliff is left standing.
            let soft = min(1, min(x - a, b - x) / 14 + 0.15), gone = snow[i] * part * soft
            snow[i] -= gone; drawn[i] = min(drawn[i], snow[i] + 1); out.append((x, gone * Self.step))
        }
        needsPath = true
        return out
    }
    /// What is too steep slips to the side, and past the ends it runs over.
    func settle(_ dt: Double) {
        guard snow.count > 2 else { return }
        for i in 0..<snow.count - 1 {
            let d = snow[i] - snow[i + 1], limit = 0.95
            if abs(d) > limit { let move = (abs(d) - limit) * 0.25 * (d > 0 ? 1 : -1); snow[i] -= move; snow[i + 1] += move }
        }
        for i in snow.indices {
            let x = Double(i) * Self.step, over = snow[i] - cap(x)
            if over > 0, cap(x) < 16 { snow[i] -= over; if x < width / 2 { spill.left += over * Self.step } else { spill.right += over * Self.step } }
        }
        let follow = min(1, dt * 4)
        // Drawn rounder than it lies, so that no peak is pointed.
        for i in snow.indices { let a = max(0, i - 3), b = min(snow.count - 1, i + 3), d = min(cap(Double(i) * Self.step), snow[a...b].reduce(0, +) / Double(b - a + 1)) - drawn[i]; if abs(d) > 0.02 { drawn[i] += d * follow; needsPath = true } }
        if needsPath { draw() }
    }
    private func draw() {
        needsPath = false
        guard drawn.count > 3, (drawn.max() ?? 0) > 0.3 else { body.path = nil; shade.path = nil; return }
        let p = CGMutablePath(), low = CGMutablePath()
        let first = 2, last = drawn.count - 3
        func point(_ i: Int, _ d: Double) -> CGPoint { let x = Double(i) * Self.step; return CGPoint(x: x, y: edge(x) + d) }
        // It hangs over the edge a little, more where there is more of it.
        func hang(_ i: Int) -> Double { min(3.4, drawn[i] * 0.36) * (0.75 + 0.25 * sin(Double(i) * 0.55)) }
        paint()
        for (path, more) in [(p, 0.0), (low, thick)] {
            path.move(to: point(first, 0))
            for i in first...last { path.addLine(to: point(i, -drawn[i])) }
            for i in (first...last).reversed() { path.addLine(to: point(i, hang(i) + min(more, drawn[i]))) }
            path.closeSubpath()
        }
        body.path = p; shade.path = low
    }

    // MARK: Leaves and pumpkins

    func rest(_ t: Thing, at x: Double) {
        t.ledge = self; t.x = min(max(x, 8), width - 8); t.vy = 0; things.append(t)
        let under = things.filter { $0 !== t && abs($0.x - t.x) < 11 }.count
        t.lift = t.kind == .leaf ? Double(min(under, 3)) * 3 : 0
        if t.kind == .leaf { t.angle = .random(in: -0.5...0.5) + (Bool.random() ? .pi / 2 : -.pi / 2); t.vx = 0 }
        layer.addSublayer(t.layer); place(t)
    }
    func place(_ t: Thing) {
        t.y = edge(t.x) - (t.kind == .leaf ? 3 : t.size * 0.42) - t.lift
        t.show(at: CGPoint(x: t.x, y: t.y), flat: true)
    }
}

/// A leaf, a pumpkin or a bat.
@MainActor final class Thing {
    enum Kind { case leaf, pumpkin, bat }
    let kind: Kind, layer = CALayer(), size: Double, phase = Double.random(in: 0...6.28)
    var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, angle = 0.0, spin = 0.0, turn = Double.random(in: 0...6.28), lift = 0.0
    /// Falls past this many cards before it lands on one.
    var passes = 0
    /// Knocked off: it falls in front and doesn't land again.
    var isLoose = false
    weak var ledge: Ledge?

    init(_ kind: Kind) {
        self.kind = kind
        let image: UIImage
        switch kind {
        case .leaf: image = SeasonArt.leaves.randomElement()!; size = .random(in: 17...25)
        case .pumpkin: image = SeasonArt.pumpkins[Double.random(in: 0...1) < 0.7 ? 0 : 1]; size = .random(in: 19...26)
        case .bat: image = SeasonArt.bat; size = .random(in: 24...40)
        }
        layer.contents = image.cgImage; layer.contentsScale = 4; layer.allowsEdgeAntialiasing = true
        layer.bounds = CGRect(x: 0, y: 0, width: size, height: size * image.size.height / image.size.width)
        layer.actions = ["position": NSNull(), "transform": NSNull(), "opacity": NSNull(), "bounds": NSNull(), "contents": NSNull(), "sublayers": NSNull()]
    }
    func show(at p: CGPoint, flat: Bool = false) {
        layer.position = p
        switch kind {
        case .leaf:
            // A lying leaf is seen from the side, a falling one turns over and over.
            var m = CATransform3DIdentity; m.m34 = -1 / 120
            m = CATransform3DRotate(m, flat ? 0.8 : sin(turn) * 1.1, 1, 0, 0); layer.transform = CATransform3DRotate(m, angle, 0, 0, 1)
        case .pumpkin: layer.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        case .bat: layer.transform = CATransform3DScale(CATransform3DMakeRotation(angle, 0, 0, 1), 0.82 + 0.18 * cos(turn), 0.62 + 0.38 * sin(turn), 1)
        }
    }
}

/// Moves everything, thirty to sixty times a second, and only while a page with cards is really seen.
@MainActor final class SeasonStage: NSObject {
    static let shared = SeasonStage()
    weak var back: UIView?, front: UIView?
    let ledges = NSHashTable<Ledge>.weakObjects()
    private final class Flake { let layer = CALayer(); var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, size = 3.0, phase = 0.0, isClump = false, lands = true, area = 0.0 }
    private var flakes: [Flake] = [], pool: [Flake] = [], things: [Thing] = []
    private var look: Season.Look?, link: CADisplayLink?, last = 0.0, time = 0.0, next = 0.0
    private var tilt = 0.0, wind = 0.0, shaken = 0.0
    private let motion = CMMotionManager()
    private lazy var tap = UIImpactFeedbackGenerator(style: .soft)
    /// A card that can be seen, in the coordinates of the air.
    private struct Seen { let ledge: Ledge, rect: CGRect }

    func set(_ new: Season.Look, runs: Bool) {
        if new != look { empty(); look = new }
        let runs = runs && !ProcessInfo.processInfo.isLowPowerModeEnabled
        if runs, link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick)); l.preferredFrameRateRange = .init(minimum: 30, maximum: 60, preferred: 60); l.add(to: .main, forMode: .common); link = l; last = 0
            if motion.isDeviceMotionAvailable { motion.deviceMotionUpdateInterval = 1 / 30; motion.startDeviceMotionUpdates() }
        } else if !runs, link != nil { link?.invalidate(); link = nil; motion.stopDeviceMotionUpdates() }
    }
    func leave(_ v: UIView) {
        guard v === back || back == nil else { return }
        link?.invalidate(); link = nil; motion.stopDeviceMotionUpdates(); empty(); look = nil
    }
    private func empty() { for f in flakes + pool { f.layer.removeFromSuperlayer() }; for t in things { t.layer.removeFromSuperlayer() }; flakes = []; pool = []; things = [] }

    // MARK: One moment

    @objc private func tick(_ l: CADisplayLink) {
        guard let look, let back, let front, back.window != nil, back.bounds.height > 100 else { return }
        if last == 0 { last = l.timestamp }
        let dt = min(l.timestamp - last, 1 / 20); last = l.timestamp; time += dt
        guard dt > 0 else { return }
        feel(dt)
        let size = back.bounds.size, page = back.bounds.insetBy(dx: 0, dy: -20)
        var seen: [Seen] = []
        for g in ledges.allObjects where g.isOpen && g.isWide && g.window === back.window {
            let r = g.convert(g.bounds, to: back)
            if r.intersects(page), r.maxX > 30, r.minX < size.width - 30 { seen.append(Seen(ledge: g, rect: r)) } else { g.lastY = nil }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        jolt(seen, dt)
        switch look {
        case .winter: snow(seen, size, dt, back, front)
        case .fall: while things.filter({ !$0.isLoose }).count < 13 { drop(.leaf, size, isFirst: time < 1) }
        case .halloween:
            while things.filter({ $0.kind == .bat }).count < 4 { drop(.bat, size, isFirst: time < 1) }
            if time > next, seen.reduce(0, { $0 + $1.ledge.things.count }) + things.filter({ $0.kind == .pumpkin }).count < 7 { next = time + .random(in: 2.5...5); drop(.pumpkin, size, isFirst: false) }
        }
        if look != .winter { move(seen, size, dt, back) }
        CATransaction.commit()
    }

    /// Which way the phone leans, and whether it is being shaken.
    private func feel(_ dt: Double) {
        if let m = motion.deviceMotion {
            tilt += (m.gravity.x - tilt) * min(1, dt * 6)
            let a = m.userAcceleration, force = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            if force > 1.15 { shake(CGVector(dx: a.x / force, dy: -a.y / force)) }
        }
        wind += (tilt * 70 + sin(time * 0.21) * 9 - wind) * min(1, dt * 2)
    }

    /// Everything on the cards comes off at once.
    func shake(_ way: CGVector) {
        guard link != nil, let back, time - shaken > 0.45 else { return }
        shaken = time; wind += way.dx * 160
        var fell = false
        for g in ledges.allObjects where g.isOpen && g.window === back.window {
            let r = g.convert(g.bounds, to: back)
            guard r.intersects(back.bounds) else { continue }
            if look == .winter, g.amount > 40 { crumble(g.take(from: -20, to: r.width + 20, part: 0.94), of: r, g, way: way, limit: 26); fell = true }
            for t in g.things { loosen(t, r, CGVector(dx: way.dx * 170 + .random(in: -80...80), dy: .random(in: -260 ... -90))); fell = true }
            g.things = []
        }
        for f in flakes where !f.isClump { f.vx += way.dx * .random(in: 80...220); f.vy += .random(in: -90...30) }
        for t in things where t.kind != .bat { t.vx += way.dx * 150 }
        if fell, UserDefaults.standard.object(forKey: Haptics.key) as? Bool ?? true { tap.impactOccurred() }
    }

    /// A card that is flung or stopped suddenly loses some of what lies on it.
    private func jolt(_ seen: [Seen], _ dt: Double) {
        for s in seen {
            let g = s.ledge, y = Double(s.rect.minY)
            defer { g.lastY = y }
            guard let before = g.lastY else { g.lastSpeed = 0; continue }
            let speed = (y - before) / dt, jerk = abs(speed - g.lastSpeed); g.lastSpeed = speed
            guard jerk > 1_100, abs(speed) < 7_000, Double.random(in: 0...1) < 0.3 else { continue }
            let w = Double(s.rect.width)
            if look == .winter, g.amount > w * 2 {
                let from = Double.random(in: 0...w * 0.7)
                crumble(g.take(from: from, to: from + w * 0.3, part: 0.6), of: s.rect, g, way: CGVector(dx: 0, dy: speed > 0 ? -0.4 : 0), limit: 7)
            } else if jerk > 2_200, let t = g.things.randomElement() { g.things.removeAll { $0 === t }; loosen(t, s.rect, CGVector(dx: .random(in: -70...70), dy: -140)) }
        }
    }

    // MARK: Snow

    private func fresh(_ isFront: Bool) -> Flake? {
        guard flakes.count < 330 else { return nil }
        let f = pool.popLast() ?? Flake()
        f.layer.contents = SeasonArt.flake.cgImage; f.phase = .random(in: 0...6.28)
        (isFront ? front : back)?.layer.addSublayer(f.layer); f.layer.isHidden = false; flakes.append(f)
        return f
    }
    /// Turns snow that came off into lumps that fall in front of the card.
    private func crumble(_ parts: [(x: Double, area: Double)], of r: CGRect, _ g: Ledge, way: CGVector, limit: Int, lands: Bool = false) {
        guard !parts.isEmpty else { return }
        let all = parts.reduce(0) { $0 + $1.area }, count = min(limit, max(2, Int(all / 22)))
        for _ in 0..<count {
            guard let p = parts.randomElement(), let f = fresh(true) else { return }
            f.isClump = true; f.lands = lands; f.area = all / Double(count) * 0.6
            f.size = .random(in: 4...9); f.x = r.minX + p.x + .random(in: -3...3); f.y = r.minY + g.edge(p.x) - .random(in: 0...7)
            f.vx = way.dx * .random(in: 40...190) + .random(in: -26...26); f.vy = way.dy * .random(in: 60...190) + .random(in: 0...30)
        }
    }

    private func snow(_ seen: [Seen], _ size: CGSize, _ dt: Double, _ back: UIView, _ front: UIView) {
        let w = Double(size.width), h = Double(size.height), isFirst = flakes.isEmpty
        var falling = flakes.reduce(0) { $0 + ($1.isClump ? 0 : 1) }
        while falling < 78, let f = fresh(false) {
            falling += 1; f.isClump = false; f.lands = true; begin(f, w); f.y = isFirst ? .random(in: -20...h) : -.random(in: 5...60)
        }
        var gone: [ObjectIdentifier] = []
        for f in flakes {
            let before = f.y
            if f.isClump { f.vy += 760 * dt; f.vx *= 1 - 0.7 * dt; f.x += f.vx * dt }
            else {
                let own = 24 + f.size * 9
                f.vy += (own - f.vy) * min(1, dt * 1.6); f.vx += (wind * (0.5 + f.size * 0.1) - f.vx) * min(1, dt * 1.4)
                f.x += (f.vx + sin(time * 0.9 + f.phase) * 11) * dt
            }
            f.y += f.vy * dt
            var over = false, landed = false
            for s in seen where f.x > s.rect.minX && f.x < s.rect.maxX {
                let x = f.x - s.rect.minX, top = s.rect.minY + s.ledge.top(x)
                if f.lands, before < top, f.y >= top, x > 9, x < s.rect.width - 9, Double.random(in: 0...1) < (f.isClump ? 0.55 : 0.42) { s.ledge.add(f.isClump ? f.area : f.size * 30, at: x); landed = true; break }
                if f.y > top, f.y < s.rect.maxY { over = true }
            }
            if landed || f.y > h + 12 { if f.isClump { gone.append(ObjectIdentifier(f)); continue }; begin(f, w); f.y = -.random(in: 4...40) }
            if f.x < -12 { f.x = w + 10 } else if f.x > w + 12 { f.x = -10 }
            // Behind a card only a hint of it is left, so that the words stay easy to read.
            f.layer.opacity = f.isClump ? 1 : over ? 0.16 : Float(0.5 + f.size * 0.09)
            let d = f.size * (f.isClump ? 1.25 : 1.5); f.layer.bounds = CGRect(x: 0, y: 0, width: d, height: d); f.layer.position = CGPoint(x: f.x, y: f.y)
        }
        if !gone.isEmpty { let ids = Set(gone); flakes.removeAll { f in guard ids.contains(ObjectIdentifier(f)) else { return false }; f.layer.isHidden = true; pool.append(f); return true } }

        for s in seen {
            let g = s.ledge, wide = Double(s.rect.width); g.settle(dt)
            for isLeft in [true, false] where (isLeft ? g.spill.left : g.spill.right) > 34 {
                let area = isLeft ? g.spill.left : g.spill.right; if isLeft { g.spill.left = 0 } else { g.spill.right = 0 }
                crumble([(isLeft ? 6 : wide - 6, area)], of: s.rect, g, way: CGVector(dx: isLeft ? -0.12 : 0.12, dy: 0), limit: 3, lands: true)
            }
            // Too much of it, or the phone leans far over: a part slides off, never all at the same moment.
            let mean = g.amount / wide
            if mean > 7.6, Double.random(in: 0...1) < dt * 0.8 {
                let part = wide * .random(in: 0.35...0.6), from = Bool.random() ? 0 : wide - part
                crumble(g.take(from: from - 14, to: from + part, part: 0.92), of: s.rect, g, way: CGVector(dx: from == 0 ? -0.15 : 0.15, dy: 0), limit: 24, lands: true)
            } else if abs(tilt) > 0.62, mean > 0.8, Double.random(in: 0...1) < dt * 2.2 {
                let part = wide * 0.35, from = tilt > 0 ? wide - part : 0
                crumble(g.take(from: from - 14, to: from + part + 14, part: 0.9), of: s.rect, g, way: CGVector(dx: tilt, dy: 0), limit: 12)
                // The rest moves up behind it.
                for p in g.take(from: 0, to: wide, part: 0.3) { g.add(p.area, at: min(max(p.x + tilt * 60, 12), wide - 12)) }
            }
        }
    }
    private func begin(_ f: Flake, _ w: Double) { f.size = 1.6 + pow(.random(in: 0...1), 2) * 4; f.x = .random(in: -20...w + 20); f.vy = 24 + f.size * 9; f.vx = wind }

    // MARK: Leaves, pumpkins and bats

    private func drop(_ kind: Thing.Kind, _ size: CGSize, isFirst: Bool) {
        guard let back else { return }
        let t = Thing(kind), w = Double(size.width), h = Double(size.height)
        t.x = .random(in: 10...w - 10); t.y = isFirst ? .random(in: -20...h * 0.9) : -.random(in: 20...140); t.passes = .random(in: 0...4)
        switch kind {
        case .leaf: t.vy = .random(in: 38...66)
        case .pumpkin: t.vy = 60; t.spin = .random(in: -2...2); t.x = .random(in: 40...w - 40)
        case .bat:
            let right = Bool.random(); t.vx = (right ? 1 : -1) * .random(in: 34...70)
            t.x = isFirst ? .random(in: 0...w) : right ? -40 : w + 40; t.y = h * .random(in: 0.08...0.6); t.layer.opacity = 0.75
        }
        things.append(t); back.layer.addSublayer(t.layer)
    }
    private func loosen(_ t: Thing, _ r: CGRect, _ v: CGVector) {
        t.ledge = nil; t.isLoose = true; t.x += r.minX; t.y += r.minY; t.vx = v.dx; t.vy = v.dy; t.spin = .random(in: -5...5); t.layer.opacity = 1
        front?.layer.addSublayer(t.layer); t.show(at: CGPoint(x: t.x, y: t.y)); things.append(t)
    }

    private func move(_ seen: [Seen], _ size: CGSize, _ dt: Double, _ back: UIView) {
        let w = Double(size.width), h = Double(size.height)
        // What lies on a card rolls when the phone leans.
        for s in seen {
            let g = s.ledge, wide = Double(s.rect.width)
            for t in g.things {
                let slips = abs(tilt) > (t.kind == .pumpkin ? 0.2 : 0.5)
                if slips { t.vx += tilt * (t.kind == .pumpkin ? 420 : 240) * dt }
                t.vx *= max(0, 1 - (slips ? 0.5 : 3.2) * dt)
                guard abs(t.vx) > 1.5 else { t.vx = 0; continue }
                t.x += t.vx * dt; if t.kind == .pumpkin { t.angle += t.vx / (t.size * 0.42) * dt }
                if t.x < 6 || t.x > wide - 6 { g.things.removeAll { $0 === t }; loosen(t, s.rect, CGVector(dx: t.vx, dy: 10)) } else { g.place(t) }
            }
            // Full: the oldest one makes room.
            let room = look == .fall ? max(2, Int(wide / 30)) : 2
            if g.things.count > room { let t = g.things.removeFirst(); loosen(t, s.rect, CGVector(dx: t.x < wide / 2 ? -45 : 45, dy: -40)) }
        }
        var gone: [ObjectIdentifier] = []
        for t in things {
            let before = t.y
            if t.kind == .bat {
                t.turn += dt * (13 + t.phase); t.x += t.vx * dt; t.y += sin(time * 1.3 + t.phase) * 22 * dt; t.angle = sin(time * 1.3 + t.phase) * 0.16 * (t.vx > 0 ? 1 : -1)
                if t.x < -60 || t.x > w + 60 { gone.append(ObjectIdentifier(t)); continue }
            } else if t.isLoose {
                t.vy += (t.kind == .leaf ? 330 : 820) * dt
                if t.kind == .leaf { t.vy = min(t.vy, 230); t.turn += dt * 6 }
                t.vx *= 1 - 0.6 * dt; t.x += t.vx * dt; t.y += t.vy * dt; t.angle += t.spin * dt
            } else if t.kind == .leaf {
                let sway = sin(time * 1.5 + t.phase); t.turn += dt * 1.9; t.angle += (sway * 0.9 + 0.25) * dt
                t.vx *= 1 - 1.2 * dt; t.x += (sway * 40 + wind + t.vx) * dt; t.y += t.vy * (1 + 0.35 * cos(time * 3 + t.phase * 2)) * dt
            } else { t.vy += 560 * dt; t.x += (t.vx + wind * 0.3) * dt; t.y += t.vy * dt; t.angle += t.spin * dt }

            var over = false
            if !t.isLoose {
                let foot = t.kind == .leaf ? 2 : t.size * 0.42
                for s in seen where t.x > s.rect.minX + 12 && t.x < s.rect.maxX - 12 {
                    let x = t.x - s.rect.minX, top = s.rect.minY + s.ledge.edge(x)
                    if t.kind != .bat, before + foot < top, t.y + foot >= top {
                        if t.passes > 0 { t.passes -= 1 }
                        else if t.kind == .leaf || t.vy < 90 { gone.append(ObjectIdentifier(t)); t.vx = t.kind == .pumpkin ? t.vx * 0.5 : 0; s.ledge.rest(t, at: x); break }
                        else { t.y = top - foot - 0.5; t.vy = -t.vy * 0.34; t.vx += .random(in: -26...26); t.spin = t.vx / foot; t.passes = 0 }
                    }
                    if t.y > top + 4, t.y < s.rect.maxY + 6 { over = true }
                }
                if t.ledge != nil { t.layer.opacity = 1; continue }
            }
            if t.y > h + 40 || t.x < -70 || t.x > w + 70 { gone.append(ObjectIdentifier(t)); continue }
            if t.kind != .bat { t.layer.opacity = over ? 0.2 : 1 } else { t.layer.opacity = over ? 0.14 : 0.75 }
            t.show(at: CGPoint(x: t.x, y: t.y))
        }
        if !gone.isEmpty { let ids = Set(gone); things.removeAll { t in guard ids.contains(ObjectIdentifier(t)) else { return false }; if t.ledge == nil { t.layer.removeFromSuperlayer() }; return true } }
    }
}
#endif
