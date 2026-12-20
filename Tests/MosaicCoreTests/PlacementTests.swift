import CoreGraphics
import Testing
@testable import MosaicCore

private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

/// A desk in Accessibility coordinates: a 1440×900 primary with a menu bar and a Dock on its right,
/// a 2560×1440 display to its right, one above it, one below it offset to the left, and a 1080×1920
/// portrait display beside the wide one.
@Suite struct Placement {
    static let primary = ScreenGeometry(visibleFrame: r(0, 25, 1380, 875), frame: r(0, 0, 1440, 900))
    static let wide = ScreenGeometry(visibleFrame: r(1440, 25, 2560, 1415), frame: r(1440, 0, 2560, 1440))
    static let above = ScreenGeometry(visibleFrame: r(300, -1055, 1920, 1055), frame: r(300, -1080, 1920, 1080))
    static let below = ScreenGeometry(visibleFrame: r(-300, 900, 1440, 900), frame: r(-300, 900, 1440, 900))
    static let portrait = ScreenGeometry(visibleFrame: r(4000, 25, 1080, 1895), frame: r(4000, 0, 1080, 1920))
    let screens = [primary, wide, above, below, portrait]
    let primaryIndex = 0, wideIndex = 1, aboveIndex = 2, belowIndex = 3, portraitIndex = 4

    /// Where `action` puts a window sitting at `rect` (normalized) on screen `index`.
    private func place(_ action: WindowAction, _ rect: CGRect, on index: Int) -> (screen: Int, rect: CGRect) {
        let frame = screens[index].denormalize(rect)
        return Layout.placement(for: action, window: frame, current: screens[index].normalize(frame), previous: nil,
                                screenIndex: index, screens: screens)
    }

    private func expect(_ placed: (screen: Int, rect: CGRect), _ screen: Int, _ rect: CGRect,
                        sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(placed.screen == screen, sourceLocation: sourceLocation)
        #expect(placed.rect.isClose(to: rect, tolerance: 0.001), "\(placed.rect) ≠ \(rect)", sourceLocation: sourceLocation)
    }

    @Test func aThirdAtTheRightEdgeHopsOntoTheWideDisplayAtItsLeftEdge() {
        expect(place(.stepRight, r(2/3, 0, 1/3, 1), on: primaryIndex), wideIndex, r(0, 0, 1/3, 1))
        expect(place(.stepRight, r(1/2, 1/3, 1/2, 2/3), on: primaryIndex), wideIndex, r(0, 1/3, 1/2, 2/3))
    }

    @Test func aQuarterStepsLeftOntoThePrimaryAsAThird() {
        // Sized for the display it enters (1440 points, no quarters), not the one it leaves.
        expect(place(.stepLeft, r(0, 0, 1/4, 1), on: wideIndex), primaryIndex, r(2/3, 0, 1/3, 1))
    }

    @Test func aQuarterStepsRightOntoThePortraitDisplayAsAThird() {
        expect(place(.stepRight, r(3/4, 0, 1/4, 1), on: wideIndex), portraitIndex, r(0, 0, 1/3, 1))
    }

    @Test func steppingDownAndUpHopsToTheDisplaysThere() {
        expect(place(.stepDown, r(0, 2/3, 1/2, 1/3), on: primaryIndex), belowIndex, r(0, 0, 1/2, 1/3))
        expect(place(.stepUp, r(0, 0, 1/2, 2/3), on: primaryIndex), aboveIndex, r(0, 1/3, 1/2, 2/3))
        expect(place(.stepUp, r(0, 0, 1/2, 2/3), on: belowIndex), primaryIndex, r(0, 1/3, 1/2, 2/3))
    }

    @Test func withNoDisplayThatWayAStepStaysPut() {
        expect(place(.stepLeft, r(0, 0, 1/3, 1), on: primaryIndex), primaryIndex, r(0, 0, 1/3, 1))
        expect(place(.stepRight, r(2/3, 0, 1/3, 1), on: portraitIndex), portraitIndex, r(2/3, 0, 1/3, 1))
        expect(place(.stepDown, r(0, 2/3, 1/2, 1/3), on: belowIndex), belowIndex, r(0, 2/3, 1/2, 1/3))
    }

    @Test func aStepAwayFromTheEdgeStaysOnTheDisplay() {
        expect(place(.stepRight, r(0, 0, 1/3, 1), on: primaryIndex), primaryIndex, r(1/3, 0, 1/3, 1))
    }

    @Test func anOffGridWindowAtTheEdgeSnapsOnItsOwnDisplay() {
        expect(place(.stepLeft, r(0, 0, 0.4, 1), on: primaryIndex), primaryIndex, r(0, 0, 1/3, 1))
        expect(place(.stepRight, r(0.6, 0, 0.4, 1), on: primaryIndex), primaryIndex, r(2/3, 0, 1/3, 1))
    }

    @Test func otherActionsStayOnTheirDisplayExceptSwitchDisplay() {
        expect(place(.moveLeft, r(0.3, 0.2, 0.4, 0.5), on: primaryIndex), primaryIndex, r(0, 0, 1/2, 1))
        expect(place(.switchDisplay, r(0.25, 0.1, 0.5, 0.6), on: primaryIndex), wideIndex, r(0.25, 0.1, 0.5, 0.6))
        expect(place(.switchDisplay, r(0.25, 0.1, 0.5, 0.6), on: portraitIndex), primaryIndex, r(0.25, 0.1, 0.5, 0.6))
    }
}
