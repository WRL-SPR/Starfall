import Foundation
import Testing
@testable import FreefallApp

struct WidgetDockTests {
    @Test func placement() {
        for f in [CGRect(x: 0, y: 0, width: 5120, height: 1440), CGRect(x: -1280, y: 20, width: 1280, height: 700)] {
            let places = WidgetDock.allCases.map { $0.rect(in: f, expanded: false) }
            #expect(places.count == 8)
            for d in WidgetDock.allCases {
                let a = d.rect(in: f, expanded: false)
                let b = d.rect(in: f, expanded: true)
                #expect(f.contains(a) && f.contains(b))
                #expect(a.minY == b.minY)
                #expect(places.filter { $0 == a }.count == 1)
                #expect(a.minX == b.minX || a.maxX == b.maxX || a.midX == b.midX)
            }
            #expect(WidgetDock.top.rect(in: f, expanded: false).midX == f.midX)
        }
    }
}
