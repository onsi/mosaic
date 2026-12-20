import AppKit
import MosaicCore

/// Carries out each action on real windows.
@MainActor
final class WindowManager {
    /// Each window's rect (normalized) before Mosaic last moved it, for maximize to restore.
    private var previousRects: [WindowKey: CGRect] = [:]
    /// The last step of the tidy → fill → undo cycle on each screen, for the next press of
    /// ⌃⌥⌘T there to step on from. Each screen keeps its own cycle.
    private var lastTidies: [TidyRecord] = []

    private struct TidyRecord {
        /// Which step this is, so the delayed follow-ups to one press never act on a later one.
        let id = UUID()
        /// The usable area of the screen it tidied.
        let screen: CGRect
        let step: Step
        /// The random seed the cycle's tidy and fill share: each fresh cycle rolls a new one,
        /// so tidying the same windows again can give a different, equally good arrangement.
        let seed: UInt64
        var windows: [TidiedWindow]
    }

    /// Where a screen is in its cycle.
    private enum Step { case tidy, fill }

    private struct TidiedWindow {
        let window: AXWindow
        let from: CGRect
        /// The frame Mosaic asked for, and the frames the window actually took. Apps often round
        /// what they're given (Terminal to whole character cells, others to a minimum size), or
        /// settle a moment later, so the request alone can't tell "untouched" from "moved".
        var settled: [CGRect]
    }

    /// How far a tidied window may be from a frame it took and still count as untouched.
    private static let untouchedTolerance: CGFloat = 4

    func perform(_ action: WindowAction) {
        AXWindow.beginOperation()
        if action == .tidy { return arrangeScreen() }
        lastTidies = []

        let window: AXWindow
        switch AXWindow.focused() {
        case .success(let w): window = w
        case .failure(.notAllowed(let bundleID)):
            if let bundleID { Permission.explain(refusedApps: [bundleID]) }
            return
        case .failure(.noWindow):
            return
        }
        guard let frame = window.movableFrame else { return }

        let screens = Self.screens()
        guard let index = ScreenGeometry.indexOfScreen(holding: frame, in: screens) else { return }
        let screen = screens[index]
        let current = screen.normalize(frame)
        let key = WindowKey(element: window.element)

        var target = Layout.target(for: action, current: current, previous: previousRects[key],
                                   screenWidth: screen.visibleFrame.width, screenHeight: screen.visibleFrame.height)
        var destination = action == .switchDisplay ? screens[(index + 1) % screens.count] : screen
        if Layout.isAgainstEdge(current, for: action, screenWidth: screen.visibleFrame.width, screenHeight: screen.visibleFrame.height),
           let beside = ScreenGeometry.indexOfScreen(beside: index, toward: action, window: frame, in: screens) {
            destination = screens[beside]
            target = Layout.entering(current, toward: action, screenWidth: destination.visibleFrame.width,
                                     screenHeight: destination.visibleFrame.height)
        }

        window.setFrame(destination.denormalize(target), within: destination.visibleFrame)
        previousRects[key] = current
    }

    // MARK: Tidy

    /// ⌃⌥⌘T cycles the focused window's screen through tidy, fill, and back to where the windows
    /// were (skipping fill when the tidy already covers the screen, and tidy when nothing overlaps).
    /// Each press steps the cycle on as long as no window has moved since: an untouched
    /// tidy becomes a fill, an untouched fill is undone. A window moved in between starts the
    /// cycle afresh at tidy.
    private func arrangeScreen() {
        let frontmost: AXWindow
        switch AXWindow.focused() {
        case .success(let w): frontmost = w
        case .failure(.notAllowed(let bundleID?)):
            Permission.explain(refusedApps: [bundleID])
            return
        case .failure:
            return
        }
        guard let frontFrame = frontmost.frame else { return }
        let screens = Self.screens()
        guard let index = ScreenGeometry.indexOfScreen(holding: frontFrame, in: screens) else { return }
        let screen = screens[index]
        let screenArea = screen.visibleFrame

        if let last = takeUntouched(on: screenArea) {
            switch last.step {
            case .tidy:
                // Fill from where the tidy left them (and where any window that resisted its size
                // ended up), but undo goes back to before the tidy. A tidy that already covers the
                // screen, or one the fill wouldn't change, has no fill step: this press undoes.
                let windows = last.windows.map(\.window)
                let current = last.windows.map { $0.window.frame ?? $0.settled[0] }
                if Fill.covers(current, screenArea) { return undo(last) }
                let targets = Fill.arrange(current, in: screenArea, options: Self.fillOptions(seed: last.seed))
                if zip(targets, current).allSatisfy({ $0.isClose(to: $1, tolerance: Self.untouchedTolerance) }) { return undo(last) }
                place(.fill, windows: windows, from: last.windows.map(\.from),
                      targets: targets, seed: last.seed, on: screenArea)
            case .fill:
                undo(last)
            }
            return
        }

        let (found, notAllowed) = Self.visibleWindows(on: screen, screens: screens)
        guard !found.isEmpty else { return Permission.explain(refusedApps: notAllowed) }

        // One snapshot of the frames, already checked as sane, is what the layout and the undo use.
        let windows = found.map(\.window), frames = found.map(\.frame)
        let seed = UInt64.random(in: .min ... .max)
        let targets = Tidy.arrange(frames, in: screenArea, options: Self.tidyOptions(seed: seed))
        if zip(targets, frames).allSatisfy({ $0.isClose(to: $1, tolerance: 1) }) {
            // Nothing overlaps, so a tidy would move nothing: fill straight away instead (the next
            // press undoes), unless the windows already fill the screen too.
            let filled = Fill.arrange(frames, in: screenArea, options: Self.fillOptions(seed: seed))
            if !zip(filled, frames).allSatisfy({ $0.isClose(to: $1, tolerance: Self.untouchedTolerance) }) {
                place(.fill, windows: windows, from: frames, targets: filled, seed: seed, on: screenArea)
            }
        } else {
            place(.tidy, windows: windows, from: frames, targets: targets, seed: seed, on: screenArea)
        }
        Permission.explain(refusedApps: notAllowed)
    }

    /// Moves `windows` to `targets` and records it as the screen's last step, for the next press
    /// to step on from. `from` is where each window was before the cycle began.
    private func place(_ step: Step, windows: [AXWindow], from: [CGRect], targets: [CGRect], seed: UInt64, on screenArea: CGRect) {
        let tidied = (0..<windows.count).map { i in
            windows[i].setFrame(targets[i], within: screenArea)
            return TidiedWindow(window: windows[i], from: from[i], settled: [targets[i]] + [windows[i].frame].compactMap { $0 })
        }
        let record = TidyRecord(screen: screenArea, step: step, seed: seed, windows: tidied)
        lastTidies.removeAll { $0.screen == screenArea }
        lastTidies.append(record)
        // A moment later, windows that refused their size get the others re-planned around them.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.replanAroundStubbornWindows(record.id, windows: windows, targets: targets)
        }
        // Some apps finish resizing a moment later: note where they settle, after the re-plan
        // and again once that has settled too.
        for delay in [0.5, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.noteSettledFrames(record.id) }
        }
    }

    /// Adds where each window of step `id` is now to the frames it counts as untouched at, if
    /// that step is still the screen's latest.
    private func noteSettledFrames(_ id: UUID) {
        guard let r = lastTidies.firstIndex(where: { $0.id == id }) else { return }  // superseded
        AXWindow.beginOperation()
        for i in lastTidies[r].windows.indices {
            if let frame = lastTidies[r].windows[i].window.frame { lastTidies[r].windows[i].settled.append(frame) }
        }
    }

    /// Some windows refuse the size they're given (a minimum or fixed size, or a terminal that
    /// keeps to whole character cells), which only shows once they've been placed. A window whose
    /// size ended up more than `stubbornTolerance` from its target is locked at the frame it
    /// took, and, if that left a substantial gap or overlap, the others are arranged again around
    /// it, once. Rounding by a few points never triggers this, so there's no repaint for nothing.
    private func replanAroundStubbornWindows(_ id: UUID, windows: [AXWindow], targets: [CGRect]) {
        guard let r = lastTidies.firstIndex(where: { $0.id == id }) else { return }  // superseded
        let step = lastTidies[r].step, screen = lastTidies[r].screen, seed = lastTidies[r].seed
        AXWindow.beginOperation()
        let actual = windows.indices.map { windows[$0].frame ?? targets[$0] }
        let stubborn = Set(windows.indices.filter {
            abs(actual[$0].width - targets[$0].width) > Self.stubbornTolerance
                || abs(actual[$0].height - targets[$0].height) > Self.stubbornTolerance
        })
        guard !stubborn.isEmpty else { return }
        let off = Tidy.overlapArea(actual) + (step == .fill ? Fill.uncoveredArea(actual, in: screen) : 0)
        guard off > Self.substantialFraction * screen.width * screen.height else { return }

        let replanned: [CGRect]
        if step == .fill {
            var options = Self.fillOptions(seed: seed)
            options.locked = stubborn
            replanned = Fill.arrange(actual, in: screen, options: options)
        } else {
            var options = Self.tidyOptions(seed: seed)
            options.locked = stubborn
            replanned = Tidy.arrange(actual, in: screen, options: options)
        }
        for i in windows.indices {
            if !stubborn.contains(i) && !replanned[i].isClose(to: actual[i], tolerance: 2) {
                windows[i].setFrame(replanned[i], within: screen)
                lastTidies[r].windows[i].settled += [replanned[i]] + [windows[i].frame].compactMap { $0 }
            }
            lastTidies[r].windows[i].settled.append(actual[i])
        }
    }

    private static func tidyOptions(seed: UInt64) -> Tidy.Options {
        var options = Tidy.Options()
        options.seed = seed
        return options
    }

    private static func fillOptions(seed: UInt64) -> Fill.Options {
        var options = Fill.Options()
        options.tidy.seed = seed
        return options
    }

    /// A window this far (in points) from the size it was asked for is refusing it.
    private static let stubbornTolerance: CGFloat = 8
    /// Gaps or overlap worth re-planning for: this fraction of the screen.
    private static let substantialFraction: CGFloat = 0.01

    /// Takes the last step recorded on the screen with usable area `screen`, if none of its
    /// windows has moved since. Either way that step can't be stepped on from again.
    private func takeUntouched(on screen: CGRect) -> TidyRecord? {
        guard let r = lastTidies.firstIndex(where: { $0.screen == screen }) else { return nil }
        let last = lastTidies.remove(at: r)
        let untouched = last.windows.allSatisfy { entry in
            guard let now = entry.window.frame else { return false }
            return entry.settled.contains { now.isClose(to: $0, tolerance: Self.untouchedTolerance) }
        }
        return untouched ? last : nil
    }

    /// Puts every window of `record` back where it was before the cycle began.
    private func undo(_ record: TidyRecord) {
        let screens = Self.screens()
        for entry in record.windows {
            let screen = ScreenGeometry.indexOfScreen(holding: entry.from, in: screens).map { screens[$0] }
            entry.window.setFrame(entry.from, within: screen?.visibleFrame ?? entry.from)
        }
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

    /// Every screen's usable area and full frame in Accessibility coordinates, in NSScreen order.
    static func screens() -> [ScreenGeometry] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.map {
            ScreenGeometry.fromAppKit(visibleFrame: $0.visibleFrame, frame: $0.frame, primaryScreenHeight: primaryHeight)
        }
    }
}
