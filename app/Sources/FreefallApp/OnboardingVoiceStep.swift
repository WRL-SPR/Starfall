import FreefallClient
import FreefallCore
import SwiftUI

/// Step 3, Voice: the talk shortcut, then speech to text. The on-device
/// models are the installer from Settings > Voice (`SpeechModels`): size,
/// installed state, the recommended default, download progress and Cancel.
/// Nothing downloads until the user picks a model, and nothing is bundled in
/// the DMG; every file is checked against its SHA-256 by the brain before it
/// counts. Continuing with no model is fine: speech then goes to the cloud,
/// or the user types instead.
extension OnboardingView {
    @ViewBuilder var voiceStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(sfText("Press")).font(.body).foregroundStyle(OB.ink)
                if state.companion.talk == .defaultTalk {
                    OBKeycap(text: "⌃ control")
                    Text("+").font(.body).foregroundStyle(OB.ink2)
                    OBKeycap(text: "space")
                } else {
                    OBKeycap(text: state.companion.talk.display)
                }
                Text(sfText("to talk, again to stop.")).font(.body).foregroundStyle(OB.ink)
            }
            .accessibilityElement(children: .ignore)
            .obLabel(String(format: sfText("Press %@ to talk, press it again to stop."), state.companion.talk.words))

            speechModelList

            OBSwitch(title: "Also speak replies", detail: "Off by default. Answers are always written on screen; this reads them out loud too.",
                     isOn: $state.voiceOn, hint: "Turns spoken replies on or off. Answers stay written on screen either way.")
            if state.voiceOn {
                HStack(spacing: 12) {
                    OBSegments(label: "Reply voice", options: [(SpeechSettings.Engine.system, "On this Mac"), (.openai, "OpenAI")],
                               selection: Binding(get: { state.voiceEngine }, set: { e in
                                   state.voiceEngine = e
                                   state.voiceName = ""
                               }))
                    Button { state.playTestReply(sfText(AppState.testReplyText)) } label: {
                        Label(sfText("Play a test reply"), systemImage: "speaker.wave.2.fill").labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(OBSecondaryButton())
                    .obControl("Play a test reply", hint: "Speaks one sample line in the chosen voice. No microphone needed.")
                }
                Text(sfText(voiceNote)).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { if !isStatic { speech.refresh() } }
        .task { if !isStatic { await speech.lookForApple(AppleSpeech.locale(voiceLanguage: state.voiceLanguage)) } }
    }

    var voiceNote: String {
        if state.voiceEngine == .system { return "Spoken on this Mac. Nothing leaves it." }
        return state.keyIsSaved("OPENAI_API_KEY")
            ? "Each reply's text goes to OpenAI." : "Needs an OpenAI key. Until then it speaks on this Mac."
    }

    // MARK: Speech to text

    @ViewBuilder var speechModelList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sfText("Speech to text")).font(.system(.headline)).foregroundStyle(OB.ink)
                .obLabel("Speech to text").accessibilityAddTraits(.isHeader)
            if !speech.available {
                Text(sfText("On-device speech needs Python 3.12 or 3.13 in this brain. You can still use the cloud, or set it up later in Settings > Voice."))
                    .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            } else if speech.needsRuntime {
                Text(sfText("On-device speech is not part of this copy. You can still use the cloud."))
                    .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                if speech.apple == .ready {
                    appleSpeechRow
                    OBLine()
                }
                if showMoreSpeech {
                    ForEach(LocalSpeechModel.all, id: \.id) { m in
                        speechRow(m)
                        OBLine()
                    }
                    cloudRow
                } else {
                    Button { withAnimation(pageAnimation) { moreSpeech = true } } label: {
                        Label(sfText("Other models"), systemImage: "chevron.right").labelStyle(.titleAndIcon)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(OBTextButton()).padding(.vertical, 6)
                    .obControl("Other models", hint: "Models to download, and the cloud")
                }
            }
            Text(sfText(speechNote)).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// macOS's own model is enough for most; the rest is one click away.
    var showMoreSpeech: Bool {
        moreSpeech || speech.apple != .ready || state.speechModel != LocalSpeechModel.apple.id
    }

    var speechNote: String {
        state.speechModel.isEmpty
            ? "Nothing downloads until you pick a model. You can continue without one and pick it later in Settings > Voice."
            : "Your voice stays on this Mac, so Live mode stays off. The text of what you say still goes to your model."
    }

    /// macOS's own model: nothing to download.
    var appleSpeechRow: some View {
        let inUse = state.speechModel == LocalSpeechModel.apple.id
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sfText("Built into macOS (recommended)")).font(.system(.body, weight: .medium)).foregroundStyle(OB.ink)
                Text(sfText(LocalSpeechModel.apple.note)).font(.callout).foregroundStyle(OB.ink2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if inUse {
                OBStatusTag(on: true, onText: "In use").obLabel(sfText("Built into macOS (recommended)") + ": " + sfText("In use"))
            } else {
                Button(sfText("Use")) { state.speechModel = LocalSpeechModel.apple.id }
                    .buttonStyle(OBSecondaryButton())
                    .obControl("Use the speech built into macOS", hint: "Already on this Mac. Turns your speech into text here.")
            }
        }
        .padding(.vertical, 10)
    }

    func speechRow(_ m: LocalSpeechModel) -> some View {
        let s = speech.state(m.id)
        let inUse = state.speechModel == m.id && s == .ready
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(m.name).font(.system(.body, weight: .medium)).foregroundStyle(OB.ink)
                    Text(m.isDefault && speech.apple != .ready ? sfText("Recommended") + " · \(m.size)" : m.size).font(.callout).foregroundStyle(OB.ink2)
                }
                if case .downloading(let p) = s {
                    HStack(spacing: 8) {
                        OBProgressBar(value: p).frame(width: 180)
                        Text(String(format: sfText("Downloading %d%%"), Int(p * 100))).font(.callout.monospacedDigit()).foregroundStyle(OB.ink2)
                    }
                } else if case .failed(let why) = s {
                    Text(sfText(why)).font(.callout).foregroundStyle(OB.ink).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(sfText(m.note)).font(.callout).foregroundStyle(OB.ink2).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            speechAction(m, s, inUse: inUse)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder func speechAction(_ m: LocalSpeechModel, _ s: SpeechModelState, inUse: Bool) -> some View {
        switch s {
        case .checking, .unavailable:
            if speech.available && !speech.needsRuntime && !isStatic { ProgressView().controlSize(.small) }
        case .missing, .failed:
            Button(sfText(s == .missing ? "Download" : "Try again")) { download(m) }
                .buttonStyle(OBSecondaryButton())
                .disabled(speech.working != nil || speech.needsRuntime || !speech.available)
                .obControl("Download \(m.name)", hint: "Downloads \(m.size) once from Hugging Face, checks every file, then keeps your voice on this Mac")
        case .downloading:
            Button(sfText("Cancel")) { speech.cancel() }
                .buttonStyle(OBSecondaryButton())
                .obControl("Cancel download", hint: "Stops the \(m.name) download. Nothing half-downloaded is kept.")
        case .ready:
            if inUse {
                OBStatusTag(on: true, onText: "In use").obLabel("\(m.name): in use")
            } else {
                Button(sfText("Use")) { state.speechModel = m.id }
                    .buttonStyle(OBSecondaryButton())
                    .obControl("Use \(m.name)", hint: "Already on this Mac. Turns your speech into text here.")
            }
        }
    }

    func download(_ m: LocalSpeechModel) {
        speech.install(m.id) { [state] in state.speechModel = m.id }
    }

    var cloudRow: some View {
        let on = state.speechModel.isEmpty
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sfText("Cloud")).font(.system(.body, weight: .medium)).foregroundStyle(OB.ink)
                Text(sfText("No download. Your voice goes with your request, to the companies you agreed to."))
                    .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if on {
                OBStatusTag(on: true, onText: "In use").obLabel("Cloud speech to text: in use")
            } else {
                Button(sfText("Use")) { state.speechModel = "" }
                    .buttonStyle(OBSecondaryButton())
                    .obControl("Use cloud speech to text", hint: "Sends your voice with your request instead of keeping it on this Mac")
            }
        }
        .padding(.vertical, 10)
    }
}

/// A thin progress bar drawn in SwiftUI (so it also renders to PNG).
struct OBProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(OB.line)
                Capsule().fill(OB.action).frame(width: g.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Download progress")
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}
