import Foundation

public struct StrokePoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    public func distance(to p: Self) -> Double { hypot(x - p.x, y - p.y) }
}

public struct Shortcut: Codable, Equatable, Hashable, Sendable {
    public static let mask: UInt64 = 0x1e0000 // Shift, Control, Option, Command; exclude device bits.
    public let keyCode: UInt16
    public let modifiers: UInt64
    public let modifierKeys: [Modifier]?

    public init(_ keyCode: UInt16 = 0, _ modifiers: UInt64 = 0) {
        if let primary = Modifier.recordedKey(keyCode) {
            let preceding = Modifier.allCases.filter { $0 != primary && modifiers & $0.flag != 0 }
            self.init(modifierKeys: preceding + [primary], last: primary)
        } else {
            self.init(keyCode: keyCode, modifiers: modifiers & Self.mask, modifierKeys: nil)
        }
    }

    public init?(modifiersOnly keys: [Modifier]) {
        var seen: Set<Modifier> = []
        let unique = keys.filter { seen.insert($0).inserted }
        guard let last = unique.last else { return nil }
        self.init(modifierKeys: unique, last: last)
    }

    private init(modifierKeys: [Modifier], last: Modifier) {
        self.init(keyCode: last.eventKeyCode, modifiers: modifierKeys.reduce(0) { $0 | $1.flag }, modifierKeys: modifierKeys)
    }

    private init(keyCode: UInt16, modifiers: UInt64, modifierKeys: [Modifier]?) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.modifierKeys = modifierKeys
    }

    public var display: String {
        if let modifierKeys { return modifierKeys.map(\.symbol).joined(separator: " + ") }
        var parts = Modifier.allCases.filter { modifiers & $0.flag != 0 }.map(\.symbol)
        parts.append(KeyboardLayoutLabels.label(for: keyCode) ?? Self.fallbackKeyNames[keyCode] ?? "Key \(keyCode)")
        return parts.joined(separator: " + ")
    }
    private static let fallbackKeyNames: [UInt16: String] = [0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"−",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",34:"I",35:"P",36:"↩",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",48:"Tab",49:"Space",50:"`",51:"⌫",53:"Esc",96:"F5",97:"F6",98:"F7",99:"F3",100:"F8",101:"F9",103:"F11",109:"F10",111:"F12",115:"Home",116:"Page Up",117:"⌦",118:"F4",119:"End",120:"F2",121:"Page Down",122:"F1",123:"←",124:"→",125:"↓",126:"↑"]
    public var isSafeTrigger: Bool {
        modifierKeys == nil && (modifiers != 0 || [UInt16(96), 97, 98, 99, 100, 101, 103, 109, 111, 118, 120, 122].contains(keyCode))
    }
}

public enum TriggerKind: String, Codable, CaseIterable, Sendable {
    case keyboard, gesture, click, trackpad
    public var title: String {
        switch self { case .keyboard: return L10n.text("键盘快捷键"); case .gesture: return L10n.text("鼠标手势"); case .trackpad: return L10n.text("触控板"); case .click: return L10n.text("鼠标点击") }
    }
}

public enum ActionKind: String, Codable, CaseIterable, Sendable {
    case unassigned, shortcut, pageBack, pageForward, pageTop, pageBottom, missionControl, nextDesktop, previousDesktop, openApplication, block
    case reloadPage, newTab, closeTab, reopenTab, nextTab, previousTab, find
    case cut, copy, paste, selectAll, undo, redo, save, pressReturn, dictation
    case hideApp, minimizeWindow, quitApp, fullScreen, showDesktop, appWindows, openFinder, screenshot
    case openLink, openFileOrFolder

    public static var groups: [(String, [Self])] {
        [
            (L10n.text("自定义"), [.shortcut, .openApplication, .openLink, .openFileOrFolder]),
            (L10n.text("网页与标签页"), [.pageBack, .pageForward, .pageTop, .pageBottom, .reloadPage, .newTab, .closeTab, .reopenTab, .nextTab, .previousTab, .find]),
            (L10n.text("编辑"), [.cut, .copy, .paste, .selectAll, .undo, .redo, .save, .pressReturn, .dictation]),
            (L10n.text("窗口与系统"), [.hideApp, .minimizeWindow, .quitApp, .fullScreen, .missionControl, .showDesktop, .nextDesktop, .previousDesktop, .openFinder])
        ]
    }
    public var systemAppPath: String? {
        switch self {
        case .missionControl: return "/System/Applications/Mission Control.app"
        case .openFinder: return "/System/Library/CoreServices/Finder.app"
        default: return nil
        }
    }
    public var isSystemShortcut: Bool {
        [.shortcut, .nextDesktop, .previousDesktop, .showDesktop, .appWindows, .screenshot].contains(self)
    }
    public var switchesSpace: Bool { self == .nextDesktop || self == .previousDesktop }
    public var title: String {
        switch self {
        case .shortcut: return L10n.text("发送快捷键")
        case .pageBack: return L10n.text("网页后退")
        case .pageForward: return L10n.text("网页前进")
        case .pageTop: return L10n.text("网页到顶")
        case .pageBottom: return L10n.text("网页到底")
        case .missionControl: return L10n.text("调度中心")
        case .nextDesktop: return L10n.text("下一个空间")
        case .previousDesktop: return L10n.text("上一个空间")
        case .openApplication: return L10n.text("打开应用")
        case .openLink: return L10n.text("打开链接")
        case .openFileOrFolder: return L10n.text("打开文件或文件夹")
        case .block: return L10n.text("阻止触发")
        case .unassigned: return L10n.text("选择动作")
        case .reloadPage: return L10n.text("刷新网页")
        case .newTab: return L10n.text("新建标签页")
        case .closeTab: return L10n.text("关闭标签页或窗口")
        case .reopenTab: return L10n.text("重新打开关闭的标签页")
        case .nextTab: return L10n.text("下一个标签页")
        case .previousTab: return L10n.text("上一个标签页")
        case .find: return L10n.text("查找")
        case .pressReturn: return L10n.text("回车")
        case .dictation: return L10n.text("开始听写")
        case .cut: return L10n.text("剪切")
        case .copy: return L10n.text("复制")
        case .paste: return L10n.text("粘贴")
        case .selectAll: return L10n.text("全选")
        case .undo: return L10n.text("撤销")
        case .redo: return L10n.text("重做")
        case .save: return L10n.text("保存")
        case .hideApp: return L10n.text("隐藏当前应用")
        case .minimizeWindow: return L10n.text("最小化窗口")
        case .quitApp: return L10n.text("退出当前应用")
        case .fullScreen: return L10n.text("切换全屏")
        case .showDesktop: return L10n.text("显示桌面")
        case .appWindows: return L10n.text("显示当前应用的窗口")
        case .openFinder: return L10n.text("打开访达")
        case .screenshot: return L10n.text("区域截屏")
        }
    }
    public var standardShortcut: Shortcut? {
        switch self {
        case .pageBack: return Shortcut(33, 0x100000)
        case .pageForward: return Shortcut(30, 0x100000)
        case .pageTop: return Shortcut(126, 0x100000)
        case .pageBottom: return Shortcut(125, 0x100000)
        case .nextDesktop: return Shortcut(124, 0x40000)
        case .previousDesktop: return Shortcut(123, 0x40000)
        case .reloadPage: return Shortcut(15, 0x100000)
        case .newTab: return Shortcut(17, 0x100000)
        case .closeTab: return Shortcut(13, 0x100000)
        case .reopenTab: return Shortcut(17, 0x120000)
        // Control-Tab is the tab shortcut Chrome, Safari and Firefox document; Shift-Command-Bracket is not.
        case .nextTab: return Shortcut(48, 0x40000)
        case .previousTab: return Shortcut(48, 0x60000)
        case .find: return Shortcut(3, 0x100000)
        case .pressReturn: return Shortcut(36)
        case .cut: return Shortcut(7, 0x100000)
        case .copy: return Shortcut(8, 0x100000)
        case .paste: return Shortcut(9, 0x100000)
        case .selectAll: return Shortcut(0, 0x100000)
        case .undo: return Shortcut(6, 0x100000)
        case .redo: return Shortcut(6, 0x120000)
        case .save: return Shortcut(1, 0x100000)
        case .hideApp: return Shortcut(4, 0x100000)
        case .minimizeWindow: return Shortcut(46, 0x100000)
        case .quitApp: return Shortcut(12, 0x100000)
        case .fullScreen: return Shortcut(3, 0x140000)
        case .showDesktop: return Shortcut(103)
        case .appWindows: return Shortcut(125, 0x40000)
        case .screenshot: return Shortcut(21, 0x120000)
        default: return nil
        }
    }
}

public struct Rule: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var kind: TriggerKind
    public var requiresTextSelection: Bool?
    public var isSelectionSwipe: Bool { kind == .trackpad && padGesture != .drawing && requiresTextSelection == true }
    public var padGesture: TrackpadGesture?
    public var usesShape: Bool { kind == .gesture || (kind == .trackpad && padGesture == .drawing) }
    public var triggerKey: Shortcut?
    public var mouseButton: Int // CGEvent numbering: right=1, middle=2, side4=3, side5=4.
    public var points: [StrokePoint]
    public var shapeName: String
    public var action: ActionKind
    public var outputKey: Shortcut?
    public var appPath: String
    public var linkAddress: String?
    public var fileOrFolderPath: String?
    public var bundleID: String // empty = all apps
    public var note: String
    public var needsReview: Bool
    public var storedClickCount: Int?
    public var showsName: Bool?
    public var scopeName: String?
    public var clickCount: Int {
        get { storedClickCount ?? 1 }
        set { storedClickCount = newValue }
    }

    public init(name: String = "", kind: TriggerKind = .keyboard,
                key: Shortcut? = nil, button: Int = 1,
                points: [StrokePoint] = [], shapeName: String = "",
                action: ActionKind = .shortcut, output: Shortcut? = nil,
                bundleID: String = "", enabled: Bool = true, note: String = "", needsReview: Bool = false) {
        id = UUID(); self.name = name; self.kind = kind; triggerKey = key; mouseButton = button
        self.points = points; self.shapeName = shapeName; self.action = action; outputKey = output
        appPath = ""; self.bundleID = bundleID; self.enabled = enabled; self.note = note; self.needsReview = needsReview
    }
    public var triggerDescription: String {
        switch kind {
        case .keyboard: return triggerKey?.display ?? L10n.text("未录入")
        case .trackpad:
            if padGesture == .drawing { return "\(TrackpadGesture.drawing.title) · \(shapeName.isEmpty ? L10n.text("手绘轨迹") : shapeName)" }
            return padGesture?.title ?? L10n.text("未录入")
        case .click: return "\(Self.buttonName(mouseButton)) · \(clickCount == 2 ? L10n.text("双击") : L10n.text("单击"))"
        case .gesture: return "\(Self.buttonName(mouseButton)) · \(ShapePreset(rawValue: shapeName)?.title ?? L10n.text("手绘轨迹"))"
        }
    }
    public var displayName: String {
        // Keep user-defined names; only relabel the old names of these two built-in actions.
        if action == .nextDesktop && ["下一个桌面", "Next Desktop"].contains(name) { return action.title }
        if action == .previousDesktop && ["上一个桌面", "Previous Desktop"].contains(name) { return action.title }
        let remark = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return remark.isEmpty ? actionDescription : remark
    }
    /// Drafts can keep fields while switching actions. Committed/exported rules keep only the active target.
    public var withoutUnusedActionFields: Self {
        var saved = self
        if !isSelectionSwipe { saved.requiresTextSelection = nil }
        if kind == .trackpad && padGesture != .drawing { saved.points = []; saved.shapeName = "" }
        if action != .shortcut { saved.outputKey = nil }
        if action != .openApplication { saved.appPath = "" }
        if action != .openLink { saved.linkAddress = nil }
        if action != .openFileOrFolder { saved.fileOrFolderPath = nil }
        return saved
    }
    public var shortcutToSend: Shortcut? { action == .shortcut ? outputKey : action.standardShortcut }
    public static func webURL(_ input: String) -> URL? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains(where: { $0.isWhitespace || $0.isNewline }),
              let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty, components.user == nil, components.password == nil else { return nil }
        return components.url
    }
    public var locationToOpen: URL? {
        switch action {
        case .openLink: return Self.webURL(linkAddress ?? "")
        case .openFileOrFolder:
            guard let path = fileOrFolderPath, path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
            return URL(fileURLWithPath: path)
        default: return nil
        }
    }
    public var actionTarget: String? {
        if action == .shortcut { return outputKey?.display }
        if action == .openApplication, !appPath.isEmpty { return URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent }
        if action == .openLink, let host = locationToOpen?.host { return host }
        if action == .openFileOrFolder, let url = locationToOpen { return url.lastPathComponent }
        return nil
    }
    public var actionDescription: String {
        guard let target = actionTarget, !target.isEmpty else { return action.title }
        return "\(action.title) | \(target)"
    }
    public static func buttonName(_ n: Int) -> String {
        switch n { case 0: return L10n.text("选择按键"); case 1: return L10n.text("右键"); case 2: return L10n.text("中键"); default: return L10n.text("第 %1$@ 键", "\(n + 1)") }
    }
    public var validationError: String? {
        validationError(gestureIsValid: Shape.normalize(points) != nil)
    }
    func validationError(gestureIsValid: @autoclosure () -> Bool) -> String? {
        if needsReview { return L10n.text("此规则来自旧版不支持的导入格式。") }
        if kind == .keyboard && triggerKey == nil { return L10n.text("请录入触发快捷键。") }
        if kind == .keyboard && triggerKey?.isSafeTrigger != true { return L10n.text("请使用修饰键组合或功能键。") }
        if kind == .trackpad && padGesture == nil { return L10n.text("请选择触控板手势。") }
        if (kind == .click || kind == .gesture) && !(1...7).contains(mouseButton) { return L10n.text("请选择右键、中键或侧键。") }
        if usesShape && !gestureIsValid() { return L10n.text("请绘制轨迹。") }
        if kind == .click && !(1...2).contains(clickCount) { return L10n.text("请选择单击或双击。") }
        if action == .unassigned { return L10n.text("请选择执行动作。") }
        if action == .shortcut && outputKey == nil { return L10n.text("请录入要发送的快捷键。") }
        if action == .openApplication && appPath.isEmpty { return L10n.text("请选择要打开的应用。") }
        if action == .openLink && locationToOpen == nil { return L10n.text("请输入完整的 http:// 或 https:// 链接。") }
        if action == .openFileOrFolder && locationToOpen == nil { return L10n.text("请选择要打开的文件或文件夹。") }
        if !bundleID.isEmpty && !bundleID.contains(".") { return L10n.text("应用范围需要有效的 bundle ID。") }
        return nil
    }
}

public enum TrailEffect: String, CaseIterable, Sendable {
    case line, petals, squares, dots, meteor, ribbon, sparkles, fireflies, bubbles, lightning

    public var title: String {
        switch self {
        case .line: return L10n.text("直线")
        case .petals: return L10n.text("花瓣")
        case .squares: return L10n.text("方块")
        case .dots: return L10n.text("点点")
        case .meteor: return L10n.text("流星")
        case .ribbon: return L10n.text("丝带")
        case .sparkles: return L10n.text("星芒")
        case .fireflies: return L10n.text("萤火")
        case .bubbles: return L10n.text("水泡")
        case .lightning: return L10n.text("闪电")
        }
    }
}

public struct TrailTint: Codable, Equatable, Sendable {
    public let red: Double, green: Double, blue: Double

    public init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red; self.green = green; self.blue = blue
    }

    fileprivate var isValid: Bool { [red, green, blue].allSatisfy { (0...1).contains($0) } }
}

public struct TrailStyle: Codable, Equatable, Sendable {
    public static let widthRange = 1.0...5.0
    public var red = 0.478, green = 0.654, blue = 1.0, width = 3.0
    private var effectID: String?
    private var effectTints: [String: TrailTint]?
    public init() {}

    public var effect: TrailEffect {
        get { effectID.flatMap(TrailEffect.init(rawValue:)) ?? .line }
        set { effectID = newValue == .line ? nil : newValue.rawValue }
    }

    public var tint: TrailTint {
        get {
            if let saved = effectTints?[effect.rawValue], effect != .line { return saved }
            switch effect {
            case .line: return TrailTint(red, green, blue)
            case .petals: return TrailTint(0.98, 0.43, 0.65)
            case .squares: return TrailTint(0.64, 0.49, 0.93)
            case .dots: return TrailTint(0.26, 0.84, 0.75)
            case .meteor: return TrailTint(1, 0.54, 0.29)
            case .ribbon: return TrailTint(0.12, 0.71, 0.95)
            case .sparkles: return TrailTint(1, 0.69, 0.12)
            case .fireflies: return TrailTint(0.59, 0.88, 0.12)
            case .bubbles: return TrailTint(0.13, 0.69, 0.94)
            case .lightning: return TrailTint(0.47, 0.34, 1)
            }
        }
        set {
            if effect == .line {
                red = newValue.red; green = newValue.green; blue = newValue.blue
            } else {
                var saved = effectTints ?? [:]
                saved[effect.rawValue] = newValue
                effectTints = saved
            }
        }
    }

    // Older files can store up to 12 pt. Configuration clamps them to the current range.
    public var isValid: Bool {
        TrailTint(red, green, blue).isValid && (1...12).contains(width) &&
            (effectTints?.values.allSatisfy(\.isValid) ?? true)
    }
}

public enum IconLocation: String, Codable, CaseIterable, Sendable {
    case dock, menuBar, hidden
    public var title: String {
        switch self { case .dock: return L10n.text("程序坞"); case .menuBar: return L10n.text("菜单栏"); case .hidden: return L10n.text("都不显示") }
    }
}

public enum AppAppearance: String, Codable, CaseIterable, Sendable {
    case system, light, dark
}

public struct Configuration: Codable, Equatable, Sendable {
    public static let maxRules = 500
    public var version = 1
    public var rules: [Rule]
    public var showTrail = true
    public var storedTrailStyle: TrailStyle?
    public var storedIconLocation: IconLocation?
    public var storedAppearance: AppAppearance?
    public var appearance: AppAppearance {
        get { storedAppearance ?? .system }
        set { storedAppearance = newValue == .system ? nil : newValue }
    }
    public var iconLocation: IconLocation {
        get { storedIconLocation ?? .menuBar }
        set { storedIconLocation = newValue == .menuBar ? nil : newValue }
    }
    public var trailStyle: TrailStyle {
        get {
            var style = storedTrailStyle ?? TrailStyle()
            if style.isValid { style.width = min(style.width, TrailStyle.widthRange.upperBound) }
            return style
        }
        set { storedTrailStyle = newValue }
    }
    public init(rules: [Rule] = []) { self.rules = rules }
    public mutating func removeLegacyPlaceholders() { rules.removeAll(where: \.needsReview) }
    public mutating func addDefaultMissionControlGestureIfMissing() {
        guard rules.count < Self.maxRules else { return }
        let preset = Rule(name: ActionKind.missionControl.title, kind: .gesture, button: 1,
                          points: Shape.preset(.up), shapeName: ShapePreset.up.rawValue, action: .missionControl)
        guard !rules.contains(where: {
            $0.bundleID.isEmpty && ($0.action == .missionControl || RuleResolver.sameTrigger($0, preset) ||
                ($0.kind == .gesture && $0.mouseButton == preset.mouseButton && Shape.equivalentTemplates($0.points, preset.points)))
        }) else { return }
        rules.append(preset)
    }
    public func validate() throws {
        guard version == 1, rules.count <= Self.maxRules, Set(rules.map(\.id)).count == rules.count else {
            throw ConfigError.invalid(L10n.text("配置版本不支持、规则过多或 ID 重复。"))
        }
        guard (storedTrailStyle ?? TrailStyle()).isValid else { throw ConfigError.invalid(L10n.text("轨迹颜色或粗细无效。")) }
        for rule in rules {
            guard rule.points.count <= 4096, rule.points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                throw ConfigError.invalid(L10n.text("配置中包含无效轨迹。"))
            }
        }
    }
    public static var defaults: Self {
        var rules: [Rule] = zip([UInt16(18),19,20,21], [ActionKind.pageBack,.pageForward,.pageTop,.pageBottom]).map {
            Rule(name: $1.title, key: Shortcut($0, 0x40000), action: $1)
        }
        rules.append(Rule(name: L10n.text("关闭当前标签或窗口"), kind: .gesture, points: Shape.preset(.upRight), shapeName: "↗", output: Shortcut(13, 0x100000)))
        rules.append(Rule(name: L10n.text("退出当前应用"), kind: .gesture, points: Shape.preset(.v), shapeName: "V", output: Shortcut(12, 0x100000)))
        rules.append(Rule(name: ActionKind.nextDesktop.title, kind: .gesture, points: Shape.preset(.right), shapeName: "→", action: .nextDesktop))
        rules.append(Rule(name: ActionKind.previousDesktop.title, kind: .gesture, points: Shape.preset(.left), shapeName: "←", action: .previousDesktop))
        rules.append(Rule(name: L10n.text("复制"), kind: .click, button: 4, output: Shortcut(8, 0x100000)))
        rules.append(Rule(name: L10n.text("粘贴"), kind: .click, button: 3, output: Shortcut(9, 0x100000)))
        var config = Self(rules: rules)
        config.addDefaultMissionControlGestureIfMissing()
        return config
    }
}

public enum ConfigError: LocalizedError {
    case invalid(String)
    public var errorDescription: String? { switch self { case .invalid(let s): return s } }
}

public enum RuleResolver {
    /// Sort the library without changing the stored order or the order used for recognition.
    public static func libraryOrder(_ rules: [Rule], keyboard: Bool) -> [Rule] {
        rules.enumerated().filter { $0.element.kind != .trackpad && ($0.element.kind == .keyboard) == keyboard }.sorted { a, b in
            if keyboard {
                let aKey = a.element.triggerKey, bKey = b.element.triggerKey
                let aModifiers = aKey?.modifiers ?? .max, bModifiers = bKey?.modifiers ?? .max
                if aModifiers != bModifiers { return aModifiers < bModifiers }
                let keys = (aKey?.display ?? "").localizedStandardCompare(bKey?.display ?? "")
                if keys != .orderedSame { return keys == .orderedAscending }
            } else if a.element.mouseButton != b.element.mouseButton {
                return a.element.mouseButton < b.element.mouseButton
            }
            return a.offset < b.offset
        }.map(\.element)
    }
    /// Group gestures like the picker, keeping equal triggers in their saved order.
    public static func trackpadLibraryOrder(_ rules: [Rule]) -> [Rule] {
        let gestures = TrackpadGesture.chords.flatMap(\.options) + [.drawing]
        let ranks = Dictionary(uniqueKeysWithValues: gestures.enumerated().map { ($0.element, $0.offset) })
        return rules.enumerated().filter { $0.element.kind == .trackpad }.sorted { a, b in
            let left = a.element.padGesture.flatMap { ranks[$0] } ?? Int.max
            let right = b.element.padGesture.flatMap { ranks[$0] } ?? Int.max
            return left == right ? a.offset < b.offset : left < right
        }.map(\.element)
    }
    /// Exact app rules replace equivalent global triggers, including explicit block rules.
    public static func scoped(_ rules: [Rule], bundleID: String) -> [Rule] {
        let active = rules.filter { $0.enabled && $0.validationError == nil && ($0.bundleID.isEmpty || $0.bundleID == bundleID) }
        let local = active.filter { !$0.bundleID.isEmpty }
        return local + active.filter { global in
            global.bundleID.isEmpty && !local.contains { sameTrigger($0, global) }
        }
    }
    // Exact identity for editor conflicts. Fuzzy template similarity isn't a configuration-wide
    // conflict: resolve it against the actual stroke and its scoped candidates in Shape.recognize.
    public static func sameTrigger(_ a: Rule, _ b: Rule) -> Bool {
        guard a.kind == b.kind else { return false }
        switch a.kind {
        case .keyboard: return a.triggerKey == b.triggerKey
        case .click: return a.mouseButton == b.mouseButton && a.clickCount == b.clickCount
        case .trackpad, .gesture:
            if a.kind == .trackpad {
                guard a.padGesture == b.padGesture else { return false }
                if a.padGesture != .drawing { return a.isSelectionSwipe == b.isSelectionSwipe }
            } else if a.mouseButton != b.mouseButton { return false }
            if a.points == b.points { return true }
            guard a.shapeName == b.shapeName, let preset = ShapePreset(rawValue: a.shapeName) else { return false }
            if preset == .circle {
                guard let direction = Shape.circleDirection(of: a.points) else { return false }
                return direction == Shape.circleDirection(of: b.points)
            }
            return true
        }
    }
    public static func conflicts(_ rules: [Rule]) -> [String] {
        let active = rules.filter { $0.enabled && $0.validationError == nil }
        var result: [String] = []
        for i in active.indices {
            for j in active.indices where j > i && active[i].bundleID == active[j].bundleID {
                if sameTrigger(active[i], active[j]) { result.append(L10n.text("「%1$@」和「%2$@」使用相同触发方式。", "\(active[i].displayName)", "\(active[j].displayName)")) }
            }
        }
        return result
    }
}
