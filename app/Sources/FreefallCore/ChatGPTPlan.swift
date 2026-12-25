import Foundation

/// "Use my ChatGPT plan": the brain plans with OpenAI's own "Sign in with
/// ChatGPT" (src/freefall/providers/chatgpt_plan.py), which runs in the brain's
/// Python. Pure logic here, so it is testable: how to read its status, which
/// page may be opened, and what to say when a sign-in ends. The app itself
/// never sees a token. The folder search below is for the other agent CLIs.
public enum ChatGPTPlan {
    /// The name in the provider list (BrainLaunch.providers) and in UserDefaults.
    public static let providerName = "ChatGPT plan"

    /// The one line shown next to the option.
    public static let explainer =
        "Requests use the usage included in your ChatGPT plan. No API key. You sign in on OpenAI's page; Starfall keeps its sign-in on this Mac only."

    public enum SignIn: Equatable, Sendable {
        case unchecked, missing, chatgpt, apiKey, signedOut, unknown

        /// One plain sentence for Settings and onboarding.
        public var summary: String {
            switch self {
            case .unchecked: return "Checking the ChatGPT sign-in"
            case .missing: return "This copy of the app cannot sign in with ChatGPT."
            case .chatgpt: return "Signed in with ChatGPT."
            case .apiKey: return "Signed in with an API key, not a ChatGPT plan."
            case .signedOut: return "Not signed in with ChatGPT."
            case .unknown: return "Could not tell if ChatGPT is signed in."
            }
        }

        /// The option can be turned on only with a ChatGPT sign-in.
        public var usable: Bool { self == .chatgpt }

        /// "Continue with ChatGPT" is offered.
        public var canSignIn: Bool { [.signedOut, .apiKey, .unknown].contains(self) }
    }

    // MARK: - Sign in from the app

    /// The brain's module that signs in: it opens OpenAI's page in the browser
    /// and keeps the sign-in. The app reads `login status` afterwards.
    public static let module = ["-I", "-m", "freefall.providers.chatgpt_plan"]
    /// Where the user sees and limits what apps use of the plan.
    public static let usagePage = URL(string: "https://chatgpt.com/settings/usage")!
    /// The account in `login status`, to show which one is used; nil when signed out.
    public static func account(in status: String) -> String? {
        let lines = status.split(whereSeparator: \.isNewline)
        guard lines.count == 2, lines[0] == "Logged in using ChatGPT", lines[1].contains("@") else { return nil }
        return String(lines[1])
    }
    public static let signInArguments = ["login"]
    /// How long the browser step may take before the app gives up.
    public static let signInTimeout: TimeInterval = 180

    public enum SignInProgress: Equatable, Sendable {
        case idle
        /// The sign-in is running; `page` is its link when it printed one.
        case waiting(page: URL?)
        case failed(String)
    }

    /// A model the user's account offers.
    public struct Model: Equatable, Sendable {
        public let id: String, name: String
        public init(id: String, name: String) { (self.id, self.name) = (id, name) }
    }

    /// The model "default" stands for; the rule is `PREFERRED_MODEL` in chatgpt_plan.py.
    public static func defaultModel(of models: [Model]) -> Model? {
        models.first { $0.id == "gpt-6.1-terra" } ?? models.first
    }

    /// The module's `models` output: one `id<tab>name` a line.
    public static func models(in output: String) -> [Model] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0].range(of: "^[A-Za-z0-9._-]{1,80}$", options: .regularExpression) != nil else { return nil }
            return Model(id: parts[0], name: String(parts[1].prefix(60)))
        }
    }

    /// The sign-in link it printed, only when it is OpenAI's own
    /// sign-in page over HTTPS. Anything else is never offered to open.
    public static func signInPage(in output: String) -> URL? {
        for word in output.split(whereSeparator: { $0.isWhitespace || $0 == "\"" || $0 == "'" || $0 == "<" || $0 == ">" }) {
            guard word.hasPrefix("https://"),
                  let url = URL(string: String(word).trimmingCharacters(in: CharacterSet(charactersIn: ".,;)"))),
                  url.scheme == "https", url.host?.lowercased() == "auth.openai.com", url.user == nil, url.port == nil
            else { continue }
            return url
        }
        return nil
    }

    /// What to say when the sign-in ended without a ChatGPT sign-in.
    /// Nil when it worked.
    public static func signInFailure(exitCode: Int32?, timedOut: Bool, cancelled: Bool, after: SignIn) -> String? {
        if after.usable { return nil }
        if cancelled { return "Sign-in cancelled." }
        if timedOut { return "Sign-in took longer than 3 minutes, so it stopped. Try again." }
        if after == .apiKey { return "Still signed in with an API key." }
        switch exitCode {
        case 3?: return "The use of your ChatGPT plan was not allowed on the page. Try again and allow it."
        case 4?: return "That is a different ChatGPT account. Choose Use another account."
        case 5?: return "No connection to OpenAI. Check the internet and try again."
        case let code? where code != 0: return "ChatGPT sign-in did not finish. Try again."
        default: break
        }
        return "ChatGPT did not report a sign-in. Try again."
    }

    /// The usual install folders, searched before PATH so an earlier PATH
    /// folder cannot shadow a normal install. Kept in step with
    /// `_candidate_dirs` in src/freefall/providers/chatgpt.py.
    public static func candidateDirectories(home: String, nvmBins: [String] = []) -> [String] {
        ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin",
         "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/.cargo/bin"] + nvmBins.sorted(by: >)
            // The ChatGPT app brings its own Codex, signed in with the app.
            + ["/Applications/", "\(home)/Applications/"].map { $0 + "ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS" }
    }

    /// PATH folders that may be searched: absolute only. Empty, relative and
    /// current-folder entries are skipped, so PATH=. never runs ./codex.
    public static func pathDirectories(_ path: String?, cwd: String?) -> [String] {
        let here = cwd.map { ($0 as NSString).standardizingPath }
        return (path ?? "").split(separator: ":", omittingEmptySubsequences: true).map(String.init).filter {
            $0.hasPrefix("/") && ($0 as NSString).standardizingPath != here
        }
    }

    /// The absolute path of the first trusted `codex`. An explicit choice
    /// (FREEFALL_CODEX_BIN) must be absolute and trusted, and nothing else
    /// is tried. `isTrusted` checks an absolute path (see `trustedExecutable`).
    public static func find(path: String?, home: String, explicit: String? = nil, nvmBins: [String] = [],
                            cwd: String? = FileManager.default.currentDirectoryPath,
                            isTrusted: (String) -> Bool) -> String? {
        if let explicit, !explicit.trimmingCharacters(in: .whitespaces).isEmpty {
            let p = (explicit as NSString).expandingTildeInPath
            return p.hasPrefix("/") && isTrusted(p) ? p : nil
        }
        var seen = Set<String>()
        for dir in candidateDirectories(home: home, nvmBins: nvmBins) + pathDirectories(path, cwd: cwd)
        where dir.hasPrefix("/") && seen.insert(dir).inserted {
            let candidate = (dir as NSString).appendingPathComponent("codex")
            if isTrusted(candidate) { return candidate }
        }
        return nil
    }

    /// Owned by root or this user, not writable by others, and group-writable
    /// only for wheel or admin (Homebrew's /opt/homebrew/bin is admin-writable).
    public static func safeOwner(uid: UInt32, gid: UInt32, mode: UInt16, me: UInt32) -> Bool {
        guard uid == 0 || uid == me, mode & 0o002 == 0 else { return false }
        return mode & 0o020 == 0 || gid == 0 || gid == 80
    }

    /// An absolute executable file that only root, admins or this user can
    /// replace: the file, its folder, and the file and folder a symlink points
    /// to. Same rule as `trusted_executable` in the brain.
    public static func trustedExecutable(_ path: String, fm: FileManager = .default, me: UInt32 = getuid()) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let real = (path as NSString).resolvingSymlinksInPath
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: real, isDirectory: &isDir), !isDir.boolValue, fm.isExecutableFile(atPath: real)
        else { return false }
        let checks = Set([(path as NSString).deletingLastPathComponent, real, (real as NSString).deletingLastPathComponent])
        return checks.allSatisfy { safeItem($0, fm: fm, me: me) }
    }

    /// `safeOwner` for an item on disk; false when it cannot be read.
    public static func safeItem(_ p: String, fm: FileManager = .default, me: UInt32 = getuid()) -> Bool {
        guard let a = try? fm.attributesOfItem(atPath: p),
              let uid = (a[.ownerAccountID] as? NSNumber)?.uint32Value,
              let gid = (a[.groupOwnerAccountID] as? NSNumber)?.uint32Value,
              let mode = (a[.posixPermissions] as? NSNumber)?.uint16Value else { return false }
        return safeOwner(uid: uid, gid: gid, mode: mode, me: me)
    }

    /// The environment `codex login status` gets: no keys, PATH of trusted folders only.
    public static func childEnvironment(_ env: [String: String], codex: String, home: String, nvmBins: [String] = [],
                                        isSafeFolder: (String) -> Bool = { safeItem($0) }) -> [String: String] {
        let keep: Set<String> = ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "TERM", "CODEX_HOME",
                                 "SSL_CERT_FILE", "SSL_CERT_DIR", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY", "ALL_PROXY",
                                 "https_proxy", "http_proxy", "no_proxy", "all_proxy", "__CF_USER_TEXT_ENCODING"]
        var out = env.filter { keep.contains($0.key) || $0.key.hasPrefix("LC_") }
        var path: [String] = []
        let dirs = [(codex as NSString).deletingLastPathComponent,
                    ((codex as NSString).resolvingSymlinksInPath as NSString).deletingLastPathComponent]
            + candidateDirectories(home: home, nvmBins: nvmBins) + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        for d in dirs where d.hasPrefix("/") && !path.contains(d) && isSafeFolder(d) { path.append(d) }
        out["PATH"] = path.joined(separator: ":")
        return out
    }

    /// `codex login status` -> a category. The text itself is never kept.
    public static func classify(exitCode: Int32, output: String) -> SignIn {
        let t = output.lowercased()
        if exitCode != 0 || t.contains("not logged in") { return .signedOut }
        if t.contains("chatgpt") { return .chatgpt }
        if t.contains("api key") { return .apiKey }
        return .unknown
    }
}
