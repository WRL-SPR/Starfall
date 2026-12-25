import Foundation

enum InterfaceLanguage: String, CaseIterable {
    case system, ko, en
    static let key = "starfall.interfaceLanguage"
    static var current: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }
    func resolved(_ preferred: [String] = Locale.preferredLanguages) -> String {
        if self != .system { return rawValue }
        return preferred.first?.lowercased().hasPrefix("ko") == true ? "ko" : "en"
    }
    static let bundles: [String: Bundle] = Dictionary(uniqueKeysWithValues: ["en", "ko"].compactMap { code in
        guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return nil }
        return (code, bundle)
    })
    static let original: [String:String] = [
        "다시 시도": "Retry",
        "말하기": "Talk",
        "답변": "Answer",
        "왼쪽 상단": "Top left",
        "상단 중앙": "Top center",
        "오른쪽 상단": "Top right",
        "왼쪽 중앙": "Center left",
        "오른쪽 중앙": "Center right",
        "왼쪽 하단": "Bottom left",
        "하단 중앙": "Bottom center",
        "오른쪽 하단": "Bottom right",
        "듣는 중": "Listening",
        "내 요청": "My request",
        "승인 대기": "Awaiting approval",
        "생각 중": "Thinking",
        "작업 중": "Working",
        "일시 정지": "Paused",
        "입력 대기": "Waiting for input",
        "처리 중": "Processing",
        "음성 명령": "Voice command",
        "대화": "Conversation",
        "대화 종료": "Conversation ended",
        "오류": "Error",
        "작업 중단": "Task stopped",
    ]
}

func sfText(_ source: String) -> String {
    let key = InterfaceLanguage.original[source] ?? source
    return InterfaceLanguage.bundles[InterfaceLanguage.current.resolved()]?.localizedString(forKey: key, value: key, table: nil) ?? key
}

/// Sentences that name something in the middle, as FreefallCore writes them.
let sfTemplates = [
    "%@ is used by macOS for %@.",
    "%@ is already a Starfall shortcut. Each one needs its own keys.",
    "%@ is already used by another app. Pick another shortcut.",
    "%@ is your talk shortcut, so it cannot also open the command box. %@",
    "%@ is your stop shortcut, so it cannot also open the command box. %@",
    "%@ switches the keyboard input source on this Mac. %@",
    "%@ is already used by another app. %@",
    "Sending your screen and app text to %@; your voice stays on this Mac",
    "Shared with %@ when you ask: your screen and app text; your voice stays on this Mac",
    "Sending your screen, voice and app text to %@",
    "Shared with %@ when you ask: your screen, voice and app text",
    "Private: only %@, and it stays on this Mac",
    "Private: sending only %@ to %@; your voice stays on this Mac",
    "Private: sending only %@ to %@",
    "Private: %@ only, shared with %@ when you ask; your voice stays on this Mac",
    "Private: %@ only, shared with %@ when you ask",
    "Notes for one app go to %@ with requests while that app is the one Starfall works in or the one in front.",
    "Already on for Starfall in System Settings? macOS can keep the entry of an older copy after an update or a rebuild. In %@, select Starfall, remove it with -, add this copy with +, then quit and reopen Starfall.",
    "Remove all notes for %@?",
    "A Starfall brain this app did not start is using %@, so Starfall did not connect to it. Quit that brain, or to use a brain you started yourself, turn off Start the brain automatically in Settings > Models > Brain.",
    "Port %@ and the next %@ are used by other programs (not a Starfall brain), so Starfall's brain could not start. Quit one of them (to see which: %@), or set another port in Settings > Models > Brain.",
    "%@ also switches the keyboard input source on this Mac. Pick another shortcut, for example %@.",
    "New since you last agreed: %@.",
    "Using the brain already running at %@. Your %@ key is saved in Starfall, but this brain was started outside the app and uses its own environment (%@).",
    "Using the brain already running at %@.",
    "Port %@ is used by another program (not a Starfall brain), so Starfall's brain listens on %@ this time.",
    "Port %@ is taken by another program. Quit it, or change the brain URL in Settings.",
    "The brain stopped: %@",
]

/// `sfText` for a finished sentence that may name an app, a company or keys.
func sfMessage(_ source: String, words: (String) -> String = sfText) -> String {
    let whole = words(source)
    guard whole == source else { return whole }
    for template in sfTemplates where words(template) != template {
        let pattern = "^" + NSRegularExpression.escapedPattern(for: template).replacingOccurrences(of: "%@", with: "(.+?)") + "$"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) else { continue }
        // An app's own name (first here) and an error stay as they are, " and " included.
        let verbatim = ["Private:", "Remove all notes", "The brain stopped"].contains { template.hasPrefix($0) }
        let names = (1..<m.numberOfRanges).compactMap { i -> String? in
            guard let part = Range(m.range(at: i), in: source).map({ String(source[$0]) }) else { return nil }
            return i == 1 && verbatim ? part : part.components(separatedBy: " and ").map(words).joined(separator: ", ")
        }
        return String(format: words(template), arguments: names)
    }
    return source
}
