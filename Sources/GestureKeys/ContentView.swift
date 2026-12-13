import SwiftUI
import AppKit
import GestureCore

struct QuietButton: ButtonStyle {
    var prominent = false
    var destructive = false
    var width: CGFloat? = nil
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        let color = destructive ? Ink.danger : prominent ? Ink.accentText : Ink.secondary
        return configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(color.opacity(enabled ? 1 : 0.5))
            .padding(.horizontal, 10).frame(width: width, height: 27)
            .background((destructive ? Ink.danger : Ink.primary).opacity(!enabled ? 0.02 : configuration.isPressed ? 0.14 : hovered ? 0.09 : 0.045), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(destructive ? Ink.danger.opacity(0.28) : Ink.controlBorder.opacity(enabled ? 1 : 0.5)))
            .onHover { hovered = $0 }
    }
}

struct Surface<Content: View>: View {
    var verticalInset: CGFloat = 8
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 12).padding(.vertical, verticalInset).frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.surface, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.border))
    }
}

struct PanelPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.system(size: 22, weight: .semibold)).padding(.bottom, 3)
                content
            }.padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 14)
        }.scrollIndicators(.never)
    }
}

private struct SettingsIcon: View {
    let page: SettingsPage
    let selected: Bool

    var body: some View {
        Image(systemName: page.icon)
            .font(.system(size: 14))
            .foregroundStyle(selected ? Ink.primary : Ink.secondary)
            .frame(width: 19)
            .accessibilityHidden(true)
    }
}

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var model: AppModel
    @ObservedObject var updater: AppUpdater
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 168).background(Ink.base, ignoresSafeAreaEdges: .top)
            Rectangle().fill(Ink.border).frame(width: 1).ignoresSafeArea(edges: .top)
            VStack(spacing: 0) {
                switch model.page {
                case .general: GeneralPanel(model: model)
                case .about: AboutPanel(updater: updater)
                default: library
                }
                if let error = footerError { footer(error) }
                if model.desktopOneUnavailable {
                    footer(L10n.text("无法启用 %1$@。它可能已被 macOS 用于「切换到桌面 1」（系统设置 → 键盘 → 键盘快捷键 → 调度中心）。", AppModel.desktopOneShortcut.display))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.base)
        }
        .frame(width: MainWindowLayout.width, height: MainWindowLayout.height)
        .background(Ink.base).foregroundStyle(Ink.primary).tint(Ink.accent).preferredColorScheme(model.configuration.appearance.colorScheme)
        .sheet(item: $model.editor) { draft in RuleEditor(model: model, draft: draft) }
        .sheet(item: $model.prompt) { prompt in PromptPanel(prompt: prompt) }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(spacing: 2) {
                Image(nsImage: colorScheme == .dark ? Brand.darkSidebarMark : Brand.sidebarMark)
                    .renderingMode(.original)
                    .resizable().scaledToFit()
                    .frame(width: 76, height: 80).accessibilityHidden(true)
                Text("GestureKeys").font(.system(size: 15, weight: .semibold))
            }.frame(maxWidth: .infinity).padding(.top, 24).padding(.bottom, 20)
            ForEach(SettingsPage.allCases, id: \.self) { navigation($0) }
            Spacer()
        }.padding(.horizontal, 10)
    }
    private func navigation(_ page: SettingsPage) -> some View {
        let selected = model.page == page
        let showUpdate = page == .about && updater.hasUpdate
        return Button { model.page = page } label: {
            HStack(spacing: 10) {
                SettingsIcon(page: page, selected: selected)
                Text(page.title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.leading, 22).padding(.trailing, 12).frame(height: 32)
                .overlay(alignment: .trailing) {
                    if showUpdate {
                        Circle().fill(Ink.accent).frame(width: 6, height: 6).padding(.trailing, 12)
                            .accessibilityHidden(true).allowsHitTesting(false)
                    }
                }
                .foregroundStyle(selected ? Ink.primary : Ink.secondary)
                .background(selected ? Ink.accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? Ink.accent.opacity(0.34) : .clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(showUpdate ? L10n.text("有新版本可用") : "")
    }
    private var library: some View {
        let rules = model.visibleRules
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(model.page.title).font(.system(size: 22, weight: .semibold))
                let count = rules.count
                Text(count == 1 ? L10n.text("1 条规则") : L10n.text("%1$@ 条规则", "\(count)")).font(.system(size: 11)).foregroundStyle(Ink.secondary)
                Spacer()
                if model.page == .trackpad {
                    FingerGapControl(model: model)
                }
                Button(action: model.addRule) { Label(L10n.text("添加规则"), systemImage: "plus") }.buttonStyle(QuietButton(prominent: true))
            }.padding(.bottom, 18)
            RuleColumns {
                Text(L10n.text("触发方式"))
            } action: {
                Text(L10n.text("执行动作"))
            } scope: {
                Text(L10n.text("应用范围"))
            } hint: {
                Text(L10n.text("触发提示")).help(L10n.text("触发时显示备注，未填写时显示动作"))
            } status: {
                Text(L10n.text("启用"))
            } tools: {
                Color.clear.accessibilityHidden(true)
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.secondary).frame(height: 24)
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(rules) { rule in
                        RuleRow(model: model, rule: model.binding(for: rule.id))
                    }
                    if rules.isEmpty {
                        Text(L10n.text("还没有规则")).font(.system(size: 13)).foregroundStyle(Ink.secondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 38)
                    }
                }.padding(.bottom, 8)
            }.scrollIndicators(.never)
        }.padding(.horizontal, 22).padding(.top, 26)
    }
    private var footerError: String? {
        if let error = model.monitorError ?? model.actionError { return error }
        if !model.unavailableShortcuts.isEmpty {
            return L10n.text("系统未能注册：%1$@", model.unavailableShortcuts.map(\.display).joined(separator: ", "))
        }
        return nil
    }
    private func footer(_ error: String) -> some View {
        Label(error, systemImage: "exclamationmark.circle")
            .font(.system(size: 11)).foregroundStyle(Ink.danger).lineLimit(2).help(error)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22).padding(.vertical, 8).frame(minHeight: 32)
            .overlay(alignment: .top) { Rectangle().fill(Ink.border).frame(height: 1) }
    }
}

private struct FingerGapControl: View {
    @ObservedObject var model: AppModel
    @State private var expanded = false

    var body: some View {
        HStack(spacing: 4) {
            Stepper(value: $model.fingerGapMM, in: TrackpadSession.fingerGapRangeMM) {
                Text(L10n.text("双指间距上限 %1$@ mm", String(model.fingerGapMM)))
                    .monospacedDigit().foregroundStyle(Ink.secondary)
            }.fixedSize().font(.system(size: 12)).controlSize(.small)
            Button { expanded.toggle() } label: {
                SettingsIcon(page: .about, selected: expanded)
                    .frame(width: 22, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text("双指间距说明与校准"))
            .help(L10n.text("双指间距说明与校准"))
            .popover(isPresented: $expanded, arrowEdge: .bottom) { FingerGapHelp(model: model) }
        }
    }
}

private struct FingerGapHelp: View {
    @ObservedObject var model: AppModel
    @State private var measuring = false
    @State private var result: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L10n.text("双指间距说明与校准")).font(.system(size: 13, weight: .semibold))
            Text(L10n.text("建议先用「自动测量」。测量后会自动留出余量，通常无需手动调整。"))
            Text(L10n.text("绘图或使用双指滑动手势时，两指间距需始终在上限内。"))
            Text(L10n.text("如果滚动时经常误触绘图，可调低 1 mm。如果两指并拢仍经常画不出来，可调高 1 mm。"))
            DividerLine()
            Text(L10n.text("点击「自动测量」，将两指自然并拢，轻放在触控板上，静止一秒后抬起。不要按下去。"))
            if let hint = model.padDeviceHint {
                Text(hint).foregroundStyle(Ink.secondary)
            } else if measuring {
                Text(L10n.text("等待双指轻触…")).foregroundStyle(Ink.accentText)
            } else if let result {
                Text(result).foregroundStyle(Ink.accentText)
            }
            HStack {
                if measuring {
                    Button(L10n.text("取消"), action: cancel).buttonStyle(QuietButton())
                } else {
                    Button(L10n.text("自动测量")) {
                        result = nil
                        measuring = true
                        model.measureFingerGap { calibration in
                            measuring = false
                            result = calibration.map {
                                L10n.text("测得 %1$@ mm，上限已设为 %2$@ mm。", String($0.measuredMM), String($0.limitMM))
                            } ?? L10n.text("未测到稳定间距，请重试。原设置已保留。")
                        }
                    }.buttonStyle(QuietButton(prominent: true)).disabled(model.padDeviceHint != nil)
                    Spacer()
                    Button(L10n.text("恢复默认值")) {
                        model.fingerGapMM = TrackpadSession.defaultFingerGapMM
                        result = nil
                    }.buttonStyle(QuietButton())
                }
            }
        }
        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        .padding(10).popupSurface(width: 310)
        .onDisappear(perform: cancel)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in cancel() }
    }

    private func cancel() {
        model.cancelFingerGapMeasurement()
        measuring = false
    }
}

private struct RuleColumns<Trigger: View, Action: View, Scope: View, Hint: View, Status: View, Tools: View>: View {
    @ViewBuilder var trigger: Trigger
    @ViewBuilder var action: Action
    @ViewBuilder var scope: Scope
    @ViewBuilder var hint: Hint
    @ViewBuilder var status: Status
    @ViewBuilder var tools: Tools
    var body: some View {
        HStack(spacing: 6) {
            trigger.frame(width: 125, alignment: .leading)
            action.frame(width: 190, alignment: .leading)
            scope.frame(width: 72, alignment: .leading)
            hint.frame(width: 68)
            status.frame(width: 48)
            tools.frame(width: 84, alignment: .trailing)
        }.padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RuleIconButton: View {
    let title: String
    let icon: String
    var destructive = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let highlight = destructive ? Ink.danger : Ink.accentText
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovered ? highlight : Ink.secondary)
                .frame(width: 26, height: 26)
                .background(hovered ? highlight.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }.accessibilityLabel(title).help(title)
    }
}

struct RuleRow: View {
    @ObservedObject var model: AppModel
    @Binding var rule: Rule
    @State private var hovered = false
    private var friendlyName: String { rule.displayName }
    var body: some View {
        RuleColumns {
            if rule.kind == .keyboard {
                ShortcutRecorder(shortcut: Binding(get: { rule.triggerKey }, set: { key in
                    var edited = rule; edited.triggerKey = key
                    if let error = model.commit(edited, isNew: false) { model.prompt = AppPrompt(title: L10n.text("无法修改快捷键"), detail: error) }
                }), onRecording: { model.recordingShortcut = $0 }).frame(width: 88, height: 24)
            } else if rule.kind == .trackpad {
                Button { model.edit(rule) } label: {
                    HStack(spacing: 4) {
                        if model.padRuleStatus(rule) != nil { Image(systemName: "exclamationmark.circle") }
                        Text(rule.triggerDescription).lineLimit(1)
                        if rule.isSelectionSwipe { Image(systemName: "text.cursor").accessibilityLabel(L10n.text("有选中文字时优先使用此规则")) }
                    }.font(.system(size: 11)).foregroundStyle(Ink.accentText)
                }.buttonStyle(.plain).help(model.padRuleStatus(rule) ?? rule.triggerDescription)
            } else {
                let button = Rule.buttonName(rule.mouseButton)
                let detail = rule.kind == .gesture ? (TrailPresetOption(rule: rule)?.title ?? L10n.text("手绘轨迹")) : (rule.clickCount == 2 ? L10n.text("双击") : L10n.text("单击"))
                Button { model.edit(rule) } label: {
                    HStack(spacing: 12) {
                        Text(button).frame(width: 63, alignment: .leading)
                        if rule.kind == .gesture {
                            GestureThumbnail(points: rule.points)
                        } else {
                            Text(detail).frame(width: 50).foregroundStyle(Ink.secondary)
                        }
                    }.font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accentText).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("\(button)，\(detail)").help("\(button)  \(detail)")
            }
        } action: {
            Button { model.edit(rule) } label: {
                Text(rule.actionDescription).foregroundStyle(Ink.primary).fontWeight(.medium).lineLimit(1)
                    .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(rule.actionDescription)
        } scope: {
            let title = ApplicationNames.scope(for: rule)
            Button { model.edit(rule) } label: {
                Text(title).font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(L10n.text("应用范围：%1$@", "\(title)"))
        } hint: {
            Toggle(L10n.text("显示触发提示：%1$@", "\(friendlyName)"), isOn: Binding(get: { rule.showsName == true }, set: { model.setTriggerHint($0, for: rule.id) }))
                .toggleStyle(MiniSwitchStyle()).help(L10n.text("触发时显示备注，未填写时显示动作"))
        } status: {
            Toggle(L10n.text("启用 %1$@", "\(friendlyName)"), isOn: Binding(get: { rule.enabled }, set: { model.setEnabled($0, for: rule) }))
                .toggleStyle(MiniSwitchStyle())
        } tools: {
            HStack(spacing: 3) {
                RuleIconButton(title: L10n.text("编辑"), icon: "pencil") { model.edit(rule) }
                RuleIconButton(title: L10n.text("复制"), icon: "plus.square.on.square") { model.duplicate(rule) }
                RuleIconButton(title: L10n.text("删除"), icon: "trash", destructive: true) { model.confirmDelete(rule) }
            }
        }.frame(height: 34)
            .background(hovered ? Ink.rowHover : Ink.surface, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(hovered ? Ink.rowBorderHover : Ink.border))
            .onHover { hovered = $0 }
    }
}

struct PromptPanel: View {
    let prompt: AppPrompt
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: prompt.destructive ? 8 : 12) {
            Label(prompt.title, systemImage: prompt.destructive ? "trash" : prompt.confirm == nil ? "info.circle" : "exclamationmark.circle")
                .font(.system(size: prompt.destructive ? 15 : 17, weight: .semibold)).foregroundStyle(prompt.destructive ? Ink.danger : Ink.primary)
            if !prompt.detail.isEmpty {
                if prompt.destructive {
                    Text(prompt.detail).font(.system(size: 12)).foregroundStyle(Ink.secondary)
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true).help(prompt.detail)
                } else {
                    ScrollView { Text(prompt.detail).font(.system(size: 12)).foregroundStyle(Ink.secondary).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                        .scrollIndicators(.never).frame(minHeight: 24, idealHeight: 46, maxHeight: 120)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                if prompt.confirm != nil { Button(L10n.text("取消")) { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction) }
                Button(prompt.confirmTitle) {
                    dismiss()
                    if let next = prompt.confirm { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: next) }
                }.buttonStyle(QuietButton(prominent: !prompt.destructive, destructive: prompt.destructive))
                    .keyboardShortcut(prompt.destructive ? KeyboardShortcut("\r", modifiers: [.command]) : .defaultAction)
            }
        }.padding(.horizontal, prompt.destructive ? 14 : 18)
            .padding(.vertical, prompt.destructive ? 12 : 18)
            .frame(width: prompt.destructive ? 264 : 360).fixedSize(horizontal: false, vertical: true)
            .background(Ink.popup).foregroundStyle(Ink.primary)
    }
}

struct GeneralPanel: View {
    @ObservedObject var model: AppModel
    private let smallButtonWidth: CGFloat = 104
    @Environment(\.locale) private var locale
    private func languageTitle(_ language: AppLanguage) -> String {
        switch language {
        case .simplifiedChinese: return "简体中文"
        case .english: return "English"
        }
    }
    private var trailColor: Binding<Color> {
        Binding(get: { Color(nsColor: model.configuration.trailStyle.nsEffectColor) }, set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            var style = model.configuration.trailStyle
            style.tint = TrailTint(min(1, max(0, rgb.redComponent)), min(1, max(0, rgb.greenComponent)), min(1, max(0, rgb.blueComponent)))
            model.configuration.trailStyle = style
        })
    }
    var body: some View {
        PanelPage(title: L10n.text("通用")) {
            Surface {
                VStack(spacing: 4) {
                    EditorField(label: L10n.text("语言")) {
                        ChoiceMenu(selection: Binding(get: { model.appLanguage }, set: model.setLanguage),
                                   options: AppLanguage.allCases, title: languageTitle)
                    }
                    DividerLine()
                    EditorField(label: L10n.text("外观")) {
                        ForEach(AppAppearance.allCases, id: \.self) { appearance in
                            SelectionButton(title: appearance.title, selected: model.configuration.appearance == appearance) {
                                model.configuration.appearance = appearance
                            }
                        }
                    }
                    DividerLine()
                    EditorField(label: L10n.text("登录时启动")) {
                        Toggle(L10n.text("登录时启动"), isOn: Binding(get: { model.loginItemStatus == .enabled }, set: model.setLaunchAtLogin))
                            .toggleStyle(MiniSwitchStyle()).disabled(model.loginItemStatus == .requiresApproval)
                    }
                    if model.loginItemStatus == .requiresApproval {
                        EditorField(label: L10n.text("需要在系统设置中批准登录项")) {
                            Button(L10n.text("打开登录项"), action: model.showLoginItems).buttonStyle(QuietButton())
                        }
                    }
                }
            }
            Surface {
                VStack(spacing: 4) {
                    EditorField(label: L10n.text("显示手势轨迹")) {
                        Toggle(L10n.text("显示手势轨迹"), isOn: $model.configuration.showTrail).toggleStyle(MiniSwitchStyle())
                    }
                    DividerLine()
                    EditorField(label: L10n.text("轨迹样式")) {
                        TrailSample(style: model.configuration.trailStyle).frame(width: 142, height: 46).accessibilityHidden(true)
                        ChoiceMenu(selection: $model.configuration.trailStyle.effect, options: TrailEffect.allCases, title: \.title)
                            .help(L10n.text("轨迹样式"))
                        ColorPicker(L10n.text("轨迹颜色"), selection: trailColor, supportsOpacity: false).labelsHidden().controlSize(.small)
                        Slider(value: $model.configuration.trailStyle.width, in: TrailStyle.widthRange, step: 1) { Text(L10n.text("轨迹粗细")) }
                            .labelsHidden().controlSize(.small).frame(width: 102)
                        Text("\(Int(model.configuration.trailStyle.width)) pt").font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Ink.secondary).frame(width: 38, alignment: .trailing)
                    }.disabled(!model.configuration.showTrail).opacity(model.configuration.showTrail ? 1 : 0.52)
                }
            }
            Surface {
                VStack(alignment: .trailing, spacing: 4) {
                    EditorField(label: L10n.text("应用图标")) {
                        ForEach(IconLocation.allCases, id: \.self) { location in
                            SelectionButton(title: location.title, selected: model.configuration.iconLocation == location) {
                                model.configuration.iconLocation = location
                            }
                        }
                    }
                    if model.configuration.iconLocation == .hidden {
                        Text(L10n.text("可从「应用程序」重新打开 GestureKeys。"))
                            .font(.system(size: 11)).foregroundStyle(Ink.secondary)
                    }
                }
            }
            sectionTitle(L10n.text("权限"))
            Surface {
                VStack(spacing: 5) {
                    permission(L10n.text("辅助功能"), detail: L10n.text("向应用发送快捷键"), granted: model.accessibilityGranted, action: model.requestAccessibility)
                    DividerLine()
                    permission(L10n.text("输入监控"), detail: L10n.text("识别鼠标和触控板手势"), granted: model.inputGranted, action: model.requestInput)
                }
            }
            sectionTitle(L10n.text("配置"))
            Surface {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        Button(L10n.text("导入"), action: model.importConfiguration).buttonStyle(QuietButton(prominent: true, width: smallButtonWidth))
                        Button(L10n.text("导出"), action: model.exportConfiguration).buttonStyle(QuietButton(width: smallButtonWidth))
                        Spacer()
                        Button(L10n.text("打开配置文件夹"), action: model.showConfigurationFolder).buttonStyle(QuietButton())
                    }
                    if let date = model.configurationSavedAt {
                        Text(L10n.text("最近保存：%1$@", date.formatted(.dateTime.year().month().day().hour().minute().second().locale(locale))))
                            .font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary)
                    }
                }
            }
            sectionTitle(L10n.text("排障"))
            Surface {
                EditorField(label: L10n.text("诊断日志")) {
                    Button(L10n.text("在 Finder 中显示"), action: model.showDiagnosticLog).buttonStyle(QuietButton())
                }
            }
        }
    }
    private func permission(_ title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: granted ? "checkmark.circle" : "lock").foregroundStyle(granted ? Ink.accentText : Ink.secondary).frame(width: 18)
            Text(title).font(.system(size: 12))
            Text(detail).font(.system(size: 11)).foregroundStyle(Ink.secondary)
            Spacer()
            Button(granted ? L10n.text("查看") : L10n.text("授权"), action: action).buttonStyle(QuietButton(prominent: !granted, width: smallButtonWidth))
        }.frame(minHeight: 30)
    }
}

private struct TrailSample: View {
    var style: TrailStyle
    var body: some View {
        Canvas { context, size in
            let zoom = 0.68
            let width = size.width / zoom, height = size.height / zoom
            let points = (0...56).map { index in
                let t = Double(index) / 56
                // Leave room for the brightest part of the meteor at the end of the sample.
                return CGPoint(x: 22 + (width - 59) * t, y: height / 2 - 8 * sin(2 * .pi * t))
            }
            context.withCGContext { cg in
                cg.scaleBy(x: zoom, y: zoom)
                TrailRenderer.draw(points, style: style, phase: 0.32, in: cg)
            }
        }
    }
}

struct AboutPanel: View {
    @ObservedObject var updater: AppUpdater
    var body: some View {
        PanelPage(title: L10n.text("关于")) {
            Surface {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("GestureKeys").font(.system(size: 17, weight: .semibold))
                        Text(updater.version).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.accentText)
                            .padding(.horizontal, 7).padding(.vertical, 3).background(Ink.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
                    }
                    Text(L10n.text("用全局快捷键、鼠标点击或手势，执行常用操作。")).font(.system(size: 12)).foregroundStyle(Ink.secondary)
                    Link(destination: UpdateRelease.projectURL) {
                        Text(verbatim: UpdateRelease.projectURL.absoluteString).underline()
                    }.font(.system(size: 12)).tint(Ink.accentText)
                    DividerLine()
                    Text(L10n.text("规则与备份仅保存在本机。关闭窗口后，已启用的规则仍会在后台运行。"))
                        .font(.system(size: 11)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                }.padding(4)
            }
            if updater.isSupported {
                Surface {
                    VStack(spacing: 4) {
                        EditorField(label: L10n.text("自动检查更新")) {
                            Toggle(L10n.text("自动检查更新"), isOn: $updater.checksAutomatically)
                                .toggleStyle(MiniSwitchStyle())
                        }
                        DividerLine()
                        HStack(spacing: 8) {
                            if updater.state.isBusy { ProgressView().controlSize(.small).accessibilityHidden(true) }
                            Text(updateStatus).font(.system(size: 12)).foregroundStyle(updateStatusColor)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            updateButton
                        }.frame(minHeight: 30)
                    }
                }
            }
        }
    }

    private var updateStatusColor: Color {
        switch updater.state {
        case .current: return Ink.accentText
        case .checkFailed, .downloadFailed, .installFailed, .unwritable: return Ink.danger
        default: return Ink.secondary
        }
    }

    private var updateStatus: String {
        switch updater.state {
        case .idle: return L10n.text("软件更新")
        case .checking: return L10n.text("正在检查更新…")
        case .current: return L10n.text("已是最新版本。")
        case .checkFailed: return L10n.text("检查更新失败，请重试。")
        case .unavailable(let version): return L10n.text("%1$@ 暂无适用于当前安装的更新包。", version)
        case .available(let release): return L10n.text("新版本 %1$@ 可用。", release.version)
        case .downloading(let release): return L10n.text("正在下载 %1$@…", release.version)
        case .downloadFailed: return L10n.text("下载或验证更新失败，请重试。")
        case .ready(let release): return L10n.text("%1$@ 已下载，可以安装。", release.version)
        case .installing: return L10n.text("正在验证和安装更新…")
        case .installFailed: return L10n.text("安装更新失败。请检查安装位置和更新包后重试。")
        case .unwritable: return L10n.text("无法写入安装目录。请将 GestureKeys 移到可写的「应用程序」文件夹后重试。")
        }
    }

    @ViewBuilder private var updateButton: some View {
        switch updater.state {
        case .available(let release), .downloading(let release):
            Button(L10n.text("下载更新")) { updater.download(release) }
                .buttonStyle(QuietButton(prominent: true)).disabled(updater.state.isBusy)
        case .ready(let release), .installing(let release), .unwritable(let release):
            Button(L10n.text("安装并重启")) { updater.install(release) }
                .buttonStyle(QuietButton(prominent: true)).disabled(updater.state.isBusy)
        default:
            Button(L10n.text("检查更新")) { updater.check() }
                .buttonStyle(QuietButton()).disabled(updater.state.isBusy)
        }
    }
}
