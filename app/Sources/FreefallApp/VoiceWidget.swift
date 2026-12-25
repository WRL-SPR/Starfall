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
        let width = min(active ? 128 : (expanded ? 492 : 250), frame.width - 2 * margin)
        let height: CGFloat = active ? 126 : 58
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

enum AnswerLayout {
    static let font = NSFont.systemFont(ofSize: 23, weight: .semibold)
    static let inset = NSSize(width: 30, height: 20)
    static let closeRoom: CGFloat = 26

    /// One sentence per line; a line wraps only when it is wider than the card may get.
    static func sentences(_ text: String) -> String {
        var result: [String] = []
        for paragraph in text.split(whereSeparator: { $0.isNewline }) {
            let source = String(paragraph)
            source.enumerateSubstrings(in: source.startIndex..<source.endIndex, options: .bySentences) { sentence, _, _, _ in
                let line = (sentence ?? "").trimmingCharacters(in: .whitespaces)
                if !line.isEmpty { result.append(line) }
            }
        }
        return result.joined(separator: "\n")
    }

    /// The card for `text`: as wide as its longest line, as tall as all of
    /// them, up to a part of the screen; beyond that it scrolls.
    static func card(_ text: String, in frame: CGRect) -> (size: NSSize, scrolls: Bool) {
        let side = 2 * inset.width + closeRoom, widest = min(1240, frame.width * 0.8) - side
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 6
        let r = (text as NSString).boundingRect(with: NSSize(width: widest, height: .greatestFiniteMagnitude),
                                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                attributes: [.font: font, .paragraphStyle: style])
        let tall = ceil(r.height) + 2 * inset.height + 6, most = floor(frame.height * 0.5)
        return (NSSize(width: min(ceil(r.width), widest) + side + 6, height: min(tall, most)), tall > most)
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

final class AnswerCardModel: ObservableObject {
    @Published var text = ""
    @Published var scrolls = false
}

/// The answer, or what Claude does right now, on one card.
struct AnswerCard: View {
    @ObservedObject var model: AnswerCardModel
    let dismiss: () -> Void
    private var words: some View {
        Text(verbatim: model.text)
            .font(Font(AnswerLayout.font as CTFont)).lineSpacing(6).foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, AnswerLayout.inset.width)
            .padding(.trailing, AnswerLayout.inset.width + AnswerLayout.closeRoom)
            .padding(.vertical, AnswerLayout.inset.height)
            .id(model.text).transition(.opacity)
    }
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if model.scrolls { ScrollView { words } } else { words }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            Button(action: dismiss) {
                CloseMark().fill(.white.opacity(0.85)).frame(width: 15, height: 15)
                    .frame(width: 40, height: 40).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(8).accessibilityLabel(sfText("Dismiss all")).help(sfText("Dismiss all"))
        }
        .modifier(CardGlass())
    }
}

/// A panel whose glass is always the live one. macOS draws glass in a window
/// that is not active as a flat grey: no bending, no lit rim, no tint. This
/// panel never takes the keyboard, so it would always look that way. Should a
/// later macOS stop asking, only the flat look comes back.
class GlassPanel: NSPanel {
    @objc(_hasActiveAppearance) func drawsActiveGlass() -> Bool { true }
}

private final class OrbPanel: GlassPanel {
    var nebula = false
    var editing = false
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.21 }
    override func resignKey() {
        super.resignKey()
        if editing { closeText?() }
    }
    override var canBecomeKey: Bool { editing }
    var typeText: (() -> Void)?
    var pickModel: (() -> Void)?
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
                    if dx < 36 && dx > -116 { typeText?() }
                    if dx >= 36 && dx < 73 { pickModel?() }
                    if dx >= 73 && dx < 120 { tapped?() }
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
        let window = GlassPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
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
    private let card = AnswerCardModel()
    private var working = false  // the card shows progress, not an answer
    private var answerScreen: NSScreen?

    private func dismissCaptions() {
        working = false
        captionPanel.orderOut(nil)
    }

    private func layoutCaptions(animated: Bool = false) {
        let current = NSScreen.screens.first { $0 == answerScreen }
        guard let frame = (current ?? panel.screen ?? NSScreen.main)?.visibleFrame, !card.text.isEmpty else { return }
        let fit = AnswerLayout.card(card.text, in: frame)
        card.scrolls = fit.scrolls
        let to = AnswerLayout.rect(frame: frame, point: nil, widget: panel.frame, size: fit.size)
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            captionPanel.setFrame(to, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { step in
            step.duration = 0.3
            step.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            captionPanel.animator().setFrame(to, display: true)
        }
    }

    private func display(_ caption: AppState.Caption?) {
        guard let caption else {  // a new turn, or stopped: what it was doing is over
            if working { dismissCaptions() }
            return
        }
        guard AnswerLayout.shows(caption.title) else { return }
        let text = AnswerLayout.sentences(caption.text)
        guard !text.isEmpty else { return }
        working = caption.title == "진행"
        let point = caption.point.map { CGPoint(x: $0.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - $0.y) }
        answerScreen = point.flatMap { p in NSScreen.screens.first { $0.frame.contains(p) } } ?? panel.screen ?? NSScreen.main
        if captionPanel.contentView as? NSHostingView<AnswerCard> == nil {
            let host = NSHostingView(rootView: AnswerCard(model: card) { [weak self] in self?.dismissCaptions() })
            host.sizingOptions = []
            captionPanel.contentView = host
        }
        // The card on screen grows or shrinks to the new words.
        let shown = captionPanel.isVisible
        withAnimation(shown ? .easeOut(duration: 0.2) : nil) { card.text = text }
        layoutCaptions(animated: shown)
        captionPanel.orderFrontRegardless()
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
        panel.hasShadow = false  // the glass casts its own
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
                let title = confirming ? "승인 대기" : live ? "Live" : listening ? "듣는 중" :
                    phase == .thinking ? "생각 중" : phase == .working ? "작업 중" :
                    phase == .waiting ? "입력 대기" : busy ? "생각 중" : phase == .error ? "다시 시도" : "음성 명령"
                let icon = confirming ? "hand.raised.fill" : listening || live ? "waveform" :
                    busy ? "stop.fill" : "mic.fill"
                let changed = self.panel.nebula != (icon != "mic.fill")
                self.panel.nebula = icon != "mic.fill"
                if changed { self.presentation.hover = false }
                self.presentation.icon = icon
                self.presentation.title = title
                if changed, self.panel.isVisible, let frame = NSScreen.screens.first?.visibleFrame {
                    self.resize(self.state.widgetDock.rect(in: frame, expanded: false, active: self.panel.nebula, horizontal: self.horizontal))
                }
                self.updateVisibility()
                self.panel.typeText = { [weak self] in if !busy { self?.edit() } }
                if self.panel.editing && (busy || listening || confirming || live) { self.closeEditor() }
            }
        panel.pickModel = { [weak self] in
            guard let self, self.presentation.icon == "mic.fill", let view = self.panel.contentView else { return }
            self.closeEditor()
            let menu = AssistantMenu.build(self.state) { NSApp.sendAction(#selector(AppDelegate.openSettingsWindow), to: nil, from: nil) }
            AssistantMenu.refresh(self.state)
            menu.popUp(positioning: nil, at: self.panel.convertPoint(fromScreen: NSEvent.mouseLocation), in: view)
        }
        AssistantMenu.refresh(state)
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
                                  pick: { [weak self] in self?.panel.pickModel?() },
                                  mic: { [weak self] in self?.panel.tapped?() })
        let host = NSHostingView(rootView: bar)
        host.sizingOptions = []
        panel.contentView = host
        subtitles = state.$subtitle.receive(on: DispatchQueue.main).sink { [weak self] in self?.display($0) }
        place()
        updateVisibility()
    }
}

final class ComposerState: ObservableObject {
    @Published var hover = false
    @Published var editing = false
    @Published var icon = "mic.fill"
    @Published var title = "말하기"
}

struct ConversationBar: View {
    @ObservedObject var state: AppState
    @ObservedObject var ui: ComposerState
    let close: () -> Void
    let edit: () -> Void
    let pick: () -> Void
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
                NebulaControl(model: state.overlay.model, title: sfText(state.listening && state.hearing ? "인식 중" : ui.title),
                              listening: ui.icon == "waveform",
                              canStop: ui.icon != "hand.raised.fill", stop: mic)
                    .transition(.opacity.combined(with: .scale(scale: 0.86)))
            } else {
                composer
            }
        }
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(duration: 0.3, bounce: 0.12), value: ui.icon)
        .padding(.horizontal, orb ? 0 : 8).frame(height: orb ? 126 : 58)
    }

    private var orb: Bool { ui.icon != "mic.fill" }
    private var mark: ModelMark { ModelMark(provider: state.provider, claudeWidget: state.claudeWidget) }

    private var assistant: String {
        state.claudeWidget && !state.claudeModel.isEmpty ? "Claude " + state.claudeModel.capitalized
            : ModelMark.name(provider: state.provider, claudeWidget: state.claudeWidget)
            + (AssistantMenu.chatgptModels(state).first(where: \.chosen).map { " " + $0.title } ?? "")
    }

    private var composer: some View {
        HStack(spacing: 6) {
            if ui.hover && ui.icon == "mic.fill" {
                Button { state.showWidget = false } label: {
                    CloseMark().fill(.primary).frame(width: 13, height: 13)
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
                        Text(verbatim: state.draft.isEmpty ? sfText("How can I help?") : state.draft)
                            .lineLimit(1).foregroundStyle(.primary.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.help(sfText("Click to type"))
                }
            }.font(.system(size: ui.editing ? 16 : 13)).frame(maxWidth: .infinity, alignment: .leading)
            if ui.editing && !state.draft.isEmpty {
                Button(action: submit) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 24)).foregroundStyle(Color.accentColor) }.help(sfText("Send"))
            }
            // Beside the microphone: this is who the words go to.
            Button(action: pick) {
                HStack(spacing: 2) {
                    ModelIcon(mark: mark, size: 20)
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                }.frame(height: 32).contentShape(Rectangle())
            }.help(assistant + " · " + sfText("Choose model")).accessibilityLabel(sfText("Choose model") + ", " + assistant)
             .id(mark).transition(.scale(scale: 0.5).combined(with: .opacity))
            Button(action: mic) {
                Image(systemName: "mic").font(.system(size: 17, weight: .regular)).foregroundStyle(.primary)
                    .opacity(ui.hover ? 1 : 0.8)
                    .scaleEffect(ui.hover ? 1.06 : 1)
                    .frame(width: 38, height: 38).contentShape(Rectangle())
            }.disabled(state.live || ui.icon == "hand.raised.fill")
             .accessibilityLabel(sfText(ui.title)).help(ui.icon == "mic.fill" ? sfText("Start conversation") : sfText("Stop"))
        }
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(duration: 0.26, bounce: 0.18), value: mark)
        .buttonStyle(.plain).padding(.leading, ui.hover && ui.icon == "mic.fill" ? 4 : 16).padding(.trailing, 3).frame(maxWidth: .infinity).frame(height: 40)
        .modifier(BarGlass())
        .contentShape(Capsule())
        .onHover { over in
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.14)) {
                ui.hover = over
            }
        }
    }
}

private final class NebulaMotion: ObservableObject { @Published var hovering = false }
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
                    NebulaView(model: model, listening: listening, stopping: flag.hovering && canStop)
                }.frame(width: 112, height: 104).contentShape(Circle())
                Text(verbatim: title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: title)
                    .padding(.horizontal, 9).frame(height: 20).modifier(CaptionGlass())
            }
        }.buttonStyle(.plain)
         .onHover { flag.hovering = $0 }
         .accessibilityLabel(title).help(canStop ? title + " · " + sfText("Click to stop") : title)
    }
}

struct BarGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            // The system's glass alone: it bends what is behind it and lights
            // its own rim. The tint keeps the white words readable over a page.
            content.glassEffect(.regular.tint(.black.opacity(0.28)).interactive(), in: Capsule()).environment(\.colorScheme, .dark)
        } else { content.background(.regularMaterial, in: Capsule()) }
    }
}

private struct CaptionGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(.black.opacity(0.35)), in: Capsule()).environment(\.colorScheme, .dark)
        } else { content.background(.thinMaterial, in: Capsule()) }
    }
}

/// The answer card's glass, dark enough for white words over any page.
private struct CardGlass: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        if #available(macOS 26.0, *) {
            content.clipShape(shape).glassEffect(.regular.tint(.black.opacity(0.55)), in: shape).environment(\.colorScheme, .dark)
        } else {
            content.background(Color.black.opacity(0.78)).clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
        }
    }
}
