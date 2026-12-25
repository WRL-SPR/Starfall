import FreefallCore
import SwiftUI

/// Which assistant takes the widget's requests, as a small mark in place of
/// its name. Drawn here: no company's artwork is shipped.
enum ModelMark: Hashable {
    case claude, chatgpt, gemini, local, other(String)

    init(provider: String, claudeWidget: Bool) {
        let p = provider.lowercased()
        if claudeWidget || p.contains("anthropic") || p.contains("claude") { self = .claude }
        else if p.contains("chatgpt") || p.contains("codex") || p.contains("openai") { self = .chatgpt }
        else if p.contains("gemini") || p.contains("google") { self = .gemini }
        else if p.contains("local") || p.contains("ollama") { self = .local }
        else { self = .other(String(provider.prefix(1)).uppercased()) }
    }

    static func name(provider: String, claudeWidget: Bool) -> String {
        if claudeWidget { return "Claude Code" }
        return provider.contains("Codex") || provider.contains("ChatGPT") ? "ChatGPT" : provider
    }
}

struct ModelIcon: View {
    let mark: ModelMark
    var size: CGFloat = 20

    var body: some View {
        Group {
            switch mark {
            case .claude: Burst().fill(Color(red: 0.85, green: 0.46, blue: 0.33))
            case .chatgpt: Knot().stroke(.primary, style: StrokeStyle(lineWidth: size * 0.082, lineJoin: .round))
            case .gemini:
                Spark().fill(LinearGradient(colors: [Color(red: 0.25, green: 0.52, blue: 0.96), Color(red: 0.58, green: 0.45, blue: 0.90),
                                                     Color(red: 0.88, green: 0.42, blue: 0.50)], startPoint: .topLeading, endPoint: .bottomTrailing))
            case .local: Image(systemName: "laptopcomputer").resizable().scaledToFit().fontWeight(.medium).foregroundStyle(.primary)
            case .other(let initial):
                Text(verbatim: initial).font(.system(size: size * 0.62, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    .frame(width: size, height: size).background(.indigo.gradient, in: RoundedRectangle(cornerRadius: size * 0.28))
            }
        }
        .frame(width: size, height: size)
    }

    /// Tapered rays of uneven length and spacing.
    private struct Burst: Shape {
        static let rays: [(angle: Double, length: Double)] = [
            (-92, 0.98), (-61, 0.93), (-33, 1.0), (-4, 0.94), (24, 0.97), (52, 0.92),
            (84, 0.97), (113, 0.94), (143, 1.0), (176, 0.96), (207, 0.93), (238, 0.99),
        ]
        func path(in r: CGRect) -> Path {
            var p = Path()
            let R = r.width / 2
            for ray in Self.rays {
                let a = ray.angle * .pi / 180, u = CGPoint(x: cos(a), y: sin(a)), n = CGPoint(x: -sin(a), y: cos(a))
                func at(_ along: Double, _ side: Double) -> CGPoint {
                    CGPoint(x: r.midX + R * (along * u.x + side * n.x), y: r.midY + R * (along * u.y + side * n.y))
                }
                let l = ray.length
                p.move(to: at(0, -0.05))
                p.addLine(to: at(l - 0.10, -0.095))
                p.addQuadCurve(to: at(l - 0.10, 0.095), control: at(l + 0.10, 0))
                p.addLine(to: at(0, 0.05))
                p.closeSubpath()
            }
            return p
        }
    }

    /// Six links woven round a hexagon.
    private struct Knot: Shape {
        func path(in r: CGRect) -> Path {
            var all = Path()
            let w = r.width * 0.98
            for i in 0..<6 {
                var link = Path()
                link.move(to: CGPoint(x: -0.17 * w, y: 0.10 * w))
                link.addLine(to: CGPoint(x: -0.17 * w, y: -0.27 * w))
                link.addCurve(to: CGPoint(x: 0.17 * w, y: -0.34 * w), control1: CGPoint(x: -0.17 * w, y: -0.52 * w),
                              control2: CGPoint(x: 0.10 * w, y: -0.54 * w))
                all.addPath(link, transform: CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: Double(i) * .pi / 3))
            }
            return all
        }
    }

    private struct Spark: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                let k = 0.12 * r.width, m = CGPoint(x: r.midX, y: r.midY)
                p.move(to: CGPoint(x: m.x, y: r.minY))
                p.addQuadCurve(to: CGPoint(x: r.maxX, y: m.y), control: CGPoint(x: m.x + k, y: m.y - k))
                p.addQuadCurve(to: CGPoint(x: m.x, y: r.maxY), control: CGPoint(x: m.x + k, y: m.y + k))
                p.addQuadCurve(to: CGPoint(x: r.minX, y: m.y), control: CGPoint(x: m.x - k, y: m.y + k))
                p.addQuadCurve(to: CGPoint(x: m.x, y: r.minY), control: CGPoint(x: m.x - k, y: m.y - k))
            }
        }
    }
}
