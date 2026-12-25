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
