import Foundation
import Testing
@testable import FreefallClient

/// macOS's own speech model. With SPEECH_WAVS set to a folder of 24 kHz mono
/// recordings it also writes down what each one says.
struct LiveTranscriberTests {
    @Test func theLanguageIsTheOneSetElseTheMacs() {
        #expect(AppleSpeech.locale(voiceLanguage: "ko").language.languageCode?.identifier == "ko")
        #expect(!AppleSpeech.locale(voiceLanguage: "").identifier.isEmpty)
    }

    @Test func nothingBegunGivesNoText() async {
        guard let speech = AppleSpeech.make() else { return }
        speech.feed(Data(count: 960))
        speech.cancel()
        #expect(await speech.finish() == nil)
    }

    @Test func recordings() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SPEECH_WAVS"] else { return }
        let speech = try #require(AppleSpeech.make())
        for name in try FileManager.default.contentsOfDirectory(atPath: folder).sorted() where name.hasSuffix(".wav") {
            let file = try Data(contentsOf: URL(fileURLWithPath: folder + "/" + name))
            guard let at = file.range(of: Data("data".utf8))?.upperBound, file.count > at + 9600 else { continue }
            let pcm = file.subdata(in: (at + 4)..<file.count)
            var partials = 0
            speech.begin(Locale(identifier: "ko")) { _ in partials += 1 }
            for i in stride(from: 0, to: pcm.count - 1920, by: 1920) {
                speech.feed(pcm.subdata(in: i..<(i + 1920)))
                try await Task.sleep(for: .milliseconds(8))
            }
            let end = Date()
            let text = await speech.finish()
            print("WAV", name, String(format: "%.3fs", Date().timeIntervalSince(end)), "partials", partials, text ?? "nil")
        }
    }
}
