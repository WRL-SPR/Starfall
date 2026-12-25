import AppKit
import SwiftUI
import Testing
@testable import FreefallApp

/// The nebula of the widget, drawn off screen. With NEBULA_SHEET set to a
/// file it also writes a contact sheet: a row for each mood.
@MainActor struct NebulaTests {
    private func moment(_ mood: Nebula.Mood, after seconds: Double, voice: Double = 0) -> Nebula {
        var n = Nebula(mood: mood)
        for _ in 0..<Int(seconds * 30) { n.advance(1.0 / 30, mood: mood, voice: voice) }
        return n
    }

    private func pixels(_ n: Nebula) throws -> NSBitmapImageRep {
        let view = Canvas { Nebula.draw(&$0, size: $1, nebula: n) }.frame(width: 112, height: 104)
        return NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: view).cgImage))
    }

    @Test func movesAndStaysInsideItsFrame() throws {
        for mood in [Nebula.Mood.listening, .thinking, .acting] {
            let a = try pixels(moment(mood, after: 1, voice: 1)), b = try pixels(moment(mood, after: 1.5, voice: 1))
            #expect(a.tiffRepresentation != b.tiffRepresentation)
            #expect((a.colorAt(x: 56, y: 52)?.alphaComponent ?? 0) > 0.9)
            for (x, y) in [(0, 0), (111, 0), (0, 103), (111, 103), (0, 52), (111, 52)] {
                #expect((a.colorAt(x: x, y: y)?.alphaComponent ?? 1) < 0.12, "cut off at \(x),\(y)")
            }
        }
    }

    /// Star and aura grow with the voice, and shrink again after it.
    @Test func swellsWithTheVoiceAndBreathesWithoutIt() {
        var n = moment(.listening, after: 2), rest: [Double] = []
        for _ in 0..<90 { n.advance(1.0 / 30, mood: .listening, voice: 0); rest.append(n.scale) }
        #expect(rest.max()! - rest.min()! > 0.1 && rest.max()! < 0.9)
        for _ in 0..<5 { n.advance(1.0 / 30, mood: .listening, voice: 1) }
        #expect(n.swell > 1.15)
        for _ in 0..<15 { n.advance(1.0 / 30, mood: .listening, voice: 0) }
        #expect(n.swell < 0.85)
    }

    @Test func roomNoiseIsNotAVoice() {
        for room in [0.05, 0.35] {
            var l = Loudness()
            for i in 0..<150 { _ = l.voice(room + (i % 2 == 0 ? 0 : 0.04), 1.0 / 30) }
            #expect(l.voice(room + 0.04, 1.0 / 30) == 0)
            #expect(l.voice(room + 0.35, 1.0 / 30) > 0.7)
        }
    }

    @Test func aNewMoodDoesNotJump() {
        var n = moment(.thinking, after: 2)
        let before = n
        n.advance(1.0 / 30, mood: .acting, voice: 0)
        #expect(abs(n.energy - before.energy) < 0.1 && abs(n.hand - before.hand) < 0.2 && n.flow - before.flow < 0.1)
        for _ in 0..<90 { n.advance(1.0 / 30, mood: .acting, voice: 0) }
        #expect(n.hand > 0.9 && n.mind < 0.05)
    }

    @Test func contactSheet() throws {
        guard let path = ProcessInfo.processInfo.environment["NEBULA_SHEET"] else { return }
        let rows: [(Nebula.Mood, Double)] = [(.listening, 0), (.listening, -1), (.thinking, 0), (.acting, 0)]
        let sheet = HStack(spacing: 0) {
            ForEach([Color(white: 0.12), Color(white: 0.95)], id: \.self) { back in
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(0..<6, id: \.self) { i in
                                // -1: a voice that rises and falls from picture to picture
                                let voice = rows[r].1 < 0 ? [0, 0.35, 0.7, 1, 0.5, 0.1][i] : rows[r].1
                                let n = moment(rows[r].0, after: 1 + 0.27 * Double(i), voice: voice)
                                Canvas { Nebula.draw(&$0, size: $1, nebula: n) }.frame(width: 112, height: 104)
                            }
                        }
                    }
                }.background(back)
            }
        }
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 1
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        try #require(image.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
    }
}
