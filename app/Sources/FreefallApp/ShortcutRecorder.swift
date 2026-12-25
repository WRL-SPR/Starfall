import AppKit
import Carbon
import FreefallCore
import SwiftUI

/// Shows a shortcut and records a new one: press Change, then the keys.
/// Esc cancels. A shortcut macOS already uses is refused with the reason;
/// so is one that switches the input source on this Mac.
struct ShortcutRecorder: View {
    var current: Shortcut?
    /// The other Freefall shortcuts: a new one must differ from each.
    var others: [Shortcut?]
    var clearable: Bool
    var onSet: (Shortcut?) -> Void

    /// Turns Starfall's own shortcuts off and on: a registered one never reaches the recorder.
    static var pause: (Bool) -> Void = { _ in }
    private static var cancel: (() -> Void)?  // the recorder in use; there is one at a time

    @ViewState private var recording = false
    @ViewState private var held = ""  // ⌃⌥⇧⌘ pressed so far
    @ViewState private var systemKeys: UnsafeMutableRawPointer?
    @ViewState private var monitor: Any?
    @ViewState private var problem: ShortcutRules.Conflict?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Keycap(text: recording ? (held.isEmpty ? sfText("Press keys") : held + " + …") : current?.display ?? sfText("None"))
                Button(sfText(recording ? "Cancel" : "Change")) { recording ? stop() : start() }
                if clearable, current != nil, !recording {
                    Button(sfText("Remove")) {
                        problem = nil
                        onSet(nil)
                    }
                }
            }
            if let p = problem ?? current.flatMap({ ShortcutRules.conflict($0, others: others.compactMap { $0 }) }) {
                Text(sfMessage(p.message)).font(T.caption).foregroundStyle(p.blocking ? P.cutawayText : P.holdText)
                    .multilineTextAlignment(.trailing).frame(maxWidth: 280, alignment: .trailing)
            }
        }
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    func start() {
        Self.cancel?()
        Self.cancel = stop
        problem = nil
        held = ""
        recording = true
        Self.pause(true)
        // macOS keeps ⌃Space and the like for itself unless they are off; it turns them on again when the app leaves the front.
        systemKeys = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled))
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { e in
            let modifiers = Shortcut.modifiers(fromFlags: UInt64(e.modifierFlags.rawValue))
            if e.type == .flagsChanged {
                held = modifiers.sorted().map(\.symbol).joined()
                return e
            }
            let s = Shortcut(keyCode: e.keyCode, modifiers: modifiers)
            if s.keyCode == Shortcut.escapeKeyCode && s.modifiers.isEmpty {
                stop()
                return nil
            }
            let c = SystemShortcuts.holds(s, symbolicHotKeys: AppState.symbolicHotKeys, keyboardSources: AppState.keyboardSources)
                ? ShortcutRules.Conflict(message: SystemShortcuts.note(s), blocking: true)
                : ShortcutRules.conflict(s, others: others.compactMap { $0 })
            problem = c
            if !(c?.blocking ?? false) { onSet(s) }
            stop()
            return nil  // the recorded keys go nowhere else
        }
    }

    func stop() {
        guard recording else { return }
        recording = false
        Self.cancel = nil
        if let k = systemKeys { PopSymbolicHotKeyMode(k) }
        systemKeys = nil
        Self.pause(false)
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }
}
