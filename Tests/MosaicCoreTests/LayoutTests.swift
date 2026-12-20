import CoreGraphics
import Testing
@testable import MosaicCore

private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

/// Presses `action` repeatedly from `start`, returning each rect it lands on.
private func presses(_ action: WindowAction, from start: CGRect, times: Int,
                     screenWidth: CGFloat = 1440, screenHeight: CGFloat = 900) -> [CGRect] {
    var current = start
    return (0..<times).map { _ in
        current = Layout.target(for: action, current: current, screenWidth: screenWidth, screenHeight: screenHeight)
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

    @Test func aThirdHeightWindowJumpsToTheTopToo() {
        expectRects(presses(.moveUp, from: r(0, 2/3, 1, 1/3), times: 2),
                    [r(0, 0, 1, 1/3), r(0, 0, 1, 1)])
    }

    @Test func downMirrorsUp() {
        expectRects(presses(.moveDown, from: r(0, 0, 1/3, 1), times: 4),
                    [r(0, 1/3, 1/3, 2/3), r(0, 1/2, 1/3, 1/2), r(0, 2/3, 1/3, 1/3), r(0, 0, 1/3, 1)])
        expectRects(presses(.moveDown, from: r(0, 0, 1, 1/3), times: 2),
                    [r(0, 2/3, 1, 1/3), r(0, 0, 1, 1)])
    }
}

@Suite struct Stepping {
    @Test("Three thirds: ⇧← and ⇧→ step a third at a time and stop at the edge")
    func thirdsStepAThird() {
        expectRects(presses(.stepLeft, from: r(2/3, 0, 1/3, 1), times: 3),
                    [r(1/3, 0, 1/3, 1), r(0, 0, 1/3, 1), r(0, 0, 1/3, 1)])
        expectRects(presses(.stepRight, from: r(0, 0, 1/3, 1), times: 3),
                    [r(1/3, 0, 1/3, 1), r(2/3, 0, 1/3, 1), r(2/3, 0, 1/3, 1)])
        #expect(Layout.target(for: .stepRight, current: r(0, 0, 2/3, 1)).isClose(to: r(1/3, 0, 2/3, 1)))
    }

    @Test("Quarters, halves and three-quarters step a quarter")
    func quarterGridStepsAQuarter() {
        expectRects(presses(.stepLeft, from: r(3/4, 0, 1/4, 1), times: 3),
                    [r(1/2, 0, 1/4, 1), r(1/4, 0, 1/4, 1), r(0, 0, 1/4, 1)])
        expectRects(presses(.stepRight, from: r(0, 0, 1/2, 1), times: 3),
                    [r(1/4, 0, 1/2, 1), r(1/2, 0, 1/2, 1), r(1/2, 0, 1/2, 1)])
    }

    @Test func steppingKeepsTheRows() {
        #expect(Layout.target(for: .stepLeft, current: r(2/3, 1/2, 1/3, 1/2)).isClose(to: r(1/3, 1/2, 1/3, 1/2)))
    }

    @Test func plainLeftAndRightNoLongerStep() {
        #expect(Layout.target(for: .moveLeft, current: r(2/3, 0, 1/3, 1)).isClose(to: r(0, 0, 1/2, 1)))
        #expect(Layout.target(for: .moveRight, current: r(0, 0, 1/3, 1)).isClose(to: r(1/2, 0, 1/2, 1)))
    }

    @Test func offGridWindowsSnapOntoTheGridThenStep() {
        // 0.4 wide at 0.3: nearest width ⅓, nearest third-column ⅓; rows kept.
        let offGrid = r(0.3, 0.2, 0.4, 0.5)
        expectRects(presses(.stepLeft, from: offGrid, times: 2), [r(1/3, 0.2, 1/3, 0.5), r(0, 0.2, 1/3, 0.5)])
        // A third-width window off its columns snaps to the nearest one.
        #expect(Layout.target(for: .stepRight, current: r(0.1, 0, 1/3, 1)).isClose(to: r(0, 0, 1/3, 1)))
        // Vertically, thirds only: 0.5 tall at 0.2 snaps to ⅓ tall (the tie goes to the smaller) at the nearest third row.
        #expect(Layout.target(for: .stepUp, current: offGrid).isClose(to: r(0.3, 1/3, 0.4, 1/3)))
    }

    @Test func quarterSizesAreOnlySnappedToOnWideScreens() {
        let nearQuarter = r(0.05, 0, 0.27, 1)
        #expect(Layout.target(for: .stepRight, current: nearQuarter).isClose(to: r(0, 0, 1/3, 1)))
        #expect(Layout.target(for: .stepRight, current: nearQuarter, screenWidth: 2560, screenHeight: 1440).isClose(to: r(0, 0, 1/4, 1)))
    }

    @Test func againstTheEdgeAStepStaysPut() {
        #expect(Layout.target(for: .stepLeft, current: r(0, 0, 1/3, 1)) == r(0, 0, 1/3, 1))
    }

    @Test("⇧↑ and ⇧↓ step a third at a time, thirds only")
    func rowsStepByThirdsOnly() {
        expectRects(presses(.stepUp, from: r(0, 2/3, 1/2, 1/3), times: 3),
                    [r(0, 1/3, 1/2, 1/3), r(0, 0, 1/2, 1/3), r(0, 0, 1/2, 1/3)])
        #expect(Layout.target(for: .stepDown, current: r(1/2, 0, 1/2, 2/3)).isClose(to: r(1/2, 1/3, 1/2, 2/3)))
        // A half-height window isn't on the thirds grid: it snaps to ⅓ (a tie goes to the smaller).
        #expect(Layout.target(for: .stepDown, current: r(0, 0, 1, 1/2)).isClose(to: r(0, 0, 1, 1/3)))
    }
}

@Suite struct PortraitScreens {
    // A portrait screen, 1440 wide and 2560 tall: the axes swap.
    func presses(_ action: WindowAction, from start: CGRect, times: Int) -> [CGRect] {
        MosaicCoreTests.presses(action, from: start, times: times, screenWidth: 1440, screenHeight: 2560)
    }

    @Test func upAndDownCycleHeightsWithQuarters() {
        expectRects(presses(.moveUp, from: r(0.3, 0.2, 0.4, 0.5), times: 6),
                    [r(0, 0, 1, 1/2), r(0, 0, 1, 1/3), r(0, 0, 1, 1/4), r(0, 0, 1, 3/4), r(0, 0, 1, 2/3), r(0, 0, 1, 1/2)])
        #expect(presses(.moveDown, from: r(0.3, 0.2, 0.4, 0.5), times: 1)[0].isClose(to: r(0, 1/2, 1, 1/2)))
    }

    @Test func leftAndRightBehaveAsUpAndDownDoOnLandscape() {
        expectRects(presses(.moveLeft, from: r(1/2, 0, 1/2, 1/3), times: 3),
                    [r(0, 0, 1/2, 1/3), r(0, 0, 1/3, 1/3), r(0, 0, 1, 1/3)])
        expectRects(presses(.moveRight, from: r(0, 1/2, 1, 1/2), times: 2),
                    [r(1/3, 1/2, 2/3, 1/2), r(1/2, 1/2, 1/2, 1/2)])
    }

    @Test func steppingSwapsToo() {
        // ⇧↓ steps a quarter-height window down a quarter; ⇧→ steps by thirds only.
        #expect(presses(.stepDown, from: r(0, 0, 1, 1/4), times: 1)[0].isClose(to: r(0, 1/4, 1, 1/4)))
        #expect(presses(.stepRight, from: r(0, 0, 1/3, 1/2), times: 1)[0].isClose(to: r(1/3, 0, 1/3, 1/2)))
        #expect(presses(.stepRight, from: r(0, 0, 1/2, 1), times: 1)[0].isClose(to: r(0, 0, 1/3, 1)))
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

    @Test func centerOnWideScreensUsesTheQuarterGrid() {
        // ¾ → ½ → ⅓ → back to ¾, centred both ways.
        expectRects(presses(.center, from: r(0, 0, 1/2, 1), times: 4, screenWidth: 2560),
                    [r(1/8, 1/8, 3/4, 3/4), r(1/4, 1/4, 1/2, 1/2), r(1/3, 1/3, 1/3, 1/3), r(1/8, 1/8, 3/4, 3/4)])
    }

    @Test func centerSwitchesSetsAtTheThreshold() {
        let start = r(0, 0, 1/2, 1)
        #expect(Layout.target(for: .center, current: start, screenWidth: 2559).isClose(to: r(0.1, 0.1, 0.8, 0.8)))
        #expect(Layout.target(for: .center, current: start, screenWidth: 2560).isClose(to: r(1/8, 1/8, 3/4, 3/4)))
    }

    @Test func switchDisplayKeepsTheRect() {
        let rect = r(0.25, 0.1, 0.5, 0.6)
        #expect(Layout.target(for: .switchDisplay, current: rect) == rect)
    }
}

@Suite struct SteppingOntoAnotherDisplay {
    private func against(_ rect: CGRect, _ action: WindowAction, width: CGFloat = 1440, height: CGFloat = 900) -> Bool {
        Layout.isAgainstEdge(rect, for: action, screenWidth: width, screenHeight: height)
    }

    private func entering(_ rect: CGRect, _ action: WindowAction, width: CGFloat = 2560, height: CGFloat = 1440) -> CGRect {
        Layout.entering(rect, toward: action, screenWidth: width, screenHeight: height)
    }

    @Test func aStepIsAgainstTheEdgeOnlyWhenOnTheGridAndTouchingIt() {
        #expect(against(r(0, 0, 1/3, 1), .stepLeft))
        #expect(against(r(2/3, 0, 1/3, 1), .stepRight))
        #expect(against(r(1/4, 0, 1/4, 2/3), .stepUp))
        #expect(against(r(0, 1/3, 1/2, 2/3), .stepDown))
        #expect(!against(r(1/3, 0, 1/3, 1), .stepLeft))
        #expect(!against(r(1/3, 0, 1/3, 1), .stepRight))
        #expect(!against(r(0, 0, 1/3, 1), .stepRight))
        #expect(!against(r(0, 1/3, 1/2, 1/3), .stepDown))
    }

    @Test func anOffGridWindowAtTheEdgeSnapsFirst() {
        #expect(!against(r(0, 0, 0.4, 1), .stepLeft))
        #expect(!against(r(0, 0, 1, 1), .stepLeft))
        #expect(!against(r(0, 0, 1/3, 0.45), .stepUp))
    }

    @Test func otherActionsAreNeverAgainstAnEdge() {
        for action in WindowAction.allCases where ![.stepLeft, .stepRight, .stepUp, .stepDown].contains(action) {
            #expect(!against(r(0, 0, 1/3, 1), action), "\(action)")
        }
    }

    @Test func portraitScreensStepAcrossTheirWidthByThirdsOnly() {
        #expect(against(r(2/3, 0, 1/3, 1/3), .stepRight, width: 1080, height: 1920))
        #expect(!against(r(0, 0, 1/3, 1/3), .stepRight, width: 1080, height: 1920))
        // ¼ wide is on the landscape grid but not the portrait one, so it snaps first.
        #expect(against(r(3/4, 0, 1/4, 1), .stepRight))
        #expect(!against(r(3/4, 0, 1/4, 1), .stepRight, width: 1080, height: 1920))
    }

    @Test func enteringRightLandsAtTheLeftEdgeKeepingSizeAndRows() {
        expectRects([entering(r(2/3, 1/3, 1/3, 2/3), .stepRight)], [r(0, 1/3, 1/3, 2/3)])
        expectRects([entering(r(1/2, 0, 1/2, 1), .stepRight)], [r(0, 0, 1/2, 1)])
    }

    @Test func enteringLeftLandsAtTheRightEdge() {
        expectRects([entering(r(0, 0, 1/2, 1/3), .stepLeft)], [r(1/2, 0, 1/2, 1/3)])
        expectRects([entering(r(0, 1/3, 2/3, 2/3), .stepLeft)], [r(1/3, 1/3, 2/3, 2/3)])
    }

    @Test func enteringDownLandsAtTheTopKeepingSizeAndColumns() {
        expectRects([entering(r(1/4, 2/3, 1/2, 1/3), .stepDown)], [r(1/4, 0, 1/2, 1/3)])
        expectRects([entering(r(0, 1/3, 1/4, 2/3), .stepDown)], [r(0, 0, 1/4, 2/3)])
    }

    @Test func enteringUpLandsAtTheBottom() {
        expectRects([entering(r(1/4, 0, 1/2, 2/3), .stepUp)], [r(1/4, 1/3, 1/2, 2/3)])
        expectRects([entering(r(0, 0, 1, 1/3), .stepUp)], [r(0, 2/3, 1, 1/3)])
    }

    @Test func aQuarterWideWindowBecomesAThirdOnADisplayWithoutQuarters() {
        expectRects([entering(r(3/4, 0, 1/4, 1), .stepRight, width: 1440, height: 900)], [r(0, 0, 1/3, 1)])
        expectRects([entering(r(0, 1/4, 1/4, 1/2), .stepLeft, width: 1440, height: 900)], [r(2/3, 1/4, 1/3, 1/2)])
    }

    @Test func aQuarterWideWindowStaysAQuarterOnAWideDisplay() {
        expectRects([entering(r(3/4, 0, 1/4, 1), .stepRight, width: 2560, height: 1440)], [r(0, 0, 1/4, 1)])
        expectRects([entering(r(0, 0, 3/4, 1), .stepLeft, width: 2560, height: 1440)], [r(1/4, 0, 3/4, 1)])
    }

    @Test func aThreeQuarterWindowBecomesTwoThirdsWithoutQuarters() {
        expectRects([entering(r(1/4, 0, 3/4, 1), .stepRight, width: 1440, height: 900)], [r(0, 0, 2/3, 1)])
    }

    @Test func aHeightOffTheRowGridSnapsToAThird() {
        expectRects([entering(r(0, 1/2, 1, 1/2), .stepDown)], [r(0, 0, 1, 1/3)])
    }

    @Test func horizontalTravelOntoAPortraitDisplayUsesThirdsOnly() {
        expectRects([entering(r(3/4, 1/4, 1/4, 1/2), .stepRight, width: 1080, height: 1920)], [r(0, 1/4, 1/3, 1/2)])
        // ½ isn't a third: it snaps to the smaller.
        expectRects([entering(r(0, 0, 1/2, 1), .stepLeft, width: 1080, height: 1920)], [r(2/3, 0, 1/3, 1)])
    }

    @Test func verticalTravelOntoAPortraitDisplayUsesTheLongAxisGrid() {
        // ¼ tall stays ¼ on a display 2560 points tall or more, and becomes ⅓ on a shorter one.
        expectRects([entering(r(0, 3/4, 1, 1/4), .stepDown, width: 1440, height: 2800)], [r(0, 0, 1, 1/4)])
        expectRects([entering(r(0, 3/4, 1, 1/4), .stepDown, width: 1080, height: 1920)], [r(0, 0, 1, 1/3)])
        expectRects([entering(r(1/3, 0, 1/3, 1/3), .stepUp, width: 1080, height: 1920)], [r(1/3, 2/3, 1/3, 1/3)])
    }

    @Test func otherActionsLeaveTheRectAlone() {
        #expect(entering(r(0.1, 0.2, 0.3, 0.4), .moveRight) == r(0.1, 0.2, 0.3, 0.4))
    }
}

@Suite struct Screens {
    // Primary 1440×900 with a 25pt menu bar; a second 2560×1440 screen to its right, top-aligned.
    let primary = ScreenGeometry.fromAppKit(visibleFrame: r(0, 0, 1440, 875), frame: r(0, 0, 1440, 900), primaryScreenHeight: 900)
    let external = ScreenGeometry.fromAppKit(visibleFrame: r(1440, -540, 2560, 1415), frame: r(1440, -540, 2560, 1440), primaryScreenHeight: 900)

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
