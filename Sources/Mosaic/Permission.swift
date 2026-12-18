import AppKit
import ApplicationServices

/// Mosaic's one permission: control of every app. macOS 27.3 calls it "System & App Protection
/// Override" (with "Override System Protections" chosen for all apps); earlier versions call it
/// "Accessibility".
///
/// macOS 27.3 can also grant it app by app, but Mosaic asks only for the all-apps form: one
/// setting, explained once, step by step, in the permission guide.
@MainActor
enum Permission {
    /// `kAXTrustedCheckOptionPrompt`'s value. The SDK declares that constant as a mutable global,
    /// which Swift 6 won't read from concurrent code.
    private static let promptKey = "AXTrustedCheckOptionPrompt"

    /// Whether the guide shows the macOS 27.3 steps (System & App Protection Override) or the
    /// older ones (Accessibility).
    static var usesOverride: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    /// Whether Mosaic may control every app.
    static var granted: Bool {
        if #available(macOS 27.3, *) {
            return check(prompt: false)
        }
        return AXIsProcessTrusted()
    }

    /// Mosaic was refused control of these apps: show the permission guide.
    static func explain(refusedApps bundleIDs: [String]) {
        guard !bundleIDs.isEmpty else { return }
        PermissionGuide.shared.show()
    }

    /// Asks macOS for control of every app, which lists Mosaic in System Settings, then opens the
    /// pane where it's switched on.
    static func openSettings() {
        if #available(macOS 27.3, *) {
            _ = check(prompt: true)
        } else {
            _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @available(macOS 27.3, *)
    private static func check(prompt: Bool) -> Bool {
        let options: [String: Any] = [
            promptKey: prompt,
            kAXTrustedCheckOptionTargetBundleIdentifier as String: kAXTrustedCheckTargetAllApplications,
        ]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}
