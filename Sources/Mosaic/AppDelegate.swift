import AppKit
import Carbon.HIToolbox
import MosaicCore
import ServiceManagement

extension WindowAction {
    /// Every shortcut is ⌃⌥⌘ plus a key, as in the original Mosaic.
    var keyCombo: KeyCombo {
        let key = switch self {
        case .moveLeft: kVK_LeftArrow
        case .moveRight: kVK_RightArrow
        case .moveUp: kVK_UpArrow
        case .moveDown: kVK_DownArrow
        case .maximize: kVK_ANSI_M
        case .center: kVK_ANSI_C
        case .switchDisplay: kVK_Space
        case .tidy: kVK_ANSI_T
        }
        return KeyCombo(keyCode: key, modifiers: [.control, .option, .command])
    }

    /// The menu icon, kept from the original app.
    var imageName: String {
        switch self {
        case .moveLeft: "moveLeftTemplate"
        case .moveRight: "moveRightTemplate"
        case .moveUp: "moveUpTemplate"
        case .moveDown: "moveDownTemplate"
        case .maximize: "maximizeTemplate"
        case .center: "centerTemplate"
        case .switchDisplay: "nextDisplayTemplate"
        case .tidy: "square.grid.3x2"  // an SF Symbol: the original app had no tidy icon
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let windowManager = WindowManager()
    private let hotKeys = HotKeys()
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let permissionItem = NSMenuItem()
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        for action in WindowAction.allCases {
            if !hotKeys.register(action.keyCombo, action: { [weak self] in self?.windowManager.perform(action) }) {
                NSLog("Mosaic: another app holds the shortcut for %@", action.displayName)
            }
        }
        buildMenu()
        enableLaunchAtLoginOnFirstRun()
    }

    /// Opening Mosaic again from Finder or Spotlight shows its menu.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusItem.button?.performClick(nil)
        return true
    }

    // MARK: Menu

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let icon = Self.image("StatusTemplate")
        icon?.size = NSSize(width: 24, height: 24)  // as in Mosaic 1: the art itself is 17 × 13 pt
        statusItem.button?.image = icon
        statusItem.button?.toolTip = "Mosaic"
        statusItem.menu = menu
        menu.delegate = self
        menu.autoenablesItems = false

        for action in WindowAction.allCases {
            if action.startsMenuGroup && !menu.items.isEmpty { menu.addItem(.separator()) }
            let item = NSMenuItem(title: action.displayName, action: #selector(performMenuAction), keyEquivalent: action.keyCombo.keyEquivalent)
            item.keyEquivalentModifierMask = action.keyCombo.modifiers
            item.representedObject = action.rawValue
            item.target = self
            item.image = Self.image(action.imageName)
            item.image?.size = NSSize(width: 18, height: 12)
            menu.addItem(item)
        }

        menu.addItem(.separator())
        permissionItem.target = self
        menu.addItem(permissionItem)
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "About Mosaic", action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit Mosaic", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    func menuWillOpen(_ menu: NSMenu) {
        let oneScreen = NSScreen.screens.count < 2
        for item in menu.items where item.representedObject as? String == WindowAction.switchDisplay.rawValue {
            item.isEnabled = !oneScreen
        }
        if Permission.allAppsAllowed {
            permissionItem.title = "Mosaic Can Control All Apps"
            permissionItem.action = #selector(openPermissionSettings)
        } else if Permission.anyAppAllowed {
            permissionItem.title = "Apps Mosaic Can Control…"
            permissionItem.action = #selector(openPermissionSettings)
        } else {
            permissionItem.title = "Allow Control of All Apps…"
            permissionItem.action = #selector(requestAllApps)
        }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func performMenuAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = WindowAction(rawValue: raw) else { return }
        // Let the menu close and focus return to the window first.
        DispatchQueue.main.async { self.windowManager.perform(action) }
    }

    @objc private func openPermissionSettings() { Permission.openSettings() }
    @objc private func requestAllApps() { Permission.explainAllApps() }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    // MARK: Launch at login

    private static let launchAtLoginChosenKey = "LaunchAtLoginChosen"

    /// Mosaic starts at login unless you turn that off: the first run turns it on.
    private func enableLaunchAtLoginOnFirstRun() {
        guard !UserDefaults.standard.bool(forKey: Self.launchAtLoginChosenKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.launchAtLoginChosenKey)
        // Mosaic 1 started at login through a helper app, MosaicLauncher; retire its login item.
        SMLoginItemSetEnabled("com.onsi.MosaicLauncher" as CFString, false)
        try? SMAppService.mainApp.register()
    }

    @objc private func toggleLaunchAtLogin() {
        UserDefaults.standard.set(true, forKey: Self.launchAtLoginChosenKey)
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("Mosaic: couldn't change Launch at Login: %@", error.localizedDescription)
        }
    }

    // MARK: Images

    /// A template PNG from the app's Resources (with its @2x and @3x versions), or an SF Symbol.
    private static func image(_ name: String) -> NSImage? {
        let image = Bundle.main.image(forResource: name)
            ?? NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }
}
