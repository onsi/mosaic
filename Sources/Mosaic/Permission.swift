import AppKit
import ApplicationServices

/// Mosaic's one permission: the Accessibility grant, which macOS 27 calls
/// "System & App Protection Override".
///
/// Since macOS 27.3 that grant can be scoped to chosen apps instead of the whole Mac. Mosaic asks
/// for the narrow form: when a shortcut targets an app Mosaic may not control yet, Mosaic asks
/// macOS for *that app* and explains, in its own dialog, where to allow it. Nothing else is ever
/// requested. Anyone who would rather approve every app at once can choose "Allow Control of All
/// Apps…" in the menu.
///
/// The dialog is Mosaic's own because macOS 27.3 shows nothing for an accessory (menu-bar) app's
/// request, even with the prompt option: tested with a signed probe, which got no dialog yet was
/// then listed in System Settings.
@MainActor
enum Permission {
    /// `kAXTrustedCheckOptionPrompt`'s value. The SDK declares that constant as a mutable global,
    /// which Swift 6 won't read from concurrent code.
    private static let promptKey = "AXTrustedCheckOptionPrompt"

    /// Whether Mosaic may control at least one app (on macOS before 27.3: every app).
    static var anyAppAllowed: Bool { AXIsProcessTrusted() }

    /// Whether Mosaic may control every app.
    static var allAppsAllowed: Bool {
        if #available(macOS 27.3, *) {
            return check(target: kAXTrustedCheckTargetAllApplications, prompt: false)
        }
        return AXIsProcessTrusted()
    }

    /// Mosaic was refused control of these apps: ask macOS for them, then explain where to allow
    /// them, with a button that opens System Settings.
    static func explain(refusedApps bundleIDs: [String]) {
        guard !bundleIDs.isEmpty else { return }
        request(apps: bundleIDs)
        let names = bundleIDs.map(displayName)
        let subject = names.count == 1 ? "\(names[0])’s windows" : "these apps’ windows"
        var text = names.count == 1 ? "" : names.map { "• \($0)" }.joined(separator: "\n") + "\n\n"
        text += "macOS lets Mosaic move windows only in the apps you choose. In System Settings, "
            + "open Privacy & Security › \(settingName), then allow "
            + (names.count == 1 ? names[0] : "them") + " for Mosaic."
        showDialog(title: "Allow Mosaic to move \(subject)", text: text)
    }

    /// "Allow Control of All Apps…": ask macOS, then explain where to switch it on.
    static func explainAllApps() {
        requestAllApps()
        showDialog(title: "Allow Mosaic to move every app’s windows",
                   text: "In System Settings, open Privacy & Security › \(settingName), then turn on "
                       + "Mosaic for your entire Mac, or choose the apps it may control one by one.")
    }

    /// What System Settings calls the grant.
    private static var settingName: String {
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        return "Accessibility"
    }

    private static var dialogShowing = false

    private static func showDialog(title: String, text: String) {
        guard !dialogShowing else { return }
        dialogShowing = true
        defer { dialogShowing = false }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        alert.window.level = .floating  // a menu-bar app can't always bring itself to the front
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { openSettings() }
    }

    private static func displayName(_ bundleID: String) -> String {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let name = app.localizedName { return name }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    /// Asks macOS to let Mosaic control the apps with these bundle identifiers, which also lists
    /// Mosaic in System Settings for them. (Where macOS shows a prompt, it does so only for apps
    /// not yet allowed.)
    private static func request(apps bundleIDs: [String]) {
        guard !bundleIDs.isEmpty else { return }
        if #available(macOS 27.3, *) {
            // The IDs come from other apps, so one can never stand in for "every app".
            let apps = bundleIDs.filter { $0 != kAXTrustedCheckTargetAllApplications as String }
            guard !apps.isEmpty else { return }
            _ = check(target: apps as CFArray, prompt: true)
        } else {
            requestAllApps()
        }
    }

    /// Asks macOS to let Mosaic control every app (the "Control your entire Mac" switch).
    private static func requestAllApps() {
        if #available(macOS 27.3, *) {
            _ = check(target: kAXTrustedCheckTargetAllApplications, prompt: true)
        } else {
            _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        }
    }

    /// Opens the settings pane listing what Mosaic may control.
    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @available(macOS 27.3, *)
    private static func check(target: CFTypeRef, prompt: Bool) -> Bool {
        let options: [String: Any] = [
            promptKey: prompt,
            kAXTrustedCheckOptionTargetBundleIdentifier as String: target,
        ]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}
