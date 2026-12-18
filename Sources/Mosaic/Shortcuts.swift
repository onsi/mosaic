import AppKit
import Carbon.HIToolbox
import Combine
import MosaicCore

/// Every action's shortcut: its default, or what you set in Customize Shortcuts (which may be none).
///
/// Only changes are stored, in UserDefaults under "Shortcuts", keyed by action: a key code and
/// modifiers, or `{"disabled": true}`. Reset to Defaults removes them all.
@MainActor
final class Shortcuts: ObservableObject {
    static let shared = Shortcuts()
    private static let defaultsKey = "Shortcuts"

    /// The shortcut each action has now; nil when it's turned off.
    @Published private(set) var combos: [WindowAction: KeyCombo] = [:]
    /// Actions whose shortcut another app already holds, so pressing it reaches that app instead.
    @Published var unavailable: Set<WindowAction> = []
    /// True while the editor waits for keys: the app lets go of its hotkeys meanwhile, so pressing
    /// one records it instead of moving a window.
    @Published var recording = false

    private init() { load() }

    func combo(for action: WindowAction) -> KeyCombo? { combos[action] }

    func set(_ combo: KeyCombo?, for action: WindowAction) {
        var stored = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) ?? [:]
        if combo == action.defaultKeyCombo {
            stored[action.rawValue] = nil
        } else if let combo {
            stored[action.rawValue] = ["keyCode": combo.keyCode, "modifiers": Int(combo.modifiers.rawValue)]
        } else {
            stored[action.rawValue] = ["disabled": true]
        }
        UserDefaults.standard.set(stored, forKey: Self.defaultsKey)
        load()
    }

    func resetAll() {
        UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
        load()
    }

    var isCustomized: Bool { WindowAction.allCases.contains { combos[$0] != $0.defaultKeyCombo } }

    /// The action already using `combo`, other than `action`.
    func owner(of combo: KeyCombo, other action: WindowAction) -> WindowAction? {
        WindowAction.allCases.first { $0 != action && combos[$0] == combo }
    }

    private func load() {
        let stored = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) ?? [:]
        var combos: [WindowAction: KeyCombo] = [:]
        for action in WindowAction.allCases {
            if let entry = stored[action.rawValue] as? [String: Any] {
                if entry["disabled"] as? Bool == true { continue }
                if let keyCode = entry["keyCode"] as? Int, let modifiers = entry["modifiers"] as? Int {
                    combos[action] = KeyCombo(keyCode: keyCode, modifiers: NSEvent.ModifierFlags(rawValue: UInt(modifiers)))
                    continue
                }
            }
            combos[action] = action.defaultKeyCombo
        }
        self.combos = combos
    }
}

extension KeyCombo {
    /// A combo from a key press, or nil when it isn't usable as a global shortcut: it needs ⌃, ⌥ or
    /// ⌘ (a function key may stand alone), and a key that isn't itself a modifier.
    init?(event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.control, .option, .command, .shift])
        let isFunctionKey = Self.functionKeys.keys.contains(Int(event.keyCode))
        guard isFunctionKey || !modifiers.intersection([.control, .option, .command]).isEmpty else { return nil }
        self.init(keyCode: Int(event.keyCode), modifiers: modifiers)
    }

    /// How the shortcut reads: modifiers in the system's order, then the key.
    var displayString: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s + keyLabel
    }

    /// The key alone, as printed on it.
    var keyLabel: String {
        if let special = Self.specialKeys[keyCode] { return special.label }
        if let f = Self.functionKeys[keyCode] { return "F\(f)" }
        return Self.character(for: keyCode)?.uppercased() ?? "#\(keyCode)"
    }

    /// The key as NSMenuItem takes it (lowercase for letters), or "" when a menu can't show it.
    var keyEquivalent: String {
        if let special = Self.specialKeys[keyCode] { return special.equivalent }
        if let f = Self.functionKeys[keyCode] { return String(UnicodeScalar(NSF1FunctionKey + f - 1)!) }
        return Self.character(for: keyCode)?.lowercased() ?? ""
    }

    private static let specialKeys: [Int: (label: String, equivalent: String)] = [
        kVK_LeftArrow: ("←", String(UnicodeScalar(NSLeftArrowFunctionKey)!)),
        kVK_RightArrow: ("→", String(UnicodeScalar(NSRightArrowFunctionKey)!)),
        kVK_UpArrow: ("↑", String(UnicodeScalar(NSUpArrowFunctionKey)!)),
        kVK_DownArrow: ("↓", String(UnicodeScalar(NSDownArrowFunctionKey)!)),
        kVK_Space: ("Space", " "),
        kVK_Return: ("↩", "\r"),
        kVK_Tab: ("⇥", "\t"),
        kVK_Delete: ("⌫", "\u{8}"),
        kVK_ForwardDelete: ("⌦", String(UnicodeScalar(NSDeleteFunctionKey)!)),
        kVK_Escape: ("⎋", "\u{1b}"),
        kVK_Home: ("↖", String(UnicodeScalar(NSHomeFunctionKey)!)),
        kVK_End: ("↘", String(UnicodeScalar(NSEndFunctionKey)!)),
        kVK_PageUp: ("⇞", String(UnicodeScalar(NSPageUpFunctionKey)!)),
        kVK_PageDown: ("⇟", String(UnicodeScalar(NSPageDownFunctionKey)!)),
    ]

    private static let functionKeys: [Int: Int] = [
        kVK_F1: 1, kVK_F2: 2, kVK_F3: 3, kVK_F4: 4, kVK_F5: 5, kVK_F6: 6, kVK_F7: 7, kVK_F8: 8,
        kVK_F9: 9, kVK_F10: 10, kVK_F11: 11, kVK_F12: 12, kVK_F13: 13, kVK_F14: 14, kVK_F15: 15,
        kVK_F16: 16, kVK_F17: 17, kVK_F18: 18, kVK_F19: 19, kVK_F20: 20,
    ]

    /// What the key types on the current keyboard layout, with no modifiers.
    private static func character(for keyCode: Int) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let layout = unsafeBitCast(data, to: CFData.self)
        guard let bytes = CFDataGetBytePtr(layout) else { return nil }
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { keyboard in
            UCKeyTranslate(keyboard, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: length)
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
    }
}
