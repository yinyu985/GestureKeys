import SwiftUI
import AppKit
import GestureCore
import Carbon
import ServiceManagement

enum Brand {
    static let icon = (Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String)
        .flatMap { Bundle.main.url(forResource: $0, withExtension: nil) }
        .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage!

    static let statusIcon = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
        let tile = NSBezierPath(roundedRect: CGRect(x: 1, y: 1, width: 16, height: 16), xRadius: 4, yRadius: 4)
        NSColor.white.setFill(); tile.fill()
        NSColor.black.setFill()
        let pointer = NSBezierPath()
        pointer.move(to: CGPoint(x: 6, y: 3.4))
        for (x, y) in [(6.0, 11.1), (7.55, 9.65), (8.75, 12.15), (10.15, 11.55), (9.1, 9.25), (11.7, 9.25)] {
            pointer.line(to: CGPoint(x: x, y: y))
        }
        pointer.close(); pointer.fill()
        for (x, width) in [(3.8, 2.15), (6.7, 4.6), (12.05, 2.15)] {
            NSBezierPath(roundedRect: CGRect(x: x, y: 13.5, width: width, height: 1.45), xRadius: 0.45, yRadius: 0.45).fill()
        }
        return true
    }
}

enum MainWindowLayout {
    static let width: CGFloat = 850
    static let height: CGFloat = 580
}

@main
struct GestureKeysApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        Window("GestureKeys", id: "main") {
            ContentView(model: model)
                .id(model.appLanguage)
                .environment(\.locale, model.appLanguage.locale)
                .onChange(of: model.appLanguage) { _ in delegate.refreshStatusTooltip() }
                .onAppear { delegate.connect(model, reopen: { openWindow(id: "main") }) }
        }
        .defaultSize(width: MainWindowLayout.width, height: MainWindowLayout.height)
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L10n.text("添加规则"), action: model.addRule).keyboardShortcut("n").disabled(!model.acceptsNewRule)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private weak var model: AppModel?
    private var smokeScheduled = false
    private var smokeActionRequested = false
    private var reopen: (() -> Void)?
    private var backgroundLaunch = false
    private weak var mainWindow: NSWindow?

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let loginMarker = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
            || event?.attributeDescriptor(forKeyword: keyAELaunchedAsLogInItem) != nil
        let mode = ProcessInfo.processInfo.environment["GESTUREKEYS_SMOKE_TEST"]
        backgroundLaunch = mode.map { $0 == "login-background" }
            ?? (loginMarker || (event == nil && SMAppService.mainApp.status == .enabled))
        diagnostics.record("app.presentation", ["background": String(backgroundLaunch)])
        if backgroundLaunch { suppressInitialWindow() }
    }
    @MainActor private func suppressInitialWindow() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.backgroundLaunch else { return }
            let window = self.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) })
            self.mainWindow = window
            window?.orderOut(nil)
        }
    }
    @MainActor func connect(_ model: AppModel, reopen: @escaping () -> Void) {
        self.model = model; self.reopen = reopen
        model.onIconLocationChanged = { [weak self] in self?.updateIconLocation($0) }
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) {
            mainWindow = window
            window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
            window.backgroundColor = Ink.nsBase
            window.isRestorable = false
            window.styleMask.remove(.resizable)
            window.standardWindowButton(.zoomButton)?.isEnabled = false
        }
        Ink.apply(model.configuration.appearance)
        updateIconLocation(model.configuration.iconLocation)
        if backgroundLaunch { suppressInitialWindow() }
        if let mode = ProcessInfo.processInfo.environment["GESTUREKEYS_SMOKE_TEST"], !smokeScheduled {
            smokeScheduled = true
            if mode.contains("dark") { model.configuration.appearance = .dark }
            if mode.contains("light") { model.configuration.appearance = .light }
            if mode == "login-background" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.verifyBackgroundLaunch() }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.smokeTest() }
        }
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
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = Brand.statusIcon
            let menu = NSMenu(); menu.delegate = self; item.menu = menu; statusItem = item
            refreshStatusTooltip()
        }
    }
    @MainActor func refreshStatusTooltip() {
        statusItem?.button?.toolTip = L10n.text("GestureKeys — 键盘与鼠标规则")
    }
    @MainActor func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = NSMenuItem(title: L10n.text("打开应用"), action: #selector(showWindow), keyEquivalent: "")
        open.target = self; menu.addItem(open)
        let quit = NSMenuItem(title: L10n.text("退出应用"), action: #selector(quitApplication), keyEquivalent: "")
        quit.target = self; menu.addItem(quit)
    }
    @MainActor @objc private func quitApplication() { NSApp.terminate(nil) }
    @MainActor @objc private func showWindow() {
        let wasBackground = backgroundLaunch
        backgroundLaunch = false
        NSApp.activate(ignoringOtherApps: true)
        if let window = (wasBackground ? mainWindow : nil) ?? NSApp.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) && $0.isVisible }) {
            window.makeKeyAndOrderFront(nil)
        } else { reopen?() }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    @MainActor func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow(); return false }
        return true
    }
    @MainActor func applicationWillTerminate(_ notification: Notification) { model?.shutdown() }
    @MainActor private func verifyBackgroundLaunch() {
        guard backgroundLaunch, mainWindow?.isVisible == false, let model else {
            fputs("SMOKE FAIL: login launch showed a window\n", stderr); exit(1)
        }
        showWindow()
        guard mainWindow?.isVisible == true else { fputs("SMOKE FAIL: reopening after login\n", stderr); exit(1) }
        print("SMOKE PASS: login launch stays in background and can reopen")
        model.shutdown(); fflush(stdout); exit(0)
    }
    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
    @MainActor private func smokeTest() {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }), let view = window.contentView, let model else {
            fputs("SMOKE FAIL: no content window\n", stderr); exit(1)
        }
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
        guard let view = window.attachedSheet?.contentView ?? window.contentView, let model,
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
                model.editor = draft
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
              window.frame.width == MainWindowLayout.width, window.frame.height >= MainWindowLayout.height else {
            fputs("SMOKE FAIL: main window mask=\(window.styleMask.rawValue) frame=\(window.frame) content=\(String(describing: window.contentView?.frame.size)) min=\(window.contentMinSize) max=\(window.contentMaxSize)\n", stderr); exit(1)
        }
        print("PASS fixed main window")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.captureSmoke(window, mode: mode) }
    }
    @MainActor private func captureSmoke(_ window: NSWindow, mode: String) {
        let captureWindow = (mode.contains("editor") || mode.contains("prompt")) ? (window.attachedSheet ?? window) : window
        if !mode.contains("editor"), model?.editor != nil {
            model?.editor = nil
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
                model?.verifyMissingApplication()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { self.captureSmoke(window, mode: mode) }
                return
            }
            guard model?.actionError?.contains(L10n.text("找不到应用「%1$@」", "Test App")) == true else {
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
        print("SMOKE PASS: window=\(Int(window.frame.width))x\(Int(window.frame.height)) rules=\(model?.configuration.rules.count ?? 0) engine=\(model?.running == true ? "active" : "paused")")
        model?.shutdown()
        fflush(stdout)
        exit(0)
    }
    @MainActor private func verifyIconLocations(_ window: NSWindow) {
        updateIconLocation(.dock)
        guard NSApp.activationPolicy() == .regular, statusItem == nil else { fputs("SMOKE FAIL: Dock visibility\n", stderr); exit(1) }
        updateIconLocation(.menuBar)
        guard let menu = statusItem?.menu, statusItem?.button?.image?.isTemplate == false, NSApp.activationPolicy() == .accessory else { fputs("SMOKE FAIL: menu-bar visibility\n", stderr); exit(1) }
        menuNeedsUpdate(menu)
        guard menu.items.map(\.title) == [L10n.text("打开应用"), L10n.text("退出应用")] else { fputs("SMOKE FAIL: menu actions\n", stderr); exit(1) }
        updateIconLocation(.hidden)
        guard statusItem == nil, NSApp.activationPolicy() == .accessory else { fputs("SMOKE FAIL: hidden visibility\n", stderr); exit(1) }
        window.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            _ = self.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain && !($0 is NSPanel) }) else {
                    fputs("SMOKE FAIL: reopen hidden app\n", stderr); exit(1)
                }
                print("PASS all icon locations, menu entry and reopening a hidden window")
                self.model?.shutdown(); fflush(stdout); exit(0)
            }
        }
    }
}
