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
    @Test func idleTimeout() {
        var d = TurnDetector()
        let silent = Data(count: 1920)
        for _ in 0..<1124 { _ = d.feed(silent) }
        if case .timeout = d.feed(silent) {} else { Issue.record("timeout") }
    }
}
