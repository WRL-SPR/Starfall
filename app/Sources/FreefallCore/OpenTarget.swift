import Foundation

/// An app, plain folder, web link or mail draft.
///
/// Pure: the file system is injected, so tests need no real apps. Paths
/// resolve only to existing plain folders (never a file, a package or a
/// program); names resolve to a well-known home folder ("downloads",
/// "desktop") or to `<name>.app` in the usual application folders,
/// case-insensitively. The client opens folders in Finder and apps with
/// NSWorkspace; nothing here launches anything.
public enum OpenTarget: Equatable, Sendable {
    case folder(path: String)
    case app(path: String)
    case link(url: URL, browser: URL?)

    public enum LinkError: String, Error {
        case scheme = "open_scheme_refused"
        case invalid = "open_invalid_url"
    }

    /// A refused scheme never falls through to an application lookup.
    public static func linkURL(_ name: String) throws -> URL? {
        let text = name.trimmingCharacters(in: .whitespaces)
        guard text.range(of: #"^[a-zA-Z][a-zA-Z0-9+.-]*:"#, options: .regularExpression) != nil else { return nil }
        let scheme = text.prefix { $0 != ":" }.lowercased()
        guard ["http", "https", "mailto"].contains(scheme) else { throw LinkError.scheme }
        guard text.count <= 200, !text.contains("\\"),
              let decoded = text.removingPercentEncoding,
              decoded.rangeOfCharacter(from: .controlCharacters) == nil,
              let url = URL(string: text, encodingInvalidCharacters: false),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil else { throw LinkError.invalid }
        if scheme == "mailto" {
            guard parts.host == nil, parts.fragment == nil,
                  parts.percentEncodedPath.range(of: #"^[^@/:,;?&%]+@[\w.-]+$"#, options: .regularExpression) != nil,
                  (parts.queryItems ?? []).allSatisfy({ ["subject", "body"].contains($0.name.lowercased()) && $0.value != nil })
            else { throw LinkError.invalid }
        } else {
            guard let host = parts.percentEncodedHost, !host.isEmpty, !host.contains("%"),
                  parts.port.map({ (1...65535).contains($0) }) ?? true else { throw LinkError.invalid }
        }
        return url
    }

    /// `Safari https://...`: a web link for the app named before it.
    public static func linkInApp(_ name: String) -> (app: String, link: String)? {
        guard let at = name.range(of: #" https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let app = name[..<at.lowerBound].trimmingCharacters(in: .whitespaces)
        guard !app.isEmpty, !app.contains(":"), !app.contains("/") else { return nil }
        return (app, name[at].trimmingCharacters(in: .whitespaces))
    }

    /// `System Settings > Trackpad`: that page of System Settings. Only the
    /// pages listed here; a written-out settings address stays refused.
    public static func settingsPage(_ name: String) -> URL? {
        let parts = name.split(separator: ">", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard parts.count == 2, parts[0] == "system settings", let id = settingsPages[parts[1]] else { return nil }
        return URL(string: "x-apple.systempreferences:" + id)
    }

    public static let settingsPages = [
        "about": "com.apple.SystemProfiler.AboutExtension",
        "accessibility": "com.apple.Accessibility-Settings.extension",
        "airdrop": "com.apple.AirDrop-Handoff-Settings.extension",
        "appearance": "com.apple.Appearance-Settings.extension",
        "battery": "com.apple.Battery-Settings.extension",
        "bluetooth": "com.apple.BluetoothSettings",
        "control center": "com.apple.ControlCenter-Settings.extension",
        "date & time": "com.apple.Date-Time-Settings.extension",
        "desktop & dock": "com.apple.Desktop-Settings.extension",
        "displays": "com.apple.Displays-Settings.extension",
        "focus": "com.apple.Focus-Settings.extension",
        "keyboard": "com.apple.Keyboard-Settings.extension",
        "language & region": "com.apple.Localization-Settings.extension",
        "lock screen": "com.apple.Lock-Screen-Settings.extension",
        "login items": "com.apple.LoginItems-Settings.extension",
        "mouse": "com.apple.Mouse-Settings.extension",
        "network": "com.apple.Network-Settings.extension",
        "notifications": "com.apple.Notifications-Settings.extension",
        "printers": "com.apple.Print-Scan-Settings.extension",
        "privacy & security": "com.apple.settings.PrivacySecurity.extension",
        "screen time": "com.apple.Screen-Time-Settings.extension",
        "sharing": "com.apple.Sharing-Settings.extension",
        "siri": "com.apple.Siri-Settings.extension",
        "software update": "com.apple.Software-Update-Settings.extension",
        "sound": "com.apple.Sound-Settings.extension",
        "spotlight": "com.apple.Spotlight-Settings.extension",
        "storage": "com.apple.settings.Storage",
        "time machine": "com.apple.Time-Machine-Settings.extension",
        "touch id": "com.apple.Touch-ID-Settings.extension",
        "trackpad": "com.apple.Trackpad-Settings.extension",
        "users & groups": "com.apple.Users-Groups-Settings.extension",
        "wallpaper": "com.apple.Wallpaper-Settings.extension",
        "wi-fi": "com.apple.wifi-settings-extension",
    ]

    /// Spoken folder names -> path under the home folder ("" = home itself),
    /// or an absolute path.
    public static let folders: [String: String] = [
        "home": "", "home folder": "", "desktop": "Desktop", "documents": "Documents", "downloads": "Downloads",
        "pictures": "Pictures", "music": "Music", "movies": "Movies", "public": "Public",
        "applications": "/Applications",
    ]

    public static func appDirectories(home: String) -> [String] {
        ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
         home + "/Applications"]
    }

    /// - Parameters:
    ///   - isFolder: true when `path` is an existing plain folder (not a package).
    ///   - list: the entry names of a directory.
    public static func resolve(_ name: String, home: String, isFolder: (String) -> Bool,
                               list: (String) -> [String]) -> OpenTarget? {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !n.contains("\0") else { return nil }
        if n.hasPrefix("/") || n == "~" || n.hasPrefix("~/") {
            let raw = n.hasPrefix("~") ? home + n.dropFirst() : n
            let path = (raw as NSString).standardizingPath
            return isFolder(path) ? .folder(path: path) : nil
        }
        let low = n.lowercased()
        if let sub = folders[low] {
            let path = sub.hasPrefix("/") ? sub : sub.isEmpty ? home : home + "/" + sub
            if isFolder(path) { return .folder(path: path) }
        }
        guard !n.contains("/") else { return nil }
        let want = low.hasSuffix(".app") ? low : low + ".app"
        for dir in appDirectories(home: home) {
            if let hit = list(dir).first(where: { $0.lowercased() == want }) { return .app(path: dir + "/" + hit) }
        }
        return nil
    }
}
