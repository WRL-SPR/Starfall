import FreefallClient
import FreefallCore
import SwiftUI

/// Settings: 700 x 520, sidebar + grouped forms.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general = "General", voice = "Voice", models = "Models", safety = "Safety", shortcuts = "Shortcuts", privacy = "Privacy", about = "About"
        var id: String { rawValue }
        var icon: (String, Color) {
            switch self {
            case .general: return ("gearshape.fill", .gray)
            case .voice: return ("mic.fill", P.canopy)
            case .models: return ("cpu", P.sky)
            case .safety: return ("shield.fill", P.hold)
            case .shortcuts: return ("command", .gray)
            case .privacy: return ("lock.fill", P.landed)
            case .about: return ("info", .gray)
            }
        }
    }

    @ObservedObject var state: AppState
    @ViewState var pane: Pane? = .general
    @StateObject var mic = MicrophonePermission()
    @StateObject var appNotes = AppNotesModel()
    @ViewState var reportNote: String?
    @ViewState var noteApp = ""
    @ViewState var noteText = ""
    /// The app whose notes Remove is about to delete (asks first).
    @ViewState var removeNotesApp: String?

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { p in
                Label {
                    Text(sfText(p.rawValue)).font(T.body)
                } icon: {
                    Image(systemName: p.icon.0).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5).fill(p.icon.1.opacity(0.85)))
                }
                .tag(p)
            }
            .navigationSplitViewColumnWidth(170)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: general
                case .models: models
                case .safety: safety
                case .privacy: privacy
                case .shortcuts: shortcuts
                case .voice: voice
                case .about: about
                }
            }
            .formStyle(.grouped)
            .toggleStyle(CanopySwitch())
            .safeAreaInset(edge: .top, spacing: 0) {
                Text(sfText((pane ?? .general).rawValue)).font(T.title).foregroundStyle(P.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 14)
            }
        }
        .tint(P.canopy)
        .frame(width: 700, height: 520)
    }

    var general: some View {
        Form {
            Section {
                Picker(sfText("Interface language"), selection: $state.interfaceLanguage) {
                    Text(sfText("Follow system")).tag(InterfaceLanguage.system)
                    Text(verbatim: "한국어").tag(InterfaceLanguage.ko)
                    Text(verbatim: "English").tag(InterfaceLanguage.en)
                }
            }
            Section(header: FormHeader(sfText("Behaviour"))) {
                LabeledContent(sfText("Input mode")) {
                    ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent).frame(width: 320)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(sfText("Speed")).accessibilityHidden(true)
                        Spacer()
                        Text(sfText("Careful")).font(T.caption).foregroundStyle(P.ink2)
                        Slider(value: $state.speed, in: 0...1, step: 0.5).labelsHidden().frame(width: 150)
                            .accessibilityLabel(sfText("Speed"))
                        Text(sfText("Fast")).font(T.caption).foregroundStyle(P.ink2)
                    }
                    Text(sfText("Careful waits for the screen to settle after every step.")).font(T.callout).foregroundStyle(P.ink2)
                }
                Toggle(sfText("Show widget when idle"), isOn: $state.showWidget)
                Picker(sfText("Widget position"), selection: $state.widgetDock) {
                    ForEach(WidgetDock.allCases, id: \.self) { position in
                        Text(sfText(position.rawValue)).tag(position)
                    }
                }
                Toggle(sfText("Show Starfall pointer at action location"), isOn: $state.showBuddy)
                Picker(sfText("Pointer speed"), selection: $state.cursorSpeed) {
                    Text(sfText("Slow")).tag(Theme.Buddy.Speed.slow)
                    Text(sfText("Normal")).tag(Theme.Buddy.Speed.normal)
                    Text(sfText("Fast")).tag(Theme.Buddy.Speed.fast)
                }
                .pickerStyle(.segmented)
            }
            Section(header: FormHeader(sfText("Drawing on screen"))) {
                Toggle(isOn: $state.drawingOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sfText("Let Starfall draw on my screen"))
                        Text(sfText("Boxes, arrows, numbered steps, notes and written answers. Esc clears them; click one to dismiss it."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Toggle(isOn: $state.drawingsVisible) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sfText("Let the model see its drawings"))
                        Text(sfText("Screenshots then include the drawings, so the model can check where it drew. Private mode never includes them."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            startupSection
        }
    }

    /// The user's own requests with a ChatGPT or Claude plan never ask; Live and
    /// other clients still do (the brain's `never_asks`).
    var neverAsks: Bool { state.claudeWidget || state.useChatGPTPlan }

    var safety: some View {
        Form {
            Section(header: FormHeader(sfText("Asking first"))) { askingRows }
            Section(header: FormHeader(sfText("Mouse and keyboard"))) { controlRows }
        }
    }

    @ViewBuilder var askingRows: some View {
        Toggle(isOn: $state.confirmRisky) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sfText("Ask before sending, deleting, paying or entering a password"))
                Text(sfText(neverAsks
                    ? "Requests with your ChatGPT or Claude plan never ask, and payments, signatures and passwords are left to you. This is for Live and requests from other apps."
                    : "Off: Starfall asks only before quitting an app or closing a window or tab.")).font(T.callout).foregroundStyle(P.ink2)
            }
        }
        Stepper(value: $state.countdown, in: 1...10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text(sfText("Countdown")); Spacer(); Text(String(format: sfText("%d s"), state.countdown)).font(T.mono.monospacedDigit()).foregroundStyle(P.ink2) }
                Text(sfText("How long a confirmation waits. If you don't choose Now, Starfall does not do it.")).font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    @ViewBuilder var controlRows: some View {
        Toggle(isOn: $state.driveConsent) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sfText("Allow Drive mode"))
                Text(sfText("Drive uses your real mouse and keyboard. Press Esc twice to stop.")).font(T.callout).foregroundStyle(P.ink2)
            }
        }
        LabeledContent(sfText("Stop")) { Text(sfText("Esc twice, always on")).foregroundStyle(P.ink2) }
        VStack(alignment: .leading, spacing: 4) {
            Picker(sfText("Pointer tolerance"), selection: $state.pointerTolerance) {
                ForEach(PointerTolerance.allCases, id: \.self) { Text(sfText($0.title)).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(sfText(state.pointerTolerance.note) + " " + sfText("Used in Drive and Dry-run.")).font(T.callout).foregroundStyle(P.ink2)
        }
    }

    /// Where the brain is, for whoever runs their own.
    @ViewBuilder var engineRows: some View {
        LabeledContent(sfText("Address")) {
            HStack(spacing: 8) {
                statusDot
                TextField("", text: $state.brainURL).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 240)
                    .accessibilityLabel(sfText("Address"))
                if case .unreachable = state.status { Button(sfText("Retry")) { state.connect() } }
            }
        }
        if let note = state.brainNote {
            Text(sfMessage(note)).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
        }
        Toggle(isOn: $state.autoStartBrain) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sfText("Start the brain automatically"))
                Text(sfText("When none is running on this Mac, Starfall starts its own.")).font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    var statusDot: some View {
        let (text, color): (String, Color) = {
            switch state.status {
            case .connected: return (sfText("Connected"), P.landed)
            case .connecting: return (sfText("Connecting"), P.hold)
            case .unreachable: return (sfText("Not reachable"), P.cutaway)
            case .off: return (sfText("Not connected"), P.ink2)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(T.caption).foregroundStyle(P.ink2)
        }
    }

    @ViewState var keyDraft = KeychainDraft()
    @ViewState var keyAccount = "OPENAI_API_KEY"

    var models: some View {
        Form {
            if case .unreachable = state.status {
                Section {
                    LabeledContent(sfText("Brain")) {
                        HStack(spacing: 8) { statusDot; Button(sfText("Retry")) { state.connect() } }
                    }
                    if let note = state.brainNote { Text(sfMessage(note)).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled) }
                }
            }
            ModelSettings(state: state)
            Section {
                DisclosureGroup(sfText("Saved API keys")) { savedKeys }
                DisclosureGroup(sfText("Brain")) { engineRows }
            }
        }
    }

    /// Every key, also one kept for voice only.
    @ViewBuilder var savedKeys: some View {
        Picker(sfText("Key"), selection: $keyAccount) {
            ForEach(BrainLaunch.keyAccounts, id: \.self) { Text($0).font(T.mono) }
        }
        .onChange(of: keyAccount) { _, _ in
            keyDraft = KeychainDraft()
        }
        if KeychainStore.has(account: keyAccount) && !keyDraft.replacing {
            LabeledContent(sfText("Saved in Keychain")) {
                Button(sfText("Replace")) { keyDraft.beginReplacement() }
            }
        } else {
            HStack {
                SecureField(sfText("Paste the key"), text: $keyDraft.value)
                Button(sfText("Save")) {
                    if keyDraft.save(using: { KeychainStore.save($0, account: keyAccount) }) {
                        state.keySaved(account: keyAccount)
                    }
                }.disabled(!keyDraft.canSave)
            }
        }
        if keyDraft.saveFailed { Text(sfText("Could not save to Keychain. Try again.")).foregroundStyle(P.cutawayText) }
        Text(sfText("Keys stay in your login Keychain, never in files or logs. Starfall gives them only to the brain it starts on this Mac, and restarts it when you save one."))
            .font(T.callout).foregroundStyle(P.ink2)
    }

    var privacy: some View {
        Form {
            Section(header: FormHeader(sfText("What leaves your Mac"))) {
                Picker(sfText("Share"), selection: $state.captureMode) {
                    Text(sfText("Whole screen")).tag(CaptureMode.screen)
                    Text(sfText("Private mode: one app")).tag(CaptureMode.app)
                }
                if state.captureMode == .app {
                    Picker(sfText("App to share"), selection: $state.privateApp) {
                        Text(sfText("Pick an app")).tag("")
                        ForEach(Self.appChoices(state.privateApp), id: \.self) { Text($0).tag($0) }
                    }
                }
                Text(sfMessage(state.sendingText) + ".").font(T.callout).foregroundStyle(P.ink2)
                Text(state.captureMode == .screen
                     ? sfText("Every window on the display you are using streams to the model while Starfall runs, plus your voice and the text of the app you are using.")
                     : sfText("Only that app's windows are sent; everything else is blacked out, and Starfall reads and acts in that app only."))
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.memoryEnabled {
                    Text(sfText(state.shownRecipients.isEmpty ? Disclosure.memoryLocal : Disclosure.memorySent))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
                if appNotes.answer.enabled, !appNotes.answer.apps.isEmpty {
                    Text(sfMessage(Disclosure.appNotesLine(recipient: state.notesRecipient)))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Section(header: FormHeader(sfText("What the model sees"))) {
                Toggle(isOn: $state.letModelSeeFreefall) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sfText("Let the model see Starfall"))
                        Text(sfText("Screenshots then include Starfall's own pointer and windows.")).font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Toggle(isOn: $state.hidePasswordManagers) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sfText("Hide password managers"))
                        Text(sfText("Blacks out password apps such as 1Password, Bitwarden, KeePassXC and Passwords, and windows that ask for a password. Browser extension popups are not covered."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            memorySection
            appNotesSection
            Section(header: FormHeader(sfText("Permissions"))) {
                let granted = state.currentPermissions()
                permissionRow(sfText("Screen Recording"), granted.screenRecordingWorks) {
                    PermissionsModel.open("Privacy_ScreenCapture")
                }
                permissionRow(ControlPermission.name(), granted.accessibility) {
                    PermissionsModel.open("Privacy_Accessibility")
                }
                if let note = ControlPermission.note() {
                    Text(sfText(note)).font(T.callout).foregroundStyle(P.ink2)
                }
                if let stale = InputReadiness.staleGrantNote(granted) {
                    Text(sfMessage(stale)).font(T.callout).foregroundStyle(P.ink2)
                }
                permissionRow(sfText("Microphone"), mic.status == .authorized,
                              button: mic.status == .notDetermined ? sfText("Allow") : sfText("Open")) {
                    Task { await mic.resolve { PermissionsModel.open("Privacy_Microphone") } }
                }
                .disabled(mic.requesting)
                .onAppear { mic.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    mic.refresh()
                }
            }
        }
    }

    /// Running apps for the Private mode picker, keeping the saved one listed.
    static func appChoices(_ saved: String) -> [String] {
        var apps = AppState.shareableApps()
        if !saved.isEmpty, !apps.contains(saved) { apps.insert(saved, at: 0) }
        return apps
    }

    func permissionRow(_ name: String, _ ok: Bool, button: String = sfText("Open"), action: @escaping () -> Void) -> some View {
        LabeledContent(sfText(name)) {
            HStack {
                Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? P.landedText : P.ink2)
                Button(sfText(button), action: action).accessibilityLabel(sfText(button) + ", " + sfText(name))
            }
        }
    }

    var shortcuts: some View {
        Form {
            Section(header: FormHeader(sfText("Keys"))) {
                LabeledContent(sfText("Push to talk (hold)")) {
                    ShortcutRecorder(current: state.companion.talk, others: [state.companion.stop, state.companion.open],
                                     clearable: false) { s in
                        if let s { state.companion.talk = s }
                    }
                }
                LabeledContent(sfText("Open the command box")) {
                    ShortcutRecorder(current: state.companion.open, others: [state.companion.talk, state.companion.stop],
                                     clearable: true) { s in
                        state.companion.open = s
                    }
                }
                if let note = state.openShortcutNote { Text(sfMessage(note)).font(T.callout).foregroundStyle(P.cutawayText) }
                LabeledContent(sfText("Stop everything")) { Keycap(text: "Esc Esc") }
                LabeledContent(sfText("Also stop with")) {
                    ShortcutRecorder(current: state.companion.stop, others: [state.companion.talk, state.companion.open],
                                     clearable: true) { s in
                        state.companion.stop = s
                    }
                }
                LabeledContent(sfText("Confirm / cancel")) { HStack { Keycap(text: "Return"); Keycap(text: "Esc") } }
                if let note = state.shortcutNote { Text(sfMessage(note)).font(T.callout).foregroundStyle(P.cutawayText) }
                Text(sfText("Esc twice always stops everything and cannot be changed. Shortcuts macOS already uses (Spotlight, screenshots, app switching and others) are refused."))
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.talk != .defaultTalk {
                    Button(sfText("Restore ⌃Space")) { state.companion.talk = .defaultTalk }
                }
            }
        }
    }

    @ViewState var microphoneList: [AudioInputDevice] = []

    var voice: some View {
        Form {
            SpeechRecognitionSection(state: state)
            Section(header: FormHeader(sfText("Microphone"))) {
                Picker(sfText("Microphone"), selection: Binding(get: { state.companion.microphoneUID ?? "" },
                                                        set: { state.companion.microphoneUID = $0.isEmpty ? nil : $0 })) {
                    Text(sfText("System default")).tag("")
                    ForEach(microphoneList) { Text($0.name).tag($0.uid) }
                    if let uid = state.companion.microphoneUID, MicrophoneChoice.resolve(uid: uid, in: microphoneList) == nil {
                        Text(sfText("Not connected (system default)")).tag(uid)
                    }
                }
                Text(sfText("The microphone opens while you hold the talk keys, and stays open while Live is on. A chosen microphone that is unplugged falls back to the system default."))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader(sfText("Spoken replies"))) {
                Toggle(isOn: $state.voiceOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sfText("Speak replies"))
                        Text(sfText("Answers are always written on screen; this reads them out loud too."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker(sfText("Voice engine"), selection: $state.voiceEngine) {
                    Text(sfText("On this Mac")).tag(SpeechSettings.Engine.system)
                    Text(sfText("OpenAI (cloud)")).tag(SpeechSettings.Engine.openai)
                }
                .disabled(!state.voiceOn)
                .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }
                Picker(sfText("Voice"), selection: $state.voiceName) {
                    Text(sfText("Default")).tag("")
                    if state.voiceEngine == .system {
                        ForEach(SystemSpeech.voices, id: \.id) { v in Text(v.name).tag(v.id) }
                    } else {
                        ForEach(SpeechSettings.cloudVoices, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                }
                .disabled(!state.voiceOn)
                HStack {
                    Text(sfText("Rate")).accessibilityHidden(true)
                    Spacer()
                    Text(sfText("Slow")).font(T.caption).foregroundStyle(P.ink2)
                    Slider(value: $state.voiceRate, in: 0...1).labelsHidden().frame(width: 150)
                        .accessibilityLabel(sfText("Speech rate"))
                    Text(sfText("Fast")).font(T.caption).foregroundStyle(P.ink2)
                }
                .disabled(!state.voiceOn)
                LabeledContent(sfText("Test")) {
                    Button(sfText("Play a test reply")) { state.playTestReply() }
                        .accessibilityHint(sfText("Speaks one sample line in the chosen voice. No microphone needed."))
                }
                .disabled(!state.voiceOn)
                Text(state.voiceEngine == .system
                     ? sfText("Spoken on this Mac: no key, nothing leaves your computer. The talk keys or Esc stop it at once.")
                     : (KeychainStore.has(account: "OPENAI_API_KEY")
                        ? sfText("Each reply's text goes to OpenAI with your OpenAI key and plays as it streams. The talk keys or Esc stop it at once.")
                        : sfText("Needs an OpenAI key (Settings > Models). Until then replies are spoken on this Mac.")))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            whisperServer
        }
        .onAppear { microphoneList = state.microphones.inputDevices() }
    }

    /// A Whisper server the user runs, for whoever set one up.
    var whisperServer: some View {
        Section {
            DisclosureGroup(sfText("Your own Whisper server")) {
                Toggle(isOn: Binding(get: { state.voiceLocal }, set: { on in state.setVoiceLocal(on) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sfText("Use the server on this Mac"))
                        Text(BrainLaunch.Voice.localURL).font(T.mono).foregroundStyle(P.ink2)
                        Text(sfText("Counts only while Cloud is chosen above. Your voice then goes to that server instead of a cloud service."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
        }
    }

    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?

    var startupSection: some View {
        Section(header: FormHeader(sfText("Startup"))) {
            Toggle(sfText("Open Starfall at login"), isOn: Binding(get: { launchAtLogin }, set: { on in
                state.loginItem.set(on)
                launchAtLogin = state.loginItem.isOn
                launchNote = state.loginItem.note
            }))
            if let launchNote { Text(sfText(launchNote)).font(T.callout).foregroundStyle(P.ink2) }
            if UpdateController.offered {
                Toggle(isOn: $state.updateDaily) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sfText("Check for updates once a day"))
                        Text(sfText("Tells you when a new version is out. Nothing downloads without your OK."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            LabeledContent(sfText("Onboarding")) {
                Button(sfText("Run onboarding again")) { state.runOnboarding() }
                    .accessibilityHint(sfText("Opens the first-run setup from the start. Your settings and consent stay."))
            }
        }
        .onAppear {
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
        }
    }

    @ViewState var memoryContents = MemoryStore.Contents()
    @ViewState var clearsMemory = false

    var memorySection: some View {
        Section(header: FormHeader(sfText("Memory"))) {
            Toggle(isOn: $state.companion.memoryEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sfText("Remember my recent tasks and preferences"))
                    Text(sfText("Kept on this Mac. A short summary goes to the chosen model with each request."))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            if memoryContents.isEmpty {
                Text(sfText("Nothing remembered yet.")).font(T.callout).foregroundStyle(P.ink2)
            } else {
                ForEach(memoryContents.preferences) { e in
                    LabeledContent(sfText("Preference")) { Text(e.text).font(T.callout).lineLimit(2).textSelection(.enabled) }
                }
                ForEach(memoryContents.tasks) { e in
                    LabeledContent(sfText("Task")) { Text(e.text).font(T.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
            }
            Button(sfText("Clear memory")) { clearsMemory = true }
                .disabled(memoryContents.isEmpty)
        }
        .confirmationDialog(sfText("Clear everything Starfall remembers?"), isPresented: $clearsMemory, titleVisibility: .visible) {
            Button(sfText("Clear memory"), role: .destructive) {
                state.clearMemory()
                memoryContents = state.memory.load()
            }
            Button(sfText("Cancel"), role: .cancel) {}
        } message: {
            Text(sfText("Your saved tasks and preferences are deleted. This cannot be undone."))
        }
        .onAppear { memoryContents = state.memory.load() }
    }

    /// Per-app notes (#143): the brain keeps them and sends an app's notes
    /// only while that app is the one Freefall works in or the one in front.
    var appNotesSection: some View {
        Section(header: FormHeader(sfText("Notes for one app"))) {
            Text(sfText("Instructions the model follows in one app only, such as how to sign emails."))
                .font(T.callout).foregroundStyle(P.ink2)
            Text(sfMessage(Disclosure.appNotesLine(recipient: state.notesRecipient))).font(T.callout).foregroundStyle(P.ink2)
            if !appNotes.answer.enabled {
                Text(sfText("Notes are turned off in the brain's settings file, so none are sent."))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            ForEach(appNotes.answer.appNames, id: \.self) { app in
                LabeledContent(app) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            // Keyed by position, never by the text: two equal notes
                            // would make SwiftUI log a fault that quotes them.
                            ForEach(Array((appNotes.answer.apps[app] ?? []).enumerated()), id: \.offset) { _, line in
                                Text(line).font(T.callout).lineLimit(2).textSelection(.enabled)
                            }
                        }
                        Button(sfText("Remove")) { removeNotesApp = app }
                            .disabled(appNotes.working)
                    }
                }
            }
            Picker(sfText("App"), selection: $noteApp) {
                Text(sfText("Choose a running app")).tag("")
                ForEach(appNotes.choices, id: \.self) { Text($0).tag($0) }
            }
            TextField(sfText("Note"), text: $noteText, prompt: Text(sfText("One line, up to 200 characters")))
            Button(sfText("Add note")) {
                appNotes.add(app: noteApp, note: noteText) { ok in if ok { noteText = "" } }
            }
            .disabled(appNotes.working || noteApp.isEmpty || noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            if let why = appNotes.error { Text(why).font(T.callout).foregroundStyle(P.cutawayText) }
        }
        .confirmationDialog(
            sfMessage("Remove all notes for \(removeNotesApp ?? sfText("this app"))?"),
            isPresented: Binding(get: { removeNotesApp != nil }, set: { if !$0 { removeNotesApp = nil } }),
            titleVisibility: .visible
        ) {
            Button(sfText("Remove all notes"), role: .destructive) {
                if let app = removeNotesApp { appNotes.remove(app: app) }
                removeNotesApp = nil
            }
            Button(sfText("Cancel"), role: .cancel) { removeNotesApp = nil }
        } message: {
            Text(sfText("Every note for this app is deleted. This cannot be undone."))
        }
        .onAppear {
            appNotes.refreshChoices()
            appNotes.refresh()
        }
    }

    var about: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    DropMark(size: 36)
                    VStack(alignment: .leading) {
                        Text("Starfall").font(T.title)
                        Text(verbatim: "Starfall " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? Freefall.version)).font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            Section(header: FormHeader(sfText("Something not working?"))) {
                HStack {
                    Button(sfText("Copy a report")) { reportNote = state.pasteboard.write(state.diagnosticReport()) ? sfText("Copied") : sfText("Could not copy") }
                    if let reportNote { Text(reportNote).font(T.caption).foregroundStyle(P.ink2) }
                }
                Text(sfText(DiagnosticReport.contents)).font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }
}
