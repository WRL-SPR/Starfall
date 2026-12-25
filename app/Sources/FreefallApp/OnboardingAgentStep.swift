import FreefallClient
import FreefallCore
import SwiftUI

/// Where a pasted key is: not checked yet, being checked, or the answer.
enum KeyCheckPhase: Equatable {
    case idle, checking
    case done(KeyCheck.Verdict)
}

/// Step 1: the plans you already pay for and the model on this Mac first, as
/// in Settings > Models, then an API key (into the login Keychain, checked
/// before it is saved), then the Demo model.
extension OnboardingView {
    static let manualProviders: [(value: String, title: String)] = BrainLaunch.providers.filter { $0.keyAccount != nil }.map { ($0.name, $0.name) }

    var chosen: BrainLaunch.Provider { BrainLaunch.provider(named: state.provider) }
    var hasKey: Bool { chosen.keyAccount.map { state.keyIsSaved($0) } ?? true }

    /// Open when a key is what this Mac works with.
    var showManual: Bool {
        manualOpen ?? (!state.claudeWidget && Self.manualProviders.contains { $0.value == state.provider } && hasKey)
    }

    /// Who receives data with this provider, from the same rule as the
    /// disclosure (Live off, as it is during setup).
    func dataLine(_ provider: String) -> String {
        let model = provider == state.provider ? state.model : ModelChoice.preselectedModel(provider: provider)
        let r = Disclosure.recipients(provider: provider, model: model, liveProvider: nil,
                                      openAIKey: state.keyIsSaved("OPENAI_API_KEY"),
                                      localBaseURL: state.localBaseURL, voiceLocal: state.voiceStaysLocal)
        return r.isEmpty ? sfText("Data stays on this Mac") : String(format: sfText("Data goes to %@"), Disclosure.list(r, words: sfText))
    }

    func pick(_ name: String) {
        let before = state.provider
        state.claudeWidget = false
        state.chooseModel(name)  // restarts a running brain (Run onboarding again)
        opened = nil
        if state.provider != before {
            keyDraft = KeychainDraft()
            keyCheck = .idle
        }
    }

    /// Under the Demo model. Not "nothing leaves this Mac": with a saved key,
    /// speech to text and the safety check still go to that company.
    static let demoLine = "Demo runs on this Mac and never acts. It shows a plan and where it would act. Pick a real model to get work done."

    static let firstLookHint = "A dry run with no model, no key and no permission: Starfall turns the words into a "
        + "scroll and shows it. Nothing moves, nothing is captured and nothing leaves this Mac."

    /// What the first look did, in one line; nil before it ran.
    var firstLookLine: String? {
        switch state.firstLookState {
        case .idle: return nil
        case .running: return state.brainNote.map { sfMessage($0) } ?? sfText("Starting Starfall on this Mac")
        case .done:
            return String(format: sfText("Done in %d ms: \u{201C}scroll down\u{201D} became a scroll, with no model. Dry run, nothing moved."), state.firstLookMS ?? 0)
        case .failed(let why): return sfMessage(why)
        }
    }

    /// "See it work first", before any choice: the instant dry run (OnboardingFlow.firstLookAllowed).
    @ViewBuilder var firstLookSection: some View {
        if state.firstLookAvailable || state.firstLookState != .idle {
            HStack(spacing: 10) {
                Button(sfText(state.firstLookState == .idle ? "See it work first: try \u{201C}scroll down\u{201D}"
                                                            : "Try \u{201C}scroll down\u{201D} again")) {
                    state.runFirstLook()
                }
                .buttonStyle(OBTextButton(accent: true))
                .disabled(state.firstLook || !state.firstLookAvailable)
                .obControl("See it work first: try \(AppState.instantDemoText)", hint: Self.firstLookHint)
                if let line = firstLookLine {
                    Text(line).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                        .obLabel(line)
                }
            }
        }
    }

    /// Used once it is ready; until then its setup opens under the row.
    func choose(_ ai: ModelSettings.AI) {
        withAnimation(pageAnimation) { opened = ai }
        guard ModelSettings.ready(ai, state) else { return }
        state.providerPickedForMe = false
        ModelSettings.use(ai, state)
        keyCheck = .idle
    }

    @ViewBuilder var agentStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                ForEach(Array((ModelSettings.plans + ModelSettings.local).enumerated()), id: \.element) { i, ai in
                    if i > 0 { OBLine().padding(.leading, 40) }
                    assistantRow(ai)
                }
            }
            manualSection
        }
        .onAppear { if !isStatic { state.lookForModels() } }
        // Back from the browser, Terminal or Ollama: see what is set up now.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !isStatic, let opened, !ModelSettings.ready(opened, state) { state.lookForModels() }
        }
        // The setup the user opened is done: use it.
        .onChange(of: opened.map { ModelSettings.ready($0, state) } ?? false) { _, ready in
            if ready, let opened { choose(opened) }
        }
    }

    static func line(_ ai: ModelSettings.AI) -> String {
        switch ai {
        case .claude: return "Your plan, signed in through Claude Code"
        case .provider(ChatGPTPlan.providerName): return "Your plan, signed in with ChatGPT"
        case .provider: return "Free. Your screen stays on this Mac"
        }
    }

    func checking(_ ai: ModelSettings.AI) -> Bool {
        switch ai {
        case .claude: return state.agentAccounts.isEmpty || state.agentAccounts[.claude] == .checking
        case .provider(ChatGPTPlan.providerName): return state.agentAccounts[.codex] == .checking
        case .provider: return false
        }
    }

    func assistantRow(_ ai: ModelSettings.AI) -> some View {
        let ready = ModelSettings.ready(ai, state), checking = !ready && checking(ai)
        let selected = ready && ModelSettings.inUse(state) == ai
        let title = ModelSettings.title(ai)
        let mark: ModelMark = ai == .claude ? .claude : ai == .provider("Local") ? .local : .chatgpt
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                ModelIcon(mark: mark, size: 22).foregroundStyle(OB.ink).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(.body, weight: .medium)).foregroundStyle(OB.ink)
                    Text(sfText(Self.line(ai))).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                if selected {
                    OBStatusTag(on: true, onText: "In use").obLabel("\(title): " + sfText("In use"))
                } else if checking {
                    Text(sfText("Checking…")).font(.callout).foregroundStyle(OB.ink2)
                } else if ready || opened != ai {
                    Button(sfText(ready ? "Use" : "Set it up")) { choose(ai) }
                        .buttonStyle(OBSecondaryButton())
                        .obControl("\(title): " + sfText(ready ? "Use" : "Set it up"), hint: Self.line(ai))
                }
            }
            if opened == ai, !ready, !checking { assistantSetup(ai).padding(.leading, 40) }
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder func assistantSetup(_ ai: ModelSettings.AI) -> some View {
        switch ai {
        case .provider(ChatGPTPlan.providerName):
            ChatGPTSignInControls(state: state)
            if !state.chatgptSignIn.canSignIn { Text(sfText(state.chatgptSignIn.summary)).font(.callout).foregroundStyle(OB.ink2) }
        case .claude:
            Text(sfText("Install Claude Code and sign in there with your Claude plan, then check again."))
                .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            checkAgain
        case .provider:
            let pull = "ollama pull " + BrainLaunch.provider(named: "Local").defaultModel
            Text(sfText("Runs on this Mac: free, and the screen is not sent out. Install Ollama, then run this in Terminal to get a model that can see the screen:"))
                .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            Text(verbatim: pull).font(.system(.callout, design: .monospaced)).foregroundStyle(OB.ink).textSelection(.enabled)
            HStack(spacing: 14) {
                Button(sfText("Get Ollama")) { NSWorkspace.shared.open(URL(string: "https://ollama.com/download")!) }
                    .buttonStyle(OBTextButton(accent: true))
                    .obControl("Get Ollama", hint: "Opens ollama.com")
                checkAgain
            }
        }
    }

    var checkAgain: some View {
        Button(sfText("Check again")) { state.lookForModels() }
            .buttonStyle(OBTextButton(accent: true))
            .obControl("Check again", hint: "Looks again for what is set up on this Mac")
    }

    // MARK: With an API key

    @ViewBuilder var manualSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(pageAnimation) { manualOpen = !showManual } } label: {
                Label(sfText("Other ways"), systemImage: showManual ? "chevron.down" : "chevron.right")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(OBTextButton())
            .obControl("Other ways", hint: "An API key, kept in the login Keychain, or the Demo model",
                       value: showManual ? "Open" : "Closed")
            if showManual {
                VStack(alignment: .leading, spacing: 10) {
                    OBSegments(label: "Provider", options: Self.manualProviders,
                               selection: Binding(get: { state.claudeWidget ? "" : state.provider }, set: { pick($0) }))
                    if !state.claudeWidget, Self.manualProviders.contains(where: { $0.value == state.provider }) {
                        keyRow
                        modelRow
                        Text(dataLine(state.provider)).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink)
                    }
                }
                if state.provider == "Demo" && !state.claudeWidget {
                    Text(sfText(Self.demoLine)).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(sfText("Just looking? Use the Demo model")) { pick("Demo") }
                        .buttonStyle(OBTextButton(accent: true))
                        .obControl("Just looking? Use the Demo model", hint: "A scripted model with no key and no network, for a first look")
                }
                firstLookSection
            }
        }
    }

    @ViewBuilder var keyRow: some View {
        if chosen.keyAccount != nil {
            HStack(spacing: 10) {
                if hasKey && !keyDraft.replacing {
                    OBStatusTag(on: true, onText: keyCheck == .done(.notVerified) ? "Key saved, not verified" : "Key saved in Keychain")
                    Button(sfText("Replace")) { keyDraft.beginReplacement(); keyCheck = .idle }.buttonStyle(OBTextButton(accent: true))
                        .obControl("Replace key", hint: "Paste a new \(chosen.name) key")
                } else {
                    Group {
                        if isStatic {
                            OBFieldLook(text: String(format: sfText("Paste your %@ key"), chosen.name), placeholder: true)
                        } else {
                            SecureField(String(format: sfText("Paste your %@ key"), chosen.name), text: $keyDraft.value)
                                .textFieldStyle(.roundedBorder).font(.body)
                                .onSubmit(checkAndSaveKey)
                        }
                    }
                    .obControl("\(chosen.name) API key", hint: "Checked with \(chosen.name), then saved to the login Keychain, never to a file. Return does this.")
                    Button(sfText(keyCheck == .checking ? "Checking…" : "Check and save"), action: checkAndSaveKey)
                        .buttonStyle(OBSecondaryButton())
                        .disabled(!keyDraft.canSave || keyCheck == .checking)
                        .obControl("Check and save key", hint: "Asks \(chosen.name) whether the key works (a free request, no screenshot), then saves it to the login Keychain")
                }
            }
            if case .done(let verdict) = keyCheck {
                HStack(spacing: 10) {
                    Label(sfText(verdict.message), systemImage: verdict.saves ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(verdict.saves ? OB.ok : OB.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .obLabel(verdict.message)
                    if (verdict == .unreachable || verdict == .refused) && keyDraft.canSave {
                        Button(sfText("Save without checking")) {
                            saveKey()
                            if hasKey { keyCheck = .done(.notVerified) }
                        }
                        .buttonStyle(OBTextButton(accent: true))
                            .obControl("Save without checking", hint: "Saves the key to the login Keychain without asking \(chosen.name)")
                    }
                }
            }
            if keyDraft.saveFailed {
                Label(sfText("Could not save to Keychain. Try again."), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(OB.ink)
            }
            Text(String(format: sfText("Get one at %@. It is kept in your login Keychain."), chosen.keyHint))
                .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    var modelRow: some View {
        HStack(spacing: 10) {
            Text(sfText("Model")).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
            Group {
                if isStatic {
                    OBFieldLook(text: state.model, mono: true).frame(width: 220)
                } else {
                    TextField("Model", text: $state.model).font(.system(.body, design: .monospaced))
                        .textFieldStyle(.roundedBorder).frame(width: 220)
                        .onSubmit { state.applyBrainSettings() }  // as in Settings: a running brain picks it up
                }
            }
            .obControl("Model name", hint: "The model id for \(chosen.name). The default is fine.")
        }
    }

    /// Asks the provider whether the key works (one free request, no
    /// screenshot), then saves it. A refused key is not saved; with no answer
    /// the user may save it anyway.
    func checkAndSaveKey() {
        guard chosen.keyAccount != nil, keyDraft.canSave, keyCheck != .checking else { return }
        let provider = chosen.name, key = keyDraft.value
        keyCheck = .checking
        Task { @MainActor in
            // Where the brain will send this key: a custom base URL (a gateway) when one is set.
            let base = KeyCheck.vendor(provider: provider).flatMap { state.brainBaseURL(vendor: $0) }
            let cleartext = ProcessInfo.processInfo.environment["FREEFALL_ALLOW_CLEARTEXT_BASE_URL"] == "1"
            let verdict = await KeyCheck.check(provider: provider, key: key, baseURL: base, allowCleartext: cleartext,
                                               send: Self.send)
            guard state.provider == provider, keyDraft.value == key else { return }  // changed meanwhile
            keyCheck = .done(verdict)
            if verdict.saves { saveKey() }
        }
    }

    func saveKey() {
        guard let account = chosen.keyAccount else { return }
        if keyDraft.save(using: { KeychainStore.save($0, account: account) }) {
            state.keySaved(account: account)
        }
    }

    /// The key check's network: an ephemeral session (no cookies, no cache).
    static func send(_ request: URLRequest) async -> Int? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }
}
