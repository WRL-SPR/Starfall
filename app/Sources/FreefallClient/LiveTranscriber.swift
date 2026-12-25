import AVFoundation
import Foundation
import Speech

/// Words while they are spoken. `finish` gives the whole text a moment after
/// the last sound, or nil when it could not be recognized (the brain's own
/// speech-to-text then takes the recording).
public protocol LiveSpeech: AnyObject {
    func begin(_ locale: Locale, partial: @escaping (String) -> Void)
    func feed(_ pcm: Data)
    func finish() async -> String?
    func cancel()
}

/// macOS's own speech model (macOS 26 and later), on this Mac: nothing to
/// download with the app, no key, and nothing leaves the computer.
public enum AppleSpeech {
    /// Unknown to macOS before 26, or the language's model is not on this Mac yet.
    public enum State: Equatable, Sendable { case unsupported, missing, ready }

    /// The language to recognize: the one in Settings > Voice, else the Mac's first.
    public static func locale(voiceLanguage: String) -> Locale {
        Locale(identifier: voiceLanguage.isEmpty ? (Locale.preferredLanguages.first ?? Locale.current.identifier) : voiceLanguage)
    }

    public static func state(_ locale: Locale) async -> State {
        guard #available(macOS 26, *), SpeechTranscriber.isAvailable,
              let known = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return .unsupported }
        let id = known.identifier(.bcp47)
        return await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == id } ? .ready : .missing
    }

    /// Asks macOS to fetch the language's model (only when the user pressed Download).
    public static func install(_ locale: Locale) async -> Bool {
        guard #available(macOS 26, *), let known = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return false }
        do {
            let module = SpeechTranscriber(locale: known, preset: .transcription)
            try await AssetInventory.assetInstallationRequest(supporting: [module])?.downloadAndInstall()
        } catch { return false }
        return await state(locale) == .ready
    }

    public static func make() -> LiveSpeech? {
        guard #available(macOS 26, *) else { return nil }
        return AppleLiveSpeech()
    }
}

@available(macOS 26, *)
final class AppleLiveSpeech: LiveSpeech, @unchecked Sendable {
    /// Speech in the first moment of a recording can be missed: silence goes before it.
    static let lead = Data(count: 24_000)  // 0.5 s of 24 kHz PCM16
    static let patience = 2.0

    private let lock = NSLock()
    private var input: AsyncStream<Data>.Continuation?
    private var work: Task<String?, Never>?

    func begin(_ locale: Locale, partial: @escaping (String) -> Void) {
        cancel()
        let (sound, input) = AsyncStream.makeStream(of: Data.self)
        input.yield(Self.lead)
        let work = Task.detached(priority: .userInitiated) { () -> String? in
            do { return try await Self.run(sound, locale, partial) } catch { return nil }
        }
        lock.withLock { (self.input, self.work) = (input, work) }
    }

    func feed(_ pcm: Data) { lock.withLock { _ = input?.yield(pcm) } }

    func cancel() {
        let (input, work) = lock.withLock { defer { (self.input, self.work) = (nil, nil) }; return (self.input, self.work) }
        work?.cancel()
        input?.finish()
    }

    func finish() async -> String? {
        let (input, work) = lock.withLock { defer { (self.input, self.work) = (nil, nil) }; return (self.input, self.work) }
        input?.finish()
        guard let work else { return nil }
        let late = Task { try await Task.sleep(for: .seconds(Self.patience)); work.cancel() }
        defer { late.cancel() }
        return await work.value
    }

    private static func run(_ sound: AsyncStream<Data>, _ locale: Locale, _ partial: @escaping (String) -> Void) async throws -> String? {
        guard let known = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return nil }
        let words = SpeechTranscriber(locale: known, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [words])
        guard let from = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true),
              let to = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [words]),
              let converter = AVAudioConverter(from: from, to: to) else { return nil }
        converter.primeMethod = .none
        let (buffers, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let heard = Task { () -> String in
            var done = ""
            for try await r in words.results {
                let text = String(r.text.characters)
                if r.isFinal { done += text }
                partial((r.isFinal ? done : done + text).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return done.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        defer { heard.cancel() }
        return try await withTaskCancellationHandler {
            try await analyzer.start(inputSequence: buffers)
            for await pcm in sound {
                if let b = AppleOnDeviceSpeech.buffer(pcm).flatMap({ convert($0, converter, to) }) { feed.yield(AnalyzerInput(buffer: b)) }
            }
            feed.finish()
            try Task.checkCancellation()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            return try await heard.value
        } onCancel: {
            feed.finish()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    private static func convert(_ b: AVAudioPCMBuffer, _ c: AVAudioConverter, _ to: AVAudioFormat) -> AVAudioPCMBuffer? {
        let room = AVAudioFrameCount((Double(b.frameLength) * to.sampleRate / b.format.sampleRate).rounded(.up)) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return nil }
        var given = false
        var problem: NSError?
        c.convert(to: out, error: &problem) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : b
        }
        return problem == nil && out.frameLength > 0 ? out : nil
    }
}
