import FreefallCore
import FreefallClient
import SwiftUI

/// Settings > Models: one list of the AIs, and under the chosen one only what
/// that AI needs (a sign-in, a key or a model). An AI that is not set up yet
/// opens its setup and is used as soon as that is done; until then the
/// present one stays in use.
struct ModelSettings: View {
    enum AI: Hashable {
        case claude, provider(String)
    }

    @ObservedObject var state: AppState
    /// The row that is open; nil shows the AI in use.
    @ViewState var opened: AI?
    @ViewState var draft = KeychainDraft()
    @ViewState var typedModel = ""

    static let plans: [AI] = [.provider(ChatGPTPlan.providerName), .claude]
    static let local: [AI] = [.provider("Local")]
    static let keyed: [AI] = BrainLaunch.providers.filter { $0.keyAccount != nil }.map { .provider($0.name) }

    static func inUse(_ state: AppState) -> AI { state.claudeWidget ? .claude : .provider(state.provider) }

    static func ready(_ ai: AI, _ state: AppState) -> Bool {
        switch ai {
        case .claude: return state.agentAccounts[.claude] == .signedIn
        case .provider(ChatGPTPlan.providerName): return state.chatgptSignIn.usable
        case .provider("Local"): return !state.localModels.isEmpty
        case .provider(let name): return BrainLaunch.provider(named: name).keyAccount.map(state.keyIsSaved) ?? true
        }
    }

    /// Plans with `ai` from now on.
    static func use(_ ai: AI, _ state: AppState) {
        guard inUse(state) != ai else { return }
        switch ai {
        case .claude: state.claudeWidget = true
        case .provider(ChatGPTPlan.providerName): state.useChatGPT(model: state.useChatGPTPlan ? state.model : "default")
        case .provider(let name):
            state.claudeWidget = false
            guard state.provider != name else { return }
            state.provider = name
            state.model = (name == "Local" ? state.localModels.first : nil) ?? ModelChoice.preselectedModel(provider: name)
            state.brainSettingsChanged()
        }
    }

    private var shown: AI { opened ?? Self.inUse(state) }
    private var busy: Bool { state.live || state.listening || state.conversation || state.claudeTicket != nil }

    var body: some View {
        Group {
            section("Your plan, no API key", Self.plans)
            section("On this Mac", Self.local)
            section("With an API key", Self.keyed)
        }
        .disabled(busy)
        .onAppear { state.lookForModels() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Back from a browser, Ollama or Terminal: see what is there now.
            if !Self.ready(shown, state) { state.lookForModels() }
        }
        .onChange(of: shown) { _, _ in draft = KeychainDraft() }
        .onChange(of: state.localModels) { before, now in  // the setup the user opened is done
            if before.isEmpty, !now.isEmpty, opened == .provider("Local") { Self.use(.provider("Local"), state) }
        }
    }

    private func section(_ title: String, _ all: [AI]) -> some View {
        Section(header: FormHeader(sfText(title))) {
            ForEach(all, id: \.self) { ai in
                row(ai)
                if shown == ai { detail(ai).padding(.leading, 30) }
            }
        }
    }

    private func row(_ ai: AI) -> some View {
        let used = Self.inUse(state) == ai, ready = Self.ready(ai, state)
        return Button {
            opened = ai
            if ready { Self.use(ai, state) }
        } label: {
            HStack(spacing: 10) {
                ModelIcon(mark: ai == .claude ? .claude : ModelMark(provider: Self.name(ai), claudeWidget: false), size: 20)
                Text(Self.title(ai)).font(T.body).foregroundStyle(P.ink)
                Spacer()
                Text(sfText(ai == .claude && state.agentAccounts[.claude] == .checking ? "Checking…" : used && ready ? "In use" : used ? "In use, not ready" : ready ? "Ready" : "Set up"))
                    .font(T.caption).foregroundStyle(used && ready ? P.landed : used ? P.cutaway : P.ink3)
                Image(systemName: used ? "checkmark.circle.fill" : "circle").foregroundStyle(used ? P.canopy : P.ink3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(used ? .isSelected : [])
    }

    private static func name(_ ai: AI) -> String {
        if case .provider(let name) = ai { return name }
        return "Claude"
    }

    static func title(_ ai: AI) -> String {
        switch name(ai) {
        case ChatGPTPlan.providerName: return "ChatGPT"
        case "Local": return sfText("Local model (Ollama)")
        case let other: return other
        }
    }

    @ViewBuilder private func detail(_ ai: AI) -> some View {
        switch ai {
        case .claude: claude
        case .provider(ChatGPTPlan.providerName): chatgpt
        case .provider("Local"): ollama
        case .provider(let name): keyed(BrainLaunch.provider(named: name))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var claude: some View {
        if state.agentAccounts[.claude] == .signedIn || state.claudeWidget {
            Picker(sfText("Model"), selection: $state.claudeModel) {
                ForEach(AssistantMenu.claudeModels, id: \.0) { id, title in Text(id.isEmpty ? sfText("Plan default") : title).tag(id) }
            }
            note(sfText("Claude Code runs in the background with your Claude plan. Local speech only. It sees the screen and acts without asking, also when it sends or deletes. It leaves payments and passwords to you."))
        }
        if ![.signedIn, .checking].contains(state.agentAccounts[.claude]) {
            VStack(alignment: .leading, spacing: 6) {
                note(sfText("Install Claude Code and sign in there with your Claude plan, then check again."))
                Button(sfText("Check again")) { state.lookForModels() }.buttonStyle(LinkButton())
            }
        }
    }

    @ViewBuilder private var chatgpt: some View {
        if state.chatgptSignIn.usable {
            Picker(sfText("Model"), selection: Binding(get: { state.useChatGPTPlan ? state.model : "default" },
                                                       set: { state.useChatGPT(model: $0) })) {
                Text(AssistantMenu.chatgptDefault(state)).tag("default")
                ForEach(state.chatgptModels, id: \.id) { Text($0.name).tag($0.id) }
                if state.useChatGPTPlan, state.model != "default", !state.chatgptModels.contains(where: { $0.id == state.model }) {
                    Text(state.model).tag(state.model)
                }
            }
            LabeledContent(sfText("Account")) { Text(state.chatgptAccount ?? sfText("Signed in with ChatGPT.")).foregroundStyle(P.ink2) }
            HStack(spacing: 14) {
                Button(sfText("Manage usage")) { NSWorkspace.shared.open(ChatGPTPlan.usagePage) }
                Button(sfText("Use another account")) { state.signInToChatGPT(another: true) }
                Button(sfText("Sign out")) { state.signOutOfChatGPT() }
            }
            .buttonStyle(LinkButton())
        } else {
            note(sfText(ChatGPTPlan.explainer))
        }
        ChatGPTSignInControls(state: state)
        if state.chatgptSignIn == .unknown { Button(sfText("Check again")) { state.lookForModels() }.buttonStyle(LinkButton()) }
    }

    @ViewBuilder private var ollama: some View {
        if state.localModels.isEmpty {
            let pull = "ollama pull " + BrainLaunch.provider(named: "Local").defaultModel
            VStack(alignment: .leading, spacing: 6) {
                note(sfText("Runs on this Mac: free, and the screen is not sent out. Install Ollama, then run this in Terminal to get a model that can see the screen:"))
                Text(pull).font(T.mono).textSelection(.enabled)
                HStack(spacing: 14) {
                    Button(sfText("Get Ollama")) { NSWorkspace.shared.open(URL(string: "https://ollama.com/download")!) }
                    Button(sfText("Copy command")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(pull, forType: .string)
                    }
                    Button(sfText("Check again")) { state.lookForModels() }
                }
                .buttonStyle(LinkButton())
            }
        } else {
            let on = Self.inUse(state) == .provider("Local")
            Picker(sfText("Model"), selection: Binding(get: { on ? state.model : state.localModels[0] }, set: { pick(model: $0, "Local") })) {
                ForEach(state.localModels, id: \.self) { Text($0).tag($0) }
                if on, !state.localModels.contains(state.model) { Text(state.model).tag(state.model) }
            }
            note(sfText("Only models that can see the screen are listed."))
        }
    }

    private func pick(model: String, _ name: String) {
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty, Self.inUse(state) != .provider(name) || state.model != model else { return }
        state.claudeWidget = false
        (state.provider, state.model) = (name, model)
        state.brainSettingsChanged()
    }

    /// The models worth offering for a provider with a key: its default and the benchmark's picks.
    static func suggested(_ p: BrainLaunch.Provider, picks: ModelPicks = .shared) -> [String] {
        let best = picks.providers[p.vendor].map { [$0.bestOverall?.model, $0.bestValue?.model] } ?? []
        var seen = Set<String>()
        return ([ModelChoice.preselectedModel(provider: p.name, picks: picks), p.defaultModel] + best.compactMap { $0 })
            .filter { !picks.unsafe($0) || $0 == p.defaultModel }.filter { seen.insert($0).inserted }
    }

    @ViewBuilder private func keyed(_ p: BrainLaunch.Provider) -> some View {
        let account = p.keyAccount ?? "", saved = state.keyIsSaved(account)
        if saved && !draft.replacing {
            LabeledContent(sfText("API key")) {
                HStack(spacing: 10) {
                    Text(sfText("Saved in Keychain")).foregroundStyle(P.ink2)
                    Button(sfText("Replace")) { draft.beginReplacement() }
                }
            }
            LabeledContent(sfText("Model")) {
                HStack(spacing: 6) {
                    TextField("", text: $typedModel).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 210)
                        .accessibilityLabel(sfText("Model"))
                        .onSubmit { pick(model: typedModel, p.name) }
                    if typedModel != state.model { Button(sfText("Apply")) { pick(model: typedModel, p.name) } }
                    Menu(sfText("Suggested")) {
                        ForEach(Self.suggested(p), id: \.self) { m in
                            Button(m) { typedModel = m; pick(model: m, p.name) }
                        }
                    }
                    .fixedSize()
                }
            }
            .onAppear { typedModel = state.model }
            .onChange(of: state.model) { _, now in typedModel = now }
            if ModelPicks.shared.providers[p.vendor]?.bestOverall != nil { ModelPicksNote(provider: p.name, model: state.model) }
        } else {
            HStack {
                SecureField(sfText("API key"), text: $draft.value, prompt: Text(sfText("Paste the key")))
                Button(sfText("Save and use")) {
                    guard draft.save(using: { KeychainStore.save($0, account: account) }) else { return }
                    if state.provider == p.name {
                        state.claudeWidget = false
                        state.keySaved(account: account)
                    } else {
                        AppState.keyPresence.clear()
                        Self.use(.provider(p.name), state)
                    }
                }
                .disabled(!draft.canSave)
            }
            if draft.saveFailed { Text(sfText("Could not save to Keychain. Try again.")).foregroundStyle(.red) }
            if let page = p.keyHint.split(separator: " ").last.flatMap({ URL(string: "https://" + $0) }) {
                Button(sfText("Get a key")) { NSWorkspace.shared.open(page) }.buttonStyle(LinkButton())
            }
            note(sfText("The key stays in your login Keychain. The provider bills you for what you use."))
        }
    }
}
