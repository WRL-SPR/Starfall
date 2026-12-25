import Foundation
import FreefallClient
import FreefallCore
import Testing
@testable import FreefallApp

private struct MicFailure: Error {}

private final class FakeMic: MicrophoneStreaming {
    var onChunk: ((Data) -> Void)?
    var onLevel: ((Double) -> Void)?
    var deviceID: UInt32?
    var startError: Error?
    private(set) var starts = 0
    private(set) var stops = 0

    func start() throws {
        starts += 1
        if let startError { throw startError }
    }

    func stop() { stops += 1 }

    func emit(_ data: Data = Data([0, 0])) { onChunk?(data) }
}

@MainActor
private func watchState(_ mic: FakeMic, speechModel: String? = nil) -> AppState {
    KeychainStore.service = "ai.freefall.listening-watch-tests"
    let suite = "ai.freefall.app.listening-watch-tests" + (speechModel == nil ? "" : ".conversation")
    let store = UserDefaults(suiteName: suite)!
    store.removePersistentDomain(forName: suite)
    if let speechModel { store.set(speechModel, forKey: "speechModel"); store.set("background", forKey: "mode") }
    let s = AppState(store: store, mic: mic)
    s.keyIsSaved = { _ in false }
    s.chatgptSignIn = .chatgpt
    s.agentAccounts = [.codex: .signedIn, .claude: .missing, .antigravity: .missing]
    if speechModel == nil { s.speechModel = "" }
    s.provider = "OpenAI"
    s.model = "gpt-6-luna"
    s.captureMode = .screen
    s.voiceOn = true
    s.consent = Disclosure.Consent(accepted: Set(s.recipients(includeLive: true)))
    s.startAudioWatch = { _ in { } }  // no timer in tests: tests call the check directly
    s.readPermissions = { .init(screenRecording: true, accessibility: true, microphone: .allowed) }
    s.recordReadiness = { _ in }
    s.session = ClientSession(config: SessionConfig())
    s.status = .connected
    return s
}

// MARK: - Pure watchdog

@Test func watchWarnsOnceAfterNoAudioAndRecoversWhenAudioReturns() {
    var watch = MicrophoneAudioWatch(timeout: 2)
    watch.start(now: 10)
    let beforeTimeout = watch.check(now: 11.9)
    #expect(!beforeTimeout)
    let first = watch.check(now: 12)
    #expect(first)
    let repeatTick = watch.check(now: 15)
    #expect(!repeatTick, "one warning per stall, not one per tick")
    let recovered = watch.pcm(now: 16)
    #expect(recovered, "audio ends the warned stall")
    let again = watch.pcm(now: 16.1)
    #expect(!again, "normal audio after recovery is not another recovery")
    let early = watch.check(now: 17.9)
    #expect(!early)
    let nextStall = watch.check(now: 18.1)
    #expect(nextStall, "a new stall warns again once")
}

@Test func watchIgnoresAudioAfterStopAndTracksQuietPCMAsAudio() {
    var watch = MicrophoneAudioWatch(timeout: 2)
    watch.start(now: 0)
    let quiet = watch.pcm(now: 1)
    #expect(!quiet, "silent PCM still counts: it is a callback")
    let quietTick = watch.check(now: 2.9)
    #expect(!quietTick)
    let stalled = watch.check(now: 3.0)
    #expect(stalled)
    watch.stop()
    let stopped = watch.check(now: 10)
    #expect(!stopped)
    let late = watch.pcm(now: 10.1)
    #expect(!late, "late PCM after stop is ignored")
    watch.start(now: 20)
    let freshTick = watch.check(now: 21.9)
    #expect(!freshTick)
    let stalledAgain = watch.check(now: 22)
    #expect(stalledAgain)
}

// MARK: - Push to talk

@MainActor @Test func pushToTalkWarnsWhenNoPCMArrivesAndClearsOnRecovery() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 100
    state.audioClock = { now }

    state.startListening()
    #expect(state.listening && mic.starts == 1)
    #expect(state.overlay.model.state == .listening)

    now += 2.1
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .error)
    #expect(state.overlay.model.labelText == AppState.noAudioWarning)

    // Still stalled: no repeated warning.
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.labelText == AppState.noAudioWarning)

    // Silent PCM still counts and clears the warning back to Listening.
    mic.emit(Data(repeating: 0, count: 1920))
    #expect(state.overlay.model.state == .listening)
    now += 1
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .listening)

    state.stopListening()
    #expect(!state.listening && mic.stops == 1)
    #expect(state.overlay.model.state == .thinking)
}

@MainActor @Test func shortPressStopsWithoutWarningAndLateCallbackIsIgnored() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 10
    state.audioClock = { now }

    state.startListening()
    let oldChunk = mic.onChunk
    now += 1
    state.stopListening()
    #expect(state.overlay.model.state == .thinking)

    now += 5
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .thinking, "a stopped short press never warns")

    state.startListening()
    now += 0.5
    oldChunk?(Data([0, 0]))  // late callback from the earlier capture run
    now += 1.6  // 2.1 s since the new run started, with no new-run PCM
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .error)
    #expect(state.overlay.model.labelText == AppState.noAudioWarning)
    state.stopListening()
}

@MainActor @Test func failedMicStartDoesNotLeaveTheWatchRunning() {
    let mic = FakeMic()
    mic.startError = MicFailure()
    let state = watchState(mic)
    var now: TimeInterval = 0
    state.audioClock = { now }

    state.startListening()
    #expect(!state.listening)
    #expect(state.overlay.model.state == .error)
    #expect(state.overlay.model.labelText == "Microphone unavailable")

    now += 5
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.labelText == "Microphone unavailable")
}

// MARK: - Live

@MainActor @Test func liveWarnsRecoversAndWarnsAgainOnANewStall() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 50
    state.audioClock = { now }

    state.setLive(true)
    #expect(state.live && mic.starts == 1)

    now += 2.1
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .error)
    #expect(state.overlay.model.labelText == AppState.noAudioWarning)

    mic.emit(Data(repeating: 0, count: 1920))
    #expect(state.overlay.model.state == .listening)

    // The stream stalls again after recovering: warn once more.
    now += 2.1
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .error)
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .error)

    state.endLive(notify: false)
    #expect(!state.live && mic.stops == 1)
    #expect(state.overlay.model.state == .idle)
    now += 5
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .idle, "ended Live never warns")
}

@MainActor @Test func modeChangeThatEndsLiveStopsTheWatch() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 100
    state.audioClock = { now }
    state.autoStartBrain = true
    state.brainURL = "ws://127.0.0.1:8765/v1/session"
    state.ensureBrain = { _, done in done(.failed("The brain could not start.")) }

    state.setLive(true)
    #expect(state.live && mic.starts == 1)

    state.mode = .guide  // closes the session and reconnects; the brain fails
    #expect(!state.live && mic.stops == 1)

    now += 5
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.labelText != AppState.noAudioWarning)
}

// MARK: - A stall that goes on (review round 2)

/// The overlay's own 4 s error reset, run through its real code path.
@MainActor
private func runOverlayErrorReset(_ state: AppState) {
    state.overlay.model.advance(pointer: .zero, now: BuddyModel.now + 5)
}

@MainActor @Test func liveStaysWarnedThroughTheOverlayResetAndThenStops() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 100
    state.audioClock = { now }
    state.setLive(true)

    now += 2.1
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.labelText == AppState.noAudioWarning)

    runOverlayErrorReset(state)
    #expect(state.overlay.model.state == .idle)  // the reset ran
    now += 0.25
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .error, "the warning stays while the stall goes on")
    #expect(state.overlay.model.labelText == AppState.noAudioWarning)
    #expect(state.live && mic.stops == 0)

    now = 100 + AppState.micStopAfter - 0.1
    state.checkMicrophoneAudio()
    #expect(state.live, "not stopped before micStopAfter")

    now = 100 + AppState.micStopAfter
    state.checkMicrophoneAudio()
    #expect(!state.live && mic.stops == 1, "Live ends")
    #expect(state.overlay.model.state == .error)
    #expect(state.overlay.model.labelText == AppState.liveMicStopped)

    now += 30
    state.checkMicrophoneAudio()  // stopped: nothing more
    #expect(mic.stops == 1)
}

@MainActor @Test func pushToTalkStaysWarnedThroughTheOverlayResetAndThenStops() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 10
    state.audioClock = { now }
    state.startListening()

    now += 2.1
    state.checkMicrophoneAudio()
    runOverlayErrorReset(state)
    now += 0.25
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.labelText == AppState.noAudioWarning)

    now = 10 + AppState.micStopAfter
    state.checkMicrophoneAudio()
    #expect(!state.listening && mic.stops == 1, "push to talk stops listening")
    #expect(state.overlay.model.labelText == AppState.talkMicStopped)
}

@MainActor @Test func soundAfterTheOverlayResetShowsListeningAgain() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 50
    state.audioClock = { now }
    state.setLive(true)

    now += 2.1
    state.checkMicrophoneAudio()
    runOverlayErrorReset(state)
    #expect(state.overlay.model.state == .idle)

    mic.emit(Data(repeating: 0, count: 1920))
    #expect(state.overlay.model.state == .listening, "the mic is hearing again")
    now = 50 + AppState.micStopAfter + 1
    state.checkMicrophoneAudio()
    #expect(state.live, "sound came back: no stop")
    state.endLive(notify: false)
}

@MainActor @Test func theFirstWarningNeverAnswersAPendingConfirmation() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 0
    state.audioClock = { now }
    state.setLive(true)
    var answers: [(String, Bool)] = []
    state.overlay.model.onConfirm = { answers.append(($0, $1)) }

    // The question is already up when the stall is first noticed.
    state.overlay.model.requestConfirm(id: "c1", summary: "Send the email", countdown: 30)
    now += 2.1
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.state == .waiting && state.overlay.model.confirm != nil)
    #expect(answers.isEmpty, "the warning did not answer it")

    // Once the user answers (here: no) and the pill is free, the warning shows.
    state.overlay.model.answerConfirm(false)
    #expect(state.overlay.model.confirm == nil)
    state.overlay.model.set(state: .idle)
    now += 0.25
    state.checkMicrophoneAudio()
    #expect(state.overlay.model.labelText == AppState.noAudioWarning)
    state.endLive(notify: false)
}

@MainActor @Test func aPendingConfirmationIsNeverOverriddenByTheMicState() {
    let mic = FakeMic()
    let state = watchState(mic)
    var now: TimeInterval = 0
    state.audioClock = { now }
    state.setLive(true)

    now += 2.1
    state.checkMicrophoneAudio()
    state.overlay.model.requestConfirm(id: "c1", summary: "Send the email", countdown: 30)
    #expect(state.overlay.model.state == .waiting)

    now += 0.25
    state.checkMicrophoneAudio()  // the warning does not cover the question
    #expect(state.overlay.model.state == .waiting && state.overlay.model.confirm != nil)
    mic.emit(Data(repeating: 0, count: 1920))  // nor does the recovery
    #expect(state.overlay.model.state == .waiting && state.overlay.model.confirm != nil)
    state.endLive(notify: false)
}

// MARK: - A conversation goes on after each Claude request

private func heard(_ role: String, _ text: String) -> LiveTranscript {
    let data = try! JSONSerialization.data(withJSONObject: ["role": role, "text": text, "final": true])
    return try! JSONDecoder().decode(LiveTranscript.self, from: data)
}

@MainActor private func settle(_ done: () -> Bool) async {
    for _ in 0..<200 where !done() { try? await Task.sleep(nanoseconds: 10_000_000) }
}

/// Speech, then a pause: one spoken turn.
@MainActor private func speak(_ mic: FakeMic, _ state: AppState) async {
    for _ in 0..<6 { mic.emit(Data(repeating: 8, count: 1920)) }
    for _ in 0..<50 { mic.emit(Data(count: 1920)) }
    await settle { state.claudeTicket != nil }
}

@MainActor private func claudeConversation(_ mic: FakeMic) throws -> (AppState, ClientSession) {
    let state = watchState(mic, speechModel: "whisper:turbo")
    state.claudeWidget = true
    state.consent = Disclosure.Consent(accepted: Set(state.recipients(includeLive: true)))
    UserDefaults.standard.removeObject(forKey: "starfall.claudeWidget")  // other tests start without it
    let session = try #require(state.session)
    try #require(state.effectiveMode == .background)
    state.wire(session)
    state.beginConversation()
    try #require(state.conversation && state.listening)
    return (state, session)
}

@MainActor @Test func listensAgainAfterEveryAnswer() async throws {
    let mic = FakeMic()
    let (state, session) = try claudeConversation(mic)
    for (turn, role) in ["answer:", "unheard:", "unnamed:", "answer:"].enumerated() {
        await speak(mic, state)
        let id = try #require(state.claudeTicket)
        #expect(!state.listening && state.conversation, "the microphone rests while Claude works")
        session.events.liveTranscript(heard(role + id, "13"))
        await settle { state.listening }
        #expect(state.listening && state.claudeTicket == nil && mic.starts == turn + 2, "\(role) \(state.status)")
    }
    state.stop()
    #expect(!state.listening && !state.conversation)
}

@MainActor @Test func aConversationEndsWhenTheUserSaysOrPressesStop() async throws {
    for spoken in [true, false] {
        let mic = FakeMic()
        let (state, session) = try claudeConversation(mic)
        await speak(mic, state)
        let id = try #require(state.claudeTicket)
        if spoken { session.events.liveTranscript(heard("stopped:" + id, "")) } else { state.stop() }
        session.events.liveTranscript(heard("answer:" + id, "late"))
        try? await Task.sleep(nanoseconds: 600_000_000)
        #expect(!state.listening && !state.conversation && mic.starts == 1)
    }
}

/// The shortcut: a tap opens a conversation and the next one ends it; held,
/// it listens until it is let go.
@MainActor @Test func theTalkShortcutTapsAndHolds() async throws {
    let mic = FakeMic()
    let (state, _) = try claudeConversation(mic)
    state.talkKeyDown()
    #expect(!state.conversation && !state.listening, "a tap during a conversation ends it")
    state.talkKeyUp()
    #expect(!state.conversation && !state.listening)
    var now = 0.0
    state.audioClock = { now }
    state.talkKeyDown()
    #expect(state.listening && !state.conversation)
    now = 0.1
    state.talkKeyUp()
    #expect(state.listening && state.conversation, "a tap opens a conversation")
    state.stop()
    state.talkKeyDown()
    now = 2
    state.talkKeyUp()
    #expect(!state.listening && !state.conversation && state.claudeTicket != nil, "what was said is sent")
    state.stop()
}

/// Esc is taken only while there is something to stop; one goes on to the app
/// in front, two within a second end the conversation.
@MainActor @Test func escTwiceEndsListening() async throws {
    let mic = FakeMic()
    let (state, _) = try claudeConversation(mic)
    var now = 10.0
    state.audioClock = { now }
    var passed = 0
    state.escapeKey { passed += 1 }
    #expect(state.canStop && state.conversation && passed == 0, "it waits for a second one")
    await settle { passed == 1 }
    #expect(passed == 1 && state.conversation, "one Esc belongs to the app in front")
    now = 12
    state.escapeKey { passed += 1 }
    now = 12.2
    state.escapeKey { passed += 1 }
    #expect(!state.listening && !state.conversation && !state.canStop)
    try await Task.sleep(nanoseconds: 700_000_000)
    #expect(passed == 1, "neither of the two reaches the app in front")
}

// MARK: - Speech while a request is worked on

private final class FakeSpeech: LiveSpeech {
    var said: [String]
    init(_ said: [String]) { self.said = said }
    func begin(_ locale: Locale, partial: @escaping (String) -> Void) {}
    func feed(_ pcm: Data) {}
    func finish() async -> String? { said.removeFirst() }
    func cancel() {}
}

@Test func whatIsSaidMeanwhileIsUnderstood() {
    func m(_ t: String, soon: Bool = false, name: Bool = false) -> Aside.Meaning { Aside.meaning(t, soon: soon, needsName: name).0 }
    #expect(m("그만해.") == .stop && m("멈춰 줘", soon: true) == .stop && m("스타폴, 중지", name: true) == .stop && m("멈춰", name: true) == .stop)
    #expect(m("침착맨 영상 틀어 줘", soon: true) == .addTo)
    #expect(m("아니, 계산기 열어 줘") == .instead && m("메모장도 열어 줘") == .next)
    #expect(m("  .") == .ignore && m("오늘의 뉴스입니다", name: true) == .ignore)
    #expect(Aside.meaning("스타폴 메모장 열어 줘", soon: false, needsName: true) == (.next, "메모장 열어 줘"))
}

/// A sentence goes on after a pause, a second request waits its turn, and
/// "stop" ends it: none of it is lost because the first part is being worked on.
@MainActor @Test func theMicrophoneStaysOpenWhileItWorks() async throws {
    let mic = FakeMic()
    let (state, session) = try claudeConversation(mic)
    let speech = FakeSpeech(["침착맨 영상 틀어 줘", "메모장도 열어 줘", "그만"])
    var now = 0.0
    state.audioClock = { now }
    state.otherAudio = { false }
    state.makeAside = { speech }
    func sayAside() {
        for _ in 0..<6 { mic.emit(Data(repeating: 8, count: 1920)) }
        for _ in 0..<50 { mic.emit(Data(count: 1920)) }
    }
    await speak(mic, state)
    session.events.heard("사파리로 유튜브에서")
    let first = try #require(state.claudeTicket)
    #expect(state.aside != nil && !state.listening && state.conversation)

    now = 1
    sayAside()
    await settle { state.claudeTicket != nil && state.claudeTicket != first }
    let second = try #require(state.claudeTicket)
    #expect(second != first && state.lastRequest == "사파리로 유튜브에서 침착맨 영상 틀어 줘" && state.conversation && state.aside != nil)

    // Words right after the request, once it has begun to act, wait too:
    // the work under way is never thrown away for them.
    state.workActed = true
    now = 2
    sayAside()
    await settle { state.nextRequest != nil }
    #expect(state.nextRequest == "메모장도 열어 줘" && state.claudeTicket == second, "the work under way is not disturbed")
    session.events.liveTranscript(heard("answer:" + second, "틀었습니다"))
    await settle { state.lastRequest == "메모장도 열어 줘" }
    #expect(state.claudeTicket != nil && state.claudeTicket != second && state.nextRequest == nil)

    now = 60
    sayAside()
    await settle { !state.conversation }
    #expect(!state.conversation && state.claudeTicket == nil && state.aside == nil && !state.listening)
}
