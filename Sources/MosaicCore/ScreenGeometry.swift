import CoreGraphics

/// A screen's usable area in Accessibility coordinates: origin at the top-left of the
/// primary display, y growing downward. (AppKit's NSScreen frames grow upward from the
/// bottom-left; `ScreenGeometry.fromAppKit` converts.)
public struct ScreenGeometry: Equatable, Sendable {
    public var visibleFrame: CGRect
    /// The screen's full frame. Neighbouring screens are found by it: visible frames don't abut
    /// when the Dock or the menu bar trims an edge.
    public var frame: CGRect

    public init(visibleFrame: CGRect, frame: CGRect? = nil) {
        self.visibleFrame = visibleFrame
        self.frame = frame ?? visibleFrame
    }

    /// Converts an AppKit `visibleFrame` and full `frame` (bottom-left origin) given the primary screen's height.
    public static func fromAppKit(visibleFrame f: CGRect, frame: CGRect? = nil, primaryScreenHeight: CGFloat) -> ScreenGeometry {
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: primaryScreenHeight - r.maxY, width: r.width, height: r.height) }
        return ScreenGeometry(visibleFrame: flip(f), frame: flip(frame ?? f))
    }

    /// A window frame (Accessibility coordinates) as a fraction of this screen's usable area.
    public func normalize(_ frame: CGRect) -> CGRect {
        let v = visibleFrame
        return CGRect(
            x: (frame.minX - v.minX) / v.width,
            y: (frame.minY - v.minY) / v.height,
            width: frame.width / v.width,
            height: frame.height / v.height)
    }

    /// The window frame (Accessibility coordinates) for a normalized rect on this screen.
    public func denormalize(_ rect: CGRect) -> CGRect {
        let v = visibleFrame
        return CGRect(
            x: (v.minX + rect.minX * v.width).rounded(),
            y: (v.minY + rect.minY * v.height).rounded(),
            width: (rect.width * v.width).rounded(),
            height: (rect.height * v.height).rounded())
    }

    /// The index of the screen that holds the most of `frame`, or nil when there are no screens.
    public static func indexOfScreen(holding frame: CGRect, in screens: [ScreenGeometry]) -> Int? {
        guard !screens.isEmpty else { return nil }
        func overlap(_ s: ScreenGeometry) -> CGFloat {
            let i = s.visibleFrame.intersection(frame)
            return i.isNull ? 0 : i.width * i.height
        }
        return screens.indices.max { overlap(screens[$0]) < overlap(screens[$1]) }
    }

    /// The screen `action` (a step) carries a window into from the screen at `index`: the one whose
    /// full frame abuts that side and shares some of its span. Of several, the one `window` overlaps
    /// most along that edge, else the one nearest its centre. Nil for any other action, or when no
    /// screen lies that way.
    public static func indexOfScreen(
        beside index: Int, toward action: WindowAction, window: CGRect, in screens: [ScreenGeometry]
    ) -> Int? {
        guard screens.indices.contains(index) else { return nil }
        let from = screens[index].frame
        let horizontal: Bool, forward: Bool
        switch action {
        case .stepRight: (horizontal, forward) = (true, true)
        case .stepLeft: (horizontal, forward) = (true, false)
        case .stepDown: (horizontal, forward) = (false, true)
        case .stepUp: (horizontal, forward) = (false, false)
        default: return nil
        }
        func travel(_ r: CGRect) -> (min: CGFloat, max: CGFloat) { horizontal ? (r.minX, r.maxX) : (r.minY, r.maxY) }
        func along(_ r: CGRect) -> (min: CGFloat, max: CGFloat) { horizontal ? (r.minY, r.maxY) : (r.minX, r.maxX) }
        func overlap(_ a: (min: CGFloat, max: CGFloat), _ b: (min: CGFloat, max: CGFloat)) -> CGFloat {
            Swift.min(a.max, b.max) - Swift.max(a.min, b.min)
        }
        let edgeTolerance: CGFloat = 2

        let candidates = screens.indices.filter { i in
            guard i != index else { return false }
            let f = screens[i].frame
            let gap = forward ? travel(f).min - travel(from).max : travel(from).min - travel(f).max
            return Swift.abs(gap) <= edgeTolerance && overlap(along(f), along(from)) > 0
        }
        let windowSpan = along(window)
        let windowCentre = (windowSpan.min + windowSpan.max) / 2
        func distance(_ i: Int) -> CGFloat {
            let s = along(screens[i].frame)
            return Swift.abs((s.min + s.max) / 2 - windowCentre)
        }
        return candidates.min { a, b in
            let (oa, ob) = (Swift.max(0, overlap(along(screens[a].frame), windowSpan)),
                            Swift.max(0, overlap(along(screens[b].frame), windowSpan)))
            return oa != ob ? oa > ob : distance(a) < distance(b)
        }
    }
}
