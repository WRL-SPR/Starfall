import AppKit
import Foundation
import FreefallClient
import FreefallCore
import SwiftUI

/// The brain's Python and how the ChatGPT sign-in runs in it: trimmed
/// environment, home folder.
struct ChatGPTLaunch: Equatable {
    var python: String
    var another = false  // a different ChatGPT account than the last one
    var env: [String: String]
    var home: String
}

/// "Use my ChatGPT plan" for Settings and onboarding. Off by default: it is
/// on only while the provider is ChatGPT plan, which the user picks.
extension AppState {
    var useChatGPTPlan: Bool { provider == ChatGPTPlan.providerName }

    func setUseChatGPTPlan(_ on: Bool) {
        guard on != useChatGPTPlan else { return }
        if on {
            defaults.set(provider, forKey: "providerBeforeChatGPT")
            defaults.set(model, forKey: "modelBeforeChatGPT")
            provider = ChatGPTPlan.providerName
            model = BrainLaunch.provider(named: provider).defaultModel
        } else {
            // Never back to the Demo model: the user already chose a real one.
            let before = defaults.string(forKey: "providerBeforeChatGPT")
            provider = ModelChoice.providerAfterChatGPTOff(previous: before)
            model = (provider == before ? defaults.string(forKey: "modelBeforeChatGPT") : nil)
                ?? ModelChoice.preselectedModel(provider: provider)
        }
        brainSettingsChanged()
    }

    /// What the popover offers while the selected model cannot do real work
    /// (the Demo model, or a provider with no key): the ChatGPT plan when the
    /// user is signed in with it, else a provider whose key is saved, else Settings.
    var modelOffer: ModelChoice.Offer? {
        ModelChoice.offer(provider: provider, chatgpt: chatgptSignIn, keySaved: keyIsSaved)
    }

    /// The offer's button. Returns false when there is nothing to switch to
    /// (the caller opens Settings > Models). A new company gets the
    /// disclosure again before any frame goes to it (connect() waits for it).
    @discardableResult
    func acceptModelOffer() -> Bool {
        guard let name = modelOffer?.provider else { return false }
        if name == ChatGPTPlan.providerName {
            setUseChatGPTPlan(true)
        } else {
            provider = name
            model = ModelChoice.preselectedModel(provider: name)
            brainSettingsChanged()
        }
        if session == nil { connect() }
        return true
    }

    /// A key was saved for `account`. On the Demo model this selects that
    /// key's provider, so Demo never silently stays on; then the brain restarts.
    func keySaved(account: String) {
        AppState.keyPresence.clear()
        if let name = ModelChoice.providerAfterSavingKey(current: provider, account: account) {
            provider = name
            model = ModelChoice.preselectedModel(provider: name)
        }
        brainSettingsChanged()
    }

    /// Whether the user is signed in with ChatGPT, and as whom.
    func checkChatGPTPlan(then done: (() -> Void)? = nil) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let (result, account) = Self.loginStatus(Self.chatGPTLaunch())
            DispatchQueue.main.async {
                self?.chatgptSignIn = result
                self?.chatgptAccount = account
                done?()
            }
        }
    }

    /// Reads the account's models for the widget's menu.
    func refreshChatGPTModels() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let launch = Self.chatGPTLaunch(), let r = Self.run(launch, ["models"]), r.code == 0 else { return }
            let models = ChatGPTPlan.models(in: r.text)
            guard !models.isEmpty else { return }
            DispatchQueue.main.async {
                self?.chatgptModels = models
                UserDefaults.standard.set(r.text, forKey: "chatgptModels")
            }
        }
    }

    /// Plans with this ChatGPT model from now on ("default": the app's own choice).
    func useChatGPT(model id: String) {
        claudeWidget = false
        if provider != ChatGPTPlan.providerName { setUseChatGPTPlan(true) }
        guard model != id else { return }
        model = id
        brainSettingsChanged()
    }

    /// The brain's own Python and the trimmed environment it runs with (no
    /// keys); nil in a build without one.
    static func chatGPTLaunch() -> ChatGPTLaunch? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let python = BrainLaunch.bundledPython(bundlePath: Bundle.main.bundlePath)
        guard FileManager.default.isExecutableFile(atPath: python) else { return nil }
        return ChatGPTLaunch(python: python, env: ChatGPTPlan.childEnvironment(ProcessInfo.processInfo.environment,
                                                                                codex: python, home: home), home: home)
    }

    // MARK: - Sign in with ChatGPT

    /// "Continue with ChatGPT": OpenAI's page opens in the browser, the brain's
    /// Python keeps the sign-in (the app never sees a token), then the status
    /// is read. With a sign-in the ChatGPT plan is selected, or, when it
    /// already was, the brain restarts so the next request uses it at once.
    func signInToChatGPT(another: Bool = false) {
        if case .waiting = chatgptSigningIn { return }
        guard var launch = findChatGPT() else {
            chatgptSignIn = .missing
            chatgptSigningIn = .failed(ChatGPTPlan.SignIn.missing.summary)
            return
        }
        launch.another = another
        chatgptSigningIn = .waiting(page: nil)
        var cancelled = false
        var loginEnded = false
        var abandoned = false  // cancelled while only the status check ran
        let cancel = runChatGPTLogin(launch, { [weak self] page in
            guard let self, case .waiting = self.chatgptSigningIn else { return }
            self.chatgptSigningIn = .waiting(page: page)
        }, { [weak self] exitCode, timedOut in
            loginEnded = true
            guard let self, !abandoned else { return }
            self.checkChatGPTSignIn { [weak self] in
                guard let self, !abandoned else { return }
                self.cancelChatGPTSignIn = nil
                let after = self.chatgptSignIn
                if let why = ChatGPTPlan.signInFailure(exitCode: exitCode, timedOut: timedOut, cancelled: cancelled, after: after) {
                    self.chatgptSigningIn = .failed(why)
                    return
                }
                self.chatgptSigningIn = .idle
                self.useNewChatGPTSignIn()
            }
        })
        guard case .waiting = chatgptSigningIn else { return }  // it already ended
        cancelChatGPTSignIn = { [weak self] in
            cancelled = true
            guard loginEnded else { cancel(); return }
            // The sign-in is over and only its status is read, which may
            // hang: stop waiting for it now and ignore its late answer.
            abandoned = true
            self?.cancelChatGPTSignIn = nil
            self?.chatgptSigningIn = .failed("Sign-in cancelled.")
        }
    }

    /// The sign-in worked: select the plan, or restart a brain already on it
    /// so its next request uses the new sign-in (public #1533).
    func useNewChatGPTSignIn() {
        if !agentAccounts.isEmpty { agentAccounts[.codex] = .signedIn }  // onboarding's list shows it at once
        claudeWidget = false  // the user just chose ChatGPT
        if !useChatGPTPlan {
            setUseChatGPTPlan(true)
        } else if brainIsRunning() {
            restartBrainForNewSignIn()
        }
        if !defaults.bool(forKey: "chatgptPlanWelcomed") {  // OpenAI asks apps to say this once
            defaults.set(true, forKey: "chatgptPlanWelcomed")
            welcomeToChatGPTPlan()
        }
    }

    static func planWelcome() {
        let alert = NSAlert()
        alert.messageText = sfText("You're using your ChatGPT plan")
        alert.informativeText = sfText("Requests to ChatGPT in Starfall use the usage included in your plan. You can see and limit it in ChatGPT's settings.")
        alert.addButton(withTitle: sfText("Got it"))
        alert.addButton(withTitle: sfText("Manage usage"))
        if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(ChatGPTPlan.usagePage) }
    }

    /// Ends the sign-in at OpenAI and forgets it here.
    func signOutOfChatGPT() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ended = Self.chatGPTLaunch().flatMap { Self.run($0, ["logout"]) }?.code == 0
            DispatchQueue.main.async {
                guard let self else { return }
                self.chatgptSigningIn = ended ? .idle
                    : .failed(sfText("Signed out on this Mac, but OpenAI did not confirm it. You can also disconnect Starfall in ChatGPT's settings."))
                self.checkChatGPTPlan { [weak self] in
                    guard let self, self.useChatGPTPlan, self.brainIsRunning() else { return }
                    self.restartBrainForNewSignIn()
                }
            }
        }
    }

    /// Runs the sign-in in the background with the trimmed environment,
    /// its output read only for the sign-in link (never kept), stopped
    /// after `ChatGPTPlan.signInTimeout`. The output buffer and flags are
    /// shared by the pipe reader, the timer and the exit handler, so they sit
    /// behind a lock; the last read never blocks, so a child that keeps the
    /// pipe open cannot hang the exit.
    static func chatGPTLogin(_ launch: ChatGPTLaunch, page: @escaping (URL) -> Void,
                           done: @escaping (Int32?, Bool) -> Void) -> () -> Void {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launch.python)
        p.arguments = ChatGPTPlan.module + ChatGPTPlan.signInArguments + (launch.another ? ["--another"] : [])
        p.environment = launch.env
        p.currentDirectoryURL = URL(fileURLWithPath: launch.home)
        p.standardInput = FileHandle.nullDevice
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        let state = LoginOutput()
        out.fileHandleForReading.readabilityHandler = { h in
            let chunk = h.availableData
            guard !chunk.isEmpty, let url = state.add(chunk) else { return }
            DispatchQueue.main.async { page(url) }
        }
        let timer = DispatchWorkItem { [weak p] in  // never keeps the process for the whole timeout
            guard let p, p.isRunning else { return }
            state.markTimedOut()
            stop(p)
        }
        p.terminationHandler = { proc in
            timer.cancel()
            out.fileHandleForReading.readabilityHandler = nil
            // Whatever it printed last (it may exit before the handler read it).
            let url = state.add(Self.readAvailable(out.fileHandleForReading), last: true)
            try? out.fileHandleForReading.close()
            let code = proc.terminationStatus
            let timedOut = state.timedOut
            DispatchQueue.main.async {
                if let url { page(url) }
                done(code, timedOut)
            }
        }
        do {
            try p.run()
        } catch {
            out.fileHandleForReading.readabilityHandler = nil
            try? out.fileHandleForReading.close()
            DispatchQueue.main.async { done(nil, false) }
            return {}
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + ChatGPTPlan.signInTimeout, execute: timer)
        return { stop(p) }
    }

    /// SIGTERM, then SIGKILL when the process still runs after `grace`
    /// seconds, so one that ignores SIGTERM cannot keep running.
    static func stop(_ p: Process, grace: TimeInterval = 3) {
        guard p.isRunning else { return }
        p.terminate()
        let pid = p.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + grace) {
            if p.isRunning { kill(pid, SIGKILL) }
        }
    }

    /// What is in the pipe now, at most 8 KB, without waiting for its end.
    static func readAvailable(_ h: FileHandle, limit: Int = 8 * 1024) -> Data {
        let fd = h.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return Data() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < limit {
            let n = read(fd, &buffer, min(buffer.count, limit - data.count))
            if n <= 0 { break }  // end, nothing more yet (EAGAIN), or an error
            data.append(buffer, count: n)
        }
        return data
    }

    /// Onboarding's agent page: run every agent CLI's own status command at
    /// once (`claude auth status`, `agy login --status`; ours for ChatGPT),
    /// each with its own deadline. Only categories are kept; no credential
    /// file of any of them is opened. ChatGPT's answer also updates the plan state.
    func checkAgentAccounts() {
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        agentAccounts = Dictionary(uniqueKeysWithValues: AgentCLI.allCases.map { ($0, AgentAccount.checking) })
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let nvm = (try? FileManager.default.contentsOfDirectory(atPath: home + "/.nvm/versions/node"))?
                .map { "\(home)/.nvm/versions/node/\($0)/bin" } ?? []
            var found = AgentAccounts.detect([.claude, .antigravity], env: env, home: home, nvmBins: nvm)
            let (plan, account) = Self.loginStatus(Self.chatGPTLaunch())
            found[.codex] = plan == .chatgpt ? .signedIn : plan == .missing ? .missing : .signedOut
            DispatchQueue.main.async {
                guard let self else { return }
                self.agentAccounts = found
                (self.chatgptSignIn, self.chatgptAccount) = (plan, account)
            }
        }
    }

    /// Runs one short command of the sign-in module; nil when it did not start or hung.
    static func run(_ launch: ChatGPTLaunch, _ arguments: [String]) -> (code: Int32, text: String)? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launch.python)
        p.arguments = ChatGPTPlan.module + arguments
        p.environment = launch.env  // trimmed: no keys
        p.currentDirectoryURL = URL(fileURLWithPath: launch.home)
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(arguments == ["logout"] ? 70 : 10)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning { stop(p); return nil }
        return (p.terminationStatus, String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    private static func loginStatus(_ launch: ChatGPTLaunch?) -> (ChatGPTPlan.SignIn, String?) {
        guard let launch else { return (.missing, nil) }
        guard let r = run(launch, ["login", "status"]) else { return (.unknown, nil) }
        return (ChatGPTPlan.classify(exitCode: r.code, output: r.text), ChatGPTPlan.account(in: r.text))
    }
}

/// "Sign in with ChatGPT" and what happens next, for Settings and onboarding.
/// Shown only while not signed in with ChatGPT, or
/// while a sign-in runs or just failed.
struct ChatGPTSignInControls: View {
    @ObservedObject var state: AppState

    var body: some View {
        switch state.chatgptSigningIn {
        case .waiting(let page):
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(sfText("Finish signing in on the ChatGPT page in your browser.")).font(T.callout).foregroundStyle(P.ink2)
                    Button(sfText("Cancel")) { state.cancelChatGPTSignIn?() }.buttonStyle(LinkButton())
                }
                if let page {
                    Button(sfText("No page opened? Open the sign-in page")) { NSWorkspace.shared.open(page) }
                        .buttonStyle(LinkButton())
                }
            }
        case .failed(let why):
            HStack(spacing: 8) {
                Text(sfText(why)).font(T.callout).foregroundStyle(P.cutaway).fixedSize(horizontal: false, vertical: true)
                if state.chatgptSignIn != .missing {
                    Button(sfText("Try again")) { state.signInToChatGPT() }.buttonStyle(LinkButton())
                    Button(sfText("Use another account")) { state.signInToChatGPT(another: true) }.buttonStyle(LinkButton())
                }
            }
        case .idle:
            if state.chatgptSignIn.canSignIn {
                Button(sfText("Continue with ChatGPT")) { state.signInToChatGPT() }
                    .buttonStyle(SecondaryButton())
            }
        }
    }
}

/// The sign-in's output while it runs: the last 8 KB, searched for the
/// sign-in link, which is offered once. Thread-safe.
final class LoginOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var seen = ""
    private var offered = false
    private var didTimeOut = false

    /// Adds output; returns the sign-in link the first time one appears.
    /// While it runs only finished lines are searched, so a link cut
    /// between two reads is never offered half; `last` searches the rest.
    func add(_ chunk: Data, last: Bool = false) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        guard !offered else { return nil }
        seen = String((seen + String(decoding: chunk, as: UTF8.self)).suffix(8 * 1024))
        let lines = last ? Substring(seen) : seen[..<(seen.lastIndex(where: \.isNewline) ?? seen.startIndex)]
        guard let url = ChatGPTPlan.signInPage(in: String(lines)) else { return nil }
        offered = true
        seen = ""
        return url
    }

    func markTimedOut() {
        lock.lock()
        didTimeOut = true
        lock.unlock()
    }

    var timedOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didTimeOut
    }
}
