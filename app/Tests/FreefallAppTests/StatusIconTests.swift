import AppKit
import Testing
@testable import FreefallApp

struct StatusIconTests {
    @MainActor @Test func starAtRestAndDuringWork() throws {
        for active in [false, true] {
            let icon = StatusIcon.image(running: active)
            #expect(icon.isTemplate == !active)
            #expect(icon.size == NSSize(width: 18, height: 18))
            let data = try #require(icon.tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: data))
            let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
            let center = try #require(bitmap.colorAt(x: w/2, y: h/2))
            #expect(center.alphaComponent > 0.95)
            for (x,y) in [(1,1),(1,h-2),(w-2,1),(w-2,h-2)] {
                let pixel = try #require(bitmap.colorAt(x: x, y: y))
                #expect(pixel.alphaComponent < 0.05)
            }
        }
    }
}
