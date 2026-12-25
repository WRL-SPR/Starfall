import AppKit
import Testing
@testable import FreefallClient
@testable import FreefallCore

/// A request that works in a browser clicks as a hand does: the browser in
/// front, the real pointer, and the pointer back afterwards.
struct RealClickTests {
    let browser: pid_t = 42, other: pid_t = 7
    let page = StackedWindow(x: 0, y: 0, w: 800, h: 600, isTarget: true, owner: "Browser")
    let cover = StackedWindow(x: 0, y: 0, w: 800, h: 600, isTarget: false, owner: "Other")

    func working(front: Bool = true, comes: Bool = true, stack: [StackedWindow]? = nil) -> (Executor, RecordingPoster, () -> Int) {
        let poster = RecordingPoster()
        let e = Executor(mode: .background, poster: poster)
        var ahead = front, asked = 0
        e.focusPID = browser
        e.drawsWebPages = { $0 == 42 }
        e.frontmostWait = 0.05
        e.frontmostPID = { ahead ? 42 : 7 }
        e.activate = { pid in
            asked += 1
            ahead = pid == 42 && comes
        }
        e.pageHit = { _, _ in nil }
        (e.sinceUserKey, e.userDragging, e.settleBeforeGivingBack) = ({ 1000 }, { false }, 0)
        e.windowsInFront = { _ in stack ?? [self.page] }
        e.pointerLocation = { (5, 6) }
        e.typesIntoSecureField = { false }
        return (e, poster, { asked })
    }

    let map = Mapping(shotW: 400, shotH: 300, display: DisplayGeometry(id: 1, x: 0, y: 0, widthPt: 800, heightPt: 600, scale: 1))

    @Test func clicksTheRealWindowAndReturnsThePointer() {
        for front in [true, false] {
            let (e, poster, asked) = working(front: front)
            let out = e.execute(.click(x: 100, y: 50, button: .left, count: 1), mapping: map)
            #expect(out.ok && out.via == "hid-events" && asked() == (front ? 0 : 2), "the front goes back to the user")
            #expect(e.frontmostPID() == (front ? 42 : 7))
            #expect(poster.log.map(\.0.kind) == [.mouseMove, .mouseDown, .mouseUp, .mouseMove])
            #expect(poster.log.allSatisfy { $0.1 == .system })
            #expect(poster.log[1].0.x == 201 && poster.log[1].0.y == 101)
            #expect(poster.log[3].0.x == 5 && poster.log[3].0.y == 6)
        }
    }

    @Test func scrollsAndDoubleClicksToo() {
        for command in [Command.scroll(x: 10, y: 10, dx: 0, dy: 300), .double(x: 10, y: 10)] {
            let (e, poster, _) = working()
            #expect(e.execute(command, mapping: map).via == "hid-events")
            #expect(poster.log.allSatisfy { $0.1 == .system })
        }
    }

    /// The wheel needs no front at all, and a hidden page stays in front only
    /// while the user does nothing else.
    @Test func theUsersAppKeepsTheFront() {
        let (e, _, asked) = working(front: false)
        #expect(e.execute(.scroll(x: 10, y: 10, dx: 0, dy: 300), mapping: map).ok && asked() == 0)
        for typing in [false, true] {
            let (hidden, _, _) = working(front: false)
            hidden.showsWindow = { _ in false }
            hidden.beginSharing()
            if typing {
                usleep(600_000)
                hidden.sinceUserKey = { 0.05 }
            }
            #expect(hidden.execute(.double(x: 10, y: 10), mapping: map).ok)
            #expect(hidden.frontmostPID() == (typing ? 7 : 42), "typing \(typing), working \(hidden.userIsWorking)")
        }
    }

    @Test func showsHowMuchOfAWindowIsUncovered() {
        #expect(Executor.visibleShare([page]) == 1 && Executor.visibleShare([cover, page]) == 0 && Executor.visibleShare([]) == 0)
        let half = StackedWindow(x: 0, y: 0, w: 400, h: 600, isTarget: false, owner: "Other")
        #expect(Executor.visibleShare([half, page]) == 0.5)
    }

    /// Never a click on another app, and never a "done" for a click that was not sent.
    @Test func coveredOrBehindMeansNoClickAndAnError() {
        let (covered, a, _) = working(stack: [cover, page])
        let out = covered.execute(.click(x: 100, y: 50, button: .left, count: 1), mapping: map)
        #expect(!out.ok && out.error?.hasPrefix("off_target_window") == true && a.log.isEmpty)
        let (behind, b, _) = working(front: false, comes: false)
        for command in [Command.click(x: 100, y: 50, button: .left, count: 1), .press(keys: ["return"]), .type(text: "a")] {
            let out = behind.execute(command, mapping: map)
            #expect(!out.ok && out.error?.hasPrefix("target_not_front") == true && b.log.isEmpty)
        }
    }

    @Test func bundleIdsMatchInAnyCase() {
        #expect(SecureFieldMask.wantsManualAccessibility(bundleID: "at.studio.asidebrowser", electron: false))
        #expect(SecureFieldMask.wantsManualAccessibility(bundleID: "at.studio.AsideBrowser", electron: false))
        #expect(!SecureFieldMask.wantsManualAccessibility(bundleID: "com.apple.calculator", electron: false))
    }

    /// "in Safari" opens Safari, whatever the default browser is, and what
    /// follows goes to Safari.
    @Test func aLinkOpensInTheBrowserNamed() {
        let e = Executor(mode: .background, poster: RecordingPoster())
        var opened: [OpenTarget] = []
        e.resolveOpen = { $0 == "Safari" ? .app(path: "/Applications/Safari.app") : $0 == "Notes" ? .app(path: "/Applications/Notes.app") : nil }
        e.opensLinks = { app, _ in app.lastPathComponent == "Safari.app" }
        e.performOpen = { target, _ in opened.append(target); return nil }
        e.runningPID = { $0 == "/Applications/Safari.app" ? 42 : 7 }
        e.defaultHandler = { _ in URL(fileURLWithPath: "/Applications/Aside.app") }
        let link = "https://www.youtube.com/@name/videos"
        #expect(e.execute(.open(target: "Safari " + link), mapping: nil).ok)
        #expect(opened == [.link(url: URL(string: link)!, browser: URL(fileURLWithPath: "/Applications/Safari.app"))] && e.lastPID == 42)
        #expect(e.execute(.open(target: link), mapping: nil).ok && e.lastPID == 7)
        #expect(e.execute(.open(target: "Notes " + link), mapping: nil).error == "open_not_a_browser")
        #expect(e.execute(.open(target: "Nothing " + link), mapping: nil).error == "open_not_found")
        #expect(opened.count == 2)
    }

    /// Safari's place in Applications is a link; it runs from elsewhere.
    @Test func safariIsFoundWhereItRuns() throws {
        let e = Executor(mode: .background, poster: RecordingPoster())
        let running = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.Safari" }?.processIdentifier
        #expect(e.runningPID("/Applications/Safari.app") == running)
        #expect(e.opensLinks(URL(fileURLWithPath: "/Applications/Safari.app"), URL(string: "https://example.com")!))
        #expect(!e.opensLinks(URL(fileURLWithPath: "/System/Applications/Calculator.app"), URL(string: "https://example.com")!))
    }

    /// A settings page opens by its name; every page listed exists on this Mac's macOS.
    @Test func aSettingsPageOpensByName() throws {
        let e = Executor(mode: .background, poster: RecordingPoster())
        var opened: [OpenTarget] = []
        e.performOpen = { target, _ in opened.append(target); return nil }
        #expect(e.execute(.open(target: "System Settings > Desktop & Dock"), mapping: nil).ok)
        #expect(opened == [.link(url: URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!, browser: nil)])
        #expect(!e.execute(.open(target: "System Settings > Nothing"), mapping: nil).ok)
        #expect(e.execute(.open(target: "x-apple.systempreferences:com.apple.Desktop-Settings.extension"), mapping: nil).error == "open_scheme_refused")
        #expect(opened.count == 1)
        #expect(e.defaultHandler(OpenTarget.settingsPage("System Settings > Trackpad")!)?.lastPathComponent == "System Settings.app")
        let folder = "/System/Library/ExtensionKit/Extensions"
        let here = Set(try FileManager.default.contentsOfDirectory(atPath: folder).compactMap { Bundle(path: folder + "/" + $0)?.bundleIdentifier })
        #expect(OpenTarget.settingsPages.values.filter { !here.contains($0) } == [])
    }

    /// Menu shortcuts come out as `press` takes them.
    @Test func menuShortcutsAreKeysToPress() {
        #expect(AXSearch.shortcut(char: "N", code: nil, modifiers: 0) == "cmd+n")
        #expect(AXSearch.shortcut(char: "N", code: 45, modifiers: 1) == "shift+cmd+n")
        #expect(AXSearch.shortcut(char: "", code: 124, modifiers: 2) == "option+cmd+right")
        #expect(AXSearch.shortcut(char: "\u{8}", code: 51, modifiers: 0) == "cmd+delete")
        #expect(AXSearch.shortcut(char: "\t", code: 48, modifiers: 12) == "control+tab")
        for (c, m) in [("", 0), ("a", 8), ("F", 16), ("ㄱ", 0)] { #expect(AXSearch.shortcut(char: c, code: nil, modifiers: m) == nil) }
        for k in ["shift+cmd+n", "option+cmd+right", "control+tab"] { #expect(Keys.parseCombo(k) != nil) }
    }

    /// A blocked click in any other app is a failure too, never a click that
    /// is reported and did nothing.
    @Test func aBlockedClickIsNeverReportedAsDone() {
        let (e, poster, _) = working(stack: [cover, page])
        e.drawsWebPages = { _ in false }
        e.clickOwner = { _ in 7 }
        let out = e.execute(.click(x: 100, y: 50, button: .left, count: 1), mapping: map)
        #expect(!out.ok && out.error?.hasPrefix("off_target_window") == true && poster.log.isEmpty)
    }

    /// Notification Center's clear window covers the whole screen and every
    /// click goes through it: it blocked each real click in every app.
    @Test func aClearWindowOverTheScreenDoesNotBlockTheClick() {
        let (e, poster, _) = working(stack: [cover, page])
        e.clickOwner = { _ in 42 }
        #expect(e.execute(.click(x: 100, y: 50, button: .left, count: 1), mapping: map).via == "hid-events")
        #expect(poster.log.map(\.0.kind) == [.mouseMove, .mouseDown, .mouseUp, .mouseMove] && e.showsWindow(42))

        let (covered, silent, _) = working(stack: [cover, page])
        covered.clickOwner = { _ in 7 }
        let out = covered.execute(.click(x: 100, y: 50, button: .left, count: 1), mapping: map)
        #expect(!out.ok && silent.log.isEmpty && !covered.showsWindow(42), "a window that takes the click still blocks it")
    }
}
