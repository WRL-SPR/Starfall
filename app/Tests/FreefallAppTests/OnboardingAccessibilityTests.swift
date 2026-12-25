import AppKit
import FreefallClient
import FreefallCore
import SwiftUI
import Testing
@testable import FreefallApp

// MARK: - Contrast (WCAG 2.1 AA)

@Test func onboardingTextMeetsAAContrastInLightAndDark() {
    #expect(abs(OB.contrast(0x000000, 0xFFFFFF) - 21) < 0.01)
    for p in OB.textPairs {
        let light = OB.contrast(p.text.light, p.on.light)
        let dark = OB.contrast(p.text.dark, p.on.dark)
        #expect(light >= 4.5, "\(p.name), light: \(light)")
        #expect(dark >= 4.5, "\(p.name), dark: \(dark)")
    }
}

@Test func heroTextAndControlsStandOut() {
    // The quiet step names on the blue field, the faintest text of the window.
    func mix(_ bg: UInt32) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { out, shift in
            let b = Double((bg >> UInt32(shift)) & 0xFF)
            return out | UInt32(b + (255 - b) * OB.fieldQuiet) << UInt32(shift)
        }
    }
    for field in [OB.fieldHex.light, OB.fieldHex.dark] { #expect(OB.contrast(mix(field), field) >= 4.5) }
    // Buttons and selected borders against the page: 3:1 for non-text (WCAG 1.4.11).
    #expect(OB.contrast(OB.actionHex.light, OB.surfaceHex.light) >= 3)
    #expect(OB.contrast(OB.actionHex.dark, OB.surfaceHex.dark) >= 3)
    #expect(OB.contrast(OB.okHex.light, OB.cardHex.light) >= 3)
    #expect(OB.contrast(OB.okHex.dark, OB.cardHex.dark) >= 3)
}

// MARK: - VoiceOver labels on every screen
//
// SwiftUI builds its AppKit accessibility tree only for a connected
// accessibility client, so a test process sees an empty tree. Instead every
// onboarding control sets its label and hint through `obControl` (and every
// heading or status through `obLabel`), which records what it set while the
// real view body runs. Each screen is rendered once and the record checked.

@MainActor
func onboardingState() -> AppState {
    KeychainStore.service = "ai.freefall.onboarding-tests"  // never the real keys
    let suite = "ai.freefall.app.onboarding-tests"
    let store = UserDefaults(suiteName: suite)!  // never the real settings
    store.removePersistentDomain(forName: suite)
    let s = AppState(store: store)
    s.keyIsSaved = { _ in false }
    s.chatgptSignIn = .chatgpt  // no `codex` process in tests
    s.agentAccounts = [.codex: .signedIn, .claude: .missing, .antigravity: .missing]  // no CLI runs in tests
    s.speechModel = ""
    s.claudeWidget = false
    s.provider = "OpenAI"
    s.model = "gpt-6-luna"
    s.captureMode = .screen
    s.voiceOn = true
    s.consent = Disclosure.Consent(accepted: Set(s.recipients(includeLive: false)))
    return s
}

/// Renders one screen and returns what it gave VoiceOver. Yields the main
/// actor first, so tests in other suites waiting on the main queue keep running.
@MainActor
func spoken(_ step: OnboardingStep, _ state: AppState, manualOpen: Bool? = nil) async -> [OBAccessibilityLog.Entry] {
    try? await Task.sleep(nanoseconds: 2_000_000)
    _ = NSApplication.shared
    OBAccessibilityLog.entries = []
    OBAccessibilityLog.recording = true
    defer { OBAccessibilityLog.recording = false }
    var install = SpeechInstall()  // no brain is asked in tests
    for m in LocalSpeechModel.all { install.status(line: "\(m.id) missing") }
    let r = ImageRenderer(content: OnboardingView(state: state, flow: .walked(to: step), previewGrants: [true, false, false],
                                                  speechPreview: install, manualOpen: manualOpen)
        .environment(\.onboardingStatic, true))
    r.scale = 0.25  // only the view bodies matter here, not the pixels
    let image = r.cgImage
    #expect(image != nil, "\(step.name): did not render")
    return OBAccessibilityLog.entries
}

/// What each screen must give VoiceOver, controls and text.
let expectedLabels: [OnboardingStep: [String]] = [
    .agent: ["Step 1 of 5: Assistant", "Choose the AI Starfall uses", "ChatGPT: Use", "Claude: Set it up",
             "Local model (Ollama): Set it up", "Other ways", "Skip", "Continue"],
    .share: ["Step 2 of 5: What is sent", "What is sent, and to whom", "Starfall sends your screen",
             "Share: Whole screen", "Share: Private mode: one app", "Back", "Agree and continue"],
    .permissions: ["Step 3 of 5: Permissions", "Starfall needs three permissions", "\(ControlPermission.name()): ", "Screen Recording: ",
                   "Microphone: ", "Back", "Continue"],
    .voice: ["Step 4 of 5: Voice", "Talking to Starfall", "to talk, press it again to stop", "Speech to text", "Download Parakeet v3",
             "Cloud speech to text", "Also speak replies", "Reply voice: On this Mac", "Reply voice: OpenAI",
             "Play a test reply", "Skip", "Continue"],
    .practice: ["Step 5 of 5: Practice", "Setup is done", "Show me", "Practice: ", "on your screen", "Mode: Acts for you",
                "Mode: Points, you click", "Press Escape twice to stop everything", "asks first", "opens Starfall from any app",
                "Open Starfall at login", "Remember my recent tasks", "Back", "Done"],
]

@MainActor
@Test func everyOnboardingScreenGivesVoiceOverLabelsAndHints() async {
    let state = onboardingState()
    for step in OnboardingStep.allCases {
        let entries = await spoken(step, state)
        let labels = entries.map(\.label)
        #expect(entries.contains { $0.control }, "\(step.name): no controls")
        for want in expectedLabels[step] ?? [] {
            #expect(labels.contains { $0.contains(want) }, "\(step.name): nothing labelled \"\(want)\"")
        }
        for e in entries {
            #expect(!e.label.isEmpty, "\(step.name): an element with no label")
            if e.control { #expect(!(e.hint ?? "").isEmpty, "\(step.name): \"\(e.label)\" has no hint") }
        }
    }
}

@MainActor
@Test func skipIsNeverOfferedOnTheDisclosureOrPermissions() async {
    let state = onboardingState()
    for step in OnboardingStep.allCases {
        let offersSkip = await spoken(step, state).contains { $0.control && $0.label == "Skip" }
        #expect(offersSkip == OnboardingFlow.walked(to: step).canSkip, "\(step.name)")
        if step == .share || step == .permissions { #expect(!offersSkip, "\(step.name) offers Skip") }
    }
}

@MainActor
@Test func theDisclosureShownIsTheDisclosureTextWordForWord() async {
    let state = onboardingState()
    let entries = await spoken(.share, state)
    #expect(entries.contains { $0.label == state.disclosureText })
}

@MainActor
@Test func theFirstPageOffersPlansFirstAndSetsUpWhatIsMissing() async {
    let state = onboardingState()
    var labels = await spoken(.agent, state).map(\.label)
    #expect(labels.contains("ChatGPT: Use") && labels.contains("Other ways"))
    #expect(!labels.contains("OpenAI API key"), "folded while no key is in use")
    // A Claude plan is used through Claude Code, with no key.
    state.agentAccounts[.claude] = .signedIn
    labels = await spoken(.agent, state).map(\.label)
    #expect(labels.contains("Claude: Use"))
    ModelSettings.use(.claude, state)
    defer { state.claudeWidget = false }
    labels = await spoken(.agent, state).map(\.label)
    #expect(labels.contains("Claude: In use") && labels.contains("ChatGPT: Use"))
    #expect(state.disclosureText.contains("Anthropic"), "who gets the screen is named before the user agrees")
}
