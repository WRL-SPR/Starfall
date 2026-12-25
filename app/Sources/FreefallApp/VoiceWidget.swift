import AppKit
import Combine
import FreefallClient
import SwiftUI

private final class OrbPanel: NSPanel {
    var editing = false
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.21 }
    override func resignKey() {
        super.resignKey()
        if editing { closeText?() }
    }
    override var canBecomeKey: Bool { editing }
    var typeText: (() -> Void)?
    var closeText: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { closeText?() }
    var tapped: (() -> Void)?
    var moved: (() -> Void)?
    private var start: CGPoint?
    private var origin = CGPoint.zero
    private var dragging = false

    override func sendEvent(_ event: NSEvent) {
        if editing {
            if event.type == .keyDown && event.keyCode == 53 && (firstResponder as? NSTextView)?.hasMarkedText() != true {
                closeText?()
            } else { super.sendEvent(event) }
            return
        }
        switch event.type {
        case .leftMouseDown:
            start = NSEvent.mouseLocation
            origin = frame.origin
            dragging = false
        case .leftMouseDragged, .leftMouseUp:
            guard let start else { return }
            let p = NSEvent.mouseLocation
            let dx = p.x - start.x, dy = p.y - start.y
            if hypot(dx, dy) >= 5 { dragging = true }
            if dragging, let bounds = (NSScreen.screens.first { $0.frame.contains(p) } ?? screen)?.visibleFrame {
                setFrameOrigin(CGPoint(x: min(max(origin.x+dx, bounds.minX), bounds.maxX-frame.width),
                                       y: min(max(origin.y+dy, bounds.minY), bounds.maxY-frame.height)))
            }
            if event.type == .leftMouseUp {
                self.start = nil
                if dragging {
                    saveFrame(usingName: "StarfallComposer")
                    moved?()
                } else if abs(start.y - frame.midY) <= 23 {
                    let dx = start.x - frame.midX
                    if dx < 67 && dx > -71 { typeText?() }
                    if dx >= 67 && dx < 120 { tapped?() }
                }
            }
        default: super.sendEvent(event)
        }
    }
}

/// Keep the compact control independent of pointer and per-frame pose updates.
final class VoiceWidget {
    private let panel = OrbPanel(contentRect: NSRect(x: 0, y: 0, width: 250, height: 68),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var updates: AnyCancellable?
    private let state: AppState
    private let presentation = ComposerState()
    private var home: CGRect = .zero
    private func resize(_ frame: CGRect) {
        panel.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    private func closeEditor() {
        guard panel.editing else { return }
        panel.editing = false
        presentation.editing = false
        panel.resignKey()
        resize(home)
        panel.setFrameAutosaveName("StarfallComposer")
    }
    private func edit() {
        guard !panel.editing, !state.live, !state.listening, state.overlay.model.confirm == nil,
              !state.conversation, let frame = panel.screen?.visibleFrame else { return }
        home = panel.frame
        card.orderOut(nil)
        panel.setFrameAutosaveName("")
        panel.editing = true
        let w = min(492, frame.width - 20)
        let x = max(frame.minX, min(home.midX - w/2, frame.maxX - w))
        resize(CGRect(x: x, y: home.minY, width: w, height: 68))
        panel.makeKeyAndOrderFront(nil)
        presentation.editing = true
    }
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
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.sharingType = .none
        panel.isMovableByWindowBackground = false
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 125, y: screen.visibleFrame.minY + 14))
        }
        panel.setFrameAutosaveName("StarfallComposer")
        panel.setFrameUsingName("StarfallComposer")
        panel.closeText = { [weak self] in self?.closeEditor() }
        panel.moved = { [weak self] in
            guard let self, self.card.isVisible, self.state.subtitle?.point == nil else { return }
            self.display(self.state.subtitle)
        }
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
                self.presentation.icon = icon
                self.presentation.title = title
                self.panel.typeText = { [weak self] in if !busy { self?.edit() } }
                if self.panel.editing && (busy || listening || confirming || live) { self.closeEditor() }
            }
        panel.tapped = { [weak self] in
            guard let self, self.state.overlay.model.confirm == nil, !self.state.live else { return }
            self.closeEditor()
            if self.state.conversation { self.state.stop() }
            else if self.state.listening { self.state.stopListening() }
            else if self.presentation.icon == "stop.fill" { self.state.stop() }
            else { self.state.beginConversation() }
        }
        let bar = ConversationBar(state: state, ui: presentation, close: { [weak self] in self?.closeEditor() },
                                  edit: { [weak self] in self?.panel.typeText?() },
                                  mic: { [weak self] in self?.panel.tapped?() })
        let host = NSHostingView(rootView: bar)
        host.sizingOptions = []
        panel.contentView = host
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

private final class ComposerState: ObservableObject {
    @Published var editing = false
    @Published var icon = "mic.fill"
    @Published var title = "말하기"
}

private struct ConversationBar: View {
    @ObservedObject var state: AppState
    @ObservedObject var ui: ComposerState
    let close: () -> Void
    let edit: () -> Void
    let mic: () -> Void
    @FocusState private var focused: Bool
    private func submit() {
        guard ui.editing, state.overlay.model.confirm == nil, !state.listening, !state.live,
              !state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        state.ask(state.draft)
        if state.draft.isEmpty { close() }
    }
    var body: some View {
        HStack(spacing: 6) {
            StarfallEmblem(model: state.overlay.model, listening: state.listening || state.live)
                .frame(width: 38, height: 44).help("Starfall · 끌어서 이동")
            Group {
                if ui.editing {
                    TextField("무엇을 도와드릴까요?", text: $state.draft)
                        .textFieldStyle(.plain).focused($focused).onSubmit(submit)
                        .onAppear { DispatchQueue.main.async { focused = true } }
                } else {
                    Button(action: edit) {
                        Text(verbatim: ui.icon == "mic.fill" ? (state.draft.isEmpty ? "무엇을 도와드릴까요?" : state.draft) : ui.title)
                            .lineLimit(1).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.help("클릭하여 입력")
                }
            }.font(.system(size: ui.editing ? 16 : 13)).frame(maxWidth: .infinity, alignment: .leading)
            if ui.editing && !state.draft.isEmpty {
                Button(action: submit) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 24)).foregroundStyle(Color.accentColor) }.help("보내기")
            }
            Button(action: mic) {
                Group {
                    if ui.icon == "waveform" { ListeningBars(model: state.overlay.model) }
                    else { Image(systemName: ui.icon).font(.system(size: 18, weight: .medium)) }
                }.frame(width: 38,height: 44).contentShape(Rectangle())
            }.disabled(state.live || ui.icon == "hand.raised.fill")
             .accessibilityLabel(ui.title).help(ui.icon == "mic.fill" ? "연속 대화 시작" : "중지")
        }
        .buttonStyle(.plain).padding(.horizontal, 7).frame(maxWidth: .infinity).frame(height: 50)
        .modifier(BarGlass()).padding(.horizontal, 8).frame(height: 68)
    }
}

private struct ListeningBars: View {
    @ObservedObject var model: BuddyModel
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<5, id: \.self) { i in
                let k = Double(2 - abs(i-2))
                Capsule().fill(LinearGradient(colors: [.cyan, .indigo], startPoint: .top, endPoint: .bottom)).frame(width: 2.8, height: 4 + k*3 + (5+k*4)*model.micLevel)
            }
        }
    }
}

private struct StarfallEmblem: View {
    let model: BuddyModel
    let listening: Bool
    var body: some View {
        if listening { ListeningStar(model: model) }
        else { BuddyView(state: .idle).scaleEffect(1.14).offset(x: -1, y: -1) }
    }
}

private struct ListeningStar: View {
    @ObservedObject var model: BuddyModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        BuddyView(state: .listening, micLevel: model.micLevel * 0.53)
            .scaleEffect(reduceMotion ? 1.1 : 1.06 + 0.16 * model.micLevel)
            .shadow(color: .cyan.opacity(0.18 + model.micLevel * 0.55), radius: 5)
            .offset(x: -1, y: -1)
    }
}

private struct BarGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.62), .white.opacity(0.08), .white.opacity(0.32)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
        } else { content.background(.regularMaterial, in: Capsule()) }
    }
}

private struct CaptionGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else { content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22)) }
    }
}
