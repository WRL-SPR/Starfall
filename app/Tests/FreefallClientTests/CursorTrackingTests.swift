import Testing
import CoreGraphics
@testable import FreefallClient

struct CursorTrackingTests {
    @Test func eventMaskPreservesTakeoverAndEmergencyKeys() {
        let normal = UserInputTap.eventMask(observeMotion: true)
        let background = UserInputTap.eventMask(observeMotion: false)
        let motion = CGEventMask(1) << CGEventType.mouseMoved.rawValue
        #expect(normal == UserInputTap.mask)
        #expect((background ^ normal) == motion)
        #expect(background & motion == 0)
        #expect(background & (CGEventMask(1) << CGEventType.keyDown.rawValue) != 0)
    }
    @Test func testTrackingAtDifferentRefreshRates() {
        for rate in [60.0, 120.0, 144.0] {
            let model = BuddyModel()
            let start = BuddyModel.now
            for frame in 1...100 {
                let pointer = CGPoint(x: frame * 12, y: frame * 4)
                model.advance(pointer: pointer, now: start + Double(frame) / rate)
                #expect(model.pose.tip.x == pointer.x + Theme.Buddy.restOffset.width)
                #expect(model.pose.tip.y == pointer.y + Theme.Buddy.restOffset.height)
            }
            let pose = model.pose
            model.advance(pointer: CGPoint(x: 1200, y: 400), now: start + 101 / rate)
            #expect(model.pose == pose)
        }
    }
}
