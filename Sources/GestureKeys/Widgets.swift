import AppKit
import SwiftUI
import GestureCore

extension AppAppearance {
    var title: String {
        switch self { case .system: return L10n.text("跟随系统"); case .light: return L10n.text("浅色"); case .dark: return L10n.text("深色") }
    }
    var colorScheme: ColorScheme? {
        switch self { case .system: return nil; case .light: return .light; case .dark: return .dark }
    }
}

enum Ink {
    private static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    private static func adaptive(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }
    static let nsBase = adaptive(rgb(0xF2F8FB), .black)
    static let base = Color(nsColor: nsBase)
    static let popup = Color(nsColor: adaptive(rgb(0xEFF8F9), .black))
    static let border = Color(nsColor: adaptive(rgb(0x20334E, 0.15), rgb(0xFFFFFF, 0.085)))
    static let surface = Color(nsColor: adaptive(rgb(0xFFFFFF, 0.86), rgb(0xFFFFFF, 0.035)))
    static let rowHover = Color(nsColor: adaptive(rgb(0xE2F6F5), rgb(0xFFFFFF, 0.060)))
    static let rowBorderHover = Color(nsColor: adaptive(rgb(0x20334E, 0.25), rgb(0xFFFFFF, 0.13)))
    static let nsAccent = rgb(0x0ABAB5)
    static let nsAccentText = adaptive(rgb(0x006D6A), nsAccent)
    static let accent = Color(nsColor: nsAccent)
    static let accentText = Color(nsColor: nsAccentText)
    static let nsPrimary = adaptive(rgb(0x192638), rgb(0xE6ECF8))
    static let primary = Color(nsColor: nsPrimary)
    static let nsControlBorder = adaptive(rgb(0x192638, 0.18), rgb(0xFFFFFF, 0.16))
    static let controlBorder = Color(nsColor: nsControlBorder)
    static let switchOff = Color(nsColor: adaptive(rgb(0x818793), rgb(0x696E78)))
    static let secondary = Color(nsColor: adaptive(rgb(0x4B5C73), rgb(0xA3ABB8)))
    static let muted = Color(nsColor: adaptive(rgb(0x5E6E84), rgb(0x8995AA)))
    static let nsDanger = adaptive(rgb(0xA82635), rgb(0xFF9999))
    static let danger = Color(nsColor: nsDanger)

    @MainActor static func apply(_ appearance: AppAppearance) {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

// Keep the saved value readable when the window loses focus.
struct MiniSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: ToggleStyleConfiguration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? Ink.accent : Ink.switchOff)
                .frame(width: 26, height: 15)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 11, height: 11).padding(2)
                }
                .opacity(isEnabled ? 1 : 0.45)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isOn)
                .frame(height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

struct EditorInputReadout: NSViewRepresentable {
    func makeNSView(context: Context) -> EditorInputReadoutLabel { EditorInputReadoutLabel(frame: .zero) }
    func updateNSView(_ label: EditorInputReadoutLabel, context: Context) { label.textColor = Ink.nsAccentText }
    static func dismantleNSView(_ label: EditorInputReadoutLabel, coordinator: ()) { label.stop() }
}

final class EditorInputReadoutLabel: NSTextField {
    private var monitor: Any?
    private var expiry: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        isEditable = false; isSelectable = false; isBordered = false; drawsBackground = false
        font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        lineBreakMode = .byTruncatingTail
        setAccessibilityLabel(L10n.text("当前按下的是"))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, let sheet = self.window, sheet.isSheet, sheet.isKeyWindow, event.window === sheet else { return event }
            if event.type == .keyDown {
                self.show(Shortcut(event.keyCode, UInt64(event.modifierFlags.rawValue)).display)
            } else {
                self.show(event.buttonNumber == 0 ? L10n.text("左键") : Rule.buttonName(event.buttonNumber))
            }
            return event
        }
    }
    private func show(_ title: String) {
        stringValue = L10n.text("当前按下的是：%1$@", "\(title)")
        expiry?.invalidate()
        let timer = Timer(timeInterval: 1.4, repeats: false) { [weak self] _ in self?.stringValue = "" }
        expiry = timer; RunLoop.main.add(timer, forMode: .common)
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        expiry?.invalidate(); expiry = nil; stringValue = ""
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    @Binding var shortcut: Shortcut?
    private let label: String
    let allowsModifierChords: Bool
    let onRecording: (Bool) -> Void
    init(shortcut: Binding<Shortcut?>, allowsModifierChords: Bool = false, onRecording: @escaping (Bool) -> Void = { _ in }) {
        self.allowsModifierChords = allowsModifierChords; _shortcut = shortcut; self.onRecording = onRecording
        // A layout change can change the label without changing the bound physical key.
        label = shortcut.wrappedValue?.display ?? L10n.text("录入")
    }
    func makeNSView(context: Context) -> RecorderButton { RecorderButton() }
    func updateNSView(_ view: RecorderButton, context: Context) {
        view.allowsModifierChords = allowsModifierChords
        view.value = shortcut
        view.didRecord = { shortcut = $0 }
        view.recordingChanged = onRecording
        if !view.capturing { view.title = label; view.needsDisplay = true }
    }
    static func dismantleNSView(_ view: RecorderButton, coordinator: ()) { view.stop() }
}

final class RecorderButton: NSButton {
    private static weak var activeRecorder: RecorderButton?
    var value: Shortcut?
    var allowsModifierChords = false
    var didRecord: ((Shortcut) -> Void)?
    var recordingChanged: ((Bool) -> Void)?
    private(set) var capturing = false
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var hovered = false
    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false; focusRingType = .none
        font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        target = self; action = #selector(beginRecording)
        toolTip = L10n.text("点击后按下新的快捷键；Esc 取消")
        setAccessibilityLabel(L10n.text("录入快捷键"))
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        let color = capturing ? Ink.nsAccentText : Ink.nsPrimary
        color.withAlphaComponent(capturing ? 0.12 : hovered ? 0.09 : 0.045).setFill(); box.fill()
        (capturing ? Ink.nsAccent : Ink.nsControlBorder).setStroke(); box.lineWidth = capturing ? 1.5 : 1; box.stroke()
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: color, .paragraphStyle: paragraph]
        let height = (title as NSString).size(withAttributes: attributes).height
        (title as NSString).draw(in: NSRect(x: 6, y: bounds.midY - height / 2, width: bounds.width - 12, height: height), withAttributes: attributes)
        if window?.firstResponder === self && window?.isKeyWindow == true {
            Ink.nsAccent.setStroke(); box.lineWidth = 2; box.stroke()
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    @objc private func beginRecording() {
        if capturing { stop(); return }
        Self.activeRecorder?.stop()
        Self.activeRecorder = self
        diagnostics.record("shortcut.capture_started")
        capturing = true; title = L10n.text("请按键"); setAccessibilityLabel(L10n.text("正在录入快捷键，按 Esc 取消")); needsDisplay = true; recordingChanged?(true)
        var held: [Shortcut.Modifier] = [], chord: [Shortcut.Modifier] = []
        var previousFlags = UInt64(NSEvent.modifierFlags.rawValue) & Shortcut.mask
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, self.capturing else { return event }
            guard let window = self.window, event.window === window else { self.stop(); return event }
            let flags = UInt64(event.modifierFlags.rawValue) & Shortcut.mask
            if event.type == .flagsChanged {
                guard self.allowsModifierChords, flags != previousFlags else { return event }
                let added = flags & ~previousFlags
                previousFlags = flags
                held.removeAll { flags & $0.flag == 0 }
                if added != 0 {
                    held.append(contentsOf: Shortcut.Modifier.allCases.filter { added & $0.flag != 0 })
                    chord = held
                    self.title = Shortcut(modifiersOnly: held)?.display ?? ""
                } else if held.isEmpty, let shortcut = Shortcut(modifiersOnly: chord) {
                    self.value = shortcut; self.didRecord?(shortcut)
                    diagnostics.record("shortcut.captured")
                    self.stop()
                }
                return nil
            }
            if event.type != .keyDown && event.type != .keyUp {
                if !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.stop() }
                return event
            }
            if event.type == .keyDown {
                if event.keyCode != 53 || flags != 0 {
                    let shortcut = Shortcut(event.keyCode, flags)
                    self.value = shortcut; self.didRecord?(shortcut)
                    diagnostics.record("shortcut.captured")
                } else { diagnostics.record("shortcut.capture_cancelled") }
                self.stop()
            }
            return nil
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in self?.stop() }
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }; resignObserver = nil
        if Self.activeRecorder === self { Self.activeRecorder = nil }
        let wasCapturing = capturing; capturing = false; title = value?.display ?? L10n.text("录入"); needsDisplay = true
        if wasCapturing { setAccessibilityLabel(L10n.text("录入快捷键")); recordingChanged?(false) }
    }
    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }
}

extension TrailStyle {
    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
    var nsEffectColor: NSColor {
        let tint = self.tint
        return NSColor(srgbRed: tint.red, green: tint.green, blue: tint.blue, alpha: 1)
    }
}

private struct StrokePreview {
    let start: CGPoint
    let line: CGPath
    let arrow: CGPath?

    init?(_ points: [StrokePoint], arrowLength: Double?) {
        guard let first = points.first else { return nil }
        start = CGPoint(x: first.x, y: first.y)
        var visible = points
        if let arrowLength, points.count > 2, let last = points.last, last.distance(to: first) < arrowLength * 0.5 {
            // Leave a small gap between the start dot and the arrow on a closed loop.
            var inset = arrowLength * 0.7
            while visible.count > 1 {
                let end = visible.removeLast()
                let previous = visible[visible.count - 1]
                let length = end.distance(to: previous)
                if length > inset {
                    let fraction = inset / length
                    visible.append(StrokePoint(end.x + (previous.x - end.x) * fraction,
                                               end.y + (previous.y - end.y) * fraction))
                    break
                }
                inset -= length
            }
        }
        line = TrailRenderer.linePath(visible.map { CGPoint(x: $0.x, y: $0.y) })

        guard let arrowLength, visible.count > 1, let tip = visible.last else { arrow = nil; return }
        let previous = visible.dropLast().last(where: { $0.distance(to: tip) >= arrowLength * 0.75 }) ?? first
        let distance = tip.distance(to: previous)
        guard distance > 0 else { arrow = nil; return }
        let length = min(arrowLength, distance)
        let dx = (tip.x - previous.x) / distance, dy = (tip.y - previous.y) / distance
        let base = CGPoint(x: tip.x - dx * length, y: tip.y - dy * length)
        let spread = length * 0.55
        let head = CGMutablePath()
        head.move(to: CGPoint(x: base.x - dy * spread, y: base.y + dx * spread))
        head.addLine(to: CGPoint(x: tip.x, y: tip.y))
        head.addLine(to: CGPoint(x: base.x + dy * spread, y: base.y - dx * spread))
        arrow = head
    }
}

struct GestureThumbnail: View {
    let points: [StrokePoint]
    var width: CGFloat = 48
    var body: some View {
        Canvas { context, size in
            let fitted = Shape.thumbnail(points, width: size.width, height: size.height, padding: 4, maxWidthToHeightRatio: 2)
            guard let preview = StrokePreview(fitted, arrowLength: 4) else { return }
            let color = GraphicsContext.Shading.color(Ink.accentText)
            let style = StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
            context.stroke(Path(preview.line), with: color, style: style)
            if let arrow = preview.arrow { context.stroke(Path(arrow), with: color, style: style) }
            let start = preview.start
            context.fill(Path(ellipseIn: CGRect(x: start.x - 1.5, y: start.y - 1.5, width: 3, height: 3)), with: color)
        }.frame(width: width, height: 24).accessibilityHidden(true)
    }
}

struct StrokeCanvas: NSViewRepresentable {
    var points: [StrokePoint]
    var preset: ShapePreset?
    var style = TrailStyle()
    var trackpadInput: TrackpadInput?
    var onRecord: ([StrokePoint]) -> Void
    func makeNSView(context: Context) -> StrokeCanvasView { StrokeCanvasView() }
    func updateNSView(_ view: StrokeCanvasView, context: Context) {
        view.trackpadInput = trackpadInput
        if let trackpadInput {
            trackpadInput.editorCanvas = view
            view.setAccessibilityLabel(L10n.text("触控板画板。并拢双指轻触绘制，抬指录入。"))
        }
        view.savedPoints = points; view.preset = preset; view.style = style; view.onRecord = onRecord; view.needsDisplay = true
    }
}

final class StrokeCanvasView: NSView {
    var savedPoints: [StrokePoint] = []
    var preset: ShapePreset?
    var style = TrailStyle()
    var onRecord: (([StrokePoint]) -> Void)?
    private var livePoints: [StrokePoint]?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame); setAccessibilityElement(true)
        setAccessibilityLabel(L10n.text("手势录制区域。按住鼠标绘制轨迹。"))
        setAccessibilityHelp(L10n.text("实心点是起点，箭头是终点。"))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    private var trackpadInk: [StrokePoint] = []
    weak var trackpadInput: TrackpadInput?
    private var scrollMonitor: Any?
    private var ownsScroll = false
    private var lastScrollTime: TimeInterval?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        lastScrollTime = nil
        guard window != nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.consumesEditorScroll(event) == true ? nil : event
        }
    }
    deinit { if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) } }

    /// The editor can record with the global event tap paused. Consume the entire
    /// AppKit scroll sequence before its enclosing scroll view can handle it.
    private func consumesEditorScroll(_ event: NSEvent) -> Bool {
        guard let input = trackpadInput, input.editorCanvas === self, let window, event.window === window,
              event.hasPreciseScrollingDeltas || !event.phase.isEmpty || !event.momentumPhase.isEmpty else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        if input.isRecording(on: self) {
            ownsScroll = true
        } else if lastScrollTime == nil || event.phase.contains(.began) || event.phase.contains(.mayBegin) ||
                    (event.momentumPhase.isEmpty && now - (lastScrollTime ?? 0) > 0.20) {
            ownsScroll = containsCanvasPoint(event.locationInWindow)
        }
        lastScrollTime = now
        return ownsScroll
    }

    func noteScrollOrigin(onCanvas: Bool) {
        ownsScroll = onCanvas
        lastScrollTime = ProcessInfo.processInfo.systemUptime
    }

    func canStartTrackpadDrawing(at screenPoint: NSPoint) -> Bool {
        guard savedPoints.isEmpty, livePoints == nil, let window else { return false }
        return containsCanvasPoint(window.convertPoint(fromScreen: screenPoint))
    }
    private func containsCanvasPoint(_ location: NSPoint) -> Bool {
        guard let window, window.isKeyWindow, NSApp.isActive, !isHiddenOrHasHiddenAncestor, let content = window.contentView else { return false }
        return visibleRect.contains(convert(location, from: nil))
            && content.hitTest(content.superview?.convert(location, from: nil) ?? location) === self
    }
    private func canvasPoints(_ points: [StrokePoint], aspectRatio: Double) -> [StrokePoint] {
        let scale = min(bounds.height / 100, bounds.width / (100 * aspectRatio))
        let left = bounds.midX - 50 * aspectRatio * scale
        let top = bounds.midY - 50 * scale
        return points.map { StrokePoint(left + $0.x * scale, top + $0.y * scale) }
    }
    func showTrackpadDrawing(_ points: [StrokePoint], aspectRatio: Double) {
        if points.isEmpty { clearTrackpadInk(); return }
        trackpadInk = canvasPoints(points, aspectRatio: aspectRatio)
        needsDisplay = true
    }
    func clearTrackpadInk() {
        guard !trackpadInk.isEmpty else { return }
        trackpadInk = []
        needsDisplay = true
    }
    func finishTrackpadDrawing(_ points: [StrokePoint], aspectRatio: Double) {
        clearTrackpadInk()
        savedPoints = canvasPoints(points, aspectRatio: aspectRatio)
        preset = nil
        onRecord?(savedPoints)
        needsDisplay = true
    }
    private func point(_ event: NSEvent) -> StrokePoint {
        let p = convert(event.locationInWindow, from: nil)
        return StrokePoint(Double(p.x), Double(p.y))
    }
    override func mouseDown(with event: NSEvent) {
        if let trackpadInput, !savedPoints.isEmpty || trackpadInput.hasActiveTouch { return }
        livePoints = [point(event)]
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) { mouseDown(with: event) }
    override func mouseDragged(with event: NSEvent) {
        if (livePoints?.count ?? 0) < 2048 { livePoints?.append(point(event)) }; needsDisplay = true
    }
    override func rightMouseDragged(with event: NSEvent) { mouseDragged(with: event) }
    override func mouseUp(with event: NSEvent) {
        guard var points = livePoints else { return }
        points.append(point(event)); livePoints = nil
        if Shape.normalize(points) != nil { savedPoints = points; preset = nil; onRecord?(points) }
        needsDisplay = true
    }
    override func rightMouseUp(with event: NSEvent) { mouseUp(with: event) }
    override func otherMouseDown(with event: NSEvent) { mouseDown(with: event) }
    override func otherMouseDragged(with event: NSEvent) { mouseDragged(with: event) }
    override func otherMouseUp(with event: NSEvent) { mouseUp(with: event) }
    var displayedPoints: [StrokePoint] {
        if let livePoints { return livePoints }
        if !trackpadInk.isEmpty { return trackpadInk }
        guard let preset, let first = savedPoints.first else { return savedPoints }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in savedPoints.dropFirst() {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        // Only built-in templates are positioned on the canvas. Freehand points are already canvas coordinates.
        let previewWidth = preset == .left || preset == .right ? min(64.0, bounds.width - 28) : bounds.width - 28
        let scale = min(1, max(1, previewWidth) / max(1, maxX - minX), max(1, bounds.height - 28) / max(1, maxY - minY))
        let centerX = (minX + maxX) / 2, centerY = (minY + maxY) / 2
        return savedPoints.map { StrokePoint(($0.x - centerX) * scale + bounds.midX, ($0.y - centerY) * scale + bounds.midY) }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
        let pitch: CGFloat = 10
        let diameter: CGFloat = 1.25
        let dots = NSBezierPath()
        for x in stride(from: pitch, through: bounds.width - pitch, by: pitch) {
            for y in stride(from: pitch, through: bounds.height - pitch, by: pitch) {
                dots.appendOval(in: NSRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter))
            }
        }
        NSColor.separatorColor.withAlphaComponent(0.38).setFill(); dots.fill()
        let arrowLength = livePoints == nil && trackpadInk.isEmpty ? max(9, style.width * 1.2 + 3) : nil
        guard let preview = StrokePreview(displayedPoints, arrowLength: arrowLength),
              let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let color = style.nsColor.cgColor
        context.setStrokeColor(color); context.setFillColor(color)
        context.setLineCap(.round); context.setLineJoin(.round)
        context.setLineWidth(style.width)
        context.addPath(preview.line); context.strokePath()
        if let arrow = preview.arrow {
            context.setLineWidth(min(style.width, 3))
            context.addPath(arrow); context.strokePath()
        }
        let startRadius = max(5, style.width / 2 + 1)
        let start = preview.start
        context.fillEllipse(in: CGRect(x: start.x - startRadius, y: start.y - startRadius,
                                       width: startRadius * 2, height: startRadius * 2))
    }
}

@MainActor
final class TrailOverlay: NSObject {
    private var panels: [TrailPanel] = []
    private var fadeTimer: Timer?
    private var startedAt: TimeInterval?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(resetScreens(_:)),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func resetScreens(_ notification: Notification) {
        hide()
        panels.removeAll()
    }

    func update(_ points: [StrokePoint], style: TrailStyle) {
        guard points.count > 1 else { return }
        if panels.isEmpty {
            // With separate Spaces, macOS clips a spanning window to a single display.
            let screens = NSScreen.screens
            guard let primary = screens.first else { return }
            panels = screens.map { TrailPanel(frame: $0.frame, primaryTop: primary.frame.maxY) }
        }
        let now = ProcessInfo.processInfo.systemUptime
        if fadeTimer != nil || startedAt == nil { startedAt = now }
        fadeTimer?.invalidate()
        fadeTimer = nil
        let phase = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : now - (startedAt ?? now)
        let path = points.map { CGPoint(x: $0.x, y: $0.y) }
        let ink = TrailRenderer.bounds(path, style: style)
        for panel in panels {
            guard panel.drawing.bounds.intersects(ink) else { panel.hideTrail(); continue }
            panel.drawing.update(path, ink: ink, style: style, phase: phase)
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
    }

    func finish() {
        guard fadeTimer == nil, let panel = panels.first(where: \.isVisible) else { return }
        guard panel.drawing.style.effect != .line, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { hide(); return }
        let began = ProcessInfo.processInfo.systemUptime
        let duration = 0.22
        let timer = Timer(timeInterval: 1 / 30.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.fadeTimer === timer else { return }
                let elapsed = ProcessInfo.processInfo.systemUptime - began
                if elapsed >= duration { self.hide(); return }
                for panel in self.panels where panel.isVisible {
                    panel.drawing.fade(opacity: 1 - elapsed / duration, elapsed: elapsed)
                }
            }
        }
        fadeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func hide() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        startedAt = nil
        for panel in panels { panel.hideTrail() }
    }
}

private final class TrailPanel: NSPanel {
    let drawing = TrailView()

    init(frame: NSRect, primaryTop: CGFloat) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        backgroundColor = .clear; isOpaque = false; hasShadow = false
        sharingType = .none
        ignoresMouseEvents = true; level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = drawing
        // The flipped views share CGEvent coordinates, so even seeded effects join at the seam.
        drawing.setBoundsOrigin(NSPoint(x: frame.minX, y: primaryTop - frame.maxY))
    }

    func hideTrail() {
        guard isVisible else { return }
        drawing.update([], ink: .null, style: drawing.style, phase: 0)
        orderOut(nil)
    }
}

final class TrailView: NSView {
    private var points: [CGPoint] = []
    private(set) var style = TrailStyle()
    private var phase = 0.0
    private var fadeElapsed = 0.0
    private var opacity = 1.0
    private var inkBounds = CGRect.null

    override var isFlipped: Bool { true }

    func update(_ points: [CGPoint], ink: CGRect, style: TrailStyle, phase: Double) {
        let oldBounds = inkBounds
        self.points = points
        self.style = style
        self.phase = phase
        fadeElapsed = 0
        opacity = 1
        inkBounds = ink.intersection(bounds)
        let dirty = oldBounds.union(inkBounds)
        if !dirty.isNull { setNeedsDisplay(dirty) }
    }

    func fade(opacity: Double, elapsed: Double) {
        self.opacity = opacity
        fadeElapsed = elapsed
        if !inkBounds.isNull { setNeedsDisplay(inkBounds) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        TrailRenderer.draw(points, style: style, phase: phase + fadeElapsed, opacity: opacity, in: context)
    }
}

@MainActor
final class RuleNameHUD {
    private var panel: NSPanel?
    private var timer: Timer?
    func show(_ name: String) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .white; label.lineBreakMode = .byTruncatingTail
        label.alignment = .center
        let width = min(370, max(94, label.intrinsicContentSize.width + 32))
        let height: CGFloat = 38
        let frame = NSRect(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.minY + 52, width: width, height: height)
        let p = panel ?? NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.backgroundColor = .clear; p.isOpaque = false; p.hasShadow = true
        p.ignoresMouseEvents = true; p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let surface = NSView(frame: NSRect(origin: .zero, size: frame.size)); surface.wantsLayer = true
        surface.layer?.backgroundColor = NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 0.96).cgColor
        surface.layer?.cornerRadius = 9; surface.layer?.borderWidth = 1
        surface.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        label.frame = NSRect(x: 12, y: (height - label.intrinsicContentSize.height) / 2, width: width - 24, height: label.intrinsicContentSize.height)
        surface.addSubview(label); p.contentView = surface; p.setFrame(frame, display: true)
        panel = p; p.orderFrontRegardless()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.25, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.hide() }
        }
    }
    func hide() { timer?.invalidate(); timer = nil; panel?.orderOut(nil) }
}
