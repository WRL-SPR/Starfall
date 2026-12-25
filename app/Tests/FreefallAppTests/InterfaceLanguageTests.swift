import Foundation
import FreefallCore
import Testing
@testable import FreefallApp

struct InterfaceLanguageTests {
    @Test func selection() {
        #expect(InterfaceLanguage.system.resolved(["ko-KR"]) == "ko")
        #expect(InterfaceLanguage.system.resolved(["en-US"]) == "en")
        #expect(InterfaceLanguage.en.resolved(["ko-KR"]) == "en")
        #expect(InterfaceLanguage.ko.resolved(["en-US"]) == "ko")
        #expect(InterfaceLanguage.original["왼쪽 상단"] == "Top left")
    }

    /// Every text exists in both languages, and the English one has no Korean in it.
    @Test func bothLanguagesHaveEveryText() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources").standardizedFileURL
        let en = try #require(NSDictionary(contentsOf: folder.appendingPathComponent("en.lproj/Localizable.strings")) as? [String: String])
        let ko = try #require(NSDictionary(contentsOf: folder.appendingPathComponent("ko.lproj/Localizable.strings")) as? [String: String])
        #expect(Set(en.keys).symmetricDifference(ko.keys).isEmpty)
        #expect(en.filter { $0.value.range(of: "[가-힣]", options: .regularExpression) != nil }.isEmpty)
        #expect(ko["Click to stop"] == "클릭하여 중지" && ko["Taken as the next thing to do: %@"]?.contains("%@") == true)
    }

    /// What Settings shows from FreefallCore reads as Korean, names in the middle included.
    @Test func messagesFromTheCoreAreTranslated() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/ko.lproj/Localizable.strings").standardizedFileURL
        let ko = try #require(NSDictionary(contentsOf: file) as? [String: String])
        let words = { (s: String) in ko[s] ?? s }
        var shown = sfTemplates.map { $0.replacingOccurrences(of: "%@", with: "X") }
        for combo in ["cmd+space", "control+space", "escape", "k", "shift+cmd+3", "control+left"] {
            let keys = try #require(Shortcut(combo))
            shown.append(try #require(ShortcutRules.conflict(keys)).message)
        }
        shown.append(try #require(ShortcutRules.conflict(.defaultTalk, others: [.defaultTalk])).message)
        for app in [nil, "Safari"] as [String?] {
            for who in [[], ["OpenAI"], ["OpenAI", "Google"]] {
                for active in [true, false] {
                    for local in [true, false] {
                        shown.append(Disclosure.indicator(capture: .screen, targetApp: nil, recipients: who, active: active, voiceLocal: local))
                        shown.append(Disclosure.indicator(capture: .app, targetApp: app, recipients: who, active: active, voiceLocal: local))
                    }
                }
            }
        }
        shown += [Disclosure.memorySent, Disclosure.memoryLocal, Disclosure.appNotesLine(recipient: "OpenAI"),
                  Disclosure.appNotesLine(recipient: nil), DiagnosticReport.contents, BrainLaunch.ownBrainMissingNote,
                  BrainLaunch.foreignListenerNote(url: "ws://127.0.0.1:8765/v1/session"), BrainLaunch.portsTakenMessage(port: 8765, count: 10)]
        shown += [try #require(Disclosure.newRecipientsLine(["Anthropic"])), BrainLaunch.notInstalledMessage,
                  BrainLaunch.externalBrainNote(brainURL: "ws://127.0.0.1:1", provider: "OpenRouter", keySaved: true),
                  BrainLaunch.externalBrainNote(brainURL: "ws://127.0.0.1:1", provider: "OpenRouter", keySaved: false)]
        shown += ["No module named x", "already in use", "must be private", "SyntaxError", "boom", ""].map { BrainLaunch.explain(logTail: $0, port: 1) }
        shown.append(BrainLaunch.explain(logTail: "No module named x", port: 1, bundled: true))
        shown += PointerTolerance.allCases.flatMap { [$0.title, $0.note] }
        for s in shown {
            let text = sfMessage(s, words: words)
            #expect(text != s && text.contains { ("가"..."힣").contains($0) } && !text.contains("%"), "\(s)")
        }
        #expect(sfMessage("Remove all notes for Draw and Paint?", words: words).contains("Draw and Paint"))
        #expect(sfMessage("⌘Space is used by macOS for Quit.", words: words).hasSuffix("종료"))
        #expect(sfMessage("⌘Space is used by macOS for Quit.", words: { $0 }) == "⌘Space is used by macOS for Quit.")
    }
}
