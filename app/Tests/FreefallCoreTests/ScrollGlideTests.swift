import Testing
@testable import FreefallCore

/// A scroll moves as far as asked in every app, in small steps.
struct ScrollGlideTests {
    @Test func stepsAddUpAndSlowDown() {
        for far in [-2000, -600, -37, -1, 5, 900] {
            let steps = EventPlanner.glide(0, far)
            #expect(steps.reduce(0) { $0 + $1.y } == far && steps.count <= 18)
            #expect(abs(steps[0].y) >= abs(steps[steps.count - 1].y))
        }
        #expect(EventPlanner.glide(0, 0).isEmpty)
        #expect(EventPlanner.glide(300, -600).reduce(0) { $0 + $1.x } == 300)
    }

    @Test func theDistanceFollowsTheSizeOfThePicture() throws {
        // The picture shows the display at half its size.
        let half = Mapping(shotW: 400, shotH: 300, display: DisplayGeometry(id: 1, x: 0, y: 0, widthPt: 800, heightPt: 600, scale: 1))
        var held = HeldState()
        let wheel = try EventPlanner.plan(.scroll(x: 10, y: 10, dx: 0, dy: 300), mapping: half, held: &held)[1]
        #expect(wheel.pointsY == -600 && wheel.pointsX == 0)
        held.keys = ["cmd"]
        let zoom = try EventPlanner.plan(.scroll(x: 10, y: 10, dx: 0, dy: 300), mapping: half, held: &held)[1]
        #expect(zoom.pointsY == 0 && zoom.dy == -8, "a zoom stays one wheel event")
    }
}
