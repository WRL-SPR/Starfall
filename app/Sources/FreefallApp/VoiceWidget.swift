import AppKit
import Combine
import FreefallClient
import SwiftUI

enum WidgetDock: String, CaseIterable {
    case topLeft = "왼쪽 상단", top = "상단 중앙", topRight = "오른쪽 상단"
    case left = "왼쪽 중앙", right = "오른쪽 중앙"
    case bottomLeft = "왼쪽 하단", bottom = "하단 중앙", bottomRight = "오른쪽 하단"

    func rect(in frame: CGRect, expanded: Bool, active: Bool = false, horizontal: CGFloat? = nil) -> CGRect {
        let margin: CGFloat = 12
        let width = min(active ? 84 : (expanded ? 492 : 250), frame.width - 2 * margin)
        let height: CGFloat = active ? 82 : 58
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
        let center = horizontal.map { frame.minX + frame.width * $0 - width/2 } ?? x
        let left = max(frame.minX + margin, min(center, frame.maxX - margin - width))
        return CGRect(x: left.rounded(), y: y, width: width, height: height)
    }
}

struct CaptionBuffer {
    var pending: [String] = []
    private(set) var visible: [String] = []

    mutating func advance() -> String? {
        guard !pending.isEmpty else { return nil }
        let message = pending.removeFirst()
        if visible.count == 3 { visible.removeFirst() }
        visible.append(message)
        return message
    }

    mutating func clear() {
        visible.removeAll()
        pending.removeAll()
    }
}

enum AnswerLayout {
    static func lines(_ text: String, limit: CGFloat) -> [String] {
        let font = NSFont.systemFont(ofSize: 16, weight: .medium)
        func fits(_ s: String) -> Bool { (s as NSString).size(withAttributes: [.font: font]).width <= limit }
        var result: [String] = []
        for paragraph in text.split(whereSeparator: { $0.isNewline }) {
            let source = String(paragraph)
            source.enumerateSubstrings(in: source.startIndex..<source.endIndex, options: .bySentences) { sentence, _, _, _ in
                var line = ""
                for word in (sentence ?? "").split(whereSeparator: { $0.isWhitespace }) {
                    let joined = line.isEmpty ? String(word) : line + " " + word
                    if fits(joined) { line = joined; continue }
                    if !line.isEmpty { result.append(line); line = "" }
                    for ch in word {
                        if !line.isEmpty && !fits(line + String(ch)) { result.append(line); line = "" }
                        line.append(ch)
                    }
                }
                if !line.isEmpty { result.append(line) }
            }
        }
        return result
    }

    static func shows(_ title: String) -> Bool {
        title != "듣는 중" && title != "내 요청"
    }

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

/// One transparent canvas. Only the text capsules and the single close control draw.
private final class CaptionCanvas: NSView {
    private var rows: [NSView] = []
    private var dismissButton: NSView?
    override var isOpaque: Bool { false }

    func append(_ message: String, dismiss: @escaping () -> Void) {
        if rows.count == 3 { rows.removeFirst().removeFromSuperview() }
        let row = NSHostingView(rootView:
            Text(verbatim: message)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white).lineLimit(1).fixedSize()
                .padding(.horizontal, 15).frame(height: 34)
                .background(Color.black.opacity(0.72), in: Capsule()))
        row.wantsLayer = true
        row.setFrameSize(NSSize(width: ceil(row.fittingSize.width), height: 34))
        addSubview(row)
        rows.append(row)
        if dismissButton == nil {
            let close = NSHostingView(rootView:
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white).frame(width: 24, height: 24)
                        .background(Color.black.opacity(0.65), in: Circle())
                        .frame(width: 30, height: 34).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(sfText("Dismiss all")).help(sfText("Dismiss all")))
            close.sizingOptions = []
            close.setFrameSize(NSSize(width: 30, height: 34))
            addSubview(close)
            dismissButton = close
        }
    }

    var canvasSize: NSSize {
        NSSize(width: (rows.map { $0.frame.width }.max() ?? 0) + 72,
               height: CGFloat(rows.count) * 41 - 7)
    }

    func arrange() {
        dismissButton?.setFrameOrigin(NSPoint(x: bounds.maxX - 31, y: bounds.maxY - 34))
        for (index, row) in rows.reversed().enumerated() {
            row.setFrameOrigin(NSPoint(x: (bounds.midX - row.frame.width/2).rounded(), y: CGFloat(index) * 41))
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
            let rise = CABasicAnimation(keyPath: "position.y")
            rise.isAdditive = true
            rise.fromValue = -41
            rise.toValue = 0
            rise.duration = 0.24
            rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
            row.layer?.add(rise, forKey: "captionRise")
        }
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
    private var originX: CGFloat = 0
    var moved: ((CGFloat) -> Void)?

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
            originX = frame.minX
            dragging = false
        case .leftMouseDragged, .leftMouseUp:
            guard let start else { return }
            let p = convertPoint(toScreen: event.locationInWindow)
            let dx = p.x - start.x, dy = p.y - start.y
            if hypot(dx, dy) >= 5 { dragging = true }
            if dragging, let f = NSScreen.screens.first?.visibleFrame {
                let x = min(max(f.minX + 12, originX + dx), f.maxX - frame.width - 12)
                setFrameOrigin(CGPoint(x: x.rounded(), y: frame.minY))
                if event.type == .leftMouseUp {
                    self.start = nil
                    moved?((frame.midX - f.minX) / f.width)
                }
                return
            }
            if event.type == .leftMouseUp {
                self.start = nil
                if nebula {
                    if !dragging { tapped?() }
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
    private var horizontal: CGFloat? {
        (UserDefaults.standard.object(forKey: "starfall.horizontal") as? NSNumber).map { CGFloat($0.doubleValue) }
    }
    private func place() {
        guard let frame = NSScreen.screens.first?.visibleFrame else { return }
        panel.setFrame(state.widgetDock.rect(in: frame, expanded: panel.editing, active: panel.nebula, horizontal: horizontal), display: true)
        layoutCaptions()
    }
    private func resize(_ frame: CGRect) {
        panel.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    private func closeEditor() {
        guard panel.editing else { return }
        panel.editing = false
        presentation.editing = false
        panel.resignKey()
        if let f = NSScreen.screens.first?.visibleFrame { resize(state.widgetDock.rect(in: f, expanded: false, active: panel.nebula, horizontal: horizontal)) }
    }
    private func edit() {
        guard !panel.editing, !state.live, !state.listening, state.overlay.model.confirm == nil,
              !state.conversation, let frame = NSScreen.screens.first?.visibleFrame else { return }
        panel.editing = true
        resize(state.widgetDock.rect(in: frame, expanded: true, horizontal: horizontal))
        panel.makeKeyAndOrderFront(nil)
        presentation.editing = true
    }
    private var subtitles: AnyCancellable?
    private let captionPanel: NSPanel = {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.animationBehavior = .none
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.sharingType = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return window
    }()
    private var captions = CaptionBuffer()
    private var nextLine: DispatchWorkItem?
    private var answerScreen: NSScreen?

    private func dismissCaptions() {
        nextLine?.cancel()
        nextLine = nil
        captions.clear()
        captionPanel.orderOut(nil)
        captionPanel.contentView = nil
    }

    private func layoutCaptions() {
        let current = NSScreen.screens.first { $0 == answerScreen }
        guard let frame = (current ?? panel.screen ?? NSScreen.main)?.visibleFrame,
              !captions.visible.isEmpty else { return }
        let size = captionPanel.frame.size
        captionPanel.setFrame(AnswerLayout.rect(frame: frame, point: nil, widget: panel.frame, size: size), display: true)
    }

    private func display(_ caption: AppState.Caption?) {
        guard let caption, AnswerLayout.shows(caption.title) else { return }
        let point = caption.point.map { CGPoint(x: $0.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - $0.y) }
        answerScreen = point.flatMap { p in NSScreen.screens.first { $0.frame.contains(p) } } ?? panel.screen ?? NSScreen.main
        guard let frame = answerScreen?.visibleFrame else { return }
        let lines = AnswerLayout.lines(caption.text, limit: min(620, frame.width - 132))
        guard !lines.isEmpty else { return }
        captions.pending.append(contentsOf: lines)
        if nextLine == nil { presentNext() }
    }

    private func presentNext() {
        nextLine = nil
        guard let message = captions.advance() else { return }
        let canvas = (captionPanel.contentView as? CaptionCanvas) ?? CaptionCanvas(frame: .zero)
        if captionPanel.contentView !== canvas { captionPanel.contentView = canvas }
        canvas.append(message) { [weak self] in self?.dismissCaptions() }
        captionPanel.setContentSize(canvas.canvasSize)
        layoutCaptions()
        canvas.arrange()
        captionPanel.orderFrontRegardless()
        if !captions.pending.isEmpty {
            let item = DispatchWorkItem { [weak self] in self?.presentNext() }
            nextLine = item
            DispatchQueue.main.asyncAfter(deadline: .now() + min(4, max(1.65, Double(message.count)/12)), execute: item)
        }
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
        panel.moved = { [weak self] fraction in
            UserDefaults.standard.set(Double(fraction), forKey: "starfall.horizontal")
            self?.place()
        }
        state.$widgetDock.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            UserDefaults.standard.removeObject(forKey: "starfall.horizontal")
            self?.place()
        }
            .store(in: &layoutUpdates)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.place() }.store(in: &layoutUpdates)
        let model = state.overlay.model
        updates = state.$listening.combineLatest(model.$state, model.$confirm.map { $0 != nil }.removeDuplicates(), state.$live)
            .receive(on: DispatchQueue.main)
            .combineLatest(state.$claudeTicket)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] values, ticket in
                let (listening, phase, confirming, live) = values
                guard let self else { return }
                let busy = ticket != nil || phase == .thinking || phase == .working || phase == .waiting || (self.state.conversation && !listening)
                let title = ticket != nil ? "Claude Code" : confirming ? "승인 대기" : live ? "Live" : listening ? "듣는 중" :
                    phase == .thinking ? "생각 중" : phase == .working ? "작업 중" :
                    phase == .waiting ? "입력 대기" : busy ? "처리 중" : phase == .error ? "다시 시도" : "음성 명령"
                let icon = confirming ? "hand.raised.fill" : listening || live ? "waveform" :
                    busy ? "stop.fill" : "mic.fill"
                let changed = self.panel.nebula != (icon != "mic.fill")
                self.panel.nebula = icon != "mic.fill"
                if changed { self.presentation.hover = false }
                self.presentation.icon = icon
                self.presentation.title = title
                if changed, self.panel.isVisible, let frame = NSScreen.screens.first?.visibleFrame {
                    self.panel.hasShadow = !self.panel.nebula
                    self.resize(self.state.widgetDock.rect(in: frame, expanded: false, active: self.panel.nebula, horizontal: self.horizontal))
                }
                self.updateVisibility()
                self.panel.typeText = { [weak self] in if !busy { self?.edit() } }
                if self.panel.editing && (busy || listening || confirming || live) { self.closeEditor() }
            }
        panel.tapped = { [weak self] in
            guard let self, self.state.overlay.model.confirm == nil else { return }
            self.closeEditor()
            if self.state.conversation || self.state.listening || self.state.live || self.presentation.icon == "stop.fill" {
                self.state.stop()
            }
            else { self.state.beginConversation() }
        }
        let bar = ConversationBar(state: state, ui: presentation, close: { [weak self] in self?.closeEditor() },
                                  edit: { [weak self] in self?.panel.typeText?() },
                                  mic: { [weak self] in self?.panel.tapped?() })
        let host = NSHostingView(rootView: bar)
        host.sizingOptions = []
        panel.contentView = host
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
                              canStop: ui.icon != "hand.raised.fill", stop: mic)
                    .transition(.opacity.combined(with: .scale(scale: 0.86)))
            } else {
                composer
            }
        }
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeInOut(duration: 0.2), value: ui.icon)
        .padding(.horizontal, ui.icon == "mic.fill" ? 8 : 0).frame(height: ui.icon == "mic.fill" ? 58 : 82)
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
                        Text(verbatim: ui.icon == "mic.fill" ? (state.draft.isEmpty ? (state.claudeWidget ? "Claude Code" : sfText("How can I help?")) : state.draft) : ui.title)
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
            VStack(spacing: 0) {
                ZStack {
                    ListeningStar(model: model, thinking: !listening)
                        .scaleEffect(1.14)
                        .shadow(color: .indigo.opacity(0.35), radius: 4)
                    if flag.hovering && canStop {
                        Image(systemName: "stop.fill").font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white).frame(width: 22, height: 22)
                            .background(.indigo.gradient, in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.65), lineWidth: 1))
                            .offset(x: 18, y: 15)
                    }
                }.frame(width: 64, height: 62).contentShape(Circle())
                Text(verbatim: title).font(.system(size: 10, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 7).frame(height: 18).modifier(CaptionGlass())
            }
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
        let energy = thinking ? 0.45 : min(1, sqrt(max(0, model.micLevel)) * 1.35)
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
        }.frame(width: 38, height: 38)
         .scaleEffect(thinking || reduceMotion ? 1 : 0.81 + 0.49 * motion)
         .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: motion)
         .accessibilityHidden(true)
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
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        } else { content.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 15)) }
    }
}
