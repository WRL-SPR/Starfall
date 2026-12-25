import Foundation
import Testing
@testable import FreefallApp

struct TurnDetectorTests {
    @Test func pauseAndSilence() {
        var d = TurnDetector()
        let silent = Data(count: 1920)
        let loud = Data(repeating: 8, count: 1920)
        for _ in 0..<50 { if case .wait = d.feed(silent) {} else { Issue.record("silence") } }
        _ = d.feed(loud); _ = d.feed(loud)
        guard case .begin(let lead) = d.feed(loud) else { Issue.record("onset"); return }
        #expect(lead.count == 19200)
        for _ in 0..<36 { if case .append = d.feed(silent) {} else { Issue.record("early") } }
        _ = d.feed(loud)
        for _ in 0..<44 { _ = d.feed(silent) }
        if case .submit = d.feed(silent) {} else { Issue.record("endpoint") }
    }
    @Test func koreanClauseBoundary() {
        for (caption, count) in [("계산기를 열어서…", 80), ("계산해 줘.", 30), ("계산기", 45)] {
            var d = TurnDetector()
            for _ in 0..<3 { _ = d.feed(Data(repeating: 8, count: 1920)) }
            d.updateCaption(caption)
            for _ in 1..<count {
                if case .append = d.feed(Data(count: 1920)) {} else { Issue.record("premature send") }
            }
            if case .submit = d.feed(Data(count: 1920)) {} else { Issue.record("missing endpoint") }
        }
    }
    @Test func waitsForSpeechWithoutLimitAndEndsALongTurn() {
        var d = TurnDetector()
        let silent = Data(count: 1920), loud = Data(repeating: 8, count: 1920)
        for _ in 0..<3000 { if case .wait = d.feed(silent) {} else { Issue.record("two minutes of silence") } }
        _ = d.feed(loud); _ = d.feed(loud)
        guard case .begin = d.feed(loud) else { Issue.record("onset"); return }
        for _ in 0..<1124 { if case .append = d.feed(loud) {} else { Issue.record("cut off") } }
        if case .submit = d.feed(loud) {} else { Issue.record("45 s in one turn") }
    }

    @Test func wordsAsTheyAreSpokenEndATurnSooner() {
        for (caption, count) in [("사파리 열어 줘.", 23), ("사파리", 35), ("계산기를 열어서", 65)] {
            var d = TurnDetector()
            for _ in 0..<3 { _ = d.feed(Data(repeating: 8, count: 1920)) }
            d.updateCaption(caption, live: true)
            for _ in 1..<count { if case .append = d.feed(Data(count: 1920)) {} else { Issue.record("premature send") } }
            if case .submit = d.feed(Data(count: 1920)) {} else { Issue.record("missing endpoint") }
        }
    }
    @Test func aNoisyRoomStillEndsATurn() {
        var d = TurnDetector()
        let loud = Data(repeating: 8, count: 1920)
        for _ in 0..<3 { _ = d.feed(loud) }
        d.updateCaption("소리 좀 줄여 줘", live: true)
        for _ in 0..<40 { if case .append = d.feed(loud) {} else { Issue.record("too early") } }
        d.updateCaption("소리 좀 줄여 줘 그리고 음악 꺼 줘", live: true)  // still talking
        for _ in 1..<48 { if case .append = d.feed(loud) {} else { Issue.record("cut off") } }
        if case .submit = d.feed(loud) {} else { Issue.record("never ends") }
    }
}
