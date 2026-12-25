import AppKit

/// Starfall's own floating panels (the widget, the answer lines). They let a
/// click of Starfall's through to the app below them, for that click only.
enum OwnPanels {
    private final class Aside { var windows: [NSWindow] = [] }  // main thread only

    /// Call off the main thread. The returned closure puts them back.
    static func stepAside(_ points: [CGPoint]) -> () -> Void {
        guard !Thread.isMainThread, !points.isEmpty else { return {} }
        let aside = Aside(), ready = DispatchSemaphore(value: 0)
        // Never `main.sync`: Stop waits on this queue from the main thread.
        DispatchQueue.main.async {
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            aside.windows = (NSApp?.windows ?? []).filter { w in
                w.isVisible && !w.ignoresMouseEvents && points.contains { w.frame.contains(CGPoint(x: $0.x, y: top - $0.y)) }
            }
            for w in aside.windows { w.ignoresMouseEvents = true }
            if !aside.windows.isEmpty { usleep(15_000) }  // the window server takes the change over
            ready.signal()
        }
        _ = ready.wait(timeout: .now() + 0.15)
        return {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { for w in aside.windows { w.ignoresMouseEvents = false } }
        }
    }
}
