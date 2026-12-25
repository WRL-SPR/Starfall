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
            // Letters, not drawings that resemble the companies' logos: those need their permission.
            case .claude: tile("Cl", .purple)
            case .chatgpt: tile("Ch", .blue)
            case .gemini: tile("Ge", .pink)
            case .local: Image(systemName: "laptopcomputer").resizable().scaledToFit().fontWeight(.medium).foregroundStyle(.primary)
            case .other(let initial): tile(initial, .gray)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)  // the assistant's name is beside it or its label
    }

    private func tile(_ letters: String, _ color: Color) -> some View {
        Text(verbatim: letters).font(.system(size: size * (letters.count > 1 ? 0.54 : 0.62), weight: .bold, design: .rounded))
            .foregroundStyle(.white).fixedSize()
            .frame(width: size, height: size).background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28))
    }
}
