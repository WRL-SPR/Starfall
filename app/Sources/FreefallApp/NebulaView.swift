import FreefallClient
import SwiftUI

/// The star in its nebula: the widget while it listens, thinks or acts.
struct NebulaView: View {
    @ObservedObject var model: BuddyModel
    let listening: Bool
    /// The pointer is over it: the star turns into the stop mark.
    var stopping = false
    @StateObject private var level = SmoothLevel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let mood: Nebula.Mood = listening ? .listening : model.state == .thinking ? .thinking : .acting
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let nebula = level.next(t, mood: mood, mic: listening ? model.rawLevel : 0)
            let stop = level.stop(stopping, instantly: reduceMotion)
            Canvas { Nebula.draw(&$0, size: $1, nebula: reduceMotion ? Nebula(mood: mood) : nebula, stop: stop) }
        }
        .frame(width: 112, height: 104)
        .accessibilityHidden(true)
    }
}

/// Carries the flow from frame to frame, so a new mood changes its speed and
/// colour gradually and never makes the cloud jump.
private final class SmoothLevel: ObservableObject {
    private var last: Double?
    private var now = Nebula(mood: .listening)
    private var loudness = Loudness()
    private var turned = 0.0, turnedAt: Double?

    /// How far the star has turned into the stop mark, 0 to 1.
    func stop(_ on: Bool, instantly: Bool) -> Double {
        let dt = min(0.1, max(0, (last ?? 0) - (turnedAt ?? last ?? 0)))
        turnedAt = last
        turned = instantly ? (on ? 1 : 0) : turned + ((on ? 1 : 0) - turned) * min(1, 16 * dt)
        return turned
    }

    func next(_ t: Double, mood: Nebula.Mood, mic: Double) -> Nebula {
        let dt = min(0.1, max(0, t - (last ?? t)))
        if last == nil { now = Nebula(mood: mood) }
        last = t
        now.advance(dt, mood: mood, voice: loudness.voice(mic, dt))
        return now
    }
}

/// How far the voice stands out of the room's own noise, 0 to 1, so the star
/// rests in a noisy room and still moves for a quiet voice.
struct Loudness {
    private var room = 0.2

    mutating func voice(_ level: Double, _ dt: Double) -> Double {
        room = level < room ? level : min(0.45, room + 0.03 * dt)
        return min(1, max(0, (level - room - 0.07) / 0.35))
    }
}

/// One moment of the cloud. It drifts, swells and folds like gas; nothing in
/// it turns around the centre. Each mood moves in its own way:
/// - listening, blue: star and aura grow and shrink with the voice;
/// - thinking, violet: small stars light up one after another and dust gathers;
/// - acting, gold: the star beats and sends out rings.
struct Nebula {
    enum Mood { case listening, thinking, acting }

    var flow = 40.0  // the cloud's own time: it runs faster while acting
    var energy: Double
    var dust = 0.0
    /// The size of star and aura. While it listens they rest small, breathe
    /// slowly, and grow and shrink with the voice.
    var swell: Double
    /// How much of each mood shows, so one passes into the next.
    private(set) var ear, mind, hand: Double
    private var clock = 0.0

    init(mood: Mood) {
        energy = Self.energy(mood, 0)
        (ear, mind, hand) = (mood == .listening ? 1 : 0, mood == .thinking ? 1 : 0, mood == .acting ? 1 : 0)
        swell = Self.size(mood, 0)
    }

    private static func energy(_ mood: Mood, _ voice: Double) -> Double {
        mood == .listening ? 0.25 + 0.75 * voice : mood == .thinking ? 0.45 : 0.8
    }
    private static func size(_ mood: Mood, _ voice: Double) -> Double {
        mood == .listening ? 0.76 + 0.46 * voice : mood == .thinking ? 0.86 : 1
    }
    static let beat = 0.95  // seconds between two rings while acting
    /// 1 as a ring leaves, falling to 0 before the next.
    private var kick: Double { exp(-5 * (clock / Self.beat).truncatingRemainder(dividingBy: 1)) }
    /// `swell` with the slow breath, or the beat.
    var scale: Double { swell * (1 + 0.09 * ear * sin(2.8 * clock) + 0.03 * mind * sin(1.6 * clock) + 0.16 * hand * kick) }

    mutating func advance(_ dt: Double, mood: Mood, voice: Double) {
        energy += (Self.energy(mood, voice) - energy) * min(1, dt * (mood == .listening ? 14 : 4))
        let size = Self.size(mood, voice)
        swell += (size - swell) * min(1, dt * (mood != .listening ? 4 : size > swell ? 24 : 7))
        let k = min(1, dt * 5)
        ear += ((mood == .listening ? 1 : 0) - ear) * k
        mind += ((mood == .thinking ? 1 : 0) - mind) * k
        hand += ((mood == .acting ? 1 : 0) - hand) * k
        clock += dt
        flow += dt * (0.55 + 1.1 * energy)
        dust += dt * (hand - mind) * 0.42
    }

    /// The edge of one gas layer: a circle that waves running both ways round
    /// it push in and out, so it folds in place.
    private static func gas(_ centre: CGPoint, _ radius: Double, _ t: Double, _ seed: Double, _ depth: Double) -> Path {
        var points: [CGPoint] = []
        for i in 0..<40 {
            let a = Double(i) / 40 * 2 * .pi
            let wave = 0.50 * sin(2 * a + 0.9 * t + seed) + 0.50 * sin(2 * a - 0.8 * t + 2.1 * seed)
                + 0.34 * sin(3 * a - 1.2 * t + 1.7 * seed) + 0.34 * sin(3 * a + 1.1 * t + seed)
                + 0.20 * sin(5 * a + 1.6 * t + 0.6 * seed)
            let r = radius * (1 + depth * wave)
            points.append(CGPoint(x: centre.x + r * cos(a), y: centre.y + r * sin(a)))
        }
        return Path { p in
            func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
            p.move(to: middle(points[39], points[0]))
            for i in 0..<40 { p.addQuadCurve(to: middle(points[i], points[(i + 1) % 40]), control: points[i]) }
            p.closeSubpath()
        }
    }

    /// A colour of the cloud: its blue, violet and gold by how much of each mood shows.
    private func colour(_ blue: SIMD3<Double>, _ violet: SIMD3<Double>, _ gold: SIMD3<Double>) -> Color {
        let v = (blue * ear + violet * mind + gold * hand) / max(0.001, ear + mind + hand)
        return Color(red: v.x, green: v.y, blue: v.z)
    }

    static func draw(_ g: inout GraphicsContext, size frame: CGSize, nebula n: Nebula, stop: Double = 0) {
        // Laid out on 64 x 62 and enlarged to the frame.
        let zoom = min(frame.width / 64, frame.height / 62)
        g.scaleBy(x: zoom, y: zoom)
        let c = CGPoint(x: frame.width / zoom / 2, y: frame.height / zoom / 2), t = n.flow
        let size = n.scale, breath = (0.96 + 0.05 * sin(1.3 * t) + 0.06 * n.energy * (1 - n.ear)) * size
        let outer = n.colour([0.14, 0.34, 0.97], [0.46, 0.16, 0.90], [0.96, 0.34, 0.12])
        let middle = n.colour([0.10, 0.66, 1.00], [0.86, 0.32, 0.86], [1.00, 0.58, 0.14])
        let inner = n.colour([0.45, 0.95, 1.00], [0.62, 0.52, 1.00], [1.00, 0.84, 0.36])
        // Acting: rings leave the star with each beat.
        if n.hand > 0.02 {
            for i in 0..<2 {
                let life = (n.clock / beat + Double(i)).truncatingRemainder(dividingBy: 2) / 2, r = 9 + 20 * life
                g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(middle.opacity(n.hand * 0.9 * (1 - life) * min(1, 6 * life))), lineWidth: 1.8 - life)
            }
        }
        // Each layer wanders on its own path, never a circle round the star.
        let layers: [(Color, Double, Double, Double, Double, CGPoint)] = [
            (outer, 17.5, 0.62, 5, 0.20, CGPoint(x: 1.8 * sin(0.53 * t), y: 1.4 * sin(0.71 * t + 1))),
            (middle, 12.5, 0.60, 3.6, 0.27, CGPoint(x: 4.2 * sin(0.61 * t + 2), y: 3.0 * sin(0.97 * t))),
            (inner, 9.5, 0.62, 2.8, 0.30, CGPoint(x: 4.0 * sin(0.83 * t + 4.4), y: 3.8 * sin(0.59 * t + 2.6))),
        ]
        for (i, l) in layers.enumerated() {
            g.drawLayer { layer in
                layer.addFilter(.blur(radius: l.3))
                let at = CGPoint(x: c.x + l.5.x, y: c.y + l.5.y)
                layer.fill(gas(at, l.1 * breath, t * (1 + 0.17 * Double(i)), 1.3 + 2.4 * Double(i), l.4),
                           with: .color(l.0.opacity(l.2 + 0.22 * n.energy)))
            }
        }
        // Wisps lift off the cloud and sway like smoke.
        g.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.6))
            for i in 0..<4 {
                let k = Double(i), life = (0.16 * t + k / 4).truncatingRemainder(dividingBy: 1)
                let x = c.x + (k - 1.5) * 6.5 + 2.5 * sin(0.9 * t + 1.9 * k)
                let y = c.y + 9 - 25 * life, sway = 5 * sin(1.4 * t + 2.3 * k)
                let wisp = Path { p in
                    p.move(to: CGPoint(x: x, y: y + 6))
                    p.addCurve(to: CGPoint(x: x + 0.5 * sway, y: y - 7), control1: CGPoint(x: x - sway, y: y + 2),
                               control2: CGPoint(x: x + sway, y: y - 3))
                }
                layer.stroke(wisp, with: .color((i % 2 == 0 ? inner : middle).opacity(sin(.pi * life) * (0.35 + 0.35 * n.energy))),
                             style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            }
        }
        // Thinking: small stars light up one after another above the star.
        if n.mind > 0.02 {
            for (i, at) in [CGPoint(x: -15, y: -13), CGPoint(x: 0, y: -21), CGPoint(x: 15, y: -13)].enumerated() {
                let phase = (n.clock / 1.5 - Double(i) * 0.2).truncatingRemainder(dividingBy: 1)
                let lit = pow(max(0, sin(.pi * min(1, max(0, phase) / 0.6))), 2), r = 2.2 + 3.4 * lit
                g.fill(StarfallSpark().path(in: CGRect(x: c.x + at.x - r, y: c.y + at.y - 1.3 * r, width: 2 * r, height: 2.6 * r)),
                       with: .color(.white.opacity(n.mind * (0.3 + 0.7 * lit))))
            }
        }
        // Dust: into the star while it thinks, out of it while it acts.
        for i in 0..<9 {
            let k = Double(i), a = 2.4 * k + 0.25 * sin(0.7 * t + k)
            var life = (n.dust + 0.618 * k).truncatingRemainder(dividingBy: 1)
            if life < 0 { life += 1 }
            let r = 7 + 19 * life, d = 1.0 + 0.7 * abs(sin(1.7 * k))
            let shine = sin(.pi * life) * (0.55 + 0.45 * sin(2.6 * t + 2 * k)) * (0.45 + 0.55 * n.energy)
            g.fill(Path(ellipseIn: CGRect(x: c.x + r * cos(a) - d / 2, y: c.y + r * sin(a) * 0.92 - d / 2, width: d, height: d)),
                   with: .color(.white.opacity(max(0, shine))))
        }
        // The star itself stays, and glows with the cloud.
        let glow = (11 + 5 * n.energy + 1.2 * sin(1.9 * t)) * size
        g.fill(Path(ellipseIn: CGRect(x: c.x - glow, y: c.y - glow, width: 2 * glow, height: 2 * glow)),
               with: .radialGradient(Gradient(colors: [.white.opacity(0.55 + 0.3 * n.energy), inner.opacity(0.3), .clear]),
                                     center: c, startRadius: 0, endRadius: glow))
        let s = (1 + 0.04 * sin(1.9 * t) + 0.08 * n.energy) * size * (1 - stop)
        g.fill(StarfallSpark().path(in: CGRect(x: c.x - 11.5 * s, y: c.y - 15 * s, width: 23 * s, height: 30 * s)), with: .color(.white))
        // Stop: the same white light, folded into a square with the star's hollow sides.
        if stop > 0.02 {
            let r = 7.5 * stop
            g.drawLayer { layer in
                layer.addFilter(.shadow(color: inner.opacity(0.9), radius: 3))
                layer.stroke(StopMark().path(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(.white.opacity(stop)), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// A square whose sides curve in as the star's do.
struct StopMark: Shape {
    func path(in r: CGRect) -> Path {
        let k = 0.06 * r.width
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: r.minY + 2 * k))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.maxX - 2 * k, y: r.midY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY), control: CGPoint(x: r.midX, y: r.maxY - 2 * k))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY), control: CGPoint(x: r.minX + 2 * k, y: r.midY))
            p.closeSubpath()
        }
    }
}

/// Close: two strokes that taper to points like the star's arms, no background.
struct CloseMark: Shape {
    func path(in r: CGRect) -> Path {
        let w = 0.24 * r.width
        return Path { p in
            for side in [1.0, -1.0] {
                let from = CGPoint(x: side > 0 ? r.minX : r.maxX, y: r.minY), to = CGPoint(x: side > 0 ? r.maxX : r.minX, y: r.maxY)
                p.move(to: from)
                p.addQuadCurve(to: to, control: CGPoint(x: r.midX + w, y: r.midY - side * w))
                p.addQuadCurve(to: from, control: CGPoint(x: r.midX - w, y: r.midY + side * w))
                p.closeSubpath()
            }
        }
    }
}
