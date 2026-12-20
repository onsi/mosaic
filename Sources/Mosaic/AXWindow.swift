import AppKit
import ApplicationServices

/// Another app's window, reached through the Accessibility API. Used only from the main thread.
@MainActor
struct AXWindow {
    let element: AXUIElement
    let pid: pid_t

    /// Why a window couldn't be reached.
    enum Failure: Error {
        /// macOS refused: Mosaic isn't allowed to control this app (yet).
        case notAllowed(bundleID: String?)
        /// The app has no focused window, or didn't answer.
        case noWindow
    }

    /// The longest Mosaic waits on another app's answer. The system default is about six
    /// seconds, long enough for one hung app to freeze Mosaic's menu and shortcuts.
    static let messagingTimeout: Float = 1

    /// Apps that didn't answer in time during the current operation. One press can make dozens
    /// of calls to an app; without this, a hung app would cost the timeout on every one of them
    /// (a minute or more, all on the main thread). Once an app fails to answer, every further
    /// call to it in the same operation fails at once. `beginOperation` clears the list.
    private static var unresponsive: Set<pid_t> = []

    /// Starts an operation (a press, or a delayed follow-up to one): every app gets a fresh chance.
    static func beginOperation() { unresponsive = [] }

    /// Runs one Accessibility call to `pid`, unless that app already failed to answer in this
    /// operation, and notes it if this call times out.
    private static func call(_ pid: pid_t, _ body: () -> AXError) -> AXError {
        guard !unresponsive.contains(pid) else { return .cannotComplete }
        let error = body()
        if error == .cannotComplete { unresponsive.insert(pid) }
        return error
    }

    /// The focused window of the frontmost app. Mosaic's own windows don't count: asking itself
    /// over Accessibility from its own main thread would only wait out the timeout.
    static func focused() -> Result<AXWindow, Failure> {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return .failure(.noWindow) }
        let axApp = application(app.processIdentifier)
        var value: CFTypeRef?
        let error = call(app.processIdentifier) { AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &value) }
        if error == .apiDisabled { return .failure(.notAllowed(bundleID: app.bundleIdentifier)) }
        guard error == .success, let window = element(value, ownedBy: app.processIdentifier) else {
            return .failure(.noWindow)
        }
        return .success(window)
    }

    /// Every window of `app`, or a failure when Mosaic may not control it. Anything in the list
    /// that isn't an element of that same app is dropped: the list comes from the app itself.
    static func windows(of app: NSRunningApplication) -> Result<[AXWindow], Failure> {
        let axApp = application(app.processIdentifier)
        var value: CFTypeRef?
        let error = call(app.processIdentifier) { AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) }
        if error == .apiDisabled { return .failure(.notAllowed(bundleID: app.bundleIdentifier)) }
        guard error == .success, let value, CFGetTypeID(value) == CFArrayGetTypeID() else {
            return .failure(.noWindow)
        }
        let list = (value as! CFArray) as [AnyObject]
        return .success(list.compactMap { element($0, ownedBy: app.processIdentifier) })
    }

    private static func application(_ pid: pid_t) -> AXUIElement {
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, messagingTimeout)
        return axApp
    }

    /// `value` as a window of process `pid`, or nil when it is anything else.
    private static func element(_ value: CFTypeRef?, ownedBy pid: pid_t) -> AXWindow? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return nil }
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return AXWindow(element: element, pid: pid)
    }

    // MARK: Attributes

    /// The window's frame, or nil when the app doesn't report a sane one: every coordinate
    /// finite, the size positive, nothing beyond ±1,000,000 points.
    var frame: CGRect? {
        guard let origin = point(kAXPositionAttribute), let size = size(kAXSizeAttribute) else { return nil }
        let rect = CGRect(origin: origin, size: size)
        let limit: CGFloat = 1_000_000
        guard [rect.minX, rect.minY, rect.width, rect.height].allSatisfy({ $0.isFinite && abs($0) < limit }),
              rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    /// The window's frame if Mosaic may move it, else nil. Only standard windows are moved: never
    /// sheets, system dialogs, minimized or full-screen windows, nor anything whose role the app
    /// won't say or whose position it won't let us set. (Most windows have no full-screen
    /// attribute at all, so a missing state means "no".)
    var movableFrame: CGRect? {
        guard string(kAXRoleAttribute) == kAXWindowRole,
              string(kAXSubroleAttribute) != kAXSystemDialogSubrole,
              bool(kAXMinimizedAttribute) != true, bool("AXFullScreen") != true,
              isSettable(kAXPositionAttribute) else { return nil }
        return frame
    }

    private func isSettable(_ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        return Self.call(pid) { AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) } == .success
            && settable.boolValue
    }

    /// Moves and resizes the window. The order matters: growing a window in place before moving
    /// it can push it off the screen edge, where the app clamps it, so when the new size would
    /// overflow from the current origin we move first. Onto another display (`crossingDisplays`)
    /// the app clamps to the display the window is on, so it is sized, moved, then sized again: the
    /// first size keeps a shrinking window inside the new display, the second lets a growing one
    /// reach its size now that it is no longer clamped to the old display.
    func setFrame(_ target: CGRect, within screen: CGRect, crossingDisplays: Bool = false) {
        if crossingDisplays {
            set(kAXSizeAttribute, target.size, .cgSize)
            set(kAXPositionAttribute, target.origin, .cgPoint)
            set(kAXSizeAttribute, target.size, .cgSize)
            return
        }
        let current = frame ?? target
        let overflows = current.minX + target.width > screen.maxX || current.minY + target.height > screen.maxY
        if overflows {
            set(kAXPositionAttribute, target.origin, .cgPoint)
            set(kAXSizeAttribute, target.size, .cgSize)
        } else {
            set(kAXSizeAttribute, target.size, .cgSize)
            set(kAXPositionAttribute, target.origin, .cgPoint)
        }
    }

    // MARK: Plumbing

    private func point(_ attribute: String) -> CGPoint? {
        var point = CGPoint.zero
        return axValue(attribute, .cgPoint, &point) ? point : nil
    }

    private func size(_ attribute: String) -> CGSize? {
        var size = CGSize.zero
        return axValue(attribute, .cgSize, &size) ? size : nil
    }

    private func axValue(_ attribute: String, _ type: AXValueType, _ out: UnsafeMutableRawPointer) -> Bool {
        var raw: CFTypeRef?
        guard Self.call(pid, { AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) }) == .success,
              let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return false }
        let value = raw as! AXValue
        return AXValueGetType(value) == type && AXValueGetValue(value, type, out)
    }

    private func set(_ attribute: String, _ value: CGPoint, _ type: AXValueType) {
        var value = value
        set(attribute, AXValueCreate(type, &value))
    }

    private func set(_ attribute: String, _ value: CGSize, _ type: AXValueType) {
        var value = value
        set(attribute, AXValueCreate(type, &value))
    }

    private func set(_ attribute: String, _ value: AXValue?) {
        guard let value else { return }
        _ = Self.call(pid) { AXUIElementSetAttributeValue(element, attribute as CFString, value) }
    }

    private func string(_ attribute: String) -> String? {
        var raw: CFTypeRef?
        guard Self.call(pid, { AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) }) == .success else { return nil }
        return raw as? String
    }

    private func bool(_ attribute: String) -> Bool? {
        var raw: CFTypeRef?
        guard Self.call(pid, { AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) }) == .success else { return nil }
        return (raw as? NSNumber)?.boolValue
    }
}

/// An AXUIElement usable as a dictionary key: two references to one window compare equal.
struct WindowKey: Hashable {
    let element: AXUIElement
    static func == (a: WindowKey, b: WindowKey) -> Bool { CFEqual(a.element, b.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
}
