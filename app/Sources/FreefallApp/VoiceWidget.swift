import AppKit
import Combine
import FreefallClient
import SwiftUI

enum WidgetDock: String, CaseIterable {
    case topLeft = "왼쪽 상단", top = "상단 중앙", topRight = "오른쪽 상단"
    case left = "왼쪽 중앙", right = "오른쪽 중앙"
    case bottomLeft = "왼쪽 하단", bottom = "하단 중앙", bottomRight = "오른쪽 하단"

    func rect(in frame: CGRect, expanded: Bool, active: Bool = false) -> CGRect {
        let margin: CGFloat = 12
        let width = min(active ? 88 : (expanded ? 492 : 250), frame.width - 2 * margin)
        let height: CGFloat = active ? 88 : 58
        let x, y: CGFloat
        switch self {
        case .topLeft, .left, .bottomLeft: x = frame.minX + margin
        case .topRight, .right, .bottomRight: x = frame.maxX - margin - width
        default: x = (frame.midX - width/2).rounded()
        }
        switch self {
        case .topLeft, .top, .topRight: y = frame.maxY - height - margin
        case .bottomLeft, .bottom, .bottomRight: y = frame.minY + margin
        default: y = (frame.midY - height/2).rounded()
        }
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

enum AnswerLayout {
    static func rect(frame: CGRect, point: CGPoint?, widget: CGRect, size: CGSize) -> CGRect {
        let safe = frame.insetBy(dx: 8, dy: 8)
        func centered(_ x: CGFloat, _ y: CGFloat) -> CGRect {
            CGRect(x: min(max(safe.minX, x - size.width/2), safe.maxX - size.width),
                   y: y, width: size.width, height: size.height)
        }
        let bar = widget.insetBy(dx: -6, dy: -6)
        if let point, frame.contains(point) {
            for y in [point.y - 36 - size.height, point.y + 36] {
                var candidate = centered(point.x, y)
                if candidate.intersects(bar) {
                    candidate.origin.y = y < point.y ? bar.minY - size.height - 4 : bar.maxY + 4
                }
                if abs(candidate.midY - point.y) < size.height/2 + 96,
                   !candidate.contains(point), safe.contains(candidate), !candidate.intersects(bar) { return candidate }
            }
        }
        var fallback = centered(frame.midX, safe.minY + 32)
        if fallback.intersects(bar) { fallback.origin.y = bar.maxY + 8 }
        fallback.origin.y = min(fallback.minY, safe.maxY - size.height)
        return fallback
    }
}

private final class OrbPanel: NSPanel {
    var nebula = false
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
    var hideWidget: (() -> Void)?
    var tapped: (() -> Void)?
    private var start: CGPoint?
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
            start = convertPoint(toScreen: event.locationInWindow)
            dragging = false
        case .leftMouseDragged, .leftMouseUp:
            guard let start else { return }
            let p = convertPoint(toScreen: event.locationInWindow)
            let dx = p.x - start.x, dy = p.y - start.y
            if hypot(dx, dy) >= 5 { dragging = true }
            if event.type == .leftMouseUp {
                self.start = nil
                if nebula {
                    if !dragging && hypot(start.x - frame.midX, start.y - frame.midY) <= 37 { tapped?() }
                    return
                }
                if !dragging && abs(start.y - frame.midY) <= 20 {
                    let dx = start.x - frame.midX
                    if dx >= -113 && dx < -85 { hideWidget?(); return }
                    if dx < 67 && dx > -116 { typeText?() }
                    if dx >= 67 && dx < 120 { tapped?() }
                }
            }
        default: super.sendEvent(event)
        }
    }
}

/// Keep the compact control independent of pointer and per-frame pose updates.
final class VoiceWidget {
    private let panel = OrbPanel(contentRect: NSRect(x: 0, y: 0, width: 250, height: 58),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var updates: AnyCancellable?
    private let state: AppState
    private let presentation = ComposerState()
    private var layoutUpdates = Set<AnyCancellable>()
    private func updateVisibility() {
        if state.showWidget || presentation.icon != "mic.fill" {
            if !panel.isVisible { place(); panel.orderFrontRegardless() }
        } else {
            closeEditor()
            presentation.hover = false
            panel.orderOut(nil)
        }
    }
    private func place() {
        guard let frame = NSScreen.screens.first?.visibleFrame else { return }
        panel.setFrame(state.widgetDock.rect(in: frame, expanded: panel.editing, active: panel.nebula), display: true)
        if card.isVisible, let lastAnswer { display(lastAnswer) }
    }
    private func resize(_ frame: CGRect) {
        panel.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    private func closeEditor() {
        guard panel.editing else { return }
        panel.editing = false
        presentation.editing = false
        panel.resignKey()
        if let f = NSScreen.screens.first?.visibleFrame { resize(state.widgetDock.rect(in: f, expanded: false, active: panel.nebula)) }
    }
    private func edit() {
        guard !panel.editing, !state.live, !state.listening, state.overlay.model.confirm == nil,
              !state.conversation, let frame = NSScreen.screens.first?.visibleFrame else { return }
        panel.editing = true
        resize(state.widgetDock.rect(in: frame, expanded: true))
        panel.makeKeyAndOrderFront(nil)
        presentation.editing = true
    }
    private var subtitles: AnyCancellable?
    private var lastAnswer: AppState.Caption?
    private var transcriptExpiry: DispatchWorkItem?
    private let transcript = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
    private var expiry: DispatchWorkItem?
    private let card = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)

    private func display(_ caption: AppState.Caption?) {
        transcriptExpiry?.cancel()
        guard let caption, !caption.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            transcript.orderOut(nil)
            return
        }
        let input = caption.title == "듣는 중" || caption.title == "내 요청"
        if !input {
            expiry?.cancel()
            transcript.orderOut(nil)
            lastAnswer = caption
        }
        let point = input ? nil : caption.point.map { CGPoint(x: $0.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - $0.y) }
        let screen = point.flatMap { p in NSScreen.screens.first { $0.frame.contains(p) } }
        guard let frame = (screen ?? panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let width = min(input ? 440 : 570, frame.width - 32)
        let view = NSHostingView(rootView: VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: sfText(caption.title)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            Text(verbatim: caption.text).font(.system(size: 17, weight: .medium)).foregroundStyle(.primary)
                .lineLimit(7).truncationMode(.head).fixedSize(horizontal: false, vertical: true)
        }.padding(15).frame(width: width, alignment: .leading)
         .modifier(CaptionGlass()).padding(8))
        let h = view.fittingSize.height
        let w = width + 16
        if input {
            let bar = panel.frame
            let x = min(max(frame.minX + 8, bar.midX - w/2), frame.maxX - w - 8)
            let y = bar.minY - h > frame.minY + 8 ? bar.minY - h : bar.maxY
            transcript.contentView = view
            transcript.setFrame(CGRect(x: x, y: y, width: w, height: h), display: true)
            transcript.orderFrontRegardless()
            let hide = DispatchWorkItem { [weak self] in self?.transcript.orderOut(nil) }
            transcriptExpiry = hide
            DispatchQueue.main.asyncAfter(deadline: .now() + 7, execute: hide)
            return
        }
        card.contentView = view
        card.setFrame(AnswerLayout.rect(frame: frame, point: point, widget: panel.frame,
                                        size: CGSize(width: w, height: h)), display: true)
        card.orderFrontRegardless()
        let hide = DispatchWorkItem { [weak self] in self?.card.orderOut(nil) }
        expiry = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + min(18, 6 + Double(caption.text.count)/14), execute: hide)
    }

    init(_ state: AppState) {
        self.state = state
        panel.acceptsMouseMovedEvents = true
        panel.hideWidget = { [weak self] in
            guard let self, self.presentation.icon == "mic.fill" else { return }
            self.state.showWidget = false
        }
        state.$showWidget.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateVisibility() }.store(in: &layoutUpdates)
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.sharingType = .none
        panel.isMovableByWindowBackground = false
        panel.isMovable = false
        panel.closeText = { [weak self] in self?.closeEditor() }
        state.$widgetDock.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.place() }
            .store(in: &layoutUpdates)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.place() }.store(in: &layoutUpdates)
        let model = state.overlay.model
        updates = state.$listening.combineLatest(model.$state, model.$confirm.map { $0 != nil }.removeDuplicates(), state.$live)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] listening, phase, confirming, live in
                guard let self else { return }
                let busy = phase == .thinking || phase == .working || phase == .paused || phase == .waiting || (self.state.conversation && !listening)
                let title = confirming ? "승인 대기" : live ? "Live" : listening ? "듣는 중" :
                    phase == .thinking ? "생각 중" : phase == .working ? "작업 중" :
                    phase == .paused ? "일시 정지" : phase == .waiting ? "입력 대기" : busy ? "처리 중" : phase == .error ? "다시 시도" : "음성 명령"
                let icon = confirming ? "hand.raised.fill" : listening || live ? "waveform" :
                    busy ? "stop.fill" : "mic.fill"
                let changed = self.panel.nebula != (icon != "mic.fill")
                self.panel.nebula = icon != "mic.fill"
                if changed { self.presentation.hover = false }
                self.presentation.icon = icon
                self.presentation.title = title
                if changed, self.panel.isVisible, let frame = NSScreen.screens.first?.visibleFrame {
                    self.panel.hasShadow = !self.panel.nebula
                    self.resize(self.state.widgetDock.rect(in: frame, expanded: false, active: self.panel.nebula))
                }
                self.updateVisibility()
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
        transcript.backgroundColor = .clear
        transcript.isOpaque = false
        transcript.level = .floating
        transcript.isReleasedWhenClosed = false
        transcript.ignoresMouseEvents = true
        transcript.sharingType = .none
        transcript.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        card.backgroundColor = .clear
        card.isOpaque = false
        card.level = .floating
        card.isReleasedWhenClosed = false
        card.ignoresMouseEvents = true
        card.hidesOnDeactivate = false
        card.sharingType = .none
        card.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        subtitles = state.$subtitle.receive(on: DispatchQueue.main).sink { [weak self] in self?.display($0) }
        place()
        updateVisibility()
    }
}

private final class ComposerState: ObservableObject {
    @Published var hover = false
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
        Group {
            if ui.icon != "mic.fill" {
                NebulaControl(model: state.overlay.model, title: sfText(ui.title), listening: ui.icon == "waveform",
                              canStop: !state.live && ui.icon != "hand.raised.fill", stop: mic)
                    .transition(.opacity.combined(with: .scale(scale: 0.86)))
            } else {
                composer
            }
        }
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeInOut(duration: 0.2), value: ui.icon)
        .padding(.horizontal, ui.icon == "mic.fill" ? 8 : 0).frame(height: ui.icon == "mic.fill" ? 58 : 88)
    }

    private var composer: some View {
        HStack(spacing: 6) {
            if ui.hover && ui.icon == "mic.fill" {
                Button { state.showWidget = false } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 19, height: 19)
                        .background(LinearGradient(colors: [.cyan, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 0.7))
                        .frame(width: 28, height: 32).contentShape(Rectangle())
                }.accessibilityLabel(sfText("Hide widget")).help(sfText("Hide widget"))
                 .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            Group {
                if ui.editing {
                    TextField(sfText("How can I help?"), text: $state.draft)
                        .textFieldStyle(.plain).focused($focused).onSubmit(submit)
                        .onAppear { DispatchQueue.main.async { focused = true } }
                } else {
                    Button(action: edit) {
                        Text(verbatim: ui.icon == "mic.fill" ? (state.draft.isEmpty ? sfText("How can I help?") : state.draft) : ui.title)
                            .lineLimit(1).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.help(sfText("Click to type"))
                }
            }.font(.system(size: ui.editing ? 16 : 13)).frame(maxWidth: .infinity, alignment: .leading)
            if ui.editing && !state.draft.isEmpty {
                Button(action: submit) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 24)).foregroundStyle(Color.accentColor) }.help(sfText("Send"))
            }
            Button(action: mic) {
                Group {
                    Image(systemName: ui.icon).font(.system(size: 18, weight: .medium))
                }.frame(width: 38,height: 38).contentShape(Rectangle())
            }.disabled(state.live || ui.icon == "hand.raised.fill")
             .accessibilityLabel(sfText(ui.title)).help(ui.icon == "mic.fill" ? sfText("Start conversation") : sfText("Stop"))
        }
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(duration: 0.26, bounce: 0.18), value: state.listening)
        .buttonStyle(.plain).padding(.leading, ui.hover && ui.icon == "mic.fill" ? 4 : 16).padding(.trailing, 7).frame(maxWidth: .infinity).frame(height: 40)
        .modifier(BarGlass())
        .contentShape(Capsule())
        .onHover { over in
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.14)) {
                ui.hover = over
            }
        }
    }
}

private final class NebulaMotion: ObservableObject { @Published var hovering = false; @Published var rotating = false }
private struct NebulaControl: View {
    @ObservedObject var model: BuddyModel
    let title: String
    let listening: Bool
    let canStop: Bool
    let stop: () -> Void
    @StateObject private var flag = NebulaMotion()
    var body: some View {
        Button(action: { if canStop { stop() } }) {
            ZStack {
                ListeningStar(model: model, thinking: !listening)
                    .scaleEffect(1.85)
                    .shadow(color: .indigo.opacity(0.35), radius: 4)
                if flag.hovering && canStop {
                    Image(systemName: "stop.fill").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white).frame(width: 22, height: 22)
                        .background(.indigo.gradient, in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.65), lineWidth: 1))
                        .offset(x: 23, y: 20)
                }
            }.frame(width: 88, height: 88).contentShape(Circle())
        }.buttonStyle(.plain)
         .onHover { flag.hovering = $0 }
         .accessibilityLabel(title).help(canStop ? title + " · 클릭하여 중지" : title)
    }
}

private struct ListeningStar: View {
    @ObservedObject var model: BuddyModel
    let thinking: Bool
    @StateObject private var flag = NebulaMotion()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let energy = thinking ? 0.45 : min(1, max(0, model.micLevel))
        let motion = reduceMotion ? 0 : energy
        ZStack {
            // The star stays centred as the translucent wake stretches upwards.
            ForEach(0..<3, id: \.self) { i in
                let side = Double(i - 1)
                let length = (i == 1 ? 40.0 : 29.0) + motion * 5
                Capsule()
                    .fill(LinearGradient(colors: [.clear, i == 0 ? .cyan : .indigo, .blue.opacity(0.45)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: i == 1 ? 16 : 7, height: length)
                    .blur(radius: 2)
                    .opacity(0.62 + energy * 0.3)
                    .offset(x: side * 9, y: 10 - length / 2)
            }.rotationEffect(.degrees(28 + (flag.rotating ? 360 : 0)))
             .onChange(of: thinking && !reduceMotion, initial: true) { _, animate in
                 if animate {
                     withAnimation(.linear(duration: 2.1).repeatForever(autoreverses: false)) { flag.rotating = true }
                 } else {
                     var tx = Transaction(animation: nil)
                     tx.disablesAnimations = true
                     withTransaction(tx) { flag.rotating = false }
                 }
             }
            Circle().fill(RadialGradient(colors: [.indigo, .blue.opacity(0.74), .cyan.opacity(0)],
                                         center: .center, startRadius: 3, endRadius: 16))
                .frame(width: 32, height: 32)
            StarfallSpark().fill(.white).frame(width: 19, height: 25)
                .scaleEffect(1 + motion * 0.22)
                .shadow(color: .white.opacity(0.45 + energy * 0.55), radius: 2)
        }.frame(width: 38, height: 38).accessibilityHidden(true)
    }
}

private struct BarGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.background(.black.opacity(0.13), in: Capsule()).glassEffect(.clear.interactive(), in: Capsule())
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
