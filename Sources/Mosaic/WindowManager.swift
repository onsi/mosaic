import AppKit
import MosaicCore

/// Carries out each action on real windows.
@MainActor
final class WindowManager {
    /// Each window's rect (normalized) before Mosaic last moved it, for maximize to restore.
    private var previousRects: [WindowKey: CGRect] = [:]
    /// The last tidy, for a second ⌃⌥⌘T to undo.
    private var lastTidy: [(window: AXWindow, from: CGRect, to: CGRect)] = []

    func perform(_ action: WindowAction) {
        if action == .tidy { return tidy() }
        lastTidy = []

        let window: AXWindow
        switch AXWindow.focused() {
        case .success(let w): window = w
        case .failure(.notAllowed(let bundleID)):
            if let bundleID { Permission.explain(refusedApps: [bundleID]) } else { NSSound.beep() }
            return
        case .failure(.noWindow):
            NSSound.beep()
            return
        }
        guard let frame = window.movableFrame else { return }

        let screens = Self.screens()
        guard let index = ScreenGeometry.indexOfScreen(holding: frame, in: screens) else { return }
        let screen = screens[index]
        let current = screen.normalize(frame)
        let key = WindowKey(element: window.element)

        let target = Layout.target(for: action, current: current, previous: previousRects[key],
                                   screenWidth: screen.visibleFrame.width)
        let destination = action == .switchDisplay ? screens[(index + 1) % screens.count] : screen

        window.setFrame(destination.denormalize(target), within: destination.visibleFrame)
        previousRects[key] = current
    }

    // MARK: Tidy

    private func tidy() {
        if undoLastTidy() { return }

        let frontmost: AXWindow
        switch AXWindow.focused() {
        case .success(let w): frontmost = w
        case .failure(.notAllowed(let bundleID?)):
            Permission.explain(refusedApps: [bundleID])
            return
        case .failure:
            NSSound.beep()
            return
        }
        guard let frontFrame = frontmost.frame else { return }
        let screens = Self.screens()
        guard let index = ScreenGeometry.indexOfScreen(holding: frontFrame, in: screens) else { return }
        let screen = screens[index]

        let (found, notAllowed) = Self.visibleWindows(on: screen, screens: screens)
        guard !found.isEmpty else { return Permission.explain(refusedApps: notAllowed) }

        // One snapshot of the frames, already checked as sane, is what the layout and the undo use.
        let windows = found.map(\.window), frames = found.map(\.frame)
        let targets = Tidy.layout(frames.map(screen.normalize)).map(screen.denormalize)
        for (window, target) in zip(windows, targets) {
            window.setFrame(target, within: screen.visibleFrame)
        }
        lastTidy = (0..<windows.count).map { (windows[$0], frames[$0], targets[$0]) }
        Permission.explain(refusedApps: notAllowed)
    }

    /// Puts the last tidy's windows back, if none of them has moved since. Returns whether it did.
    private func undoLastTidy() -> Bool {
        defer { lastTidy = [] }
        guard !lastTidy.isEmpty else { return false }
        let untouched = lastTidy.allSatisfy { entry in
            guard let now = entry.window.frame else { return false }
            return now.isClose(to: entry.to, tolerance: 2)
        }
        guard untouched else { return false }
        let screens = Self.screens()
        for entry in lastTidy {
            let screen = ScreenGeometry.indexOfScreen(holding: entry.from, in: screens).map { screens[$0] }
            entry.window.setFrame(entry.from, within: screen?.visibleFrame ?? entry.from)
        }
        return true
    }

    /// The frontmost movable windows (at most `Tidy.maxWindows`) mostly on `screen`, front to
    /// back, with their frames, and the bundle IDs (at most `Tidy.maxWindows`) of apps with
    /// windows there that Mosaic may not control yet.
    /// An app with more windows than this has only its first ones considered, so one app with
    /// thousands of windows can't stall Mosaic.
    private static let maxWindowsAskedPerApp = 50

    private static func visibleWindows(on screen: ScreenGeometry, screens: [ScreenGeometry])
        -> ([(window: AXWindow, frame: CGRect)], [String]) {
        // The window server lists on-screen windows front to back; Accessibility can move them.
        // Match the two by owner and frame. Each app is asked once for its window list, and each
        // window's details are asked only when needed and only once.
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var windowsByPID: [pid_t: [AXWindow]] = [:]
        var movableFrames: [WindowKey: CGRect?] = [:]  // asked lazily, once per window
        var notAllowed: [String] = []
        var result: [(window: AXWindow, frame: CGRect)] = []
        var taken = Set<WindowKey>()

        for entry in info {
            guard result.count < Tidy.maxWindows,
                  entry[kCGWindowLayer as String] as? Int == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  ScreenGeometry.indexOfScreen(holding: bounds, in: screens).map({ screens[$0] }) == screen
            else { continue }

            if windowsByPID[pid] == nil {
                windowsByPID[pid] = []
                guard let app = NSRunningApplication(processIdentifier: pid) else { continue }
                switch AXWindow.windows(of: app) {
                case .success(let list):
                    windowsByPID[pid] = Array(list.prefix(maxWindowsAskedPerApp))
                case .failure(.notAllowed(let bundleID?)):
                    if notAllowed.count < Tidy.maxWindows, !notAllowed.contains(bundleID) {
                        notAllowed.append(bundleID)
                    }
                case .failure: break
                }
            }
            for window in windowsByPID[pid] ?? [] {
                let key = WindowKey(element: window.element)
                guard !taken.contains(key) else { continue }
                if movableFrames[key] == nil { movableFrames[key] = .some(window.movableFrame) }
                guard let frame = movableFrames[key] ?? nil, frame.isClose(to: bounds, tolerance: 1) else { continue }
                taken.insert(key)
                result.append((window, frame))
                break
            }
        }
        return (result, notAllowed)
    }

    // MARK: Screens

    /// Every screen's usable area in Accessibility coordinates, in NSScreen order.
    static func screens() -> [ScreenGeometry] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.map {
            ScreenGeometry.fromAppKit(visibleFrame: $0.visibleFrame, primaryScreenHeight: primaryHeight)
        }
    }
}
