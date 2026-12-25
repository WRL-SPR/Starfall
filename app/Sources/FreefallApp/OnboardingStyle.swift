import AppKit
import FreefallClient
import SwiftUI

/// Onboarding look: big type, few colours, every text pair at least WCAG AA
/// (4.5:1) in light and dark. The colours are hex pairs so the contrast test
/// can check the exact values drawn.
enum OB {
    struct Pair: Equatable { let light: UInt32, dark: UInt32 }

    // Text and surfaces
    static let inkHex = Pair(light: 0x1D1D1F, dark: 0xF2F2F3)
    static let ink2Hex = Pair(light: 0x5C5C61, dark: 0xB0B0B5)
    static let surfaceHex = Pair(light: 0xFFFFFF, dark: 0x1E1E1E)
    static let cardHex = Pair(light: 0xEDEDEF, dark: 0x333335)
    /// Buttons and the selected border. White text on it passes AA in both modes.
    static let actionHex = Pair(light: 0x2944E8, dark: 0x445BFF)
    static let actionTextHex = Pair(light: 0xFFFFFF, dark: 0xFFFFFF)
    /// Accent text (links, "Selected"): on surface and card.
    static let accentTextHex = Pair(light: 0x2944E8, dark: 0xA3B2FF)
    /// Granted.
    static let okHex = Pair(light: 0x0F6B45, dark: 0x4FD39A)
    static let lineHex = Pair(light: 0xDCDCDF, dark: 0x3C3C3E)
    /// The blue beside the page, and how strongly the other steps' names show on it.
    static let fieldHex = Pair(light: 0x2944E8, dark: 0x2238BE)
    static let fieldQuiet = 0.78

    static func color(_ p: Pair) -> Color {
        Color(nsColor: NSColor(name: nil) { app in
            let dark = app.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil
            return NSColor(hex: dark ? p.dark : p.light)
        })
    }

    static let ink = color(inkHex)
    static let ink2 = color(ink2Hex)
    static let surface = color(surfaceHex)
    static let card = color(cardHex)
    static let action = color(actionHex)
    static let actionText = color(actionTextHex)
    static let accentText = color(accentTextHex)
    static let ok = color(okHex)
    static let line = color(lineHex)
    static let field = color(fieldHex)

    /// Text drawn on a background; the contrast test walks this list.
    static let textPairs: [(name: String, text: Pair, on: Pair)] = [
        ("ink on surface", inkHex, surfaceHex), ("ink2 on surface", ink2Hex, surfaceHex),
        ("ink on card", inkHex, cardHex), ("ink2 on card", ink2Hex, cardHex),
        ("accent on surface", accentTextHex, surfaceHex), ("accent on card", accentTextHex, cardHex),
        ("ok on card", okHex, cardHex), ("ok on surface", okHex, surfaceHex),
        ("button text", actionTextHex, actionHex),
    ]

    // MARK: - WCAG

    static func luminance(_ hex: UInt32) -> Double {
        func ch(_ v: UInt32) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * ch((hex >> 16) & 0xFF) + 0.7152 * ch((hex >> 8) & 0xFF) + 0.0722 * ch(hex & 0xFF)
    }

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - VoiceOver

/// What the onboarding views gave VoiceOver while rendering. Tests turn it on,
/// render each screen and check that every control has a label and a hint.
@MainActor
enum OBAccessibilityLog {
    struct Entry: Equatable { let label: String; let hint: String?; let control: Bool }
    static var recording = false
    static var entries: [Entry] = []
}

extension View {
    /// A control: label and hint for VoiceOver (and the onboarding accessibility test).
    @MainActor
    func obControl(_ label: String, hint: String, value: String? = nil) -> some View {
        if OBAccessibilityLog.recording { OBAccessibilityLog.entries.append(.init(label: label, hint: hint, control: true)) }
        return accessibilityLabel(sfText(label)).accessibilityHint(sfText(hint)).accessibilityValue(sfText(value ?? ""))
    }

    /// Something VoiceOver reads that is not a control (a heading, a status).
    @MainActor
    func obLabel(_ label: String) -> some View {
        if OBAccessibilityLog.recording { OBAccessibilityLog.entries.append(.init(label: label, hint: nil, control: false)) }
        return accessibilityLabel(sfText(label))
    }
}

// MARK: - Buttons

struct OBPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, weight: .medium))
            .foregroundStyle(OB.actionText)
            .padding(.horizontal, 16)
            .frame(minHeight: 30)
            .background(Capsule().fill(OB.action))
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
            .contentShape(Capsule())
    }
}

struct OBSecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body)
            .foregroundStyle(OB.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 28)
            .background(Capsule().fill(OB.card))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .contentShape(Capsule())
    }
}

/// Quiet text button (Back, Skip, links). Underlined when it is a link.
struct OBTextButton: ButtonStyle {
    var accent = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, weight: .medium))
            .foregroundStyle(accent ? OB.accentText : OB.ink2)
            .padding(.vertical, 4)
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
            .contentShape(Rectangle())
    }
}

/// The line between two rows.
struct OBLine: View {
    var body: some View { Rectangle().fill(OB.line).frame(height: 1).accessibilityHidden(true) }
}

/// A two or three way choice drawn as a segmented control (pure SwiftUI so it renders to PNG).
struct OBSegments<V: Hashable>: View {
    let label: String
    let options: [(value: V, title: String)]
    @Binding var selection: V
    var enabled = true

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let o = options[i]
                let on = o.value == selection
                Button { selection = o.value } label: {
                    Text(sfText(o.title)).font(.system(.callout, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? OB.actionText : OB.ink)
                    .padding(.horizontal, 12).frame(minHeight: 24)
                    .background(Capsule().fill(on ? OB.action : Color.clear))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .obControl("\(sfText(label)): \(sfText(o.title))", hint: "Choose this one",
                           value: on ? "Selected" : "Not selected")
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2).background(Capsule().fill(OB.card))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}

/// On/off switch with the word next to it, never colour alone.
struct OBSwitch: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    var hint: String

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sfText(title)).font(.body).foregroundStyle(OB.ink)
                    if let detail {
                        Text(sfText(detail)).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(isOn ? OB.action : Color(nsColor: .tertiaryLabelColor)).frame(width: 38, height: 22)
                    Circle().fill(.white).frame(width: 18, height: 18).padding(2)
                        .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .obControl(title, hint: hint, value: isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

/// "On" with a check, or "Off" with an empty circle.
struct OBStatusTag: View {
    let on: Bool
    var onText = "On"
    var offText = "Off"
    var body: some View {
        HStack(spacing: 5) {
            if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
            Text(sfText(on ? onText : offText)).font(.callout)
        }
        .foregroundStyle(on ? OB.ok : OB.ink2)
        .frame(minHeight: 28)
    }
}

struct OBKeycap: View {
    let text: String
    var small = false
    var body: some View {
        Text(text).font(.system(small ? .callout : .body, weight: .medium)).foregroundStyle(OB.ink)
            .padding(.horizontal, small ? 7 : 10).frame(minWidth: small ? 28 : 34, minHeight: small ? 22 : 28)
            .background(RoundedRectangle(cornerRadius: 5).fill(OB.card))
    }
}
