import Carbon.HIToolbox
import AppKit

/// A global keyboard shortcut: a virtual key code and Carbon modifier flags.
struct KeyCombo {
    let keyCode: Int
    let modifiers: NSEvent.ModifierFlags

    var carbonModifiers: UInt32 {
        var flags: UInt32 = 0
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        return flags
    }

    /// The key as NSMenuItem shows it.
    var keyEquivalent: String {
        switch keyCode {
        case kVK_LeftArrow: String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        case kVK_RightArrow: String(UnicodeScalar(NSRightArrowFunctionKey)!)
        case kVK_UpArrow: String(UnicodeScalar(NSUpArrowFunctionKey)!)
        case kVK_DownArrow: String(UnicodeScalar(NSDownArrowFunctionKey)!)
        case kVK_Space: " "
        case kVK_ANSI_M: "m"
        case kVK_ANSI_C: "c"
        case kVK_ANSI_T: "t"
        default: ""
        }
    }
}

/// Registers global hotkeys with Carbon's `RegisterEventHotKey`, the system's own hotkey API.
/// It needs no permission at all: the system delivers only the registered combinations.
@MainActor
final class HotKeys {
    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private static let signature: OSType = 0x4D53_4943  // 'MSIC'

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, let userData else { return status }
            let hotKeys = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()
            // Carbon delivers application events on the main thread.
            MainActor.assumeIsolated { hotKeys.handlers[id.id]?() }
            return noErr
        }, 1, &spec, me, &eventHandler)
    }

    /// Registers `combo`; returns false when another app already holds it.
    @discardableResult
    func register(_ combo: KeyCombo, action: @escaping () -> Void) -> Bool {
        let id = UInt32(handlers.count + 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(combo.keyCode), combo.carbonModifiers,
                                         EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs.append(ref)
        handlers[id] = action
        return true
    }
}
