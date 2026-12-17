import CoreGraphics

/// A screen's usable area in Accessibility coordinates: origin at the top-left of the
/// primary display, y growing downward. (AppKit's NSScreen frames grow upward from the
/// bottom-left; `ScreenGeometry.fromAppKit` converts.)
public struct ScreenGeometry: Equatable, Sendable {
    public var visibleFrame: CGRect

    public init(visibleFrame: CGRect) {
        self.visibleFrame = visibleFrame
    }

    /// Converts an AppKit `visibleFrame` (bottom-left origin) given the primary screen's height.
    public static func fromAppKit(visibleFrame f: CGRect, primaryScreenHeight: CGFloat) -> ScreenGeometry {
        ScreenGeometry(visibleFrame: CGRect(x: f.minX, y: primaryScreenHeight - f.maxY, width: f.width, height: f.height))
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
}
