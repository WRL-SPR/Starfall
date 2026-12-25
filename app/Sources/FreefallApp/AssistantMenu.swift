import AppKit
import FreefallCore
import SwiftUI

/// The widget's model menu: what this Mac can use now, without a settings page.
enum AssistantMenu {
    struct Choice {
        let title: String
        let mark: ModelMark
        let chosen: Bool
        let pick: () -> Void
    }

    static let claudeModels = [("", "Claude"), ("haiku", "Claude Haiku"), ("sonnet", "Claude Sonnet"), ("opus", "Claude Opus")]

    static func choices(_ state: AppState) -> [[Choice]] {
        let claude = claudeModels.map { id, title in
            Choice(title: title + " · " + sfText(id == "" ? "Plan default" : id == "haiku" ? "Fast" : id == "sonnet" ? "Balanced" : "Most capable"),
                   mark: .claude, chosen: state.claudeWidget && state.claudeModel == id) {
                state.claudeModel = id
                state.claudeWidget = true
            }
        }
        let others = BrainLaunch.providers.compactMap { p -> Choice? in
            let current = !state.claudeWidget && state.provider == p.name
            var model = state.provider == p.name ? state.model : ModelChoice.preselectedModel(provider: p.name)
            if p.scripted { return nil }
            if p.name == "Local" {
                guard current || state.localModel != nil else { return nil }
                if state.provider != p.name, let pulled = state.localModel { model = pulled }
            } else if p.name == ChatGPTPlan.providerName {
                guard current || state.provider == p.name || state.chatgptSignIn.usable else { return nil }
            } else if let account = p.keyAccount, !state.keyIsSaved(account) { return nil }
            if p.name == ChatGPTPlan.providerName {  // its other models: `chatgptModels` below
                return Choice(title: "ChatGPT · " + chatgptDefault(state), mark: .chatgpt, chosen: current && model == "default") {
                    state.useChatGPT(model: "default")
                }
            }
            let name = p.name
            return Choice(title: model == "default" ? name : name + " · " + model,
                          mark: ModelMark(provider: p.name, claudeWidget: false), chosen: current) {
                state.claudeWidget = false
                guard state.provider != p.name else { return }
                (state.provider, state.model) = (p.name, model)
                state.brainSettingsChanged()
            }
        }
        return [claude, others]
    }

    /// "Default", with the model it stands for when that is known.
    static func chatgptDefault(_ state: AppState) -> String {
        sfText("Default") + (ChatGPTPlan.defaultModel(of: state.chatgptModels).map { " (" + $0.name + ")" } ?? "")
    }

    /// The ChatGPT account's own models, under one entry of the menu.
    static func chatgptModels(_ state: AppState) -> [Choice] {
        let on = !state.claudeWidget && state.useChatGPTPlan
        guard on || state.chatgptSignIn.usable else { return [] }
        return state.chatgptModels.map { m in
            Choice(title: m.name, mark: .chatgpt, chosen: on && state.model == m.id) { state.useChatGPT(model: m.id) }
        }
    }

    private final class Item: NSMenuItem {
        private let pick: () -> Void
        init(_ title: String, _ pick: @escaping () -> Void) {
            self.pick = pick
            super.init(title: title, action: #selector(run), keyEquivalent: "")
            target = self
        }
        required init(coder: NSCoder) { fatalError("not in a nib") }
        @objc private func run() { pick() }
    }

    static func build(_ state: AppState, settings: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        for group in choices(state) where !group.isEmpty {
            for c in group {
                let item = Item(c.title, c.pick)
                item.state = c.chosen ? .on : .off
                item.image = MainActor.assumeIsolated {  // menus open on the main thread
                    let picture = ImageRenderer(content: ModelIcon(mark: c.mark, size: 16))
                    picture.scale = 2
                    return picture.nsImage
                }
                item.image?.isTemplate = c.mark == .chatgpt || c.mark == .local  // drawn in the menu's own text colour
                menu.addItem(item)
            }
            if group.contains(where: { $0.mark == .chatgpt }) {
                let models = chatgptModels(state)
                if !models.isEmpty {
                    let picked = models.first(where: \.chosen)
                    let entry = NSMenuItem(title: sfText("ChatGPT models") + (picked.map { " · " + $0.title } ?? ""), action: nil, keyEquivalent: "")
                    entry.state = picked == nil ? .off : .on
                    entry.submenu = NSMenu()
                    for m in models {
                        let item = Item(m.title, m.pick)
                        item.state = m.chosen ? .on : .off
                        entry.submenu?.addItem(item)
                    }
                    menu.addItem(entry)
                }
            }
            menu.addItem(.separator())
        }
        if state.chatgptSignIn.canSignIn {
            menu.addItem(Item(sfText("Continue with ChatGPT")) { state.signInToChatGPT() })
        } else if !state.claudeWidget, state.useChatGPTPlan {
            menu.addItem(Item(sfText("Using ChatGPT plan") + " · " + sfText("Manage usage")) { NSWorkspace.shared.open(ChatGPTPlan.usagePage) })
        }
        menu.addItem(Item(sfText("More models…"), settings))
        return menu
    }

    /// Finds a local model and the ChatGPT sign-in for the next time the menu opens.
    static func refresh(_ state: AppState) {
        if state.chatgptSignIn.usable { state.refreshChatGPTModels() }
        else if state.chatgptSigningIn == .idle { state.checkChatGPTPlan { [weak state] in if state?.chatgptSignIn.usable == true { state?.refreshChatGPTModels() } } }
        AppState.pulledOllamaModels(baseURL: state.localBaseURL) { pulled in
            DispatchQueue.main.async { (state.localModel, state.localModels) = (ModelChoice.visionModel(pulled), ModelChoice.visionModels(pulled)) }
        }
    }
}
