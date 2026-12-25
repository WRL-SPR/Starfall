import AppKit
import FreefallClient
import FreefallCore
import SwiftUI

private let paper = Color(nsColor: NSColor(hex: 0xFFFFFF))
private let paperInk = Color(nsColor: NSColor(hex: 0x1D1D1F))
private let paperInk2 = Color(nsColor: NSColor(hex: 0x55555A))
private let paperLine = Color(nsColor: NSColor(hex: 0xD2D2D7))
private let accent = Color(nsColor: NSColor(hex: 0x2944E8))

/// How far setup has come: a meteor falls to the step you are on.
struct FallingSteps: View {
    let step: OnboardingStep
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 216
    private static func y(_ i: Int) -> CGFloat { 196 + CGFloat(i) * 64 }

    var body: some View {
        let all = OnboardingStep.allCases, now = all.firstIndex(of: step)!
        ZStack(alignment: .topLeading) {
            OB.field
            Meteor().fill(.white)
                .frame(width: 128, height: 300)
                .offset(x: 128, y: Self.y(now) - 300 + 5)
                .animation(reduceMotion ? nil : .easeIn(duration: 0.38), value: step)
            ForEach(Array(all.enumerated()), id: \.element) { i, s in
                Text(sfText(s.name))
                    .font(.system(size: 15, weight: i == now ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(i == now ? 1 : OB.fieldQuiet))
                    .frame(height: 20).offset(x: 28, y: Self.y(i) - 10)
            }
        }
        .frame(width: Self.width, height: OnboardingView.size.height, alignment: .topLeading)
        .clipped()
    }
}

/// A round head at the bottom left and a tail that narrows to a point.
struct Meteor: Shape {
    func path(in r: CGRect) -> Path {
        let head: CGFloat = 5, c = CGPoint(x: r.minX + head, y: r.maxY - head), tip = CGPoint(x: r.maxX, y: r.minY)
        let away = atan2(tip.y - c.y, tip.x - c.x)
        var p = Path()
        p.addArc(center: c, radius: head, startAngle: .radians(away + .pi / 2), endAngle: .radians(away - .pi / 2), clockwise: false)
        p.addLine(to: tip)
        p.closeSubpath()
        return p
    }
}

/// The practice directory with the star doing the search (first try).
struct PracticeStage: View {
    let phase: GuidePhase

    // Stage coordinates (492 x 134): the card's search field and button
    // (header 14 + 17, gap 10, field 28 high).
    static let card = CGRect(x: 0, y: 0, width: 380, height: 126)
    static let field = CGPoint(x: 16 + 150, y: 14 + 17 + 10 + 14)
    /// Near the button's right edge, so the star does not hide its label.
    static let search = CGPoint(x: 16 + 230 + 8 + 66, y: 14 + 17 + 10 + 20)
    static let rest = CGPoint(x: 430, y: 92)

    var query: String { phase.rawValue >= GuidePhase.typing.rawValue ? "Jev" : "" }
    var result: String { phase == .done ? "Results for Jev: Jev Lindqvist" : "No search yet" }

    var target: CGPoint {
        switch phase {
        case .idle, .asked: return Self.rest
        case .clickField, .typing: return Self.field
        case .pressSearch, .done: return Self.search
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) {
                        Circle().fill(Color(nsColor: NSColor(hex: $0))).frame(width: 9, height: 9)
                    }
                    Text(sfText("Practice: Directory")).font(.system(size: 13, weight: .semibold)).foregroundStyle(paperInk).padding(.leading, 8)
                }
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(paperInk2)
                        Text(query.isEmpty ? sfText("Search people") : query).font(.system(size: 13))
                            .foregroundStyle(query.isEmpty ? paperInk2 : paperInk)
                        Spacer()
                    }
                    .padding(.horizontal, 9).frame(width: 230, height: 28)
                    .background(RoundedRectangle(cornerRadius: 7).fill(paper))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(phase == .clickField || phase == .typing ? accent : paperLine,
                                                                      lineWidth: phase == .clickField || phase == .typing ? 2 : 1))
                    Text(sfText("Search")).font(.system(size: 13, weight: .semibold)).foregroundStyle(paperInk)
                        .frame(width: 76, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: NSColor(hex: 0xEEF0F3))))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(phase == .pressSearch ? accent : paperLine,
                                                                          lineWidth: phase == .pressSearch ? 2 : 1))
                }
                HStack(spacing: 6) {
                    if phase == .done {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(nsColor: NSColor(hex: 0x137A50)))
                    }
                    Text(sfText(result)).font(.system(size: 12, design: .default)).foregroundStyle(paperInk2)
                }
            }
            .padding(.horizontal, 16).padding(.top, 14)
            .frame(width: Self.card.width, height: Self.card.height, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10).fill(paper))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(paperLine))
            .offset(x: Self.card.minX, y: Self.card.minY)

            if phase == .asked {
                Text(sfText("\u{201C}Search the directory for Jev\u{201D}"))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(paperInk)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().fill(paper))
                    .overlay(Capsule().stroke(paperLine))
                    .fixedSize()
                    .offset(x: 176, y: 86)
            }
            // The star sits on the target.
            StarfallSpark().fill(accent).frame(width: 26, height: 30)
                .offset(x: target.x - 13, y: target.y - 15)
            if phase.running && phase != .asked {
                Text(sfText(phase.caption)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Capsule().fill(accent))
                    .fixedSize()
                    .offset(x: target.x + 30, y: target.y + 22)
            }
        }
        .frame(width: 492, height: OnboardingView.practiceHeight)
        .environment(\.colorScheme, .light)
    }
}
