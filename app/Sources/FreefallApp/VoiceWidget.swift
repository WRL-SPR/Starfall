import AppKit
import Combine
import FreefallClient
import SwiftUI

/// Keep the compact control independent of pointer and per-frame pose updates.
final class VoiceWidget {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 72, height: 72),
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
            Text(verbatim: caption.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            Text(verbatim: caption.text).font(.system(size: 17, weight: .medium)).foregroundStyle(.primary)
                .lineLimit(7).truncationMode(.head).fixedSize(horizontal: false, vertical: true)
        }.padding(15).frame(width: width, alignment: .leading)
         .modifier(CaptionGlass()).padding(8))
        let h = view.fittingSize.height
        let top = anchor.y + (point == nil ? 8 : 32)
        let y = top + h < frame.maxY - 10 ? top : anchor.y - h - (point == nil ? 70 : 32)
        let w = width + 16
        let x = min(max(frame.minX + 12, anchor.x - w/2), frame.maxX - w - 12)
        card.contentView = view
        card.setFrame(NSRect(x: x, y: max(frame.minY + 8, y), width: w, height: h), display: true)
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
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 36, y: screen.visibleFrame.minY + 14))
        }
        panel.setFrameAutosaveName("FreefallGlassOrb")
        let model = state.overlay.model
        updates = state.$listening.combineLatest(model.$state, model.$confirm.map { $0 != nil }.removeDuplicates(), state.$live)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] listening, phase, confirming, live in
                guard let self else { return }
                let busy = phase == .thinking || phase == .working || (self.state.conversation && !listening)
                let title = confirming ? "승인 대기" : live ? "Live" : listening ? "듣는 중" :
                    busy ? "처리 중" : phase == .error ? "다시 시도" : "음성 명령"
                let icon = confirming ? "hand.raised.fill" : listening || live ? "waveform" :
                    busy ? "stop.fill" : "mic.fill"
                let view = VoiceControl(model: self.state.overlay.model, title: title, icon: icon, active: listening || live,
                                        locked: confirming || live) { [weak self] in
                    guard let self, self.state.overlay.model.confirm == nil, !self.state.live else { return }
                    if self.state.conversation { self.state.stop() }
                    else if self.state.listening { self.state.stopListening() }
                    else if busy { self.state.stop() }
                    else { self.state.beginConversation() }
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

private struct InputBars: View {
    @ObservedObject var model: BuddyModel
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                Capsule().fill(.red.gradient).frame(width: 3.5, height: 5 + (1 - Double(abs(i-2))*0.26) * (4 + 20*model.micLevel))
            }
        }
    }
}

private struct FreefallMark: View {
    var body: some View {
        Canvas { context, _ in
            var wing = Path()
            wing.move(to: CGPoint(x: 2, y: 8))
            wing.addQuadCurve(to: CGPoint(x: 27, y: 8), control: CGPoint(x: 14.5, y: -4))
            wing.addLine(to: CGPoint(x: 17, y: 24))
            wing.addQuadCurve(to: CGPoint(x: 12, y: 24), control: CGPoint(x: 14.5, y: 28))
            wing.closeSubpath()
            context.fill(wing, with: .linearGradient(Gradient(colors: [.cyan, .blue, .indigo]),
                startPoint: .zero, endPoint: CGPoint(x: 22, y: 26)))
            var trail = Path()
            trail.move(to: CGPoint(x: 8, y: 9))
            trail.addQuadCurve(to: CGPoint(x: 21, y: 9), control: CGPoint(x: 14.5, y: 17))
            context.stroke(trail, with: .color(.white), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
            context.fill(Path(ellipseIn: CGRect(x: 12.5, y: 16, width: 4, height: 4)), with: .color(.white))
        }.frame(width: 29, height: 29)
    }
}

private struct VoiceControl: View {
    let model: BuddyModel
    let title: String
    let icon: String
    let active: Bool
    let locked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if icon == "waveform" { InputBars(model: model) }
                else if icon == "mic.fill" { FreefallMark() }
                else { Image(systemName: icon).font(.system(size: 19, weight: .medium)) }
            }
                .frame(width: 52, height: 52)
                .contentShape(Circle())
                .modifier(OrbGlass(active: active))
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .accessibilityLabel(title)
        .help(active ? "대화 종료" : icon == "stop.fill" ? "중지" : "연속 대화 시작 · 1초 쉬면 전송")
        .frame(width: 72, height: 72)
    }
}

private struct OrbGlass: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(active ? Color.red.opacity(0.12) : nil).interactive(), in: Circle())
        } else { content.background(.regularMaterial, in: Circle()) }
    }
}

private struct CaptionGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else { content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22)) }
    }
}
