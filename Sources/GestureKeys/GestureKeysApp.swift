import SwiftUI
import AppKit
import GestureCore
import TrackpadBridge
import Carbon
import ServiceManagement

enum Brand {
    static let sidebarMark = NSImage(named: "GestureKeys.svg") ?? NSApp.applicationIconImage!
    static let darkSidebarMark = NSImage(named: "GestureKeysDark.svg") ?? sidebarMark

    static let statusIcon: NSImage = {
        let image = sidebarMark.copy() as! NSImage
        image.size = NSSize(width: 16, height: 16)
        image.isTemplate = true
        return image
    }()
}

enum MainWindowLayout {
    static let width: CGFloat = 850
    static let height: CGFloat = 580
}

@main
struct GestureKeysApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Settings { EmptyView() }
            .commands { GestureKeysCommands(delegate: delegate, model: delegate.model) }
    }
}

private struct GestureKeysCommands: Commands {
    let delegate: AppDelegate
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(L10n.text("检查更新"), action: delegate.showUpdates).disabled(!model.updater.isSupported)
        }
        CommandGroup(replacing: .appSettings) {}
        CommandGroup(replacing: .newItem) {
            Button(L10n.text("添加规则"), action: model.addRule).keyboardShortcut("n").disabled(!model.acceptsNewRule)
        }
    }
}

private struct MainWindowContent: View {
    @ObservedObject var model: AppModel
    let onLanguageChange: () -> Void

    var body: some View {
        ContentView(model: model, updater: model.updater)
            .id(model.appLanguage)
            .environment(\.locale, model.appLanguage.locale)
            .onChange(of: model.appLanguage) { _ in onLanguageChange() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var statusItem: NSStatusItem?
    private var smokeActionRequested = false
    private var mainWindow: NSWindow?

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let loginMarker = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
            || event?.attributeDescriptor(forKeyword: keyAELaunchedAsLogInItem) != nil
        let mode = ProcessInfo.processInfo.environment["GESTUREKEYS_SMOKE_TEST"]
        if mode == "trail-screens" {
            verifyTrailScreens()
            model.shutdown(); fflush(stdout); exit(0)
        }
        let backgroundLaunch = mode.map { $0 == "login-background" }
            ?? (loginMarker || (event == nil && SMAppService.mainApp.status == .enabled))
        diagnostics.record("app.presentation", ["background": String(backgroundLaunch)])
        model.onIconLocationChanged = { [weak self] in self?.updateIconLocation($0) }
        if AppUpdater.didRestartAfterFailedUpdate { model.page = .about }
        if let mode {
            if mode.contains("dark") { model.configuration.appearance = .dark }
            if mode.contains("light") { model.configuration.appearance = .light }
            if backgroundLaunch {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.verifyBackgroundLaunch() }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.smokeTest() }
            }
        } else {
            model.updater.startAutomaticChecks()
        }
        Ink.apply(model.configuration.appearance)
        updateIconLocation(model.configuration.iconLocation)
        if !backgroundLaunch { showWindow() }
    }

    private func makeMainWindow() -> NSWindow {
        let content = NSRect(x: 0, y: 0, width: MainWindowLayout.width, height: MainWindowLayout.height)
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        // Keep the full layout below the traffic lights while extending its backgrounds behind them.
        let size = NSWindow.frameRect(forContentRect: content, styleMask: style).size
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: style.union(.fullSizeContentView), backing: .buffered, defer: false)
        window.title = "GestureKeys"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Ink.nsBase
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.contentView = NSHostingView(rootView: MainWindowContent(model: model) { [weak self] in self?.refreshStatusTooltip() })
        window.contentMinSize = size
        window.contentMaxSize = size
        window.setContentSize(size)
        window.center()
        return window
    }
    @MainActor private func updateIconLocation(_ location: IconLocation) {
        let policy: NSApplication.ActivationPolicy = location == .dock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            let foreground = NSApp.isActive
            NSApp.setActivationPolicy(policy)
            if foreground { NSApp.activate(ignoringOtherApps: true) }
        }
        if location != .menuBar, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item); statusItem = nil
        } else if location == .menuBar && statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: 22)
            item.button?.image = Brand.statusIcon
            item.button?.target = self
            item.button?.action = #selector(showWindow)
            statusItem = item
            refreshStatusTooltip()
        }
    }
    @MainActor func refreshStatusTooltip() {
        statusItem?.button?.toolTip = L10n.text("GestureKeys — 键盘与鼠标规则")
    }
    @MainActor func showUpdates() {
        model.page = .about
        showWindow()
        model.updater.check()
    }
    @MainActor @objc private func showWindow() {
        let window = mainWindow ?? makeMainWindow()
        mainWindow = window
        let needsPresentation = NSApp.isHidden || window.isMiniaturized || !window.isVisible
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if needsPresentation { diagnostics.record("app.window_shown", ["visible": String(window.isVisible)]) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    @MainActor func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }
    @MainActor func applicationWillTerminate(_ notification: Notification) { model.shutdown() }
    @MainActor private func verifyBackgroundLaunch() {
        guard mainWindow == nil else {
            fputs("SMOKE FAIL: login launch showed a window\n", stderr); exit(1)
        }
        _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        guard mainWindow?.isVisible == true else { fputs("SMOKE FAIL: reopening after login\n", stderr); exit(1) }
        print("SMOKE PASS: login launch stays in background and can reopen")
        model.shutdown(); fflush(stdout); exit(0)
    }
    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
    private func verifyTrailScreens() {
        let overlay = TrailOverlay()
        let screens = NSScreen.screens
        func visible() -> [NSWindow] { NSApp.windows.filter { $0.isVisible && $0.contentView is TrailView } }
        var path: [StrokePoint] = []
        for screen in screens {
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else {
                fputs("SMOKE FAIL: missing display ID\n", stderr); exit(1)
            }
            let rect = CGDisplayBounds(id)
            let stroke = [StrokePoint(rect.midX - 10, rect.midY), StrokePoint(rect.midX + 10, rect.midY)]
            overlay.update(stroke, style: TrailStyle())
            let windows = visible()
            guard windows.count == 1, let panel = windows.first, panel.screen == screen,
                  panel.frame == screen.frame, panel.contentView?.bounds == rect, panel.ignoresMouseEvents else {
                fputs("SMOKE FAIL: trail placement on display \(id)\n", stderr); exit(1)
            }
            path += stroke
        }
        overlay.update(path, style: TrailStyle())
        guard !screens.isEmpty, visible().count == screens.count else {
            fputs("SMOKE FAIL: cross-display trail\n", stderr); exit(1)
        }
        overlay.finish()
        guard visible().isEmpty else { fputs("SMOKE FAIL: trail cleanup\n", stderr); exit(1) }
        print("PASS trail placement, crossing and cleanup on \(screens.count) display(s)")
    }
    private func verifyTrackpadRecovery() {
        let input = TrackpadInput()
        var attempts = 0
        func poll(_ now: Double, _ result: GKTrackpadStatus) {
            input.start(now: now) { _ in attempts += 1; return result }
        }
        poll(0, GKNoDevice)
        poll(0.5, GKReady)
        guard attempts == 1, input.status == .noDevice else {
            fputs("SMOKE FAIL: trackpad retry throttling\n", stderr); exit(1)
        }
        poll(2, GKStartFailed)
        poll(3, GKReady)
        guard attempts == 2, input.status != .listening else {
            fputs("SMOKE FAIL: trackpad retry backoff\n", stderr); exit(1)
        }
        poll(4, GKReady)
        poll(6, GKNoDevice)
        guard attempts == 3, input.status == .listening else {
            fputs("SMOKE FAIL: trackpad recovery and duplicate subscription\n", stderr); exit(1)
        }
        input.stop()
        poll(7, GKNoDevice)
        input.stop()
        poll(7.1, GKUnsupported)
        poll(60, GKReady)
        guard attempts == 5, input.status == .unsupported else {
            fputs("SMOKE FAIL: trackpad retry reset and unsupported API\n", stderr); exit(1)
        }
        print("PASS trackpad reconnects after wake and stops retrying when ready")
    }
    private func verifyTrackpadClick() {
        let input = TrackpadInput()
        input.allowDrawing = true
        input.configureTrail(swipes: [], drawing: true)
        var visible = false, strokes = 0
        input.onTrail = { if case .points = $0 { visible = true } else { visible = false } }
        input.onStroke = { _ in strokes += 1 }
        func draw() {
            for (i, point) in [(0.3, 0.3), (0.45, 0.7), (0.6, 0.3)].enumerated() {
                let pair = [TrackpadContact(1, point.0 - 0.09, point.1), TrackpadContact(2, point.0 + 0.09, point.1)]
                input.receive(pair, time: Double(i) * 0.05, pressed: false, aspectRatio: 1.48, pointer: .zero)
            }
        }
        func lift() { input.receive([], time: 0.2, pressed: false, aspectRatio: 1.48, pointer: nil) }
        draw()
        guard visible else { fputs("SMOKE FAIL: two-finger trail before click\n", stderr); exit(1) }
        input.rightButtonChanged(true)
        input.rightButtonChanged(false)
        guard !visible else { fputs("SMOKE FAIL: right button did not clear trail\n", stderr); exit(1) }
        lift()
        input.rightButtonChanged(true)
        draw()
        guard !visible else { fputs("SMOKE FAIL: second trail during right drag\n", stderr); exit(1) }
        input.rightButtonChanged(false)
        lift()
        guard strokes == 0 else { fputs("SMOKE FAIL: click also dispatched a touch gesture\n", stderr); exit(1) }
        draw()
        lift()
        guard strokes == 1 else { fputs("SMOKE FAIL: next light touch blocked\n", stderr); exit(1) }
        print("PASS right drag cancels a touch until lift, next light stroke works")

        var readings: [FingerGapCalibration?] = []
        for trial in ["close", "wide", "moving", "press", "short", "cancel"] {
            input.onFingerGapMeasured = { readings.append($0) }
            for i in 0...10 {
                let x = 0.3 + (trial == "moving" ? Double(i) / 100 : 0)
                let gapMM = trial == "close" ? 19.0 : 24.0
                let pair = [TrackpadContact(1, x, 0.4), TrackpadContact(2, x + gapMM / 120, 0.4)]
                input.receive(pair, time: Double(i) * (trial == "short" ? 0.01 : 0.06),
                              pressed: trial == "press" && i == 5, aspectRatio: 1.5, pointer: .zero)
            }
            if trial == "cancel" { input.onFingerGapMeasured = nil }
            input.receive([], time: 0.8, pressed: false, aspectRatio: 1.5, pointer: nil)
        }
        guard readings.map({ $0?.measuredMM }) == [19, 24, nil, nil, nil],
              readings.map({ $0?.limitMM }) == [22, 27, nil, nil, nil], strokes == 1, !visible else {
            fputs("SMOKE FAIL: finger spacing calibration\n", stderr); exit(1)
        }
        print("PASS calibration sets 19 to 22 mm and 24 to 27 mm, rejects movement, press, short tap and cancellation")
    }
    @MainActor private func smokeTest() {
        guard let window = mainWindow, let view = window.contentView else {
            fputs("SMOKE FAIL: no content window\n", stderr); exit(1)
        }
        verifyTrackpadRecovery()
        verifyTrackpadClick()
        do { print("PASS \(try EventEngine.runInputChecks()) input-state checks (no tap, no posted input)") }
        catch { fputs("SMOKE FAIL: \(error)\n", stderr); exit(1) }
        let systemArrow = Shortcut(123, 0x40000)
        guard EventEngine.shortcutFlags(systemArrow, system: true) == [.maskControl, .maskSecondaryFn, .maskNumericPad],
              EventEngine.shortcutFlags(systemArrow, system: false) == .maskControl,
              EventEngine.shortcutFlags(Shortcut(18, 0x140000), system: true) == [.maskControl, .maskCommand] else {
            fputs("SMOKE FAIL: system shortcut event flags\n", stderr); exit(1)
        }
        print("PASS system arrow events include navigation flags without changing app-local shortcuts")
        let buttons = descendants(view).compactMap { $0 as? RecorderButton }
        let original = model.configuration
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard model.routingReason(pid: ownPID) == "none" else { fputs("SMOKE FAIL: own main window routing\n", stderr); exit(1) }
        for page in [SettingsPage.keyboard, .mouse, .trackpad] {
            model.page = page; model.addRule()
            guard let draft = model.editor, draft.isNew, draft.rule.enabled, draft.rule.name.isEmpty,
                  draft.rule.triggerKey == nil, draft.rule.outputKey == nil, draft.rule.action == .unassigned,
                  draft.rule.points.isEmpty, model.configuration == original else {
                fputs("SMOKE FAIL: blank rule draft\n", stderr); exit(1)
            }
            guard model.routingReason(pid: ownPID) == "rule_editor", model.routingReason(pid: ownPID + 1) == "none" else { exit(1) }
            model.editor = nil
        }
        model.prompt = AppPrompt(title: "Test")
        guard model.routingReason(pid: ownPID) == "confirmation_dialog" else { exit(1) }
        model.prompt = nil
        model.page = .keyboard
        guard model.routingReason(pid: ownPID) == "none" else { exit(1) }
        print("PASS main window, editor, external app and prompt routing")
        print("PASS new rules are empty, enabled and unsaved")
        guard let first = original.rules.first else { exit(1) }
        let initialHint = first.showsName == true
        model.setTriggerHint(!initialHint, for: first.id)
        guard let data = try? Data(contentsOf: model.storageURL),
              let saved = try? JSONDecoder().decode(Configuration.self, from: data),
              (saved.rules.first?.showsName == true) != initialHint,
              saved.rules.first?.enabled == first.enabled else {
            fputs("SMOKE FAIL: trigger hint persistence\n", stderr); exit(1)
        }
        model.setTriggerHint(initialHint, for: first.id)
        print("PASS trigger hint persists independently of rule enablement")
        let rows = original.rules.filter { $0.kind == .keyboard }
        guard rows.count >= 2, let a = buttons.first(where: { $0.value == rows[0].triggerKey }),
              let b = buttons.first(where: { $0.value == rows[1].triggerKey }) else { fputs("SMOKE FAIL: no shortcut recorders\n", stderr); exit(1) }
        a.performClick(nil); b.performClick(nil)
        guard !a.capturing, b.capturing, model.recordingShortcut, b.title == L10n.text("请按键") else { fputs("SMOKE FAIL: shortcut capture ownership\n", stderr); exit(1) }
        for (code, text) in [(UInt16(23), "5"), (22, "6")] {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
            NSApp.sendEvent(event) // window-local only
        }
        var expected = original; expected.rules[expected.rules.firstIndex(where: { $0.id == rows[1].id })!].triggerKey = Shortcut(23, 0x40000)
        guard !a.capturing, !b.capturing, !model.recordingShortcut, model.configuration == expected else {
            fputs("SMOKE FAIL: second shortcut edited a different row\n", stderr); exit(1)
        }
        print("PASS only the last recorder accepts a key; the following key changes neither row")
        model.configuration = original
        verifyOutputRecording(in: window, host: view)
        let mode = ProcessInfo.processInfo.environment["GESTUREKEYS_SMOKE_TEST"] ?? "1"
        if mode.contains("trackpad-editor") {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            model.page = .trackpad
            var drawing = Rule(name: "Freehand V", kind: .trackpad, points: Shape.preset(.v), shapeName: "V", action: .cut)
            drawing.padGesture = .drawing
            model.editor = RuleDraft(rule: drawing, isNew: true)
        } else if let gesture = model.configuration.rules.first(where: { mode.contains("space-editor") ? $0.action == .previousDesktop : $0.kind == .gesture }) {
            model.edit(gesture)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.checkCanvas(window, original: original) }
    }
    @MainActor private func checkCanvas(_ window: NSWindow, original: Configuration) {
        guard let view = window.attachedSheet?.contentView ?? window.contentView,
              let canvas = descendants(view).compactMap({ $0 as? StrokeCanvasView }).first else {
            fputs("SMOKE FAIL: no gesture canvas\n", stderr); exit(1)
        }
        let mode = ProcessInfo.processInfo.environment["GESTUREKEYS_SMOKE_TEST"] ?? "1"
        if mode.contains("trackpad-editor") {
            guard let sheet = canvas.window, let draft = model.editor else { exit(1) }
            let inside = sheet.convertPoint(toScreen: canvas.convert(NSPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil))
            let outside = NSPoint(x: sheet.frame.maxX + 1, y: sheet.frame.maxY + 1)
            guard model.pad.editorCanvas === canvas, !canvas.canStartTrackpadDrawing(at: inside),
                  !canvas.canStartTrackpadDrawing(at: outside) else {
                fputs("SMOKE FAIL: trackpad canvas hit test, key=\(sheet.isKeyWindow), active=\(NSApp.isActive)\n", stderr); exit(1)
            }
            func findClear(_ node: AnyObject) -> AnyObject? {
                if node.accessibilityRole?() == .button,
                   node.accessibilityLabel?() == L10n.text("清空") || node.accessibilityTitle?() == L10n.text("清空") { return node }
                for child in node.accessibilityChildren?() ?? [] {
                    if let button = findClear(child as AnyObject) { return button }
                }
                return nil
            }
            guard let clear = findClear(sheet), let clearFrame = clear.accessibilityFrame?(),
                  clear.accessibilityPerformPress?() == true else {
                fputs("SMOKE FAIL: clear drawing through editor button\n", stderr); exit(1)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            let clearPoint = NSPoint(x: clearFrame.midX, y: clearFrame.midY)
            guard canvas.savedPoints.isEmpty, !canvas.canStartTrackpadDrawing(at: clearPoint), canvas.canStartTrackpadDrawing(at: inside) else {
                fputs("SMOKE FAIL: empty canvas must only accept touchdown inside\n", stderr); exit(1)
            }
            for (i, pointer) in [clearPoint, inside, inside].enumerated() {
                model.pad.receive([TrackpadContact(2, 0.4 - Double(i) * 0.1, 0.4)], time: Double(i) * 0.04,
                                  pressed: false, aspectRatio: 1.48, pointer: pointer)
                guard canvas.displayedPoints.isEmpty else { fputs("SMOKE FAIL: recorded movement into canvas\n", stderr); exit(1) }
            }
            model.pad.receive([], time: 0.14, pressed: false, aspectRatio: 1.48, pointer: inside)
            guard canvas.savedPoints.isEmpty else { fputs("SMOKE FAIL: saved positioning stroke\n", stderr); exit(1) }
            let path = [(0.25, 0.3), (0.32, 0.5), (0.40, 0.7), (0.48, 0.5), (0.55, 0.3)]
            for (i, point) in path.enumerated() {
                model.pad.receive([TrackpadContact(3, point.0 - 0.06, point.1), TrackpadContact(4, point.0 + 0.06, point.1)],
                                  time: 0.2 + Double(i) * 0.05, pressed: false,
                                  aspectRatio: 1.48, pointer: i == 0 ? inside : outside)
                guard canvas.displayedPoints.count == i + 1, canvas.savedPoints.isEmpty else {
                    fputs("SMOKE FAIL: incremental trackpad canvas before lift\n", stderr); exit(1)
                }
            }
            model.pad.receive([], time: 0.45, pressed: false, aspectRatio: 1.48, pointer: outside)
            let points = canvas.savedPoints
            guard points.count == path.count, canvas.displayedPoints == points, model.configuration == original else {
                fputs("SMOKE FAIL: trackpad canvas lift\n", stderr); exit(1)
            }
            for i in 0..<4 {
                model.pad.receive([TrackpadContact(5, 0.3 + Double(i) * 0.08, 0.4)], time: 0.6 + Double(i) * 0.03,
                                  pressed: false, aspectRatio: 1.48, pointer: i == 0 ? inside : outside)
            }
            model.pad.receive([], time: 0.75, pressed: false, aspectRatio: 1.48, pointer: outside)
            guard canvas.savedPoints == points, canvas.displayedPoints == points else {
                fputs("SMOKE FAIL: movement toward Save overwrote the drawing\n", stderr); exit(1)
            }
            // Send the editor's default Save button through its normal keyboard equivalent.
            let save = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: sheet.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: 36)!
            guard sheet.performKeyEquivalent(with: save),
                  let data = try? Data(contentsOf: model.storageURL),
                  let saved = try? JSONDecoder().decode(Configuration.self, from: data),
                  let rule = saved.rules.first(where: { $0.id == draft.id }), rule.points == points,
                  rule.shapeName.isEmpty, rule.action == .cut,
                  case .matched(let id, _) = Shape.recognize(Shape.preset(.v), templates: RuleIndex(saved.rules).scoped(to: "test.editor").padShapes).match,
                  id == rule.id else { fputs("SMOKE FAIL: save recorded V from editor and reload cut binding\n", stderr); exit(1) }
            print("PASS two-finger V on empty canvas: live ink, automatic recording, editor save, reloaded cut rule")
            model.configuration = original
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self.model.editor = draft
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.captureSmoke(window, mode: mode) }
            }
            return
        }
        let samples: [(NSEvent.EventType, CGPoint)] = [(.rightMouseDown, CGPoint(x: 25, y: 100)), (.rightMouseDragged, CGPoint(x: 70, y: 90)), (.rightMouseUp, CGPoint(x: 140, y: 30))]
        for (type, point) in samples {
            let location = canvas.convert(point, to: nil)
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { exit(1) }
            switch type {
            case .rightMouseDown: canvas.rightMouseDown(with: event)
            case .rightMouseDragged: canvas.rightMouseDragged(with: event)
            default: canvas.rightMouseUp(with: event)
            }
        }
        guard canvas.savedPoints == samples.map({ StrokePoint($0.1.x, $0.1.y) }),
              canvas.displayedPoints == canvas.savedPoints, model.configuration == original else {
            fputs("SMOKE FAIL: gesture recording\n", stderr); exit(1)
        }
        print("PASS local gesture recorder preserves position and scale")
        model.configuration = original
        if mode.contains("gesture") { model.page = .mouse }
        else if !mode.contains("trackpad-editor") { model.editor = nil }
        if mode.contains("general") { model.page = .general }
        if mode.contains("about") { model.page = .about }
        if mode == "delete-prompt", let rule = model.configuration.rules.first { model.confirmDelete(rule) }
        guard !window.styleMask.contains(.resizable), window.contentMinSize == window.contentMaxSize,
              window.contentView?.frame.size == window.frame.size,
              window.contentLayoutRect.size == NSSize(width: MainWindowLayout.width, height: MainWindowLayout.height) else {
            fputs("SMOKE FAIL: main window mask=\(window.styleMask.rawValue) frame=\(window.frame) content=\(String(describing: window.contentView?.frame.size)) min=\(window.contentMinSize) max=\(window.contentMaxSize)\n", stderr); exit(1)
        }
        print("PASS fixed main window with content extending behind the title bar")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.captureSmoke(window, mode: mode) }
    }
    @MainActor private func captureSmoke(_ window: NSWindow, mode: String) {
        let captureWindow = (mode.contains("editor") || mode.contains("prompt")) ? (window.attachedSheet ?? window) : window
        if !mode.contains("editor"), model.editor != nil {
            model.editor = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.captureSmoke(window, mode: mode) }
            return
        }
        if mode.contains("locations") {
            verifyIconLocations(window)
            return
        }
        if mode == "action-error" {
            if !smokeActionRequested {
                smokeActionRequested = true
                model.verifyMissingApplication()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { self.captureSmoke(window, mode: mode) }
                return
            }
            guard model.actionError?.contains(L10n.text("找不到应用「%1$@」", "Test App")) == true else {
                fputs("SMOKE FAIL: missing application report\n", stderr); exit(1)
            }
            print("PASS missing application reports an action error")
        }
        guard let view = captureWindow.contentView else { exit(1) }
        view.layoutSubtreeIfNeeded()
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                let filename = mode == "1" ? "/tmp/GestureKeys-ui.png" : "/tmp/GestureKeys-ui-\(mode).png"
                try? data.write(to: URL(fileURLWithPath: filename))
            }
        }
        print("SMOKE PASS: window=\(Int(window.frame.width))x\(Int(window.frame.height)) rules=\(model.configuration.rules.count) engine=\(model.running ? "active" : "paused")")
        model.shutdown()
        fflush(stdout)
        exit(0)
    }
    @MainActor private func verifyIconLocations(_ window: NSWindow) {
        updateIconLocation(.dock)
        guard NSApp.activationPolicy() == .regular, statusItem == nil else { fputs("SMOKE FAIL: Dock visibility\n", stderr); exit(1) }
        window.close()
        _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        guard mainWindow === window, window.isVisible else { fputs("SMOKE FAIL: Dock reopen after close\n", stderr); exit(1) }
        window.miniaturize(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard window.isMiniaturized else { fputs("SMOKE FAIL: minimize window\n", stderr); exit(1) }
            _ = self.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard self.mainWindow === window, window.isVisible, !window.isMiniaturized else {
                    fputs("SMOKE FAIL: Dock reopen after minimize\n", stderr); exit(1)
                }
                self.verifyStatusButton(window)
            }
        }
    }

    private func verifyOutputRecording(in window: NSWindow, host: NSView) {
        let recorder = RecorderButton(frame: NSRect(x: 0, y: 0, width: 100, height: 27))
        recorder.allowsModifierChords = true
        var recorded: [Shortcut] = []
        recorder.didRecord = { recorded.append($0) }
        host.addSubview(recorder)
        defer { recorder.stop(); recorder.removeFromSuperview() }

        func send(_ type: NSEvent.EventType, code: UInt16, flags: UInt) {
            let text = type == .keyDown ? "q" : ""
            let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: flags),
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text,
                charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
            NSApp.sendEvent(event)
        }
        for (code, flags) in [(UInt16(59), UInt(0x40001)), (62, 0x42000)] {
            recorder.performClick(nil)
            send(.flagsChanged, code: code, flags: flags)
            send(.keyDown, code: 12, flags: flags)
        }
        recorder.performClick(nil)
        send(.flagsChanged, code: 59, flags: 0x40001)
        send(.flagsChanged, code: 62, flags: 0x42001)
        send(.flagsChanged, code: 59, flags: 0x42000)
        guard recorder.capturing, recorded == [Shortcut(12, 0x40000), Shortcut(12, 0x40000)] else {
            fputs("SMOKE FAIL: side-neutral modifier recording\n", stderr); exit(1)
        }
        send(.flagsChanged, code: 62, flags: 0)
        guard !recorder.capturing, recorded.count == 3, recorded.last == Shortcut(modifiersOnly: [.control]) else {
            fputs("SMOKE FAIL: combined Control keys should record as one modifier\n", stderr); exit(1)
        }
        print("PASS both Controls record the same shortcut and one modifier chord")
    }

    private func verifyStatusButton(_ window: NSWindow) {
        updateIconLocation(.menuBar)
        guard let button = statusItem?.button, statusItem?.menu == nil,
              button.image?.isTemplate == true, button.image?.size == NSSize(width: 16, height: 16),
              NSApp.activationPolicy() == .accessory else { fputs("SMOKE FAIL: menu-bar button\n", stderr); exit(1) }
        window.close()
        button.performClick(nil)
        guard mainWindow === window, window.isVisible else { fputs("SMOKE FAIL: menu bar reopen after close\n", stderr); exit(1) }
        button.performClick(nil)
        guard mainWindow === window, window.isVisible else { fputs("SMOKE FAIL: repeated status click\n", stderr); exit(1) }
        window.miniaturize(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard window.isMiniaturized else { fputs("SMOKE FAIL: minimize in menu-bar mode\n", stderr); exit(1) }
            button.performClick(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard self.mainWindow === window, window.isVisible, !window.isMiniaturized else {
                    fputs("SMOKE FAIL: status click after minimize\n", stderr); exit(1)
                }
                print("PASS single status click opens and restores the same window without a menu")
                self.verifyHiddenLocation(window)
            }
        }
    }

    private func verifyHiddenLocation(_ window: NSWindow) {
        updateIconLocation(.hidden)
        guard statusItem == nil, NSApp.activationPolicy() == .accessory else { fputs("SMOKE FAIL: hidden visibility\n", stderr); exit(1) }
        window.close()
        _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        guard mainWindow === window, window.isVisible else { fputs("SMOKE FAIL: reopen hidden app\n", stderr); exit(1) }
        print("PASS Dock reopen after closing or minimizing and reopening from the menu bar or Applications")
        model.shutdown(); fflush(stdout); exit(0)
    }
}
