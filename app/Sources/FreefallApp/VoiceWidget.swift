import AppKit
import Combine
import FreefallClient
import SwiftUI

/// Keep the compact control independent of pointer and per-frame pose updates.
final class VoiceWidget {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 166, height: 60),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var updates: AnyCancellable?
    private let state: AppState
    private var subtitles: AnyCancellable?
    private var expiry: DispatchWorkItem?
    private let card = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)

    private func display(_ caption: AppState.Caption?) {
        expiry?.cancel()
        guard let caption, !caption.text.isEmpty else { card.orderOut(nil); return }
        let point = caption.point.map { CGPoint(x: $0.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - $0.y) }
        let anchor = point ?? CGPoint(x: panel.frame.midX, y: panel.frame.maxY)
        guard let frame = (NSScreen.screens.first { $0.frame.contains(anchor) } ?? panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let width = min(440, frame.width - 32)
        let view = NSHostingView(rootView: VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: caption.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.mint)
            Text(verbatim: caption.text).font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                .lineLimit(7).truncationMode(.head).fixedSize(horizontal: false, vertical: true)
        }.padding(15).frame(width: width, alignment: .leading)
         .background(Color.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 17)))
        let h = view.fittingSize.height
        let top = anchor.y + (point == nil ? 8 : 32)
        let y = top + h < frame.maxY - 10 ? top : anchor.y - h - (point == nil ? 70 : 32)
        let x = min(max(frame.minX + 12, anchor.x - width/2), frame.maxX - width - 12)
        card.contentView = view
        card.setFrame(NSRect(x: x, y: max(frame.minY + 8, y), width: width, height: h), display: true)
        card.orderFrontRegardless()
        let hide = DispatchWorkItem { [weak self] in self?.card.orderOut(nil) }
        expiry = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + min(18, 6 + Double(caption.text.count)/14), execute: hide)
    }

    init(_ state: AppState) {
        self.state = state
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.sharingType = .none
        panel.isMovableByWindowBackground = true
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 83, y: screen.visibleFrame.minY + 14))
        }
        panel.setFrameAutosaveName("FreefallVoiceWidget")
        let model = state.overlay.model
        updates = state.$listening.combineLatest(model.$state, model.$confirm.map { $0 != nil }.removeDuplicates(), state.$live)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] listening, phase, confirming, live in
                guard let self else { return }
                let busy = phase == .thinking || phase == .working
                let title = confirming ? "승인 대기" : live ? "Live" : listening ? "듣는 중" :
                    busy ? "처리 중" : phase == .error ? "다시 시도" : "음성 명령"
                let icon = confirming ? "hand.raised.fill" : listening || live ? "waveform" :
                    busy ? "stop.fill" : "mic.fill"
                let view = VoiceControl(title: title, icon: icon, active: listening || live,
                                        locked: confirming || live) { [weak self] in
                    guard let self, self.state.overlay.model.confirm == nil, !self.state.live else { return }
                    if self.state.listening { self.state.stopListening() }
                    else if busy { self.state.stop() }
                    else { self.state.startListening() }
                }
                self.panel.contentView = NSHostingView(rootView: view)
            }
        card.backgroundColor = .clear
        card.isOpaque = false
        card.level = .floating
        card.isReleasedWhenClosed = false
        card.ignoresMouseEvents = true
        card.hidesOnDeactivate = false
        card.sharingType = .none
        card.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        subtitles = state.$subtitle.receive(on: DispatchQueue.main).sink { [weak self] in self?.display($0) }
        panel.orderFrontRegardless()
    }
}

private struct VoiceControl: View {
    let title: String
    let icon: String
    let active: Bool
    let locked: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").font(.caption).foregroundStyle(.secondary)
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: icon).foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(active ? Color.red : Color.indigo, in: Circle())
                    Text(title).font(.system(size: 13, weight: .semibold)).frame(width: 66)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(locked)
            .help(active ? "녹음 마치기" : "음성 명령 · ⌃⇧Space")
        }
        .frame(width: 150, height: 44)
        .modifier(WidgetMaterial())
        .frame(width: 166, height: 60)
    }
}

private struct WidgetMaterial: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}
