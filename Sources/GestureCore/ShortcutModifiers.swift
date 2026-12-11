import Carbon
import Foundation

final class ShortcutMigration {
    static let key = CodingUserInfoKey(rawValue: "GestureKeysShortcutMigration")!
    var needsSave = false
}

extension Shortcut {
    public enum Modifier: String, CaseIterable, Codable, Sendable {
        case control, option, shift, command

        public var flag: UInt64 {
            switch self {
            case .control: return 0x40000
            case .option: return 0x80000
            case .shift: return 0x20000
            case .command: return 0x100000
            }
        }

        var symbol: String {
            switch self {
            case .control: return "⌃"
            case .option: return "⌥"
            case .shift: return "⇧"
            case .command: return "⌘"
            }
        }

        var eventKeyCode: UInt16 {
            switch self {
            case .control: return UInt16(kVK_Control)
            case .option: return UInt16(kVK_Option)
            case .shift: return UInt16(kVK_Shift)
            case .command: return UInt16(kVK_Command)
            }
        }

        // Modifier-only events require a virtual key code and its matching device bit.
        var eventFlags: UInt64 {
            switch self {
            case .control: return flag | 1
            case .option: return flag | 32
            case .shift: return flag | 2
            case .command: return flag | 8
            }
        }

        static func recordedKey(_ code: UInt16) -> Self? {
            switch Int(code) {
            case kVK_Control, kVK_RightControl: return .control
            case kVK_Option, kVK_RightOption: return .option
            case kVK_Shift, kVK_RightShift: return .shift
            case kVK_Command, kVK_RightCommand: return .command
            default: return nil
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case keyCode, modifiers, modifierKeys
        case legacyModifierCodes = "physicalModifiers"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let code = try values.decode(UInt16.self, forKey: .keyCode)
        let flags = try values.decode(UInt64.self, forKey: .modifiers)
        guard flags & ~Self.mask == 0 else {
            throw DecodingError.dataCorruptedError(forKey: .modifiers, in: values, debugDescription: "Invalid shortcut modifiers")
        }
        if let keys = try values.decodeIfPresent([Modifier].self, forKey: .modifierKeys) {
            guard let shortcut = Shortcut(modifiersOnly: keys), shortcut.modifierKeys == keys,
                  shortcut.modifiers == flags, shortcut.keyCode == code else {
                throw DecodingError.dataCorruptedError(forKey: .modifierKeys, in: values, debugDescription: "Invalid modifier chord")
            }
            self = shortcut
        } else if let legacy = try values.decodeIfPresent([UInt16].self, forKey: .legacyModifierCodes) {
            let keys = legacy.compactMap(Modifier.recordedKey)
            guard !keys.isEmpty, keys.count == legacy.count, Set(legacy).count == legacy.count,
                  keys.reduce(UInt64(0), { $0 | $1.flag }) == flags,
                  Modifier.recordedKey(code) == nil || legacy.last == code else {
                throw DecodingError.dataCorruptedError(forKey: .legacyModifierCodes, in: values, debugDescription: "Invalid legacy shortcut modifiers")
            }
            if legacy.last == code, let chord = Shortcut(modifiersOnly: keys) { self = chord }
            else { self.init(code, flags) }
        } else {
            self.init(code, flags)
        }
        if values.contains(.legacyModifierCodes) || (modifierKeys != nil && !values.contains(.modifierKeys)) {
            (decoder.userInfo[ShortcutMigration.key] as? ShortcutMigration)?.needsSave = true
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(keyCode, forKey: .keyCode)
        try values.encode(modifiers, forKey: .modifiers)
        try values.encodeIfPresent(modifierKeys, forKey: .modifierKeys)
    }

    public typealias KeyStep = (key: UInt16, down: Bool, modifier: Bool, flags: UInt64)

    public var modifierSteps: [KeyStep]? {
        guard let modifierKeys else { return nil }
        var steps: [KeyStep] = []
        var flags: UInt64 = 0
        for key in modifierKeys {
            flags |= key.eventFlags
            steps.append((key.eventKeyCode, true, true, flags))
        }
        for key in modifierKeys.reversed() {
            flags &= ~key.eventFlags
            steps.append((key.eventKeyCode, false, true, flags))
        }
        return steps
    }
}
