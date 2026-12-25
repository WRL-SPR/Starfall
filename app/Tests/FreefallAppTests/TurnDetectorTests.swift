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
        for _ in 0..<20 { if case .append = d.feed(silent) {} else { Issue.record("early") } }
        _ = d.feed(loud)
        for _ in 0..<24 { _ = d.feed(silent) }
        if case .submit = d.feed(silent) {} else { Issue.record("endpoint") }
    }
    @Test func idleTimeout() {
        var d = TurnDetector()
        let silent = Data(count: 1920)
        for _ in 0..<1124 { _ = d.feed(silent) }
        if case .timeout = d.feed(silent) {} else { Issue.record("timeout") }
    }
}
