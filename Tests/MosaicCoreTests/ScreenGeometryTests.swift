import CoreGraphics
import Testing
@testable import MosaicCore

private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

private func display(_ frame: CGRect, visible: CGRect? = nil) -> ScreenGeometry {
    ScreenGeometry(visibleFrame: visible ?? frame, frame: frame)
}

@Suite struct ScreenFrames {
    @Test func theFrameDefaultsToTheVisibleFrame() {
        let screen = ScreenGeometry(visibleFrame: r(0, 25, 1440, 875))
        #expect(screen.frame == r(0, 25, 1440, 875))
    }

    @Test func appKitFullFramesFlipToTopLeftOrigin() {
        // A 1440×900 primary with a menu bar and a Dock, and a 2560×1440 screen to its right, top-aligned.
        let primary = ScreenGeometry.fromAppKit(
            visibleFrame: r(0, 60, 1440, 815), frame: r(0, 0, 1440, 900), primaryScreenHeight: 900)
        let external = ScreenGeometry.fromAppKit(
            visibleFrame: r(1440, -540, 2560, 1415), frame: r(1440, -540, 2560, 1440), primaryScreenHeight: 900)
        #expect(primary.visibleFrame == r(0, 25, 1440, 815))
        #expect(primary.frame == r(0, 0, 1440, 900))
        #expect(external.visibleFrame == r(1440, 25, 2560, 1415))
        #expect(external.frame == r(1440, 0, 2560, 1440))
    }
}

@Suite struct NeighbouringScreens {
    let left = display(r(0, 0, 1440, 900))
    let right = display(r(1440, 0, 2560, 1440))
    let below = display(r(0, 900, 1440, 900))
    let anywhere = r(100, 100, 800, 600)

    @Test func findsTheScreenBesideInEachDirection() {
        let screens = [left, right, below]
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: anywhere, in: screens) == 1)
        #expect(ScreenGeometry.indexOfScreen(beside: 1, toward: .stepLeft, window: anywhere, in: screens) == 0)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepDown, window: anywhere, in: screens) == 2)
        #expect(ScreenGeometry.indexOfScreen(beside: 2, toward: .stepUp, window: anywhere, in: screens) == 0)
    }

    @Test func noScreenThatWayIsNil() {
        let screens = [left, right, below]
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepLeft, window: anywhere, in: screens) == nil)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepUp, window: anywhere, in: screens) == nil)
        #expect(ScreenGeometry.indexOfScreen(beside: 1, toward: .stepRight, window: anywhere, in: screens) == nil)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: anywhere, in: [left]) == nil)
    }

    @Test func onlyStepsLookForANeighbour() {
        let screens = [left, right]
        for action in WindowAction.allCases where ![.stepLeft, .stepRight, .stepUp, .stepDown].contains(action) {
            #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: action, window: anywhere, in: screens) == nil, "\(action)")
        }
    }

    @Test func aDockOrMenuBarTrimmingTheVisibleFramesStillLeavesThemAdjacent() {
        // The Dock on the left screen's right edge and a menu bar across the top leave a gap between the visible frames.
        let docked = display(r(0, 0, 1440, 900), visible: r(0, 25, 1380, 875))
        let external = display(r(1440, 0, 2560, 1440), visible: r(1440, 25, 2560, 1415))
        #expect(docked.visibleFrame.maxX < external.visibleFrame.minX)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: anywhere, in: [docked, external]) == 1)
        #expect(ScreenGeometry.indexOfScreen(beside: 1, toward: .stepLeft, window: anywhere, in: [docked, external]) == 0)
    }

    @Test func aCornerTouchIsNotBeside() {
        let diagonal = display(r(1440, 900, 1440, 900))
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: anywhere, in: [left, diagonal]) == nil)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepDown, window: anywhere, in: [left, diagonal]) == nil)
    }

    @Test func edgesTwoPointsApartAreAdjacentAndMoreIsNot() {
        let near = display(r(1442, 0, 1440, 900))
        let far = display(r(1443, 0, 1440, 900))
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: anywhere, in: [left, near]) == 1)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: anywhere, in: [left, far]) == nil)
    }

    @Test func ofTwoScreensStackedToTheRightTheOneTheWindowOverlapsMostWins() {
        let upper = display(r(1440, 0, 1440, 450))
        let lower = display(r(1440, 450, 1440, 450))
        let screens = [left, upper, lower]
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: r(900, 0, 540, 200), in: screens) == 1)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: r(900, 600, 540, 200), in: screens) == 2)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: r(900, 350, 540, 300), in: screens) == 2)
    }

    @Test func withNoOverlapTheNearestCentreWins() {
        let tall = display(r(0, 0, 1440, 900))
        let top = display(r(1440, 0, 1440, 300))
        let bottom = display(r(1440, 600, 1440, 300))
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: r(900, 350, 540, 100), in: [tall, top, bottom]) == 1)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepRight, window: r(900, 480, 540, 100), in: [tall, top, bottom]) == 2)
    }

    @Test func sideBySideScreensAboveAndBelowPickByHorizontalOverlap() {
        let top = display(r(0, 0, 1440, 900))
        let leftBelow = display(r(0, 900, 720, 900))
        let rightBelow = display(r(720, 900, 720, 900))
        let screens = [top, leftBelow, rightBelow]
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepDown, window: r(100, 600, 400, 300), in: screens) == 1)
        #expect(ScreenGeometry.indexOfScreen(beside: 0, toward: .stepDown, window: r(900, 600, 400, 300), in: screens) == 2)
    }
}
