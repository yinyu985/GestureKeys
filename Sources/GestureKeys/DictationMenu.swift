import AppKit
import ApplicationServices

enum DictationMenu {
    // AppKit supplies this menu item for text input. Use the target's menu so user-defined
    // Dictation shortcuts and Fn-key preferences don't change the action.
    static func item(in pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var result: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
            return result
        }
        func children(_ element: AXUIElement) -> [AXUIElement] {
            value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        guard let bar = value(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        let bundle = Bundle(for: NSApplication.self)
        let keys = ["Start Dictation", "Start Dictation…"]
        let names = Set(keys + keys.map { bundle.localizedString(forKey: $0, value: $0, table: "DictationManager") }
                        + ["开始听写", "开始听写…", "開始聽寫", "開始聽寫…"])
        let editNames = ["Edit", "编辑", "編輯", bundle.localizedString(forKey: "Edit", value: "Edit", table: "MenuCommands")]
        for top in children(bar as! AXUIElement) {
            let title = value(top, kAXTitleAttribute) as? String ?? ""
            let identifier = value(top, kAXIdentifierAttribute) as? String
            guard editNames.contains(title) || identifier == "edit" || identifier == "_NS:Edit" else { continue }
            for menu in children(top) {
                for item in children(menu) {
                    guard let name = value(item, kAXTitleAttribute) as? String,
                          names.contains(name), value(item, kAXEnabledAttribute) as? Bool == true else { continue }
                    return item
                }
            }
        }
        return nil
    }
}
