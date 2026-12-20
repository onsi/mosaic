import CoreGraphics

/// Everything Mosaic does, one case per shortcut, in menu order.
public enum WindowAction: String, CaseIterable, Sendable {
    case moveLeft, moveRight, moveUp, moveDown, stepLeft, stepRight, stepUp, stepDown, maximize, center, switchDisplay, tidy

    public var displayName: String {
        switch self {
        case .moveLeft: "Move Left"
        case .moveRight: "Move Right"
        case .moveUp: "Move Up"
        case .moveDown: "Move Down"
        case .stepLeft: "Step Left"
        case .stepRight: "Step Right"
        case .stepUp: "Step Up"
        case .stepDown: "Step Down"
        case .maximize: "Maximize"
        case .center: "Center"
        case .switchDisplay: "Switch Display"
        case .tidy: "Tidy"
        }
    }

    /// Where a separator goes before this item in the menu.
    public var startsMenuGroup: Bool {
        self == .moveLeft || self == .stepLeft || self == .maximize || self == .switchDisplay || self == .tidy
    }

    /// The same action with the axes swapped, for a portrait screen: there Up and Down do what
    /// Left and Right do on a landscape one, and the other way round.
    var transposed: WindowAction? {
        switch self {
        case .moveLeft: .moveUp
        case .moveUp: .moveLeft
        case .moveRight: .moveDown
        case .moveDown: .moveRight
        case .stepLeft: .stepUp
        case .stepUp: .stepLeft
        case .stepRight: .stepDown
        case .stepDown: .stepRight
        case .maximize, .center, .switchDisplay, .tidy: nil
        }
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
    /// The rect mirrored across the diagonal: x and y swapped, and width and height.
    var transposed: CGRect { CGRect(x: minY, y: minX, width: height, height: width) }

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

    /// The sizes ⌃⌥⌘C steps through, as a fraction of the screen in both directions: on a wide
    /// screen they sit on the quarter grid (¾ and ½) before the shared ⅓.
    public static func centerCycle(screenWidth: CGFloat) -> [CGFloat] {
        screenWidth >= quarterWidthThreshold ? [threeQuarters, half, third] : [0.8, 0.6, third]
    }

    static let half: CGFloat = 1.0 / 2, third: CGFloat = 1.0 / 3, twoThirds: CGFloat = 2.0 / 3
    static let quarter: CGFloat = 1.0 / 4, threeQuarters: CGFloat = 3.0 / 4
    static let widthCycle: [CGFloat] = [half, third, twoThirds]
    static let wideWidthCycle: [CGFloat] = [half, third, quarter, threeQuarters, twoThirds]
    static let heightCycle: [CGFloat] = [half, third, 1, twoThirds]

    /// Where `action` sends a window now at `current`, on a screen whose usable area is
    /// `screenWidth` by `screenHeight` points. `previous` is where the window was before Mosaic
    /// last moved it, which maximize restores. Switch Display keeps the rect and changes the
    /// screen instead; Tidy arranges many windows at once (see `Tidy`), so for one window it
    /// changes nothing.
    ///
    /// On a landscape screen Left and Right snap to that edge and cycle widths (with quarters on
    /// a wide screen), Up and Down snap to that edge and cycle heights, and the Step actions
    /// (⇧) move a window along its grid. A portrait screen swaps the two axes.
    public static func target(
        for action: WindowAction, current: CGRect, previous: CGRect? = nil,
        screenWidth: CGFloat = 0, screenHeight: CGFloat = 0
    ) -> CGRect {
        if screenHeight > screenWidth, let swapped = action.transposed {
            return target(for: swapped, current: current.transposed,
                          screenWidth: screenHeight, screenHeight: screenWidth).transposed
        }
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
        case .stepLeft, .stepRight:
            let quarters = screenWidth >= quarterWidthThreshold
            return step(current, by: action == .stepLeft ? -1 : 1, grids: columnGrids, snapQuarters: quarters)
        case .stepUp, .stepDown:
            return step(current.transposed, by: action == .stepUp ? -1 : 1, grids: rowGrids, snapQuarters: false).transposed
        case .maximize:
            let full = CGRect(x: 0, y: 0, width: 1, height: 1)
            if full.isClose(to: current), let previous { return previous }
            return full
        case .center:
            let steps = centerCycle(screenWidth: screenWidth).map { size in
                CGRect(x: (1 - size) / 2, y: (1 - size) / 2, width: size, height: size)
            }
            return cycle(steps, current: current)
        case .switchDisplay, .tidy:
            return current
        }
    }

    /// Where `action` puts the window at `frame` (Accessibility coordinates), which sits on
    /// `screens[screenIndex]` at the normalized rect `current`: the screen it ends on and its
    /// normalized rect there. A step the screen's edge stops goes on to the screen beside it,
    /// sized for that screen; Switch Display goes to the next screen; anything else stays.
    public static func placement(
        for action: WindowAction, window frame: CGRect, current: CGRect, previous: CGRect?,
        screenIndex: Int, screens: [ScreenGeometry]
    ) -> (screen: Int, rect: CGRect) {
        let size = screens[screenIndex].visibleFrame.size
        if isAgainstEdge(current, for: action, screenWidth: size.width, screenHeight: size.height),
           let beside = ScreenGeometry.indexOfScreen(beside: screenIndex, toward: action, window: frame, in: screens) {
            let entered = screens[beside].visibleFrame.size
            return (beside, entering(current, toward: action, screenWidth: entered.width, screenHeight: entered.height))
        }
        let rect = target(for: action, current: current, previous: previous,
                          screenWidth: size.width, screenHeight: size.height)
        return (action == .switchDisplay ? (screenIndex + 1) % screens.count : screenIndex, rect)
    }

    /// Whether `action`, a step, finds `current` on its grid and already touching the edge it
    /// steps toward, so that `target` leaves it where it is. A window off the grid is not: it
    /// snaps first.
    public static func isAgainstEdge(
        _ current: CGRect, for action: WindowAction, screenWidth: CGFloat, screenHeight: CGFloat
    ) -> Bool {
        switch action {
        case .stepLeft, .stepRight, .stepUp, .stepDown:
            target(for: action, current: current, screenWidth: screenWidth, screenHeight: screenHeight) == current
        default:
            false
        }
    }

    /// Where a window now at `current` lands when `action`, a step, carries it onto a display whose
    /// usable area is `screenWidth` by `screenHeight` points: against the edge it enters by, keeping
    /// its size and its place across the other axis. Its size along the step snaps to that display's
    /// grid when it isn't on it (a ¼-wide window onto a display without quarters becomes ⅓).
    public static func entering(
        _ current: CGRect, toward action: WindowAction, screenWidth: CGFloat, screenHeight: CGFloat
    ) -> CGRect {
        if screenHeight > screenWidth, let swapped = action.transposed {
            return entering(current.transposed, toward: swapped,
                            screenWidth: screenHeight, screenHeight: screenWidth).transposed
        }
        switch action {
        case .stepLeft, .stepRight:
            return enter(current, atFarSide: action == .stepLeft, grids: columnGrids,
                         snapQuarters: screenWidth >= quarterWidthThreshold)
        case .stepUp, .stepDown:
            return enter(current.transposed, atFarSide: action == .stepUp, grids: rowGrids, snapQuarters: false).transposed
        default:
            return current
        }
    }

    /// `current` snapped to a grid width, pinned to the left edge, or the right with `atFarSide`.
    private static func enter(_ current: CGRect, atFarSide: Bool, grids: [Grid], snapQuarters: Bool) -> CGRect {
        let snapped = snapToGrid(current, grids: grids, quarters: snapQuarters)
        return CGRect(x: atFarSide ? 1 - snapped.width : 0, y: snapped.minY, width: snapped.width, height: snapped.height)
    }

    /// A grid a window can step along: the column (or row) it steps by, and the sizes that sit on it.
    typealias Grid = (column: CGFloat, widths: [CGFloat])

    /// Across the long axis a window steps by thirds (when ⅓ or ⅔ wide) or by quarters (when ¼,
    /// ½ or ¾ wide); along the short axis, by thirds only.
    static let columnGrids: [Grid] = [(third, [third, twoThirds]), (quarter, [quarter, half, threeQuarters])]
    static let rowGrids: [Grid] = [(third, [third, twoThirds])]

    /// The window one column further left (`direction` -1) or right (+1), keeping its width and
    /// its rows, so three thirds (or four quarters) can be set side by side. Against that edge it
    /// stays put. A window whose width or left edge isn't on one of `grids` is snapped onto the
    /// nearest grid width and column instead, keeping its rows, and the next press steps it.
    /// `snapQuarters` lets that snap choose ¼, ½ and ¾ widths (on a wide screen); without it a
    /// window snaps to ⅓, ½ or ⅔, the widths Left and Right cycle through there.
    static func step(_ current: CGRect, by direction: CGFloat, grids: [Grid], snapQuarters: Bool) -> CGRect {
        guard let (column, width) = gridColumns(current, grids: grids) else {
            return snapToGrid(current, grids: grids, quarters: snapQuarters)
        }
        let x = (current.minX / column).rounded() * column
        let atEdge = direction < 0 ? x.isClose(to: 0) : (x + width).isClose(to: 1)
        guard !atEdge else { return current }
        let stepped = min(max(x + direction * column, 0), 1 - width)
        return CGRect(x: stepped, y: current.minY, width: width, height: current.height)
    }

    /// `current` at the grid width nearest its own, at the column nearest its left edge.
    static func snapToGrid(_ current: CGRect, grids: [Grid], quarters: Bool) -> CGRect {
        let choices = grids.flatMap { grid in grid.widths.map { (column: grid.column, width: $0) } }
            .filter { quarters || $0.column == third || $0.width.isClose(to: half) }
        // Nearest width; a tie (½ between ⅓ and ⅔) goes to the smaller, so a snap never grows a window more than it shrinks one.
        func distance(_ w: CGFloat) -> CGFloat { abs(w - current.width) }
        guard let nearest = choices.min(by: {
            distance($0.width).isClose(to: distance($1.width), tolerance: 1e-6) ? $0.width < $1.width : distance($0.width) < distance($1.width)
        }) else { return current }
        let x = min(max((current.minX / nearest.column).rounded() * nearest.column, 0), 1 - nearest.width)
        return CGRect(x: x, y: current.minY, width: nearest.width, height: current.height)
    }

    /// The column a window steps by on the first of `grids` its width sits on, and its exact
    /// width. Nil when its width, or its left edge, isn't on any of them.
    static func gridColumns(_ rect: CGRect, grids: [Grid] = columnGrids) -> (column: CGFloat, width: CGFloat)? {
        for grid in grids {
            guard let width = grid.widths.first(where: { $0.isClose(to: rect.width) }) else { continue }
            let x = (rect.minX / grid.column).rounded() * grid.column
            return rect.minX.isClose(to: x) ? (grid.column, width) : nil
        }
        return nil
    }

    /// Up keeps the window's columns. At the top it cycles the height; anywhere else it jumps
    /// to the top, keeping its height.
    static func moveUp(_ current: CGRect) -> CGRect {
        let atTop = current.minY <= layoutTolerance
        let height = atTop ? cycle(heightCycle, current: current.height) : current.height
        return CGRect(x: current.minX, y: 0, width: current.width, height: height)
    }

    /// Down mirrors Up from the bottom edge.
    static func moveDown(_ current: CGRect) -> CGRect {
        let atBottom = (1 - current.maxY).isClose(to: 0)
        let height = atBottom ? cycle(heightCycle, current: current.height) : current.height
        return CGRect(x: current.minX, y: 1 - height, width: current.width, height: height)
    }
}
