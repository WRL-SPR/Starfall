import FreefallClient
import Foundation

/// What the user says while a request is being worked on. The microphone used
/// to be closed then, so the second half of a sentence, a correction or
/// "stop" was lost.
struct Aside {
    enum Meaning: Equatable { case ignore, stop, addTo, instead, next }

    /// `soon`: the words began right after the request was sent, so they are
    /// the rest of it. `called`: another app plays sound and only words that
    /// start with Starfall's name count.
    static func meaning(_ text: String, soon: Bool, needsName: Bool) -> (Meaning, String) {
        let bare = withoutName(text)
        let words = (bare ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
        if stops.contains(plain(words)) { return (.stop, words) }
        if plain(words).isEmpty || needsName && bare == nil { return (.ignore, "") }
        if soon { return (.addTo, words) }
        return (corrections.contains { plain(words).hasPrefix($0) } ? .instead : .next, words)
    }

    private static let stops: Set<String> = ["그만", "그만해", "그만해줘", "그만둬", "멈춰", "멈춰줘", "멈춰라", "정지", "정지해", "중지", "중지해",
                                             "취소", "취소해", "취소해줘", "스톱", "스탑", "stop", "stopit", "cancel", "nevermind"]
    private static let corrections = ["아니", "잠깐", "그거말고", "그게아니", "그말고", "취소하고", "멈추고", "그만하고", "no,", "wait", "instead", "actually"]

    private static func plain(_ s: String) -> String {
        s.lowercased().filter { !$0.isWhitespace && (!$0.isPunctuation || $0 == ",") }.trimmingCharacters(in: CharacterSet(charactersIn: ","))
    }

    private static func withoutName(_ s: String) -> String? {
        s.range(of: #"^\W*(?:(?:hey|헤이|야)\W+)?(?:스타\s*[폴볼펄홀팔풀]|star\s*fall)(?:[아야](?=\W|$))?(?!\w)\W*"#,
                options: [.regularExpression, .caseInsensitive]).map { String(s[$0.upperBound...]) }
    }

    let speech: LiveSpeech
    var detector = TurnDetector()
    var began: Double?
}

extension AppState {
    /// Speech that starts this soon after a request was sent continues it.
    static let continuesWithin = 3.0

    /// Opens the microphone again while the request that was just sent is worked on.
    func listenAside() {
        guard conversation, !listening, sentAt != nil, aside == nil, let speech = makeAside() else { return }
        mic.deviceID = chosenMicrophone
        mic.onLevel = nil
        asideRun &+= 1
        let run = asideRun
        mic.onChunk = { [weak self] c in
            DispatchQueue.main.async {
                guard let self, self.asideRun == run, self.aside != nil else { return }
                self.heardAside(c)
            }
        }
        do { try mic.start() } catch { return }  // it listens again after the answer, as before
        aside = Aside(speech: speech)
    }

    func endAside() {
        guard let a = aside else { return }
        asideRun &+= 1
        aside = nil
        a.speech.cancel()
        mic.stop()
    }

    private func heardAside(_ c: Data) {
        guard var a = aside else { return }
        defer { if aside != nil { aside = a } }
        switch a.detector.feed(c) {
        case .wait: break
        case .begin(let lead):
            a.began = audioClock()
            let run = asideRun
            a.speech.begin(AppleSpeech.locale(voiceLanguage: voiceLanguage)) { [weak self] words in
                DispatchQueue.main.async {
                    guard let self, self.asideRun == run else { return }
                    self.aside?.detector.updateCaption(words, live: true)
                }
            }
            a.speech.feed(lead)
        case .append: a.speech.feed(c)
        case .submit:
            let began = a.began ?? audioClock(), speech = a.speech, run = asideRun
            a.detector = TurnDetector()
            a.began = nil
            asideReading = true
            Task { @MainActor [weak self] in
                let text = await speech.finish()
                guard let self, self.asideRun == run else { return }
                self.asideReading = false
                self.takeAside(text ?? "", began: began)
            }
        }
    }

    /// The user is in the middle of a sentence, or it is being read.
    var asideSpeaking: Bool { aside?.began != nil || asideReading }

    func takeAside(_ text: String, began: Double) {
        guard conversation else { return }
        let soon = sentAt.map { began - $0 < Self.continuesWithin } ?? false
        let (meaning, words) = Aside.meaning(text, soon: soon, needsName: otherAudio())
        switch meaning {
        case .ignore: break
        case .stop: stop(); return
        case .addTo where sentAt != nil && !workActed: replaceRequest([lastRequest, words].filter { !$0.isEmpty }.joined(separator: " ")); return
        case .instead where sentAt != nil:
            replaceRequest(words + (lastRequest.isEmpty ? "" : "\n" + String(format: sfText("(Said while \"%@\" was being worked on. Do not repeat what is already done.)"), lastRequest)))
            return
        case .addTo, .instead, .next:  // what is already being done is finished first
            nextRequest = [nextRequest, words].compactMap { $0 }.joined(separator: "\n")
            if sentAt != nil { subtitle = Caption(title: "진행", text: String(format: sfText("Taken as the next thing to do: %@"), words), point: nil) }
        }
        if sentAt == nil { continueConversation() }  // the work ended while this was being said
    }

    /// Stops the work under way and starts over with `text`, without ending the conversation.
    private func replaceRequest(_ text: String) {
        forgetWork()
        session?.interruptWork()
        sendInConversation(text)
    }

    /// The next thing after the work is over: what was said meanwhile, or listening.
    /// False when the conversation should open the microphone.
    func takeNextRequest() -> Bool {
        guard let text = nextRequest else { return false }
        nextRequest = nil
        sendInConversation(text)
        return true
    }

    private func sendInConversation(_ text: String) {
        lastRequest = text
        (sentAt, workActed) = (audioClock(), false)
        ask(text)
        guard !claudeWidget || claudeTicket != nil else { endConversation(); return }  // it said why
        listenAside()
    }
}
