#if os(iOS)
import CoreMotion
import UIKit

/// Lies on a card and holds what has landed on it. It is part of the card, so it scrolls along to the point.
final class Ledge: UIView {
    static let step = 3.0, most = 9.0
    var corner = 22.0, isOpen = false
    var look: Season.Look? { didSet { if look != oldValue { clear(); setNeedsLayout() } } }
    /// How high the snow lies in each column, as it is to be and as it is drawn. The drawn one follows, so that nothing jumps.
    private(set) var snow: [Double] = [], drawn: [Double] = []
    var things: [Thing] = []
    /// What ran over the edges and hasn't dropped yet.
    var spill = (left: 0.0, right: 0.0)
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
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { SeasonStage.shared.ledges.add(self) } }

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
            let a = Double.random(in: 0...6), b = Double.random(in: 0...6), full = Double.random(in: 1.4...3.2)
            snow = (0..<Int(width / Self.step) + 1).map { i in let x = Double(i) * Self.step; return min(cap(x), full * (0.75 + 0.3 * sin(x / 31 + a) + 0.2 * sin(x / 13 + b))) }
            drawn = snow; draw()
        case .fall: for _ in 0..<Int.random(in: 1...max(1, Int(width / 70))) { rest(Thing(.leaf), at: .random(in: 16...width - 16)) }
        case .newYear: for _ in 0..<Int.random(in: 2...max(2, Int(width / 32))) { rest(Thing(.confetti), at: .random(in: 14...width - 14)) }
        case .halloween: if Double.random(in: 0...1) < (width > 220 ? 0.6 : 0.35) { rest(Thing(.pumpkin), at: .random(in: 26...width - 26)) }
        case nil: break
        }
    }

    // MARK: Where the surface is

    /// How far the round corners lie below the top edge.
    func edge(_ x: Double) -> Double { let d = min(x, width - x); guard d < corner else { return 0 }; let q = corner - max(d, 0); return corner - (corner * corner - q * q).squareRoot() }
    func cap(_ x: Double) -> Double { max(0, min(Self.most, (min(x, width - x) - 6) * 0.45)) }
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
        for i in max(0, Int(middle) - 10)...min(snow.count - 1, max(0, Int(middle) + 10)) { let d = (Double(i) - middle) / spread; snow[i] += area / (Self.step * spread * 2.507) * exp(-d * d / 2) * max(0, 1 - snow[i] / Self.most) }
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
            if over > 0, cap(x) < Self.most { snow[i] -= over; if x < width / 2 { spill.left += over * Self.step } else { spill.right += over * Self.step } }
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

    /// - Parameter falls: it just came down and settles softly. Otherwise it already lay there.
    func rest(_ t: Thing, at x: Double, falls: Bool = false) {
        t.ledge = self; t.x = min(max(x, 8), width - 8); t.vy = 0; t.vx = 0; t.isLoose = false; things.append(t)
        let under = things.filter { $0 !== t && abs($0.x - t.x) < 11 }.count
        t.lift = t.kind == .leaf ? Double(min(under, 3)) * 3 : t.kind == .confetti ? Double(min(under, 3)) : 0
        if t.kind == .leaf {
            // It lies on its side, the way it already leans.
            let half = Double.pi, side = ((t.angle - half / 2) / half).rounded() * half + half / 2
            t.aim = side + .random(in: -0.4...0.4)
        } else if t.kind == .confetti { t.aim = (t.angle / .pi).rounded() * .pi + .random(in: -0.3...0.3) }
        if !falls { t.angle = t.aim; t.lie = 1; t.y = level(t) }
        layer.addSublayer(t.layer); t.layer.opacity = 1; t.show(at: CGPoint(x: t.x, y: t.y))
    }
    func level(_ t: Thing) -> Double { edge(t.x) - (t.kind == .leaf ? 3 : t.kind == .confetti ? 1.4 : t.size * 0.42) - t.lift }
    /// What just landed turns and sinks into its place.
    func calm(_ t: Thing, _ dt: Double) {
        guard t.lie < 1 else { return }
        t.lie = min(1, t.lie + dt * 1.8)
        let k = t.lie >= 1 ? 1 : min(1, dt * 7)
        t.angle += (t.aim - t.angle) * k; t.y += (level(t) - t.y) * k
        t.show(at: CGPoint(x: t.x, y: t.y))
    }
}

/// A leaf, a pumpkin or a piece of confetti.
@MainActor final class Thing {
    enum Kind { case leaf, pumpkin, confetti }
    let kind: Kind, layer = CALayer(), size: Double, phase = Double.random(in: 0...6.28), glows: Bool
    var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, angle = 0.0, spin = 0.0, turn = Double.random(in: 0...6.28), lift = 0.0
    /// The angle it is to lie at, and how far it has settled there, up to 1.
    var aim = 0.0, lie = 0.0
    /// How much of it is seen. It always changes softly.
    var seen = 0.0
    /// Knocked off or pushed off: it falls in front of the cards. With `lands` it may come to rest on a lower one.
    var isLoose = false, lands = false
    /// Seconds since a pumpkin began to hop.
    var hop: Double?
    weak var ledge: Ledge?
    /// The card a leaf is on its way to, and whether it already falls in front of the cards above that one.
    weak var goal: Ledge?
    var isAhead = false

    init(_ kind: Kind) {
        self.kind = kind
        let image: UIImage
        switch kind {
        case .leaf: image = SeasonArt.leaves.randomElement()!; size = .random(in: 17...25); glows = false
        case .confetti: image = SeasonArt.confetti.randomElement()!; size = .random(in: 7...10.5); glows = false
        case .pumpkin: glows = Double.random(in: 0...1) < 0.7; image = SeasonArt.pumpkins[glows ? 0 : 1]; size = .random(in: 22...30)
        }
        layer.contents = image.cgImage; layer.contentsScale = 4; layer.allowsEdgeAntialiasing = true
        layer.bounds = CGRect(x: 0, y: 0, width: size, height: size * image.size.height / image.size.width)
        if glows { layer.shadowColor = UIColor(red: 1, green: 0.62, blue: 0.2, alpha: 1).cgColor; layer.shadowOffset = .zero; layer.shadowRadius = 9; layer.shadowOpacity = 0.5; layer.shadowPath = CGPath(ellipseIn: layer.bounds.insetBy(dx: 2, dy: 3), transform: nil) }
        layer.actions = ["position": NSNull(), "transform": NSNull(), "opacity": NSNull(), "bounds": NSNull(), "contents": NSNull(), "sublayers": NSNull(), "shadowOpacity": NSNull()]
    }
    func show(at p: CGPoint) {
        layer.position = p
        // A falling leaf turns over again and again, a lying one is seen from the side. Flat on purpose: with real depth, leaves that cross each other would flicker.
        let high = switch kind {
        case .leaf: (0.68 + 0.32 * cos(turn)) * (1 - lie) + 0.66 * lie
        // Paper is thin: it flashes by from its edge to its side.
        case .confetti: (0.2 + 0.8 * abs(cos(turn))) * (1 - lie) + 0.6 * lie
        case .pumpkin: 1.0
        }
        layer.setAffineTransform(CGAffineTransform(scaleX: 1, y: high).rotated(by: angle))
    }
    /// The candle inside, never quite still.
    func glow(_ time: Double) { if glows { layer.shadowOpacity = Float(0.45 + 0.16 * sin(time * 2.3 + phase) + 0.09 * sin(time * 7.1 + phase * 3)) } }
    /// A little jump with a wobble, and it lands where it was.
    func jump(_ dt: Double, _ level: Double) {
        guard let h = hop else { return }
        let t = h + dt, length = 0.42
        if t < length { let p = t / length; y = level - 4 * p * (1 - p) * 17; angle = aim * sin(p * .pi) }
        else if t < 1.1 { let p = t - length; y = level; angle = aim * 0.55 * exp(-p * 6) * sin(p * 22) }
        else { hop = nil; y = level; angle = 0; show(at: CGPoint(x: x, y: y)); return }
        hop = t; show(at: CGPoint(x: x, y: y))
    }
}

/// A bat with wings that bend twice, at the shoulder and at the wrist. A few calm beats carry it up, then it glides on open wings and sinks a little.
@MainActor final class Bat {
    let layer = CALayer()
    private var inner: [CAShapeLayer] = [], outer: [CAShapeLayer] = []
    var x = 0.0, y = 0.0, vy = 0.0, lane = 0.0, way = 1.0, speed = 0.0, hurry = 0.0, seen = 0.0
    let scale: Double, phase = Double.random(in: 0...6.28)
    private var beat = Double.random(in: 0...6.28), lean = 0.0
    /// How strongly it beats right now, from 0 while it glides to 1, and how long it goes on with what it does.
    private var power = Double.random(in: 0...1), beats = Bool.random(), left = Double.random(in: 0.3...1.4)
    var width: Double { 58 * scale }

    init(scale: Double) {
        self.scale = scale
        let body = CAShapeLayer(); body.path = SeasonArt.batBody
        for side in [1.0, -1.0] {
            let half = CALayer(), a = CAShapeLayer(), b = CAShapeLayer()
            a.path = SeasonArt.batInner; b.path = SeasonArt.batOuter
            a.position = SeasonArt.shoulder; b.position = CGPoint(x: SeasonArt.wrist.x - SeasonArt.shoulder.x, y: SeasonArt.wrist.y - SeasonArt.shoulder.y)
            half.setAffineTransform(CGAffineTransform(scaleX: side, y: 1))
            a.addSublayer(b); half.addSublayer(a); layer.addSublayer(half); inner.append(a); outer.append(b)
        }
        layer.addSublayer(body)
        for l in [body] + inner + outer { l.fillColor = SeasonArt.batColor.cgColor }
        layer.opacity = 0
    }

    func fly(_ dt: Double, _ time: Double) {
        hurry = max(0, hurry - dt * 0.7); left -= dt
        // Too low it beats, too high it glides, and otherwise it takes turns.
        let goal = lane + sin(time * 0.45 + phase) * 26
        if left <= 0 { beats = y > goal + 14 ? true : y < goal - 14 ? false : !beats; left = beats ? .random(in: 1.1...2.4) : .random(in: 0.7...1.7) }
        let on = beats || hurry > 0.1
        power += ((on ? 1 : 0) - power) * min(1, dt * 3.2)
        let climb = (goal - y) * 0.5 + (on ? -15 : 13)
        vy += (min(26, max(-30, climb)) - vy) * min(1, dt * 1.6)
        let fast = speed * (1.08 - 0.16 * power + 0.1 * sin(time * 0.6 + phase)) * (1 + hurry * 1.6)
        x += way * fast * dt; y += vy * dt
        // About two beats a second, small ones a little more. While it glides the wings come to rest wide open.
        beat += dt * 6.283 * (2.5 - 0.7 * scale + hurry * 1.6) * (0.35 + 0.65 * power)
        // The way down takes longer than the way up.
        let turn = beat + 0.35 * sin(beat), s = sin(turn), late = sin(turn - 0.9), up = max(0, -cos(turn))
        let shoulder = (0.04 + 0.50 * s) * power - 0.10 * (1 - power) + 0.02 * sin(time * 1.7 + phase), wrist = (0.42 * late + 0.26 * up) * power + 0.10 * (1 - power), narrow = 1 - 0.18 * up * power
        for a in inner { a.setAffineTransform(CGAffineTransform(rotationAngle: shoulder).scaledBy(x: narrow, y: 1)) }
        for b in outer { b.setAffineTransform(CGAffineTransform(rotationAngle: wrist)) }
        lean += (min(0.3, max(-0.3, vy / max(fast, 1) * 0.45)) * way - lean) * min(1, dt * 2.5)
        layer.position = CGPoint(x: x, y: y - s * 2.6 * scale * power)
        layer.setAffineTransform(CGAffineTransform(rotationAngle: lean).scaledBy(x: scale, y: scale))
    }
}

/// One spark of a firework, drawn as a streak along its way. Or the flash in the middle, which only grows and fades.
@MainActor final class Spark {
    let layer = CALayer(), size: Double, life: Double, drop: Double, isFlash: Bool
    var x: Double, y: Double, vx: Double, vy: Double, age = 0.0
    init(_ image: CGImage?, isFlash: Bool = false, at p: CGPoint, vx: Double, vy: Double, size: Double, life: Double, drop: Double) {
        x = p.x; y = p.y; self.vx = vx; self.vy = vy; self.size = size; self.life = life; self.drop = drop
        layer.contents = image; self.isFlash = isFlash
        layer.actions = ["position": NSNull(), "transform": NSNull(), "opacity": NSNull(), "bounds": NSNull()]
    }
    func fly(_ dt: Double, _ wind: Double, _ dim: Double) {
        age += dt
        if isFlash {
            let p = min(1, age / life), d = size * (0.35 + 0.65 * (1 - (1 - p) * (1 - p)))
            layer.bounds = CGRect(x: 0, y: 0, width: d, height: d); layer.position = CGPoint(x: x, y: y); layer.opacity = Float((1 - p) * (1 - p) * dim); return
        }
        vx += (wind * 0.4 - vx) * min(1, dt * 1.7); vy += (drop - vy) * min(1, dt * 1.7); x += vx * dt; y += vy * dt
        let fast = (vx * vx + vy * vy).squareRoot(), left = max(0, 1 - age / life)
        layer.bounds = CGRect(x: 0, y: 0, width: size * 1.6 + min(26, fast * 0.2), height: size)
        layer.position = CGPoint(x: x, y: y); layer.setAffineTransform(CGAffineTransform(rotationAngle: atan2(vy, vx)))
        // It fades towards the end and glitters a little while it does.
        let glitter = left < 0.45 ? 0.72 + 0.28 * sin(age * 31 + vx) : 1
        layer.opacity = Float(min(1, left * 1.7) * glitter * dim)
    }
}

/// A rocket on its way up. Where it runs out of speed, it bursts.
@MainActor final class Rocket {
    let way: Double, from: CGPoint, to: CGPoint, color: Int
    var age: Double, trail = 0.0
    let time: Double
    init(from: CGPoint, to: CGPoint, color: Int, wait: Double) { self.from = from; self.to = to; self.color = color; way = to.x - from.x; age = -wait; time = max(0.7, min(1.3, (from.y - to.y) / 330)) }
    var place: CGPoint { let p = min(1, max(0, age / time)), e = 1 - (1 - p) * (1 - p); return CGPoint(x: from.x + way * p, y: from.y + (to.y - from.y) * e) }
}

/// Moves everything, thirty to sixty times a second, and only while a page with cards is really seen.
@MainActor final class SeasonStage: NSObject {
    static let shared = SeasonStage()
    weak var back: UIView?, front: UIView?
    let ledges = NSHashTable<Ledge>.weakObjects()
    private final class Flake { let layer = CALayer(); var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, size = 3.0, phase = 0.0, isClump = false, lands = true, area = 0.0 }
    private var flakes: [Flake] = [], pool: [Flake] = [], things: [Thing] = [], bats: [Bat] = [], sparks: [Spark] = [], rockets: [Rocket] = []
    private var isShown = true
    private var look: Season.Look?, link: CADisplayLink?, last = 0.0, time = 0.0, next = 0.0
    private var tilt = 0.0, wind = 0.0, shaken = 0.0, jerks: [(at: Double, way: CGVector)] = []
    private let motion = CMMotionManager()
    private lazy var tap = UIImpactFeedbackGenerator(style: .soft)
    /// A card that can be seen, in the coordinates of the air.
    private struct Seen { let ledge: Ledge, rect: CGRect }

    /// - Parameter isSeen: whether the page with the cards is in front. Below another page nothing may be left hanging in the air.
    func set(_ new: Season.Look, runs: Bool, isSeen: Bool) {
        if new != look { empty(); look = new }
        let isSaving = ProcessInfo.processInfo.isLowPowerModeEnabled, runs = runs && !isSaving, shows = isSeen && !isSaving
        if shows != isShown {
            isShown = shows
            if !shows { clearAir() }
            UIView.animate(withDuration: shows ? 0.5 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.back?.alpha = shows ? 1 : 0; self.front?.alpha = shows ? 1 : 0 }
        }
        if runs, link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick)); l.preferredFrameRateRange = .init(minimum: 30, maximum: 60, preferred: 60); l.add(to: .main, forMode: .common); link = l; last = 0
            if motion.isDeviceMotionAvailable { motion.deviceMotionUpdateInterval = 1 / 30; motion.startDeviceMotionUpdates() }
        } else if !runs, link != nil { link?.invalidate(); link = nil; motion.stopDeviceMotionUpdates() }
    }
    func leave(_ v: UIView) {
        guard v === back || back == nil else { return }
        link?.invalidate(); link = nil; motion.stopDeviceMotionUpdates(); empty(); look = nil
    }
    /// What fell in front of the cards is gone once its page is left. What lies on the cards stays there.
    private func clearAir() {
        for t in things where t.isLoose || t.isAhead { t.layer.removeFromSuperlayer() }
        things.removeAll { $0.isLoose || $0.isAhead }
        for f in flakes where f.isClump { f.layer.isHidden = true; pool.append(f) }
        flakes.removeAll(where: \.isClump)
    }
    private func empty() { for f in flakes + pool { f.layer.removeFromSuperlayer() }; for t in things { t.layer.removeFromSuperlayer() }; for b in bats { b.layer.removeFromSuperlayer() }; for s in sparks { s.layer.removeFromSuperlayer() }; sparks = []; rockets = []; flakes = []; pool = []; things = []; bats = []; next = 0 }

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
            if r.intersects(page), r.maxX > 30, r.minX < size.width - 30 { seen.append(Seen(ledge: g, rect: r)) }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        switch look {
        case .winter: snow(seen, size, dt, back, front)
        case .fall:
            if next == 0 { for _ in 0..<5 { drop(seen, size, isFirst: true) } }
            if time > next, things.count < 9 { next = time + .random(in: 1.1...2.4); drop(seen, size, isFirst: false) }
            leaves(seen, size, dt)
        case .newYear: fireworks(seen, size, dt); leaves(seen, size, dt)
        case .halloween: night(seen, size, dt)
        }
        CATransaction.commit()
    }

    /// Which way the phone leans, which only bends the wind, and whether it is really being shaken: hard, and to and fro. Picking it up or walking isn't enough.
    private func feel(_ dt: Double) {
        if let m = motion.deviceMotion {
            tilt += (m.gravity.x - tilt) * min(1, dt * 3)
            let a = m.userAcceleration, force = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            jerks.removeAll { time - $0.at > 0.9 }
            if force > 1.8 {
                let way = CGVector(dx: a.x / force, dy: -a.y / force)
                if jerks.last.map({ $0.way.dx * way.dx + $0.way.dy * way.dy < 0 }) ?? true { jerks.append((time, way)) }
                if jerks.count >= 3 { jerks = []; shake(way) }
            }
        }
        wind += (tilt * 34 + sin(time * 0.21) * 9 - wind) * min(1, dt * 1.5)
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
            if look == .halloween { for t in g.things where t.hop == nil { t.hop = -.random(in: 0...0.12); t.aim = .random(in: 0.12...0.3) * (Bool.random() ? 1 : -1); fell = true } }
            else { for t in g.things { loosen(t, r, CGVector(dx: way.dx * 170 + .random(in: -80...80), dy: .random(in: -260 ... -90))); fell = true }; g.things = [] }
        }
        for f in flakes where !f.isClump { f.vx += way.dx * .random(in: 80...220); f.vy += .random(in: -90...30) }
        for t in things { t.vx += way.dx * 150 }
        if look == .newYear, rockets.count < 3 { for i in 0..<3 { launch(back.bounds.size, sky, wait: Double(i) * 0.28) }; fell = true }
        for b in bats { b.hurry = 1; b.lane -= .random(in: 10...50) }
        if fell, UserDefaults.standard.object(forKey: Haptics.key) as? Bool ?? true { tap.impactOccurred() }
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
                if f.lands, before < top, f.y >= top, x > 9, x < s.rect.width - 9, Double.random(in: 0...1) < (f.isClump ? 0.55 : 0.42) { s.ledge.add(f.isClump ? f.area : f.size * 4, at: x); landed = true; break }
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
            // When a lot has gathered, a small piece slides off now and then. Scrolling and leaning leave it alone.
            if g.amount / wide > 5.2, Double.random(in: 0...1) < dt * 0.05 {
                let part = wide * .random(in: 0.2...0.35), from = Bool.random() ? 0 : wide - part
                crumble(g.take(from: from - 14, to: from + part, part: 0.7), of: s.rect, g, way: CGVector(dx: from == 0 ? -0.15 : 0.15, dy: 0), limit: 14, lands: true)
            }
        }
    }
    private func begin(_ f: Flake, _ w: Double) { f.size = 1.6 + pow(.random(in: 0...1), 2) * 4; f.x = .random(in: -20...w + 20); f.vy = 24 + f.size * 9; f.vx = wind }

    // MARK: Leaves

    /// The card for the next leaf: any that is below it, sooner one with few leaves. So they spread over the whole page and not only over what is on top.
    private func aim(_ t: Thing, _ seen: [Seen], _ h: Double) {
        let open = seen.filter { $0.rect.minY > t.y + 60 && $0.rect.minY < h - 30 }
        let weights = open.map { s in
            let coming = things.count { $0.goal === s.ledge }, full = Double(s.ledge.things.count + coming) / max(1, Double(s.rect.width) / (look == .newYear ? 24 : 60))
            // The bar is always there, so it would get more than its share.
            return Double(s.rect.width) / 360 / (0.25 + full * full * 3) * (s.ledge.corner > 22 ? 0.3 : 1)
        }
        var pick = Double.random(in: 0...max(weights.reduce(0, +), 0.001)); t.goal = nil
        for (s, w) in zip(open, weights) { pick -= w; if pick <= 0 { t.goal = s.ledge; break } }
    }
    private func drop(_ seen: [Seen], _ size: CGSize, isFirst: Bool) {
        guard let back else { return }
        let t = Thing(.leaf), w = Double(size.width), h = Double(size.height)
        t.y = isFirst ? .random(in: -20...h * 0.55) : -.random(in: 20...40); t.vy = .random(in: 46...70); t.angle = .random(in: 0...6.28); t.layer.opacity = 0
        aim(t, seen, h)
        if let r = seen.first(where: { $0.ledge === t.goal })?.rect { t.x = .random(in: r.minX + 18...max(r.minX + 19, r.maxX - 18)) } else { t.x = .random(in: 10...w - 10) }
        things.append(t); back.layer.addSublayer(t.layer)
    }
    private func loosen(_ t: Thing, _ r: CGRect, _ v: CGVector, lands: Bool = false) {
        t.ledge = nil; t.isLoose = true; t.lands = lands; t.lie = 0; t.seen = 1; t.x += r.minX; t.y += r.minY; t.vx = v.dx; t.vy = v.dy; t.spin = .random(in: -3...3); t.turn = .pi / 2; t.layer.opacity = 1
        front?.layer.addSublayer(t.layer); t.show(at: CGPoint(x: t.x, y: t.y)); things.append(t)
    }

    private func leaves(_ seen: [Seen], _ size: CGSize, _ dt: Double) {
        let w = Double(size.width), h = Double(size.height)
        for s in seen {
            let g = s.ledge, wide = Double(s.rect.width)
            for t in g.things { g.calm(t, dt) }
            // Full: the oldest one makes room and sails down to a lower card.
            if g.things.count > max(2, Int(wide / (look == .newYear ? 17 : 42))), let t = g.things.first, t.lie >= 1 { g.things.removeFirst(); loosen(t, s.rect, CGVector(dx: t.x < wide / 2 ? -30 : 30, dy: -30), lands: true) }
        }
        var gone: Set<ObjectIdentifier> = []
        for t in things {
            let before = t.y, sway = sin(time * 1.5 + t.phase)
            t.turn += dt * (t.kind == .confetti ? 5.5 : 1.9)
            if t.isLoose, !t.lands { t.vy = min(t.vy + 330 * dt, 230); t.vx *= 1 - 0.6 * dt; t.x += t.vx * dt; t.y += t.vy * dt; t.angle += t.spin * dt }
            else {
                if t.isLoose { t.vy += (52 - t.vy) * min(1, dt * 2) }
                t.angle += (sway * 0.9 + 0.25) * dt; t.vx *= 1 - 1.2 * dt
                t.x += (sway * 40 + wind + t.vx) * dt; t.y += t.vy * (1 + 0.3 * cos(time * 3 + t.phase * 2)) * dt
            }
            let mine = seen.first { $0.ledge === t.goal }?.rect
            if let mine {
                // The wind may carry it off its way, but not past the card it is meant for.
                if t.x < mine.minX + 24 { t.vx += 60 * dt } else if t.x > mine.maxX - 24 { t.vx -= 60 * dt }
            }
            // The card was scrolled away or is already above it.
            if !t.isLoose, t.goal != nil, mine.map({ t.y > $0.minY + 30 }) ?? true { aim(t, seen, h) }
            var isBehind = false
            for s in seen where t.x > s.rect.minX + 10 && t.x < s.rect.maxX - 10 {
                let x = t.x - s.rect.minX, top = s.rect.minY + s.ledge.edge(x)
                // Only what is plainly seen lands, so nothing appears out of nowhere.
                if t.isLoose ? t.lands && Double.random(in: 0...1) < 0.45 : t.goal === s.ledge, t.seen > 0.7, before + 2 < top, t.y + 2 >= top {
                    gone.insert(ObjectIdentifier(t)); t.goal = nil; t.isAhead = false; t.x = x; t.y -= s.rect.minY; s.ledge.rest(t, at: x, falls: true); break
                }
                // The narrow gap below a card counts as covered too, or it would light up in between.
                if t.y > top + 2, t.y < s.rect.maxY + 16 { isBehind = true }
                // On its way to a lower card it passes in front of this one.
                if !t.isAhead, !t.isLoose, t.goal != nil, t.goal !== s.ledge, t.y > top - 16, t.y < s.rect.maxY { t.isAhead = true; front?.layer.addSublayer(t.layer) }
            }
            if t.isAhead { isBehind = false }
            if t.ledge != nil { continue }
            if !t.isLoose { t.seen += ((isBehind ? 0 : 1) - t.seen) * min(1, dt * (isBehind ? 7 : 3)); t.layer.opacity = Float(t.seen) }
            // Nobody sees it any more, so a new one can begin at the top.
            if t.y > h + 40 || t.x < -70 || t.x > w + 70 || isBehind && !t.isLoose && t.seen < 0.02 { gone.insert(ObjectIdentifier(t)); continue }
            t.show(at: CGPoint(x: t.x, y: t.y))
        }
        if !gone.isEmpty { things.removeAll { t in guard gone.contains(ObjectIdentifier(t)) else { return false }; if t.ledge == nil { t.layer.removeFromSuperlayer() }; return true } }
    }

    // MARK: New Year

    /// How far down the open sky above the cards reaches.
    private var sky = 200.0
    private func launch(_ size: CGSize, _ low: Double, wait: Double = 0) {
        let w = Double(size.width), h = Double(size.height)
        // Of a few places the one farthest from the last ones.
        let x = (0..<5).map { _ in Double.random(in: w * 0.14...w * 0.86) }.max { a, b in abs(a - lastBurst) < abs(b - lastBurst) } ?? w / 2
        lastBurst = x
        let up = CGPoint(x: x, y: .random(in: h * 0.09...max(h * 0.12, low - 40)))
        rockets.append(Rocket(from: CGPoint(x: x + .random(in: -34...34), y: up.y + .random(in: 250...330)), to: up, color: .random(in: 0..<SeasonArt.sparks.count), wait: wait))
    }
    private var lastBurst = 0.0

    /// Now and then a rocket climbs into the open sky above the cards and bursts. Its confetti sails down and stays lying on them.
    private func fireworks(_ seen: [Seen], _ size: CGSize, _ dt: Double) {
        guard let back else { return }
        let h = Double(size.height), light = back.traitCollection.userInterfaceStyle == .light ? 1 : 0
        let first = Double(seen.map(\.rect.minY).filter { $0 > 0 }.min() ?? h * 0.3)
        sky = max(h * 0.2, min(first, h * 0.42))
        if next == 0 { next = time + 0.5 }
        if time > next, rockets.isEmpty { launch(size, sky); if Double.random(in: 0...1) < 0.3 { launch(size, sky, wait: 0.45) }; next = time + .random(in: 2.8...5.5) }
        func add(_ s: Spark) { guard sparks.count < 230 else { return }; s.layer.opacity = 0; sparks.append(s); back.layer.insertSublayer(s.layer, at: 0) }
        for r in rockets {
            r.age += dt
            guard r.age > 0 else { continue }
            let p = r.place, colors = SeasonArt.streaks[light]
            r.trail += dt
            if r.trail > 0.024 { r.trail = 0; add(Spark(colors[0], at: p, vx: .random(in: -7...7), vy: .random(in: 14...44), size: 2.4, life: .random(in: 0.3...0.6), drop: 40)) }
            guard r.age >= r.time else { continue }
            add(Spark(SeasonArt.flashes[light], isFlash: true, at: p, vx: 0, vy: 0, size: 210, life: 0.55, drop: 0))
            burst(at: p, r.color, colors, add)
            for _ in 0..<Int.random(in: 4...7) where things.count < 26 {
                let t = Thing(.confetti); t.x = p.x + .random(in: -16...16); t.y = p.y + .random(in: -12...12); t.vx = .random(in: -110...110); t.vy = .random(in: 38...58); t.angle = .random(in: 0...6.28); t.turn = .random(in: 0...6.28); t.layer.opacity = 0
                aim(t, seen, h); things.append(t); back.layer.addSublayer(t.layer)
            }
        }
        rockets.removeAll { $0.age >= $0.time }
        for s in sparks {
            // Behind a card only a hint of it is left, so that the words stay easy to read.
            s.fly(dt, wind, seen.contains { $0.rect.contains(CGPoint(x: s.x, y: s.y)) } ? 0.14 : 0.95)
        }
        sparks.removeAll { s in guard s.age >= s.life else { return false }; s.layer.removeFromSuperlayer(); return true }
    }
    /// A ball, a ring around a heart of another color, or a golden willow that hangs down for long.
    private func burst(at p: CGPoint, _ n: Int, _ colors: [CGImage?], _ add: (Spark) -> Void) {
        let kind = Int.random(in: 0...2), wide = Double.random(in: 0.8...1.15), count = 54, color = colors[n]
        for i in 0..<count {
            let a = (Double(i) + .random(in: -0.3...0.3)) / Double(count) * 2 * .pi
            switch kind {
            case 0: let v = 165 * wide * Double.random(in: 0.25...1).squareRoot(); add(Spark(color, at: p, vx: cos(a) * v, vy: sin(a) * v, size: 3, life: .random(in: 1.3...2), drop: 34))
            case 1:
                let isHeart = i % 3 == 0, v = (isHeart ? 62 : 158) * wide * .random(in: 0.95...1.05)
                add(Spark(isHeart ? colors[(n + 2) % colors.count] : color, at: p, vx: cos(a) * v, vy: sin(a) * v, size: 3, life: .random(in: 1.3...1.8), drop: 30))
            default: let v = 140 * wide * Double.random(in: 0.3...1).squareRoot(); add(Spark(colors[0], at: p, vx: cos(a) * v, vy: sin(a) * v - 18, size: 2.6, life: .random(in: 1.9...2.9), drop: 52))
            }
        }
    }

    // MARK: Halloween

    /// Pumpkins sit on some of the cards with a candle inside, and now and then a few bats come by in the open sky above the cards.
    private func night(_ seen: [Seen], _ size: CGSize, _ dt: Double) {
        guard let back else { return }
        let w = Double(size.width), h = Double(size.height)
        for s in seen { for t in s.ledge.things { t.glow(time); t.jump(dt, s.ledge.level(t)) } }
        let first = Double(seen.map(\.rect.minY).filter { $0 > 0 }.min() ?? h * 0.3), low = max(h * 0.17, min(first - 34, h * 0.45))
        // Each comes alone, at its own height and in its own time.
        while bats.count < 3, next == 0 || time > next {
            let isFirst = next == 0
            for i in 0..<(isFirst ? 2 : 1) {
                let scale = Double.random(in: 0.55...1.05), b = Bat(scale: scale)
                // Of a few places the one farthest from the others.
                let far = { (y: Double) in self.bats.map { abs($0.lane - y) }.min() ?? 999 }
                b.lane = (0..<6).map { _ in Double.random(in: h * 0.08...low) }.max { far($0) < far($1) } ?? low
                b.way = Bool.random() ? 1 : -1; b.speed = .random(in: 40...56) * (0.7 + 0.5 * scale)
                b.x = isFirst ? w * (i == 0 ? .random(in: 0.12...0.3) : .random(in: 0.65...0.85)) : b.way > 0 ? -30 : w + 30; b.y = b.lane
                bats.append(b); back.layer.addSublayer(b.layer)
            }
            next = time + .random(in: 5...10)
        }
        for b in bats {
            b.fly(dt, time)
            let isBehind = seen.contains { b.x > $0.rect.minX - 6 && b.x < $0.rect.maxX + 6 && b.y > $0.rect.minY - 4 && b.y < $0.rect.maxY + 16 }
            b.seen += ((isBehind ? 0 : 0.75 + 0.25 * b.scale) - b.seen) * min(1, dt * 4); b.layer.opacity = Float(b.seen)
        }
        bats.removeAll { b in guard b.way > 0 ? b.x > w + 50 : b.x < -50 else { return false }; b.layer.removeFromSuperlayer(); return true }
    }
}
#endif
