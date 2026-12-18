import AppKit
import Carbon.HIToolbox
import Combine
import MosaicCore
import ServiceManagement

extension WindowAction {
    /// The shortcut each action starts with: ⌃⌥⌘ plus a key (⌃⌥⌘⇧ for the steps). Customize
    /// Shortcuts can change or turn off any of them.
    var defaultKeyCombo: KeyCombo {
        let key = switch self {
        case .moveLeft: kVK_LeftArrow
        case .moveRight: kVK_RightArrow
        case .moveUp: kVK_UpArrow
        case .moveDown: kVK_DownArrow
        case .stepLeft: kVK_LeftArrow
        case .stepRight: kVK_RightArrow
        case .stepUp: kVK_UpArrow
        case .stepDown: kVK_DownArrow
        case .maximize: kVK_ANSI_M
        case .center: kVK_ANSI_C
        case .switchDisplay: kVK_Space
        case .tidy: kVK_ANSI_T
        }
        let steps: Set<WindowAction> = [.stepLeft, .stepRight, .stepUp, .stepDown]
        return KeyCombo(keyCode: key, modifiers: steps.contains(self) ? [.control, .option, .command, .shift] : [.control, .option, .command])
    }

    /// The menu icon: a screen outline with the window's spot filled in.
    var imageName: String {
        switch self {
        case .moveLeft: "moveLeftTemplate"
        case .moveRight: "moveRightTemplate"
        case .moveUp: "moveUpTemplate"
        case .moveDown: "moveDownTemplate"
        case .stepLeft: "stepLeftTemplate"
        case .stepRight: "stepRightTemplate"
        case .stepUp: "stepUpTemplate"
        case .stepDown: "stepDownTemplate"
        case .maximize: "maximizeTemplate"
        case .center: "centerTemplate"
        case .switchDisplay: "nextDisplayTemplate"
        case .tidy: "tidyTemplate"
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let windowManager = WindowManager()
    private let hotKeys = HotKeys()
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let permissionItem = NSMenuItem(title: "Enable Permissions…", action: #selector(showPermissionGuide), keyEquivalent: "")
    private let permissionSeparator = NSMenuItem.separator()
    private let redDot = NSView()
    private var permissionTimer: Timer?
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private var actionItems: [WindowAction: NSMenuItem] = [:]
    private var shortcutChanges: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerHotKeys()
        buildMenu()
        // A change in Customize Shortcuts (or starting and finishing a recording there) re-registers
        // the hotkeys and updates the menu. Deferred a turn: @Published announces before it changes.
        shortcutChanges = Shortcuts.shared.$combos.map { _ in () }
            .merge(with: Shortcuts.shared.$recording.removeDuplicates().map { _ in () })
            .dropFirst(2)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.registerHotKeys(); self?.updateMenuShortcuts() }
        enableLaunchAtLoginOnFirstRun()
        refreshPermission()
        if !Permission.granted { PermissionGuide.shared.show() }
        // Notice the grant (or its removal) within a couple of seconds, menu open or not.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermission() }
        }
    }

    /// Without the permission: a red dot on the menu-bar icon, and Enable Permissions… atop the menu.
    private func refreshPermission() {
        let missing = !Permission.granted
        redDot.isHidden = !missing
        permissionItem.isHidden = !missing
        permissionSeparator.isHidden = !missing
    }

    /// Opening Mosaic again from Finder or Spotlight shows its menu.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusItem.button?.performClick(nil)
        return true
    }

    // MARK: Hotkeys

    /// Registers every action's current shortcut, or none while Customize Shortcuts is recording.
    private func registerHotKeys() {
        hotKeys.unregisterAll()
        let shortcuts = Shortcuts.shared
        guard !shortcuts.recording else { return }
        var unavailable: Set<WindowAction> = []
        for action in WindowAction.allCases {
            guard let combo = shortcuts.combo(for: action) else { continue }
            if !hotKeys.register(combo, action: { [weak self] in self?.windowManager.perform(action) }) {
                NSLog("Mosaic: another app holds the shortcut for %@", action.displayName)
                unavailable.insert(action)
            }
        }
        if shortcuts.unavailable != unavailable { shortcuts.unavailable = unavailable }
    }

    private func updateMenuShortcuts() {
        for (action, item) in actionItems {
            let combo = Shortcuts.shared.combo(for: action)
            item.keyEquivalent = combo?.keyEquivalent ?? ""
            item.keyEquivalentModifierMask = combo?.modifiers ?? []
        }
    }

    // MARK: Menu

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let icon = Self.image("StatusTemplate")
        icon?.size = NSSize(width: 24, height: 24)  // the art itself is 18 × 16 pt
        statusItem.button?.image = icon
        statusItem.button?.toolTip = "Mosaic"
        statusItem.menu = menu
        menu.delegate = self
        menu.autoenablesItems = false

        if let button = statusItem.button {
            redDot.wantsLayer = true
            redDot.layer?.backgroundColor = NSColor.systemRed.cgColor
            redDot.layer?.cornerRadius = 3.5
            redDot.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(redDot)
            NSLayoutConstraint.activate([
                redDot.widthAnchor.constraint(equalToConstant: 7),
                redDot.heightAnchor.constraint(equalToConstant: 7),
                redDot.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -1),
                redDot.topAnchor.constraint(equalTo: button.topAnchor, constant: 2),
            ])
        }

        permissionItem.target = self
        permissionItem.image = NSImage(systemSymbolName: "exclamationmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.white, .systemRed]))
        menu.addItem(permissionItem)
        menu.addItem(permissionSeparator)

        for action in WindowAction.allCases {
            if action.startsMenuGroup && !menu.items.isEmpty { menu.addItem(.separator()) }
            let item = NSMenuItem(title: action.displayName, action: #selector(performMenuAction), keyEquivalent: "")
            actionItems[action] = item
            item.representedObject = action.rawValue
            item.target = self
            item.image = Self.image(action.imageName)
            item.image?.size = NSSize(width: 18, height: 12)
            menu.addItem(item)
        }

        updateMenuShortcuts()

        menu.addItem(.separator())
        menu.addItem(withTitle: "Customize Shortcuts…", action: #selector(showShortcuts), keyEquivalent: "").target = self
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Mosaic", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(.separator())
        menu.addItem(versionItem())
    }

    func menuWillOpen(_ menu: NSMenu) {
        let oneScreen = NSScreen.screens.count < 2
        for item in menu.items where item.representedObject as? String == WindowAction.switchDisplay.rawValue {
            item.isEnabled = !oneScreen
        }
        refreshPermission()
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func performMenuAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = WindowAction(rawValue: raw) else { return }
        // Let the menu close and focus return to the window first.
        DispatchQueue.main.async { self.windowManager.perform(action) }
    }

    @objc private func showPermissionGuide() { PermissionGuide.shared.show() }

    @objc private func showShortcuts() { ShortcutsWindow.shared.show() }

    /// The foot of the menu: "Mosaic 2.1.0 · © 2026 Haiku Creations LLC", small and greyed.
    private func versionItem() -> NSMenuItem {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "dev"
        let copyright = (info["NSHumanReadableCopyright"] as? String)?
            .components(separatedBy: ".").first?.replacingOccurrences(of: "Copyright ", with: "") ?? "© Haiku Creations LLC"
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: "Mosaic \(version) · \(copyright)", attributes: [
            .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        item.isEnabled = false
        return item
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
