import AppKit
import FreefallClient
import FreefallCore
import SwiftUI

/// First run: three steps (Assistant, Permissions, Voice), then an optional
/// practice run. FreefallCore `OnboardingFlow` holds the order and the gates.
/// The window is a flat blue field with a meteor that falls one step at a
/// time, and a plain page beside it. Hidden title bar. The agent page and the voice page live in
/// OnboardingAgentStep.swift and OnboardingVoiceStep.swift.
///
/// Gates kept from before: nothing is captured or sent before the disclosure
/// is accepted for everyone who would receive data (`AppState.connect()`
/// still refuses on its own), Skip never passes the disclosure or the
/// permissions page, and the only thing that can send (a dry run on your own
/// screen) needs the consent at that moment. A first run that is closed or
/// relaunched resumes on the page it left (`OnboardingFlow.resume`).
struct OnboardingView: View {
    @ObservedObject var state: AppState
    @StateObject var perms = PermissionsModel()
    @StateObject var mic = MicrophonePermission()
    @StateObject var speech: SpeechModels
    @ViewState var flow: OnboardingFlow
    @ViewState var keyDraft = KeychainDraft()
    @ViewState var keyCheck: KeyCheckPhase = .idle
    @ViewState var manualOpen: Bool?
    /// The assistant whose setup is open on the first page.
    @ViewState var opened: ModelSettings.AI?
    @ViewState var moreSpeech = false
    @ViewState var apps: [String] = []
    @ViewState var guide: GuidePhase
    @ViewState var guideTask: Task<Void, Never>?
    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.onboardingStatic) var isStatic
    @ScaledMetric(relativeTo: .largeTitle) var titleSize: CGFloat = 22
    @ScaledMetric(relativeTo: .title3) var subtitleSize: CGFloat = 13
    /// Screenshots only: Accessibility, Screen Recording, Microphone as shown.
    var previewGrants: [Bool]?
    var finish: () -> Void

    static let size = CGSize(width: 780, height: 600)
    /// The practice stage's height (PracticeStage coordinates).
    static let practiceHeight: CGFloat = 134

    init(state: AppState, flow: OnboardingFlow = OnboardingFlow(), guide: GuidePhase = .idle,
         previewGrants: [Bool]? = nil, speechPreview: SpeechInstall? = nil, keyCheck: KeyCheckPhase = .idle,
         manualOpen: Bool? = nil, finish: @escaping () -> Void = {}) {
        self.state = state
        _flow = State(initialValue: flow)
        _guide = State(initialValue: guide)
        _speech = StateObject(wrappedValue: SpeechModels(preview: speechPreview))
        _keyCheck = State(initialValue: keyCheck)
        _manualOpen = State(initialValue: manualOpen)
        self.previewGrants = previewGrants
        self.finish = finish
    }

    var facts: OnboardingFlow.Facts {
        OnboardingFlow.Facts(consentCovered: state.disclosureAccepted, permissionsGranted: grantedCount == 3)
    }

    var body: some View {
        HStack(spacing: 0) {
            FallingSteps(step: flow.step).accessibilityElement(children: .ignore).obLabel(progressLabel)
            stepPage
                .id(flow.step)
                .transition(.opacity)
                .background(OB.surface)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .ignoresSafeArea()
        .onAppear {
            perms.poll()
            mic.refresh()
            apps = SettingsView.appChoices(state.privateApp)
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
            if !isStatic { remember(flow.step) }
        }
        .onDisappear {
            perms.stopPolling()
            guideTask?.cancel()
            state.testVoice?.stop()
        }
        .onChange(of: flow.step) { _, step in if !isStatic { remember(step) } }
        // Back from System Settings: pick up a switch turned on there.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            mic.refresh()
            perms.refresh()
        }
    }

    /// A first run resumes here after a relaunch (Run onboarding again starts over).
    func remember(_ step: OnboardingStep) {
        if !state.onboarded { state.onboardingResumeStep = step.key }
    }

    var pageAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.5, dampingFraction: 0.88)
    }

    // MARK: - Moves

    func move(_ change: (inout OnboardingFlow) -> Bool) {
        var f = flow
        guard change(&f) else { return }
        if f.finished { complete(); return }
        withAnimation(pageAnimation) { flow = f }
    }

    func primary() {
        if flow.step == .share { state.acceptDisclosure() }
        move { $0.next(facts) }
    }

    func complete() {
        guideTask?.cancel()
        state.testVoice?.stop()
        state.onboarded = true
        state.onboardingResumeStep = nil
        finish()
    }

    var primaryTitle: String {
        switch flow.step {
        case .share: return "Agree and continue"
        case .practice: return "Done"
        default: return "Continue"
        }
    }

    var primaryEnabled: Bool {
        switch flow.step {
        case .share: return !(state.captureMode == .app && state.sharedApp == nil)
        case .practice: return flow.canFinish(facts)
        default: return true
        }
    }

    var primaryHint: String {
        switch flow.step {
        case .share: return "Agrees to what is sent and to whom, then goes on. Nothing is sent before this."
        case .practice: return "Finishes setup. You can change all of this in Settings."
        case .permissions: return "Goes to Voice"
        default:
            var f = flow
            return f.next(facts) ? String(format: sfText("Goes to %@"), sfText(f.step.name)) : "Goes to the next step"
        }
    }

    // MARK: - Layout

    var stepPage: some View {
        VStack(spacing: 0) {
            scrolling {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    stepBody.padding(.top, 20)
                }
                .padding(.horizontal, 36)
                .padding(.top, 40)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer.padding(.horizontal, 36).padding(.top, 10).padding(.bottom, 22)
        }
    }

    /// A ScrollView in the app (large text never clips); plain in the PNG
    /// renderer, which cannot draw AppKit-backed views.
    @ViewBuilder func scrolling<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        if isStatic {
            content().frame(minHeight: 0, maxHeight: .infinity, alignment: .top).clipped()
        } else {
            ScrollView { content() }.frame(maxHeight: .infinity)
        }
    }

    var progressLabel: String {
        let all = OnboardingStep.allCases
        return String(format: sfText("Step %d of %d: %@"), all.firstIndex(of: flow.step)! + 1, all.count, sfText(flow.step.name))
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sfText(copy.title))
                .font(.system(size: titleSize, weight: .semibold))
                .foregroundStyle(OB.ink)
                .fixedSize(horizontal: false, vertical: true)
                .obLabel(copy.title)
                .accessibilityAddTraits(.isHeader)
            if !copy.subtitle.isEmpty {
                Text(sfText(copy.subtitle))
                    .font(.system(size: subtitleSize))
                    .foregroundStyle(OB.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var footer: some View {
        HStack(spacing: 14) {
            if flow.canGoBack {
                Button { move { $0.back() } } label: {
                    Label(sfText("Back"), systemImage: "chevron.left").labelStyle(.titleAndIcon)
                }
                .buttonStyle(OBTextButton())
                .keyboardShortcut(.cancelAction)
                .obControl("Back", hint: "Goes to the previous step. Esc also goes back.")
            }
            Spacer()
            if let note = footerNote {
                Text(note).font(.system(.callout, weight: .medium)).foregroundStyle(OB.ink2)
            }
            if flow.canSkip {
                Button(sfText("Skip")) { move { $0.skip(facts) } }
                    .buttonStyle(OBTextButton())
                    .obControl("Skip", hint: skipHint)
            }
            Button(sfText(primaryTitle)) { primary() }
                .buttonStyle(OBPrimaryButton())
                .keyboardShortcut(.defaultAction)
                .disabled(!primaryEnabled)
                .obControl(primaryTitle, hint: primaryHint)
        }
    }

    var skipHint: String {
        if let target = flow.skipTarget(facts) { return String(format: sfText("Keeps the defaults and goes to %@"), sfText(target.name)) }
        return "Keeps the defaults and finishes setup"
    }

    var footerNote: String? {
        switch flow.step {
        case .permissions: return String(format: sfText("%d of 3 allowed"), grantedCount)
        case .practice where !flow.canFinish(facts): return sfText("Agree to what is sent first")
        default: return nil
        }
    }

    // MARK: - Copy

    struct Copy { let title, subtitle: String }

    var copy: Copy {
        switch flow.step {
        case .agent: return Copy(title: "Choose the AI Starfall uses", subtitle: "You can change it later in Settings.")
        case .share: return Copy(title: "What is sent, and to whom", subtitle: "Nothing is sent until you agree.")
        case .permissions:
            return grantedCount == 3
                ? Copy(title: "All three permissions are on", subtitle: "")
                : Copy(title: "Starfall needs three permissions", subtitle: "")
        case .voice: return Copy(title: "Talking to Starfall", subtitle: "")
        case .practice: return Copy(title: "Setup is done", subtitle: "")
        }
    }

    @ViewBuilder var stepBody: some View {
        switch flow.step {
        case .agent: agentStep
        case .share: shareStep
        case .permissions: permissionsStep
        case .voice: voiceStep
        case .practice: practiceStep
        }
    }

    // MARK: - 1b. What is sent

    @ViewBuilder var shareStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            // The disclosure itself, word for word (Disclosure.firstRun).
            Text(state.disclosureText)
                .font(.system(size: 15)).lineSpacing(4).foregroundStyle(OB.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .obLabel(state.disclosureText)
            Text(sfText(Disclosure.onDeviceSpeech))
                .font(.callout).foregroundStyle(OB.ink2)
                .fixedSize(horizontal: false, vertical: true)
            if let new = state.disclosureNewLine {
                Label(sfMessage(new), systemImage: "exclamationmark.circle.fill")
                    .font(.system(.body, weight: .semibold)).foregroundStyle(OB.ink)
            }
            HStack(spacing: 12) {
                Text(sfText("Share")).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
                OBSegments(label: "Share", options: [(CaptureMode.screen, "Whole screen"), (CaptureMode.app, "Private mode: one app")],
                           selection: $state.captureMode)
            }
            if state.captureMode == .app {
                privateAppRow
                Text(sfMessage(state.sendingText) + ".").font(.callout).foregroundStyle(OB.ink2)
            } else {
                Text(sfText(Disclosure.privateModeHint) + " " + sfText("Turn it on here or later in Settings > Privacy."))
                    .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var privateAppRow: some View {
        HStack(spacing: 10) {
            Text(sfText("App to share")).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
            Group {
                if isStatic {
                    OBFieldLook(text: state.privateApp.isEmpty ? sfText("Pick an app") : state.privateApp, placeholder: state.privateApp.isEmpty,
                                menu: true).frame(width: 220)
                } else {
                    Picker(sfText("App to share"), selection: $state.privateApp) {
                        Text(sfText("Pick an app")).tag("")
                        ForEach(apps, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden().frame(width: 220)
                }
            }
            .obControl("App to share in Private mode", hint: "Only this app's windows are sent. The rest is blacked out.")
        }
    }

    // MARK: - 2. Permissions

    var axGranted: Bool { previewGrants?[0] ?? perms.accessibility }
    var screenGranted: Bool { previewGrants?[1] ?? perms.screen }
    var micGranted: Bool { previewGrants?[2] ?? (mic.status == .authorized) }
    var grants: [Bool] { [axGranted, screenGranted, micGranted] }
    var grantedCount: Int { grants.filter { $0 }.count }

    struct PermissionInfo {
        let name, why, pane: String
    }

    static let permissionInfo = [
        PermissionInfo(name: ControlPermission.name(),
                       why: "Press buttons and type for you.", pane: "Privacy_Accessibility"),
        PermissionInfo(name: "Screen Recording",
                       why: "See your screen, so it knows where to click.", pane: "Privacy_ScreenCapture"),
        PermissionInfo(name: "Microphone",
                       why: "Hear you when you talk to it.", pane: "Privacy_Microphone"),
    ]

    @ViewBuilder var permissionsStep: some View {
        let focus = PermissionFocus.rows(grants)
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                if i > 0 { OBLine() }
                if focus[i] == .done {
                    permissionDone(Self.permissionInfo[i])
                } else {
                    permissionRow(i, current: focus[i] == .current)
                }
            }
        }
        if grantedCount < 3 {
            Text(sfText("Not now? Continue, and turn them on later in Settings > Privacy. If macOS asks to quit and reopen, setup comes back here."))
                .font(.callout).foregroundStyle(OB.ink2).padding(.top, 16).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// An allowed permission, folded to one line.
    func permissionDone(_ p: PermissionInfo) -> some View {
        HStack {
            Text(sfText(p.name)).font(.system(.body, weight: .medium)).foregroundStyle(OB.ink)
            Spacer()
            OBStatusTag(on: true, onText: "Allowed")
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .ignore)
        .obLabel("\(sfText(p.name)): " + sfText("Allowed"))
    }

    func permissionRow(_ i: Int, current: Bool) -> some View {
        let p = Self.permissionInfo[i]
        let isMic = i == 2
        let button = isMic && mic.status == .notDetermined ? "Allow" : "Open Settings"
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(sfText(p.name)).font(.system(.body, weight: .medium)).foregroundStyle(OB.ink)
                Text(sfText(p.why)).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                if isMic, let note = micNote { Text(sfText(note)).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink) }
                if i == 0, let note = ControlPermission.note() {
                    Text(sfText(note)).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button(sfText(button)) {
                if isMic {
                    Task { await mic.resolve { PermissionsModel.open(p.pane) } }
                } else {
                    PermissionsModel.open(p.pane)
                }
            }
            .buttonStyle(current ? AnyButtonStyle(OBPrimaryButton()) : AnyButtonStyle(OBSecondaryButton()))
            .disabled(isMic && mic.requesting)
            .obControl("\(sfText(p.name)): " + sfText(button),
                       hint: button == "Allow" ? "macOS asks you once" : "Opens this page in System Settings. Turn on Starfall there.")
        }
        .padding(.vertical, 14)
    }

    var micNote: String? {
        switch mic.status {
        case .denied: return "Turn on Starfall in Privacy & Security > Microphone."
        case .restricted: return "Your Mac restricts microphone access."
        default: return nil
        }
    }

    // MARK: - Practice (optional)

    @ViewBuilder var practiceStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            PracticeStage(phase: guide).accessibilityHidden(true)
            HStack(spacing: 12) {
                Button { runGuide() } label: {
                    Label(sfText(guide == .idle ? "Show me" : "Run again"), systemImage: "play.fill").labelStyle(.titleAndIcon)
                }
                .buttonStyle(OBSecondaryButton())
                .disabled(guide.running)
                .obControl(guide == .idle ? "Show me" : "Run again",
                           hint: "Starfall searches a practice directory in the picture above. Nothing on your Mac is touched.")
                Text(sfText(guide.caption)).font(.system(.body, weight: .medium)).foregroundStyle(OB.ink2)
                    .obLabel(sfText("Practice") + ": " + sfText(guide.caption))
            }
            HStack(spacing: 10) {
                Button(sfText(hasKey ? "Or try a dry run on your own screen" : "Or try \u{201C}scroll down\u{201D} on your screen")) {
                    hasKey ? state.runDemo() : state.runInstantDemo()
                }
                .buttonStyle(OBTextButton(accent: true))
                .disabled(!flow.maySend(facts) || state.demo == .running)
                .obControl(hasKey ? "Try a dry run on your own screen" : "Try \(AppState.instantDemoText) on your screen",
                           hint: "Dry run: Starfall looks and plans on your real screen, and clicks nothing. Uses the model you picked.")
                if let line = demoLine { Text(line).font(.callout).foregroundStyle(OB.ink2).lineLimit(2) }
            }
            HStack(spacing: 12) {
                Text(sfText("Mode")).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
                OBSegments(label: "Mode", options: [(InputMode.background, "Acts for you"),
                                                    (.guide, "Points, you click")],
                           selection: $state.mode)
            }
            VStack(alignment: .leading, spacing: 6) {
                safetyRow(text: "Press Esc twice to stop everything, any time.",
                          spoken: "Press Escape twice to stop everything, any time.")
                safetyRow(text: state.claudeWidget || state.useChatGPTPlan
                            ? "It acts without asking, also when it sends or deletes. Payments and passwords are left to you."
                            : state.confirmRisky
                            ? "It asks first before sends, deletes, purchases, payments and passwords."
                            : "Asking first is off. Turn it on in Settings > Safety.")
            }
            VStack(spacing: 10) {
                OBSwitch(title: "Open Starfall at login", detail: launchNote,
                         isOn: Binding(get: { launchAtLogin }, set: { on in
                             state.loginItem.set(on)
                             launchAtLogin = state.loginItem.isOn
                             launchNote = state.loginItem.note
                         }), hint: "Starts Starfall when you log in")
                OBSwitch(title: "Remember my recent tasks", detail: "Kept on this Mac. A short summary goes with each request.",
                         isOn: $state.companion.memoryEnabled, hint: "Memory of your recent tasks and stated preferences")
            }
            openLine
        }
    }

    func safetyRow(text: String, spoken: String? = nil) -> some View {
        Text(sfText(text)).font(.body).foregroundStyle(OB.ink)
            .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .obLabel(spoken ?? text)
    }

    /// How to open the command box later, also when the menu-bar icon hides behind the notch.
    /// Only a shortcut that works on this Mac is offered; a clash is said plainly.
    var openLine: some View {
        let open = state.workingOpenShortcut
        let fallback = "Open Starfall any time from its menu-bar icon, or open the app again from Finder."
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if let open { OBKeycap(text: open.display, small: true) }
                Text(sfText(open == nil ? fallback : "opens Starfall from any app, even when its menu-bar icon is hidden."))
                    .font(.body).foregroundStyle(OB.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = state.openShortcutNote {
                Label(sfMessage(note), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(OB.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .obLabel((open.map { $0.words + ": " + sfText("opens Starfall from any app, even when its menu-bar icon is hidden.") }
                  ?? sfText(fallback)) + (state.openShortcutNote.map { " " + sfMessage($0) } ?? ""))
    }

    var demoLine: String? {
        switch state.demo {
        case .idle: return nil
        case .running: return state.brainNote.map { sfMessage($0) } ?? sfText("Planning on your screen")
        case .done(let n, _): return state.demoInstant ? sfText("Ran instantly. Dry run, nothing moved.") : String(format: sfText("Steps planned: %d. Nothing was clicked."), n)
        case .failed(let why): return sfMessage(why)
        }
    }

    func runGuide() {
        guideTask?.cancel()
        guideTask = Task { @MainActor in
            for phase in GuidePhase.script {
                withAnimation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.8)) { guide = phase }
                AccessibilityNotification.Announcement(sfText(phase.caption)).post()
                do { try await Task.sleep(for: .milliseconds(reduceMotion ? 700 : 1100)) } catch { return }
            }
            if state.voiceOn { state.playTestReply("Found one result: Jev Lindqvist.") }
        }
    }

}

/// A button style chosen at run time (the current permission is the primary one).
struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

// MARK: - The practice run

/// The scripted first try: Background mode on a practice directory drawn in
/// the window. No model, no capture, no event is posted.
enum GuidePhase: Int, CaseIterable {
    case idle, asked, clickField, typing, pressSearch, done

    static let script: [GuidePhase] = [.asked, .clickField, .typing, .pressSearch, .done]

    var running: Bool { self != .idle && self != .done }

    var caption: String {
        switch self {
        case .idle: return "Watch it search a practice app."
        case .asked: return "You said: search the directory for Jev."
        case .clickField: return "Clicking the search field"
        case .typing: return "Typing Jev"
        case .pressSearch: return "Pressing Search"
        case .done: return "Done. Your pointer never moved."
        }
    }
}

// MARK: - Environment

private struct OnboardingStaticKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True while rendering onboarding to PNG: AppKit-backed controls are
    /// drawn as lookalikes, which ImageRenderer can draw.
    var onboardingStatic: Bool {
        get { self[OnboardingStaticKey.self] }
        set { self[OnboardingStaticKey.self] = newValue }
    }
}

/// A text field or menu drawn in SwiftUI (PNG renderer only).
struct OBFieldLook: View {
    let text: String
    var placeholder = false
    var mono = false
    var menu = false
    var body: some View {
        HStack {
            Text(text).font(mono ? .system(.body, design: .monospaced) : .body)
                .foregroundStyle(placeholder ? OB.ink2 : OB.ink).lineLimit(1)
            Spacer(minLength: 4)
            if menu { Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(OB.ink2) }
        }
        .padding(.horizontal, 8).frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 6).fill(OB.surface))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(OB.line, lineWidth: 1))
    }
}
