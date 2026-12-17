import CoreGraphics
import Testing
@testable import MosaicCore

private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

/// Presses `action` repeatedly from `start`, returning each rect it lands on.
private func presses(_ action: WindowAction, from start: CGRect, times: Int, screenWidth: CGFloat = 1440) -> [CGRect] {
    var current = start
    return (0..<times).map { _ in
        current = Layout.target(for: action, current: current, screenWidth: screenWidth)
        return current
    }
}

private func expectRects(_ actual: [CGRect], _ expected: [CGRect], sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(actual.count == expected.count, sourceLocation: sourceLocation)
    for (a, e) in zip(actual, expected) {
        #expect(a.isClose(to: e, tolerance: 0.001), "\(a) ≠ \(e)", sourceLocation: sourceLocation)
    }
}

@Suite struct WidthCycles {
    let anywhere = r(0.3, 0.2, 0.4, 0.5)

    @Test func leftCyclesHalfThirdTwoThirdsOnOrdinaryScreens() {
        expectRects(presses(.moveLeft, from: anywhere, times: 4),
                    [r(0, 0, 1/2, 1), r(0, 0, 1/3, 1), r(0, 0, 2/3, 1), r(0, 0, 1/2, 1)])
    }

    @Test func rightMirrorsLeft() {
        expectRects(presses(.moveRight, from: anywhere, times: 4),
                    [r(1/2, 0, 1/2, 1), r(2/3, 0, 1/3, 1), r(1/3, 0, 2/3, 1), r(1/2, 0, 1/2, 1)])
    }

    @Test func wideScreensAddQuartersWithOneWrap() {
        // ½ → ⅓ → ¼ → ¾ → ⅔ → ½: narrower each press, one jump back up from ¼ to ¾.
        expectRects(presses(.moveLeft, from: anywhere, times: 6, screenWidth: 2560),
                    [r(0, 0, 1/2, 1), r(0, 0, 1/3, 1), r(0, 0, 1/4, 1), r(0, 0, 3/4, 1), r(0, 0, 2/3, 1), r(0, 0, 1/2, 1)])
        expectRects(presses(.moveRight, from: anywhere, times: 6, screenWidth: 3440),
                    [r(1/2, 0, 1/2, 1), r(2/3, 0, 1/3, 1), r(3/4, 0, 1/4, 1), r(1/4, 0, 3/4, 1), r(1/3, 0, 2/3, 1), r(1/2, 0, 1/2, 1)])
    }

    @Test func justBelowTheThresholdKeepsThirds() {
        let ordinary: [CGFloat] = [0.5, 1.0 / 3, 2.0 / 3]
        #expect(Layout.widthCycle(screenWidth: 2559) == ordinary)
        #expect(Layout.widthCycle(screenWidth: 2560).count == 5)
    }

    @Test func windowsPlacedByTheOldMosaicStillCycle() {
        // The old app used 0.33 / 0.66 rather than exact thirds.
        #expect(Layout.target(for: .moveLeft, current: r(0, 0, 0.33, 1)).isClose(to: r(0, 0, 2/3, 1)))
        #expect(Layout.target(for: .moveRight, current: r(0.66, 0, 0.34, 1)).isClose(to: r(1/3, 0, 2/3, 1)))
    }
}

@Suite struct HeightCycles {
    @Test func upFromTheTopCyclesHeightKeepingColumns() {
        expectRects(presses(.moveUp, from: r(0, 0, 1/2, 1), times: 5),
                    [r(0, 0, 1/2, 2/3), r(0, 0, 1/2, 1/2), r(0, 0, 1/2, 1/3), r(0, 0, 1/2, 1), r(0, 0, 1/2, 2/3)])
    }

    @Test func upFromBelowJumpsToTheTop() {
        expectRects(presses(.moveUp, from: r(1/2, 1/2, 1/2, 1/2), times: 2),
                    [r(1/2, 0, 1/2, 1/2), r(1/2, 0, 1/2, 1/3)])
    }

    @Test func thirdHeightWindowsClimbAThirdAtATime() {
        expectRects(presses(.moveUp, from: r(0, 2/3, 1, 1/3), times: 3),
                    [r(0, 1/3, 1, 1/3), r(0, 0, 1, 1/3), r(0, 0, 1, 1)])
    }

    @Test func downMirrorsUp() {
        expectRects(presses(.moveDown, from: r(0, 0, 1/3, 1), times: 4),
                    [r(0, 1/3, 1/3, 2/3), r(0, 1/2, 1/3, 1/2), r(0, 2/3, 1/3, 1/3), r(0, 0, 1/3, 1)])
        expectRects(presses(.moveDown, from: r(0, 0, 1, 1/3), times: 2),
                    [r(0, 1/3, 1, 1/3), r(0, 2/3, 1, 1/3)])
    }
}

@Suite struct MaximizeAndCenter {
    @Test func maximizeFillsTheScreen() {
        #expect(Layout.target(for: .maximize, current: r(0.1, 0.1, 0.3, 0.3)) == r(0, 0, 1, 1))
    }

    @Test func maximizeAgainRestoresWhereTheWindowWas() {
        let before = r(0.1, 0.2, 0.3, 0.4)
        #expect(Layout.target(for: .maximize, current: r(0, 0, 1, 1), previous: before) == before)
        #expect(Layout.target(for: .maximize, current: r(0, 0, 1, 1), previous: nil) == r(0, 0, 1, 1))
    }

    @Test func centerCyclesThreeSizes() {
        expectRects(presses(.center, from: r(0, 0, 1/2, 1), times: 4),
                    [r(0.1, 0.1, 0.8, 0.8), r(0.2, 0.2, 0.6, 0.6), r(1/3, 1/3, 1/3, 1/3), r(0.1, 0.1, 0.8, 0.8)])
    }

    @Test func switchDisplayKeepsTheRect() {
        let rect = r(0.25, 0.1, 0.5, 0.6)
        #expect(Layout.target(for: .switchDisplay, current: rect) == rect)
    }
}

@Suite struct Screens {
    // Primary 1440×900 with a 25pt menu bar; a second 2560×1440 screen to its right, top-aligned.
    let primary = ScreenGeometry.fromAppKit(visibleFrame: r(0, 0, 1440, 875), primaryScreenHeight: 900)
    let external = ScreenGeometry.fromAppKit(visibleFrame: r(1440, -540, 2560, 1415), primaryScreenHeight: 900)

    @Test func appKitFramesFlipToTopLeftOrigin() {
        #expect(primary.visibleFrame == r(0, 25, 1440, 875))
        #expect(external.visibleFrame == r(1440, 25, 2560, 1415))
    }

    @Test func normalizeAndDenormalizeRoundTrip() {
        let frame = r(1440 + 640, 25 + 100, 1280, 707)
        let n = external.normalize(frame)
        #expect(n.isClose(to: r(0.25, 100.0 / 1415, 0.5, 707.0 / 1415), tolerance: 0.0001))
        #expect(external.denormalize(n) == frame)
        #expect(primary.denormalize(r(0, 0, 1/2, 1)) == r(0, 25, 720, 875))
    }

    @Test func theScreenHoldingMostOfTheWindowWins() {
        let screens = [primary, external]
        #expect(ScreenGeometry.indexOfScreen(holding: r(100, 100, 800, 600), in: screens) == 0)
        #expect(ScreenGeometry.indexOfScreen(holding: r(1300, 100, 800, 600), in: screens) == 1)
        #expect(ScreenGeometry.indexOfScreen(holding: r(100, 100, 800, 600), in: []) == nil)
    }
}
