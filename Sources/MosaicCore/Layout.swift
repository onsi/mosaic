import CoreGraphics

/// Everything Mosaic does, one case per shortcut, in menu order.
public enum WindowAction: String, CaseIterable, Sendable {
    case moveLeft, moveRight, moveUp, moveDown, maximize, center, switchDisplay, tidy

    public var displayName: String {
        switch self {
        case .moveLeft: "Move Left"
        case .moveRight: "Move Right"
        case .moveUp: "Move Up"
        case .moveDown: "Move Down"
        case .maximize: "Maximize"
        case .center: "Center"
        case .switchDisplay: "Switch Display"
        case .tidy: "Tidy Into Grid"
        }
    }

    /// Where a separator goes before this item in the menu.
    public var startsMenuGroup: Bool {
        self == .moveLeft || self == .maximize || self == .switchDisplay || self == .tidy
    }
}

/// How close two normalized values must be to count as the same position or size.
public let layoutTolerance: CGFloat = 0.02

/// Screens at least this wide (usable width, in points) cycle through quarters too.
public let quarterWidthThreshold: CGFloat = 2560

extension CGFloat {
    func isClose(to other: CGFloat, tolerance: CGFloat = layoutTolerance) -> Bool {
        Swift.abs(self - other) < tolerance
    }
}

extension CGRect {
    public func isClose(to other: CGRect, tolerance: CGFloat = layoutTolerance) -> Bool {
        minX.isClose(to: other.minX, tolerance: tolerance) && maxX.isClose(to: other.maxX, tolerance: tolerance)
            && minY.isClose(to: other.minY, tolerance: tolerance) && maxY.isClose(to: other.maxY, tolerance: tolerance)
    }
}

/// The step after `current` in `steps`: the one after the last step `current` matches,
/// or the first step when it matches none (or only the last).
func cycle<T>(_ steps: [T], current: T, matches: (T, T) -> Bool) -> T {
    var next = 0
    for i in 0..<(steps.count - 1) where matches(steps[i], current) {
        next = i + 1
    }
    return steps[next]
}

func cycle(_ steps: [CGRect], current: CGRect) -> CGRect {
    cycle(steps, current: current) { $0.isClose(to: $1) }
}

func cycle(_ steps: [CGFloat], current: CGFloat) -> CGFloat {
    cycle(steps, current: current) { $0.isClose(to: $1) }
}

/// The geometry of each action, in *normalized* coordinates: (0, 0) is the top-left of the
/// screen's usable area and (1, 1) its bottom-right.
public enum Layout {
    /// The widths ⌃⌥⌘← and ⌃⌥⌘→ step through on a screen `screenWidth` points wide.
    public static func widthCycle(screenWidth: CGFloat) -> [CGFloat] {
        screenWidth >= quarterWidthThreshold ? wideWidthCycle : widthCycle
    }

    static let half: CGFloat = 1.0 / 2, third: CGFloat = 1.0 / 3, twoThirds: CGFloat = 2.0 / 3
    static let quarter: CGFloat = 1.0 / 4, threeQuarters: CGFloat = 3.0 / 4
    static let widthCycle: [CGFloat] = [half, third, twoThirds]
    static let wideWidthCycle: [CGFloat] = [half, third, quarter, threeQuarters, twoThirds]
    static let heightCycle: [CGFloat] = [half, third, 1, twoThirds]

    /// Where `action` sends a window now at `current`, on a screen whose usable area is
    /// `screenWidth` points wide. `previous` is where the window was before Mosaic last moved it,
    /// which maximize restores. Switch Display keeps the rect and changes the screen instead;
    /// Tidy arranges many windows at once (see `Tidy`), so for one window it changes nothing.
    public static func target(
        for action: WindowAction, current: CGRect, previous: CGRect? = nil, screenWidth: CGFloat = 0
    ) -> CGRect {
        switch action {
        case .moveLeft:
            let steps = widthCycle(screenWidth: screenWidth).map { CGRect(x: 0, y: 0, width: $0, height: 1) }
            return cycle(steps, current: current)
        case .moveRight:
            let steps = widthCycle(screenWidth: screenWidth).map { CGRect(x: 1 - $0, y: 0, width: $0, height: 1) }
            return cycle(steps, current: current)
        case .moveUp:
            return moveUp(current)
        case .moveDown:
            return moveDown(current)
        case .maximize:
            let full = CGRect(x: 0, y: 0, width: 1, height: 1)
            if full.isClose(to: current), let previous { return previous }
            return full
        case .center:
            let steps = [
                CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8),
                CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
                CGRect(x: 1.0 / 3, y: 1.0 / 3, width: 1.0 / 3, height: 1.0 / 3),
            ]
            return cycle(steps, current: current)
        case .switchDisplay, .tidy:
            return current
        }
    }

    /// Up keeps the window's columns. At the top it cycles the height; a third-height window
    /// climbs a third at a time; anything else jumps to the top.
    static func moveUp(_ current: CGRect) -> CGRect {
        var y = current.minY
        var height = current.height
        if y <= layoutTolerance {
            y = 0
            height = cycle(heightCycle, current: height)
        } else if height.isClose(to: 1.0 / 3) {
            y = cycle([1.0 / 3, 0], current: y)
        } else {
            y = 0
        }
        return CGRect(x: current.minX, y: y, width: current.width, height: height)
    }

    /// Down mirrors Up from the bottom edge.
    static func moveDown(_ current: CGRect) -> CGRect {
        var y = current.minY
        var height = current.height
        if (1 - current.maxY).isClose(to: 0) {
            height = cycle(heightCycle, current: height)
            y = 1 - height
        } else if height.isClose(to: 1.0 / 3) {
            y = cycle([1.0 / 3, 1 - height], current: y)
        } else {
            y = 1 - height
        }
        return CGRect(x: current.minX, y: y, width: current.width, height: height)
    }
}
