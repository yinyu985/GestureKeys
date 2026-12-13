import AppKit
import ApplicationServices
import GestureCore

enum MonitorIssue: String, Sendable {
    case conflictingRules = "存在重复触发规则，请修改或停用其中一条。"
    case missingPermissions = "缺少输入权限，请在「通用」中授权。"
    case cannotListen = "无法监听输入。请授予辅助功能和输入监控权限，然后重试。"
}

enum ActionFailure: Sendable {
    case missingApplication(String)
    case cannotOpen(String, String)
    case dictationUnavailable
    case wouldRetriggerHotkey

    var message: String {
        switch self {
        case .missingApplication(let name): return L10n.text("找不到应用「%1$@」", name)
        case .cannotOpen(let name, let detail): return L10n.text("无法打开「%1$@」：%2$@", name, detail)
        case .dictationUnavailable: return L10n.text("请在可编辑文本处启用系统听写，或将规则绑定到你的语音输入快捷键。")
        case .wouldRetriggerHotkey: return L10n.text("此系统快捷键也是触发键，请改用不同的组合键。")
        }
    }
}

final class EventEngine: @unchecked Sendable {
    static let marker: Int64 = 0x474b_4559_535f_3031
    let trackpadScroll = TrackpadScrollGate()
    private let lock = NSLock()
    private var ruleIndex: RuleIndex?
    private var scopedRules = ScopedRules.empty
    private var showTrail = false
    /// Capture this under the same lock as the rules. An action must never acquire a new target.
    private struct Target: Equatable {
        var app = "", pid: pid_t = 0, epoch: UInt64 = 0
    }
    private var target = Target()
    private var uiSuspended = false
    private var thread: Thread?
    private var loop: CFRunLoop?
    private var tap: CFMachPort?
    private var stopping = false
    private var runID: UInt64 = 0
    private let actions = DispatchQueue(label: "GestureKeys.actions", qos: .userInteractive)
    // Protected by lock. The display queue reads the latest frame when it is ready.
    private let trailQueue: DispatchQueue
    private var pendingTrail: [StrokePoint]?
    private var trailDeliveryScheduled = false
    private var trailVisible = false
    // Worker-thread-only state.
    private var discardUntilUp = Set<Int>()
    private var stroke: StrokeSession?
    private var strokeButton = 1
    private var strokeTarget = Target()
    private var strokeTrace = ""
    private var secondClick = false
    private struct PendingClick {
        let button: Int, target: Target, point: StrokePoint, releasedAt: TimeInterval
        let events: [CGEvent], single: Rule?
        let trace: String
    }
    private var pendingClick: PendingClick?
    private var clickTimer: Timer?
    private var doubleClickInterval = NSEvent.doubleClickInterval
    private var strokeBindings = MouseBindings.empty
    private var buffered: [CGEvent] = []
    private var lastTrailTime = 0.0
    // In-process checks inject sinks; they never create a tap or post real input.
    private var verificationReplay: (([CGEvent]) -> Void)?
    private var verificationActions: [UUID]?

    private let foregroundPID: () -> pid_t?
    private let hasSelection: (pid_t) -> Bool
    private let postKey: (CGEvent, pid_t?) -> Void
    init(foregroundPID: @escaping () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
         hasSelection: @escaping (pid_t) -> Bool = EventEngine.hasTextSelection(in:),
         postKey: @escaping (CGEvent, pid_t?) -> Void = { event, pid in
             if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
         }, trailQueue: DispatchQueue = .main) {
        self.foregroundPID = foregroundPID
        self.hasSelection = hasSelection
        self.postKey = postKey
        self.trailQueue = trailQueue
    }

    var onStatus: ((Bool, MonitorIssue?) -> Void)?
    var onAction: ((Rule) -> Void)?
    var onActionError: ((Rule, ActionFailure) -> Void)?
    var onTrail: (([StrokePoint]?) -> Void)?
    // Fired on the event tap thread before a right click can be swallowed for matching.
    var onRightButton: ((Bool) -> Void)?

    @discardableResult
    func update(_ index: RuleIndex, showTrail: Bool, frontmost: String, suspended: Bool,
                pid: pid_t = 0) -> (rules: ScopedRules, contextChanged: Bool) {
        lock.lock()
        if ruleIndex !== index || target.app != frontmost {
            // The input thread can keep using its old snapshot while the new scope is prepared.
            lock.unlock()
            let nextRules = index.scoped(to: frontmost)
            lock.lock()
            scopedRules = nextRules
        }
        defer { lock.unlock() }
        let changed = ruleIndex !== index || target.app != frontmost || target.pid != pid || uiSuspended != suspended
        if changed { target.epoch &+= 1 }
        if changed || (self.showTrail && !showTrail) { hideTrailLocked() }
        ruleIndex = index
        target.app = frontmost
        target.pid = pid
        uiSuspended = suspended
        self.showTrail = showTrail
        return (scopedRules, changed)
    }
    func press(_ shortcut: Shortcut) {
        let (rules, _, target, suspended, stopping) = snapshot()
        let app = target.app, trace = UUID().uuidString
        let facts = ["trace": trace, "app": app, "shortcut": shortcut.display]
        diagnostics.record("hotkey.received", facts)
        guard !suspended, !stopping else { diagnostics.record("input.skipped", facts.merging(["reason": "monitor_unavailable"]) { _, new in new }); return }
        guard let rule = rules.keyboardRule(for: shortcut) else {
            diagnostics.record("input.no_rule", facts); return
        }
        execute(rule, trace: trace, target: target)
    }
    func performTrackpad(_ stroke: TrackpadStroke) {
        let (rules, _, target, suspended, stopping) = snapshot()
        guard !suspended, !stopping else { return }
        let rule: Rule?
        switch stroke {
        case .swipe(let gesture), .tap(let gesture):
            let fallback = rules.padSwipes[gesture]
            if let selected = rules.selectionSwipes[gesture] {
                actions.async { [weak self] in
                    guard let self, self.isCurrent(target), self.foregroundPID() == target.pid else { return }
                    let matched = self.hasSelection(target.pid) ? selected : fallback
                    if let matched { self.execute(matched, trace: UUID().uuidString, target: target) }
                }
                return
            }
            rule = fallback
        case .twoFingerDrawing(let points):
            let templates = rules.padShapes.filter(\.supportsTwoFingerDrawing)
            let result = Shape.recognize(points, templates: templates)
            var facts = ["app": target.app, "points": String(points.count), "fingers": "2"]
            if let best = result.candidates.first {
                facts["closest_rule"] = best.ruleID.uuidString
                facts["distance"] = String(best.distance)
            }
            guard case .matched(let id, _) = result.match else {
                facts["reason"] = result.failure?.rawValue
                diagnostics.record("trackpad.drawing_unmatched", facts)
                return
            }
            facts["rule"] = id.uuidString
            diagnostics.record("trackpad.drawing_matched", facts)
            rule = templates.first { $0.rule.id == id }?.rule
        }
        if let rule { execute(rule, trace: UUID().uuidString, target: target) }
    }
    private static func hasTextSelection(in pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var focus: CFTypeRef?, range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focus) == .success,
              let focus, CFGetTypeID(focus) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(focus as! AXUIElement, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let range, CFGetTypeID(range) == AXValueGetTypeID() else { return false }
        var selected = CFRange()
        return AXValueGetValue(range as! AXValue, .cfRange, &selected) && selected.length > 0
    }
    private func snapshot() -> (rules: ScopedRules, showTrail: Bool, target: Target, suspended: Bool, stopping: Bool) {
        lock.lock(); defer { lock.unlock() }
        return (scopedRules, showTrail, target, uiSuspended, stopping)
    }
    private func isCurrent(_ expected: Target) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return !stopping && !uiSuspended && target == expected
    }
    func start() {
        let interval = NSEvent.doubleClickInterval
        lock.lock()
        guard thread == nil else { lock.unlock(); return }
        stopping = false; target.epoch &+= 1; runID &+= 1; doubleClickInterval = interval
        let t = Thread { [self] in run() }
        t.name = "GestureKeys.input"; t.qualityOfService = .userInteractive
        thread = t; lock.unlock()
        diagnostics.record("tap.starting")
        t.start()
    }
    func stop() {
        lock.lock(); stopping = true; hideTrailLocked(); let currentLoop = loop; lock.unlock()
        if let currentLoop {
            CFRunLoopPerformBlock(currentLoop, CFRunLoopMode.commonModes.rawValue) { CFRunLoopStop(currentLoop) }
            CFRunLoopWakeUp(currentLoop)
        }
    }
    private func status(_ running: Bool, _ issue: MonitorIssue? = nil) {
        DispatchQueue.main.async { [weak self] in self?.onStatus?(running, issue) }
    }
    private func run() {
        let mask = [CGEventType.rightMouseDown, .rightMouseUp, .rightMouseDragged,
                    .otherMouseDown, .otherMouseUp, .otherMouseDragged, .leftMouseDown, .scrollWheel]
            .reduce(UInt64(0)) { $0 | (UInt64(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { proxy, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            return Unmanaged<EventEngine>.fromOpaque(context).takeUnretainedValue().handle(proxy, type, event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                  options: .defaultTap, eventsOfInterest: mask, callback: callback,
                  userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            lock.lock(); thread = nil; lock.unlock()
            diagnostics.record("tap.start_failed")
            status(false, .cannotListen)
            return
        }
        let runLoop = CFRunLoopGetCurrent()!
        lock.lock(); tap = port; loop = runLoop; let shouldStop = stopping; lock.unlock()
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        if !shouldStop {
            diagnostics.record("tap.started")
            status(true)
            CFRunLoopRun()
        }
        // Restore pending clicks before disabling the tap and allowing physical ups through.
        resolvePendingClick(replayOnly: true)
        releaseStroke("tap_flush")
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
        CFMachPortInvalidate(port)
        discardUntilUp.removeAll()
        onRightButton?(false)
        lock.lock(); tap = nil; loop = nil; thread = nil; lock.unlock()
        diagnostics.record("tap.stopped")
        status(false)
    }
    private func submitTrail(_ points: [StrokePoint], target expected: Target) {
        lock.lock(); defer { lock.unlock() }
        guard showTrail, !stopping, !uiSuspended, target == expected else { return }
        pendingTrail = points
        scheduleTrailDeliveryLocked()
    }
    private func hideTrailLocked() {
        pendingTrail = nil
        if trailVisible { scheduleTrailDeliveryLocked() }
    }
    private func scheduleTrailDeliveryLocked() {
        guard !trailDeliveryScheduled else { return }
        trailDeliveryScheduled = true
        trailQueue.async { [weak self] in self?.deliverTrail() }
    }
    private func deliverTrail() {
        lock.lock()
        let points = pendingTrail
        let shouldUpdate = points != nil || trailVisible
        trailVisible = points != nil
        pendingTrail = nil
        trailDeliveryScheduled = false
        lock.unlock()
        if shouldUpdate { onTrail?(points) }
    }
    private func finishStrokeTrail() {
        guard lastTrailTime != 0 else { return }
        lastTrailTime = 0
        lock.lock(); hideTrailLocked(); lock.unlock()
    }
    private func resetStroke() {
        stroke = nil; secondClick = false; buffered.removeAll(keepingCapacity: true)
        strokeBindings = .empty
        finishStrokeTrail()
    }
    private func replay(_ events: [CGEvent], proxy: CGEventTapProxy? = nil) {
        if let verificationReplay { verificationReplay(events); return }
        for event in events {
            event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            if let proxy { event.tapPostEvent(proxy) }
            else { event.post(tap: .cgSessionEventTap) }
        }
    }
    private func gestureFailureDetails(_ failure: Shape.Failure, closest: [Shape.Candidate] = []) -> [String: String] {
        var facts = ["recognition_failure": failure.rawValue, "candidates": String(strokeBindings.templates.count),
                     "point_count": String(stroke?.points.count ?? 0),
                     "match_cutoff": String(Shape.matchCutoff), "ambiguity_margin": String(Shape.ambiguityMargin)]
        for (rank, candidate) in zip(["best", "second"], closest) {
            facts["\(rank)_rule"] = candidate.ruleID.uuidString
            facts["\(rank)_distance"] = String(candidate.distance)
        }
        return facts
    }
    /// Replay to the original context unless a right-button gesture has already started.
    private func releaseStroke(_ reason: String, proxy: CGEventTapProxy? = nil, finished: Bool = false,
                               log: String = "mouse.cancelled", details: [String: String] = [:]) {
        guard let stroke else { return }
        finishStrokeTrail()
        let capturedGesture = strokeButton == Int(CGMouseButton.right.rawValue) && stroke.isDrag && !strokeBindings.templates.isEmpty
        let shouldReplay = !capturedGesture && snapshot().target == strokeTarget
        var facts = details
        facts["trace"] = strokeTrace
        facts["reason"] = reason
        facts["replayed"] = String(shouldReplay)
        diagnostics.record(log, facts)
        if shouldReplay { replay(buffered, proxy: proxy) }
        else if !finished { discardUntilUp.insert(strokeButton) }
        resetStroke()
    }
    private func currentRunID() -> UInt64? {
        lock.lock(); defer { lock.unlock() }
        return stopping ? nil : runID
    }
    private func armClickTimer() {
        clickTimer?.invalidate()
        guard verificationActions == nil else { return }
        let timer = Timer(timeInterval: doubleClickInterval, repeats: false) { [weak self] _ in self?.resolvePendingClick() }
        clickTimer = timer; RunLoop.current.add(timer, forMode: .common)
    }
    private func resolvePendingClick(proxy: CGEventTapProxy? = nil, replayOnly: Bool = false) {
        clickTimer?.invalidate(); clickTimer = nil
        guard let pending = pendingClick else { return }
        pendingClick = nil
        if replayOnly {
            let sameContext = snapshot().target == pending.target
            diagnostics.record("mouse.cancelled", ["trace": pending.trace, "reason": "tap_flush", "replayed": String(sameContext)])
            if sameContext { replay(pending.events, proxy: proxy) }
        } else if isCurrent(pending.target) {
            if let single = pending.single { execute(single, trace: pending.trace, target: pending.target) }
            else {
                diagnostics.record("mouse.no_match", ["trace": pending.trace, "reason": "no_second_click", "replayed": "true"])
                replay(pending.events, proxy: proxy)
            }
        } else { diagnostics.record("mouse.cancelled", ["trace": pending.trace, "reason": "context_changed", "replayed": "false"]) }
    }
    static func shortcutFlags(_ shortcut: Shortcut, system: Bool) -> CGEventFlags {
        var flags = CGEventFlags(rawValue: shortcut.modifiers)
        // System hotkeys see an arrow as a navigation key, unlike app-local key handlers.
        if system && (123...126).contains(shortcut.keyCode) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
        return flags
    }
    private func execute(_ rule: Rule, trace: String, target: Target) {
        let facts = diagnosticRule(rule).merging(["trace": trace, "app": target.app]) { _, new in new }
        diagnostics.record("input.matched", facts)
        // Activation notifications may still be queued. Before posting/opening, also check the live PID;
        // it is a veto only, never a replacement destination.
        func canExecute(confirmForeground: Bool = false) -> Bool {
            guard (!confirmForeground || (target.pid > 0 && foregroundPID() == target.pid)), isCurrent(target) else {
                diagnostics.record("action.cancelled", facts.merging(["reason": "context_changed"]) { _, new in new }); return false
            }
            return true
        }
        guard canExecute() else { return }
        if verificationActions != nil { verificationActions?.append(rule.id); return }
        actions.async { [weak self] in
            guard let self else { return }
            guard canExecute() else { return }
            if rule.action == .block {
                diagnostics.record("action.blocked_by_rule", facts)
                DispatchQueue.main.async { [weak self] in self?.onAction?(rule) }; return
            }
            if rule.action == .dictation {
                guard canExecute(confirmForeground: true) else { return }
                let item = DictationMenu.item(in: target.pid)
                guard canExecute(confirmForeground: true) else { return }
                let success = item.map { AXUIElementPerformAction($0, kAXPressAction as CFString) == .success } ?? false
                diagnostics.record(success ? "action.dictation_started" : "action.dictation_unavailable", facts)
                DispatchQueue.main.async {
                    if success { self.onAction?(rule) } else { self.onActionError?(rule, .dictationUnavailable) }
                }
                return
            }
            let appPath = rule.action == .openApplication ? rule.appPath : rule.action.systemAppPath
            let destination = appPath.map { URL(fileURLWithPath: $0) } ?? rule.locationToOpen
            if let url = destination {
                guard let run = self.currentRunID() else { return }
                let name = appPath != nil ? url.deletingPathExtension().lastPathComponent : (rule.actionTarget ?? rule.action.title)
                DispatchQueue.main.async {
                    guard canExecute(confirmForeground: true) else { return }
                    self.onAction?(rule)
                    let failure: (ActionFailure) -> Void = { detail in
                        guard self.currentRunID() == run else { return }
                        self.onActionError?(rule, detail)
                    }
                    if appPath != nil && !FileManager.default.fileExists(atPath: url.path) {
                        diagnostics.record("action.open_failed", facts.merging(["reason": "application_not_found"]) { _, new in new })
                        failure(.missingApplication(name)); return
                    }
                    let workspace = NSWorkspace.shared
                    let options = NSWorkspace.OpenConfiguration()
                    diagnostics.record("action.open_requested", facts)
                    let completed: (NSRunningApplication?, Error?) -> Void = { application, error in
                        if let error {
                            diagnostics.record("action.open_failed", facts.merging(diagnosticError(error)) { _, new in new })
                            DispatchQueue.main.async { failure(.cannotOpen(name, error.localizedDescription)) }
                        } else if let application {
                            diagnostics.record("action.open_confirmed", facts.merging(["target_bundle": application.bundleIdentifier ?? ""]) { _, new in new })
                        } else {
                            diagnostics.record("action.open_unconfirmed", facts)
                        }
                    }
                    if appPath != nil { workspace.openApplication(at: url, configuration: options, completionHandler: completed) }
                    else { workspace.open(url, configuration: options, completionHandler: completed) }
                }
            } else {
                guard let shortcut = rule.shortcutToSend else { diagnostics.record("action.shortcut_missing", facts); return }
                // A user-defined shortcut travels the normal keyboard route, including system hotkeys.
                let targeted = !rule.action.isSystemShortcut
                if !targeted {
                    let current = self.snapshot()
                    if current.target == target && current.rules.keyboardRule(for: Shortcut(shortcut.keyCode, shortcut.modifiers)) != nil {
                        diagnostics.record("action.shortcut_failed", facts.merging(["reason": "would_retrigger_hotkey"]) { _, new in new })
                        DispatchQueue.main.async { [weak self] in
                            self?.onActionError?(rule, .wouldRetriggerHotkey)
                        }
                        return
                    }
                }
                let source = CGEventSource(stateID: .privateState)
                let flags = Self.shortcutFlags(shortcut, system: !targeted)
                let chord = shortcut.modifierSteps
                let steps: [Shortcut.KeyStep] = chord ?? [(shortcut.keyCode, true, false, flags.rawValue), (shortcut.keyCode, false, false, flags.rawValue)]
                let events: [CGEvent] = steps.compactMap { step in
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: step.key, keyDown: step.down) else { return nil }
                    if step.modifier { event.type = .flagsChanged }
                    let stepFlags = CGEventFlags(rawValue: step.flags)
                    event.flags = step.modifier ? stepFlags : stepFlags.union(flags)
                    event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
                    return event
                }
                guard events.count == steps.count else {
                    diagnostics.record("action.shortcut_failed", facts.merging(["reason": "event_creation_failed"]) { _, new in new }); return
                }
                guard canExecute(confirmForeground: true) else { return }
                var pressed = Set<UInt16>(), cancelled = false
                for (index, event) in events.enumerated() {
                    let step = steps[index]
                    if chord != nil && index > 0 { Thread.sleep(forTimeInterval: 0.038) }
                    if step.down {
                        if chord != nil && !cancelled { cancelled = !canExecute(confirmForeground: true) }
                        guard !cancelled else { continue }; pressed.insert(step.key)
                    } else if pressed.remove(step.key) == nil { continue }
                    self.postKey(event, targeted ? target.pid : nil)
                }
                guard !cancelled else { return }
                DispatchQueue.main.async { [weak self] in self?.onAction?(rule) }
                diagnostics.record("action.shortcut_posted", facts.merging(["shortcut": shortcut.display, "route": targeted ? "pid" : "system", "pid": String(target.pid), "event_flags": String(flags.rawValue, radix: 16)]) { _, new in new })
            }
        }
    }
    private func handle(_ proxy: CGEventTapProxy?, _ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            onRightButton?(false)
            trackpadScroll.invalidate()
            resolvePendingClick(replayOnly: true)
            releaseStroke("tap_flush", proxy: proxy)
            let reason = type == .tapDisabledByTimeout ? "timeout" : "system_request"
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            let enabled = tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
            diagnostics.record("tap.recovery", ["reason": reason, "enabled": String(enabled)])
            if !enabled { CFRunLoopStop(CFRunLoopGetCurrent()) }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.marker { return Unmanaged.passUnretained(event) }
        if type == .rightMouseDown || type == .rightMouseUp { onRightButton?(type == .rightMouseDown) }
        if type == .scrollWheel { return trackpadScroll.suppress(event) ? nil : Unmanaged.passUnretained(event) }
        let (rules, showTrail, target, suspended, stopping) = snapshot()
        let app = target.app, button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        let isDown = type == .rightMouseDown || type == .otherMouseDown
        let isUp = type == .rightMouseUp || type == .otherMouseUp
        let isDrag = type == .rightMouseDragged || type == .otherMouseDragged
        if let pending = pendingClick, stopping || suspended || pending.target != target || type == .leftMouseDown {
            resolvePendingClick(proxy: proxy, replayOnly: stopping)
        }
        if stroke != nil && (stopping || suspended || target != strokeTarget) {
            // Restore a pending click through the proxy before passing its physical up.
            releaseStroke(stopping ? "tap_flush" : suspended ? "editor_focused" : "context_changed", proxy: proxy)
        }
        if isDown { discardUntilUp.remove(button) }
        if isUp && discardUntilUp.remove(button) != nil { return nil }
        if isDrag && discardUntilUp.contains(button) { return nil }
        if stopping || suspended { return Unmanaged.passUnretained(event) }
        let point = StrokePoint(event.location.x, event.location.y)
        let time = event.timestamp == 0 ? ProcessInfo.processInfo.systemUptime : TimeInterval(event.timestamp) / 1_000_000_000
        if stroke != nil && ((isDown && button != strokeButton) || type == .leftMouseDown) {
            resolvePendingClick(proxy: proxy)
            releaseStroke("overlapping_button", proxy: proxy)
        }
        if isDown {
            let bindings = rules.mouseBindings(for: button)
            if let pending = pendingClick {
                let gap = time - pending.releasedAt
                secondClick = bindings.doubleClick != nil && pending.button == button && (0...doubleClickInterval).contains(gap) && pending.point.distance(to: point) <= 8
                if secondClick { armClickTimer() }
                else { resolvePendingClick(proxy: proxy) }
            }
            let trace = UUID().uuidString
            diagnostics.record("mouse.received", ["trace": trace, "app": app, "button": Rule.buttonName(button), "candidates": String(bindings.count)])
            guard bindings.count > 0 else { diagnostics.record("input.no_rule", ["trace": trace]); return Unmanaged.passUnretained(event) }
            finishStrokeTrail()
            strokeTrace = trace
            strokeButton = button; strokeTarget = target; strokeBindings = bindings
            stroke = StrokeSession(start: point, time: time)
            buffered = event.copy().map { [$0] } ?? []
            return nil
        }
        if (isDrag || isUp), button == strokeButton, stroke != nil {
            if isUp { finishStrokeTrail() }
            if let copy = event.copy() { buffered.append(copy) }
            guard stroke!.append(point, time: time), buffered.count <= 4096 else {
                resolvePendingClick(proxy: proxy)
                releaseStroke("stroke_limit", proxy: proxy, finished: isUp)
                return nil
            }
            if secondClick && stroke!.isDrag { resolvePendingClick(proxy: proxy); secondClick = false }
            if stroke!.isDrag && strokeBindings.templates.isEmpty {
                releaseStroke("no_gesture_rule", proxy: proxy, finished: isUp, log: "mouse.no_match",
                              details: gestureFailureDetails(.noTemplates))
                return nil
            }
            if isDrag && showTrail && stroke!.isDrag {
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastTrailTime > 1.0 / 30 {
                    lastTrailTime = now
                    submitTrail(stroke!.points, target: strokeTarget)
                }
            }
            if isUp {
                let current = stroke!
                var matched: Rule?
                var missReason = "no_click_rule"
                var missDetails: [String: String] = [:]
                if current.isDrag {
                    let result = Shape.recognize(current.points, templates: strokeBindings.templates)
                    switch result.match {
                    case .matched(let id, let distance):
                        matched = strokeBindings.templates.first { $0.rule.id == id }?.rule
                        diagnostics.record("gesture.recognized", ["trace": strokeTrace, "distance": String(distance), "candidates": String(strokeBindings.templates.count)])
                    case .ambiguous, .noMatch:
                        missReason = result.match == .ambiguous ? "ambiguous_gesture" : "no_matching_shape"
                        if let failure = result.failure {
                            missDetails = gestureFailureDetails(failure, closest: result.candidates)
                        }
                    }
                } else {
                    let single = strokeBindings.singleClick
                    if let double = strokeBindings.doubleClick {
                        if secondClick, pendingClick != nil {
                            if let pending = pendingClick { diagnostics.record("mouse.double_click", ["trace": strokeTrace, "first_click": pending.trace]) }
                            clickTimer?.invalidate(); clickTimer = nil; pendingClick = nil; matched = double
                        } else {
                            pendingClick = PendingClick(button: button, target: strokeTarget, point: point,
                                releasedAt: time, events: buffered, single: single, trace: strokeTrace)
                            diagnostics.record("mouse.awaiting_double_click", ["trace": strokeTrace])
                            armClickTimer()
                            resetStroke(); return nil
                        }
                    } else { matched = single }
                }
                if let matched { execute(matched, trace: strokeTrace, target: strokeTarget); resetStroke() }
                else { releaseStroke(missReason, proxy: proxy, finished: true, log: "mouse.no_match", details: missDetails) }
            }
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    static func runInputChecks() throws -> Int {
        var replayed = 0
        var checks = 0
        func engine(_ rules: [Rule]) -> EventEngine {
            let e = EventEngine()
            e.update(RuleIndex(rules), showTrail: false, frontmost: "test.browser", suspended: false)
            e.verificationActions = []; e.verificationReplay = { replayed += $0.count }
            return e
        }
        func require(_ condition: Bool, _ name: String) throws {
            if !condition { throw ConfigError.invalid(L10n.text("输入状态机检查失败：%1$@", "\(name)")) }
            checks += 1
        }
        func mouse(_ e: EventEngine, _ type: CGEventType, _ x: Double, _ y: Double,
                   button: Int = 1, flags: UInt64 = 0, time: TimeInterval? = nil) -> Bool {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y),
                                mouseButton: CGMouseButton(rawValue: UInt32(button))!)!
            event.flags = CGEventFlags(rawValue: flags)
            if let time { event.timestamp = UInt64(time * 1_000_000_000) }
            return e.handle(nil, type, event) == nil
        }
        var restoredScroll: [Int64] = []
        let scrollGate = TrackpadScrollGate { restoredScroll.append($0.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)) }
        func wheel(_ delta: Int32, phase: Int64 = 2, momentum: Int64 = 0, continuous: Bool = true) -> CGEvent {
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0)!
            e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(delta))
            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
            e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
            return e
        }
        scrollGate.configure(enabled: true)
        try require(scrollGate.suppress(wheel(2, phase: 0)), "First unphased scroll can precede the device callback")
        scrollGate.begin(1)
        try require(scrollGate.suppress(wheel(3)) && scrollGate.suppress(wheel(4, phase: 0)) &&
                    scrollGate.suppress(wheel(3, continuous: false)) && !scrollGate.suppress(wheel(5, phase: 0, continuous: false)),
                    "Drawing holds continuous or phased scroll and passes discrete mouse wheels")
        try require(scrollGate.finish(1, consumeScroll: true) && restoredScroll.isEmpty, "Drawing drops buffered scroll from touchdown")
        scrollGate.invalidate()
        try require(scrollGate.suppress(wheel(0, phase: 4)) && scrollGate.suppress(wheel(4, phase: 0, momentum: 1)) &&
                    scrollGate.suppress(wheel(3, phase: 1)) && scrollGate.suppress(wheel(4, phase: 0)),
                    "End, inertia, late begin and unphased tail are consumed after foreground change")
        scrollGate.begin(2)
        _ = scrollGate.suppress(wheel(6, phase: 1))
        _ = scrollGate.suppress(wheel(7))
        try require(restoredScroll.isEmpty, "A straight lead is held until lift")
        _ = scrollGate.finish(2, consumeScroll: false)
        try require(restoredScroll == [6, 7] && !scrollGate.suppress(wheel(8, phase: 0, momentum: 1)), "Straight scroll resumes in order and passes inertia")
        scrollGate.begin(3)
        _ = scrollGate.suppress(wheel(9))
        _ = scrollGate.finish(3, consumeScroll: false)
        try require(restoredScroll == [6, 7, 9], "Short scroll is returned on lift")
        scrollGate.beginScroll(4)
        try require(!scrollGate.suppress(wheel(0, phase: Int64(CGScrollPhase.mayBegin.rawValue))) &&
                    !scrollGate.suppress(wheel(5, phase: 1)) && !scrollGate.suppress(wheel(5, phase: 2)) &&
                    !scrollGate.finish(4, consumeScroll: true), "A wide pair can scroll immediately and cannot draw")
        scrollGate.begin(5)
        _ = scrollGate.suppress(wheel(10))
        scrollGate.invalidate()
        try require(restoredScroll == [6, 7, 9], "Old scroll does not replay into a new app")
        scrollGate.begin(6)
        _ = scrollGate.suppress(wheel(11, phase: 1))
        _ = scrollGate.suppress(wheel(12))
        scrollGate.beginScroll(6)
        scrollGate.begin(6)
        try require(restoredScroll == [6, 7, 9, 11, 12] && !scrollGate.suppress(wheel(13)) &&
                    !scrollGate.finish(6, consumeScroll: true), "A vertical start releases deltas once before lift and cannot start drawing later")
        var swipe = Rule(kind: .trackpad, action: .closeTab)
        swipe.padGesture = .threeUp
        var drawingRule = Rule(kind: .trackpad, points: Shape.preset(.v), shapeName: "V", action: .dictation)
        drawingRule.padGesture = .drawing
        let pad = engine([swipe, drawingRule])
        pad.performTrackpad(.swipe(.threeUp))
        pad.performTrackpad(.swipe(.fourUp))
        pad.performTrackpad(.twoFingerDrawing(Shape.preset(.v)))
        try require(pad.verificationActions == [swipe.id, drawingRule.id], "Trackpad swipe and V dispatch")
        let directions = TrackpadGesture.chords.flatMap { [$0.left, $0.right, $0.up, $0.down] }
        let directionalRules = directions.map { gesture in
            var rule = Rule(kind: .trackpad, action: .pressReturn, bundleID: "test.browser")
            rule.padGesture = gesture
            return rule
        }
        let swipes = engine(directionalRules)
        for gesture in directions { swipes.performTrackpad(.swipe(gesture)) }
        try require(swipes.verificationActions == directionalRules.map(\.id), "All twelve swipes dispatch their own scoped rule")
        let tapRules = TrackpadGesture.chords.map { chord in
            var rule = Rule(kind: .trackpad, action: .copy)
            rule.padGesture = chord.doubleTap
            return rule
        }
        let taps = engine(tapRules + [swipe])
        for chord in TrackpadGesture.chords { taps.performTrackpad(.tap(chord.doubleTap)) }
        try require(taps.verificationActions == tapRules.map(\.id), "Two-, three- and four-finger double taps use separate rules")
        let loop = Shape.preset(.circle)
        let drawingRules = [drawingRule] + [loop, Array(loop.reversed())].map { points in
            var rule = Rule(kind: .trackpad, points: points, shapeName: ShapePreset.circle.rawValue, action: .copy)
            rule.padGesture = .drawing
            return rule
        }
        let drawingEngine = engine(drawingRules)
        for rule in drawingRules { drawingEngine.performTrackpad(.twoFingerDrawing(rule.points)) }
        try require(drawingEngine.verificationActions == drawingRules.map(\.id), "V and opposite circles dispatch distinct rules")
        pad.update(RuleIndex([swipe]), showTrail: false, frontmost: "test.browser", suspended: true)
        pad.performTrackpad(.swipe(.threeUp))
        try require(pad.verificationActions == [swipe.id, drawingRule.id], "Editor suspends trackpad actions")

        for bundleID in ["net.imput.helium", "com.apple.Safari"] {
            var browserRule = swipe
            browserRule.bundleID = bundleID
            let index = RuleIndex([browserRule])
            var events: [(CGEvent, pid_t?)] = []
            let browser = EventEngine(foregroundPID: { 17 }, postKey: { events.append(($0, $1)) })
            browser.update(index, showTrail: false, frontmost: bundleID, suspended: false, pid: 17)
            browser.performTrackpad(.swipe(.threeUp))
            browser.actions.sync {}
            try require(events.map { $0.0.type } == [.keyDown, .keyUp] && events.allSatisfy { event, pid in
                pid == 17 && event.flags == .maskCommand && event.getIntegerValueField(.keyboardEventKeycode) == 13
            }, "Three-finger swipe sends Command-W to \(bundleID)")
            events.removeAll()
            browser.update(index, showTrail: false, frontmost: "com.apple.finder", suspended: false, pid: 17)
            browser.performTrackpad(.swipe(.threeUp))
            browser.actions.sync {}
            try require(events.isEmpty, "Browser-only swipe stays inactive in Finder")
        }

        var cut = drawingRule
        cut.action = .cut
        var cutEvents: [(CGEvent, pid_t?)] = []
        let cutEngine = EventEngine(foregroundPID: { 53 }, postKey: { cutEvents.append(($0, $1)) })
        cutEngine.update(RuleIndex([cut]), showTrail: false, frontmost: "test.editor", suspended: false, pid: 53)
        cutEngine.performTrackpad(.twoFingerDrawing(Shape.preset(.v)))
        cutEngine.actions.sync {}
        try require(cutEvents.map { $0.0.type } == [.keyDown, .keyUp] && cutEvents.allSatisfy { event, pid in
            pid == 53 && event.flags == .maskCommand && event.getIntegerValueField(.keyboardEventKeycode) == 7
        }, "V sends Command-X to the editing application")

        cut.action = .shortcut
        cut.outputKey = Shortcut(12, 0x40000)
        cutEvents.removeAll()
        cutEngine.update(RuleIndex([cut]), showTrail: false, frontmost: "test.editor", suspended: false, pid: 53)
        cutEngine.performTrackpad(.twoFingerDrawing(Shape.preset(.v)))
        cutEngine.actions.sync {}
        try require(cutEvents.map { $0.0.type } == [.keyDown, .keyUp] && cutEvents.allSatisfy { event, _ in
            event.flags == .maskControl && event.getIntegerValueField(.keyboardEventKeycode) == 12
        }, "Control-Q uses only the shared Control flag")

        cut.outputKey = Shortcut(modifiersOnly: [.option, .command])
        cutEvents.removeAll()
        cutEngine.update(RuleIndex([cut]), showTrail: false, frontmost: "test.editor", suspended: false, pid: 53)
        cutEngine.performTrackpad(.twoFingerDrawing(Shape.preset(.v)))
        cutEngine.actions.sync {}
        try require(cutEvents.map { $0.0.type } == Array(repeating: .flagsChanged, count: 4) &&
                    cutEvents.map { $0.0.getIntegerValueField(.keyboardEventKeycode) } == [58, 55, 55, 58] &&
                    cutEvents.map { $0.0.flags.rawValue } == [0x80020, 0x180028, 0x80020, 0],
                    "Option-Command holds both modifiers and releases them in reverse order")
        var selected = swipe
        selected.id = UUID()
        selected.requiresTextSelection = true
        selected.action = .copy
        var hasSelection = true
        let conditional = EventEngine(foregroundPID: { 17 }, hasSelection: { _ in hasSelection })
        conditional.update(RuleIndex([swipe, selected]), showTrail: false, frontmost: "test.editor", suspended: false, pid: 17)
        conditional.verificationActions = []
        conditional.performTrackpad(.swipe(.threeUp)); conditional.actions.sync {}
        hasSelection = false
        conditional.performTrackpad(.swipe(.threeUp)); conditional.actions.sync {}
        try require(conditional.verificationActions == [selected.id, swipe.id], "Nonempty selection takes priority over plain swipe")

        let prefs = TrackpadPreferences(trackpad: ["TrackpadThreeFingerDrag": 0, "TrackpadThreeFingerVertSwipeGesture": 2,
                                                   "TrackpadFourFingerHorizSwipeGesture": 0],
                                        dock: ["showMissionControlGestureEnabled": true, "showAppExposeGestureEnabled": false])
        try require(prefs.use(of: .threeUp) == .occupied(L10n.text("调度中心")) && prefs.use(of: .threeDown) == .free
                    && prefs.use(of: .fourLeft) == .free && prefs.use(of: .threeRight) == .unknown, "Directional system gesture conflicts")
        try require(prefs.use(of: .fourDoubleTap) == .free, "Four-finger double tap is independent of system swipes")
        let smartZoomOn = TrackpadPreferences(trackpad: ["TrackpadTwoFingerDoubleTapGesture": 1], dock: [:])
        let smartZoomOff = TrackpadPreferences(trackpad: ["TrackpadTwoFingerDoubleTapGesture": 0], dock: [:])
        try require(smartZoomOn.use(of: .twoDoubleTap) == .occupied(L10n.text("智能缩放")) &&
                    smartZoomOff.use(of: .twoDoubleTap) == .free && prefs.use(of: .twoDoubleTap) == .unknown &&
                    smartZoomOn.use(of: .twoLeft) == .free, "Two-finger double tap respects the current smart zoom setting")
        var partial = prefs.trackpad
        partial.removeValue(forKey: "TrackpadThreeFingerDrag")
        let missingDrag = TrackpadPreferences(trackpad: partial, dock: prefs.dock)
        try require(missingDrag.use(of: .threeUp) == .occupied(L10n.text("调度中心")) &&
                    missingDrag.use(of: .threeDown) == .unknown, "Known system conflict takes priority over missing drag setting")
        let hotkey = Rule(key: Shortcut(18, 0x40000), action: .pageBack)
        let h = engine([hotkey])
        h.press(Shortcut(18, 0x40000)); h.press(Shortcut(19, 0x40000))
        try require(h.verificationActions == [hotkey.id], "系统热键分发仅执行已绑定规则")
        h.update(RuleIndex([hotkey]), showTrail: false, frontmost: "test.browser", suspended: true)
        h.press(Shortcut(18, 0x40000))
        try require(h.verificationActions == [hotkey.id], "设置时不执行热键")

        let diagonal = Rule(kind: .gesture, points: Shape.preset(.upRight), shapeName: "↗", action: .closeTab)
        let d = engine([diagonal])
        var rightButtons: [Bool] = []
        d.onRightButton = { rightButtons.append($0) }
        try require(mouse(d, .rightMouseDown, 0, 100), "手势按下")
        _ = mouse(d, .rightMouseDragged, 50, 50)
        try require(mouse(d, .rightMouseUp, 100, 0) && d.verificationActions == [diagonal.id], "斜线命中")
        try require(rightButtons == [true, false], "Consumed right drag still tells the trackpad about down and up")
        replayed = 0
        let miss = engine([diagonal])
        _ = mouse(miss, .rightMouseDown, 100, 50); _ = mouse(miss, .rightMouseDragged, 50, 50)
        try require(mouse(miss, .rightMouseUp, 0, 50) && miss.verificationActions!.isEmpty && replayed == 0, "未匹配的右键轨迹整笔吞掉")

        let returned = engine([diagonal])
        _ = mouse(returned, .rightMouseDown, 0, 50)
        _ = mouse(returned, .rightMouseDragged, 20, 50)
        _ = mouse(returned, .rightMouseDragged, 0, 50)
        try require(mouse(returned, .rightMouseUp, 0, 50) && returned.verificationActions!.isEmpty && replayed == 0, "右键拖回起点仍按手势处理")

        let plain = engine([diagonal])
        try require(mouse(plain, .rightMouseDown, 5, 5) && mouse(plain, .rightMouseUp, 5, 5)
                    && plain.verificationActions!.isEmpty && replayed == 2, "普通右键交还按下和松开")
        _ = mouse(plain, .rightMouseDown, 5, 5)
        _ = mouse(plain, .rightMouseDragged, 8, 7)
        _ = mouse(plain, .rightMouseUp, 6, 6)
        try require(plain.verificationActions!.isEmpty && replayed == 5, "容差内右键抖动仍按点击回放")

        let limited = engine([diagonal]); replayed = 0
        _ = mouse(limited, .rightMouseDown, 0, 50, time: 1)
        _ = mouse(limited, .rightMouseDragged, 40, 50, time: 12)
        try require(limited.stroke == nil && mouse(limited, .rightMouseUp, 40, 50, time: 12.1)
                    && limited.verificationActions!.isEmpty && replayed == 0, "超时右键拖动及随后松开都吞掉")

        let interrupted = engine([diagonal])
        _ = mouse(interrupted, .rightMouseDown, 0, 50)
        _ = mouse(interrupted, .rightMouseDragged, 40, 50)
        try require(!mouse(interrupted, .leftMouseDown, 40, 50, button: 0)
                    && mouse(interrupted, .rightMouseUp, 40, 50)
                    && interrupted.verificationActions!.isEmpty && replayed == 0, "另一按键取消右键轨迹时不回放")

        let click = Rule(kind: .click, action: .missionControl)
        let mixed = engine([diagonal, click])
        _ = mouse(mixed, .rightMouseDown, 1, 1); _ = mouse(mixed, .rightMouseUp, 2, 1)
        try require(mixed.verificationActions == [click.id], "点击与手势分流")
        let shifted = engine([click])
        _ = mouse(shifted, .rightMouseDown, 0, 0, flags: 0x20000)
        _ = mouse(shifted, .rightMouseUp, 0, 0, flags: 0x20000)
        try require(shifted.verificationActions == [click.id], "鼠标规则不依赖 Shift")

        let clickOnly = engine([click]); replayed = 0
        _ = mouse(clickOnly, .rightMouseDown, 0, 0)
        _ = mouse(clickOnly, .rightMouseDragged, 12, 0)
        try require(!mouse(clickOnly, .rightMouseUp, 12, 0) && replayed == 2
                    && clickOnly.verificationActions!.isEmpty, "没有右键手势规则时拖动照常传递")

        let switched = engine([diagonal]); replayed = 0
        _ = mouse(switched, .rightMouseDown, 0, 100)
        switched.update(RuleIndex([diagonal]), showTrail: false, frontmost: "test.other", suspended: false)
        try require(mouse(switched, .rightMouseDragged, 40, 60) && mouse(switched, .rightMouseDragged, 60, 40) && mouse(switched, .rightMouseUp, 100, 0), "新应用不会收到孤立的拖动与松开事件")
        try require(switched.verificationActions!.isEmpty && replayed == 0, "切换应用不误操作新应用")

        let timeout = engine([diagonal]); replayed = 0
        _ = mouse(timeout, .rightMouseDown, 0, 100)
        _ = timeout.handle(nil, .tapDisabledByTimeout, CGEvent(source: nil)!)
        try require(timeout.stroke == nil && replayed == 1, "超时清理并恢复原始按下")

        let stopping = engine([diagonal]); var sequence: [CGEventType] = []
        stopping.verificationReplay = { sequence += $0.map(\.type) }
        _ = mouse(stopping, .rightMouseDown, 0, 0); stopping.stop()
        if !mouse(stopping, .rightMouseUp, 0, 0) { sequence.append(.rightMouseUp) }
        stopping.releaseStroke("tap_flush")
        try require(sequence == [.rightMouseDown, .rightMouseUp], "停止监听时先还按下再通过松开")

        // Exercise the actual final send site, not just the matched rule ID. Never post to the OS.
        var appRule = diagonal; appRule.bundleID = "test.A"
        let index = RuleIndex([appRule]); var sent: [pid_t?] = [], livePID: pid_t = 111
        let route = EventEngine(foregroundPID: { livePID }, postKey: { _, pid in sent.append(pid) })
        route.verificationReplay = { _ in }
        func draw() { _ = mouse(route, .rightMouseDown, 0, 100); _ = mouse(route, .rightMouseUp, 100, 0) }
        route.update(index, showTrail: false, frontmost: "test.A", suspended: false, pid: 111)
        draw(); route.actions.sync {}
        try require(sent == [111,111], "不切前台时仅向原 PID 发送按下和松开")
        sent.removeAll()
        let matchedTarget = route.snapshot().target
        route.update(index, showTrail: false, frontmost: "test.B", suspended: false, pid: 222)
        route.execute(appRule, trace: "check-after-match", target: matchedTarget); route.actions.sync {}
        try require(sent.isEmpty, "匹配后切换不重新领取目标 PID")
        route.update(index, showTrail: false, frontmost: "test.A", suspended: false, pid: 111)
        route.actions.suspend(); draw()
        route.update(index, showTrail: false, frontmost: "test.B", suspended: false, pid: 222)
        route.update(index, showTrail: false, frontmost: "test.A", suspended: false, pid: 111)
        route.actions.resume(); route.actions.sync {}
        try require(sent.isEmpty, "排队期间切走又切回也取消旧动作")
        livePID = 222; draw(); route.actions.sync {}
        try require(sent.isEmpty, "前台通知尚未到达时也不发送旧动作")

        let injected = engine([click])
        injected.onRightButton = { rightButtons.append($0) }
        let marked = CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: .zero, mouseButton: .right)!
        marked.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        try require(injected.handle(nil, .rightMouseDown, marked) != nil && injected.stroke == nil && rightButtons == [true, false], "回放事件不循环")

        var double = Rule(kind: .click, action: .showDesktop); double.clickCount = 2
        let both = engine([click, double]); replayed = 0
        _ = mouse(both, .rightMouseDown, 4, 5); _ = mouse(both, .rightMouseUp, 4, 5)
        try require(both.verificationActions!.isEmpty && both.pendingClick != nil, "有双击规则时等待第二击")
        _ = mouse(both, .rightMouseDown, 5, 6); _ = mouse(both, .rightMouseUp, 5, 6)
        try require(both.verificationActions == [double.id] && both.pendingClick == nil && replayed == 0, "双击只执行双击动作")
        _ = mouse(both, .rightMouseDown, 4, 5); _ = mouse(both, .rightMouseUp, 4, 5)
        both.resolvePendingClick()
        try require(both.verificationActions == [double.id, click.id], "窗口到期执行单击")
        let doublesOnly = engine([double]); replayed = 0
        _ = mouse(doublesOnly, .rightMouseDown, 4, 5); _ = mouse(doublesOnly, .rightMouseUp, 4, 5)
        doublesOnly.resolvePendingClick()
        try require(replayed == 2 && doublesOnly.verificationActions!.isEmpty, "仅绑定双击时回放普通单击")
        let other = engine([click, double]); replayed = 0
        _ = mouse(other, .rightMouseDown, 4, 5); _ = mouse(other, .rightMouseUp, 4, 5)
        other.update(RuleIndex([click, double]), showTrail: false, frontmost: "test.other", suspended: false)
        other.resolvePendingClick()
        try require(replayed == 0 && other.verificationActions!.isEmpty, "切换前台后不派发旧单击")

        let backlog = engine([click, double]); backlog.doubleClickInterval = 0.5
        _ = mouse(backlog, .rightMouseDown, 1, 1, time: 10); _ = mouse(backlog, .rightMouseUp, 1, 1, time: 10.01)
        _ = mouse(backlog, .rightMouseDown, 1, 1, time: 10.59); _ = mouse(backlog, .rightMouseUp, 1, 1, time: 10.6)
        backlog.resolvePendingClick()
        try require(backlog.verificationActions == [click.id, click.id], "积压事件按实际发生时间区分两次单击")

        let middle = engine([Rule(kind: .click, button: 2, action: .copy)]); sequence = []
        middle.verificationReplay = { sequence += $0.map(\.type) }
        _ = mouse(middle, .otherMouseDown, 0, 0, button: 2)
        _ = mouse(middle, .otherMouseDragged, 2, 0, button: 2)
        _ = mouse(middle, .otherMouseDragged, 12, 0, button: 2)
        try require(sequence == [.otherMouseDown, .otherMouseDragged, .otherMouseDragged] && middle.stroke == nil, "只配单击时拖动一旦越界立即交还原事件")
        try require(!mouse(middle, .otherMouseDragged, 24, 0, button: 2) && !mouse(middle, .otherMouseUp, 24, 0, button: 2) && middle.verificationActions!.isEmpty, "后续拖动和松开直接通过")

        let sideRule = Rule(kind: .click, button: 4, output: Shortcut(8, 0x100000))
        let side = engine([sideRule])
        _ = mouse(side, .otherMouseDown, 0, 0, button: 4); _ = mouse(side, .otherMouseUp, 0, 0, button: 4)
        try require(side.verificationActions == [sideRule.id], "第五键点击")
        _ = mouse(side, .otherMouseDown, 0, 0, button: 4)
        for i in 0..<8 { _ = mouse(side, .otherMouseDragged, i.isMultiple(of: 2) ? 1 : -1, 0, button: 4) }
        _ = mouse(side, .otherMouseUp, 0, 0, button: 4)
        try require(side.verificationActions == [sideRule.id, sideRule.id], "容差内原地抖动仍是单击")

        // Hold the display queue for each batch, then wait until its pending delivery has run.
        let displayQueue = DispatchQueue(label: "GestureKeys.trail-check")
        let trail = EventEngine(trailQueue: displayQueue)
        let trailIndex = RuleIndex([diagonal])
        trail.update(trailIndex, showTrail: true, frontmost: "test.browser", suspended: false)
        trail.verificationActions = []; trail.verificationReplay = { _ in }
        var frames: [[StrokePoint]?] = []
        trail.onTrail = { frames.append($0) }
        func batch(_ work: () -> Void) { displayQueue.sync(execute: work); displayQueue.sync {} }
        func drag(_ x: Double, _ y: Double) {
            trail.lastTrailTime = 0 // Advance past the frame cap without sleeping.
            _ = mouse(trail, .rightMouseDragged, x, y)
        }
        batch {
            _ = mouse(trail, .rightMouseDown, 0, 100)
            drag(20, 80); drag(40, 60); drag(60, 40)
        }
        let latest = [StrokePoint(0, 100), StrokePoint(20, 80), StrokePoint(40, 60), StrokePoint(60, 40)]
        try require(frames == [latest], "显示队列繁忙时只交付最新轨迹")
        batch { drag(80, 20); _ = mouse(trail, .rightMouseUp, 100, 0) }
        try require(frames == [latest, nil], "松开后丢弃未显示的轨迹并隐藏已显示的轨迹")
        frames.removeAll()
        batch {
            _ = mouse(trail, .rightMouseDown, 0, 100); drag(20, 80)
            _ = mouse(trail, .rightMouseUp, 50, 50)
            _ = mouse(trail, .rightMouseDown, 10, 100); drag(30, 80)
        }
        let nextStroke = [StrokePoint(10, 100), StrokePoint(30, 80)]
        try require(frames == [nextStroke], "开始下一笔后过期轨迹不会再出现")
        batch {
            drag(50, 60)
            trail.update(trailIndex, showTrail: false, frontmost: "test.browser", suspended: false)
            trail.update(trailIndex, showTrail: true, frontmost: "test.browser", suspended: false)
        }
        try require(frames == [nextStroke, nil], "关闭再打开轨迹仍会撤销原先排队的画面")
        frames.removeAll()
        batch { drag(70, 40); _ = mouse(trail, .leftMouseDown, 70, 40, button: 0) }
        try require(frames.isEmpty, "另一按键取消手势时撤销待显示的轨迹")
        batch { _ = mouse(trail, .rightMouseDown, 0, 100); drag(20, 80); trail.stop() }
        try require(frames.isEmpty, "停止监听时撤销尚未显示的轨迹")
        return checks
    }
}
