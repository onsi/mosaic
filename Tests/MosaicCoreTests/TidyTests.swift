import CoreGraphics
import Foundation
import Testing
@testable import MosaicCore

private let screen = CGRect(x: 0, y: 25, width: 1512, height: 920)
private let bigScreen = CGRect(x: 0, y: 30, width: 3840, height: 2130)

private func centreShift(_ a: CGRect, _ b: CGRect) -> CGFloat {
    hypot(a.midX - b.midX, a.midY - b.midY)
}

@Suite struct TidyOverlap {
    @Test func windowsThatDontOverlapStayExactlyPut() {
        let windows = [CGRect(x: 0, y: 25, width: 500, height: 400), CGRect(x: 600, y: 300, width: 500, height: 400)]
        #expect(Tidy.arrange(windows, in: screen) == windows)
    }

    @Test func twoOverlappingWindowsPartWithLittleMovement() {
        // 200 points of overlap; they fit side by side, so each should move about 100 points.
        let windows = [CGRect(x: 300, y: 200, width: 500, height: 500), CGRect(x: 600, y: 220, width: 500, height: 500)]
        let tidied = Tidy.arrange(windows, in: screen)
        #expect(Tidy.overlapArea(tidied) < 1)
        let moved = zip(windows, tidied).map { centreShift($0, $1) }.reduce(0, +)
        #expect(moved < 260, "moved \(moved) points in all")
        #expect(tidied[0].minX < tidied[1].minX, "they keep their left-to-right order")
    }

    @Test func aWindowCoveredByAnotherIsUncovered() {
        let windows = [CGRect(x: 100, y: 100, width: 900, height: 700), CGRect(x: 300, y: 250, width: 400, height: 300)]
        let tidied = Tidy.arrange(windows, in: screen)
        let before = Tidy.overlapArea(windows), after = Tidy.overlapArea(tidied)
        #expect(after < before * 0.05, "overlap \(before) → \(after)")
    }

    @Test func everyWindowStaysOnTheScreen() {
        let windows = (0..<8).map { CGRect(x: 100 + 60 * $0, y: 80 + 40 * $0, width: 700, height: 500) }
        for rect in Tidy.arrange(windows.map { CGRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }, in: screen) {
            #expect(screen.insetBy(dx: -0.5, dy: -0.5).contains(rect), "\(rect)")
        }
    }

    @Test func aPileOfWindowsMostlyUntangles() {
        // Eight windows stacked in a cascade: about four screens' worth, so they must shrink.
        let windows = (0..<8).map { CGRect(x: 100 + 60 * CGFloat($0), y: 80 + 40 * CGFloat($0), width: 700, height: 500) }
        let tidied = Tidy.arrange(windows, in: screen)
        #expect(Tidy.overlapArea(tidied) < Tidy.overlapArea(windows) * 0.15)
    }

    @Test func withoutShrinkingSizesNeverChange() {
        var options = Tidy.Options()
        options.allowShrink = false
        let windows = (0..<5).map { CGRect(x: 200 + 80 * CGFloat($0), y: 100 + 50 * CGFloat($0), width: 600, height: 450) }
        let tidied = Tidy.arrange(windows, in: screen, options: options)
        #expect(zip(windows, tidied).allSatisfy { $0.size == $1.size })
        #expect(Tidy.overlapArea(tidied) < Tidy.overlapArea(windows) * 0.5)
    }

    @Test func shrinkingStopsAtTheMinimumScale() {
        let windows = (0..<10).map { CGRect(x: 50 * CGFloat($0), y: 25 + 30 * CGFloat($0), width: 1000, height: 700) }
        for (before, after) in zip(windows, Tidy.arrange(windows, in: screen)) {
            #expect(after.width >= before.width * 0.5 - 0.5 && after.height >= before.height * 0.5 - 0.5)
            #expect(after.width <= before.width + 0.5 && after.height <= before.height + 0.5)
        }
    }

    @Test func theSameWindowsAlwaysTidyTheSameWay() {
        let windows = (0..<6).map { CGRect(x: 150 + 90 * CGFloat($0), y: 60 + 45 * CGFloat($0), width: 800, height: 600) }
        #expect(Tidy.arrange(windows, in: bigScreen) == Tidy.arrange(windows, in: bigScreen))
    }

    @Test func fourteenWindowsAreQuick() {
        let windows = (0..<14).map { CGRect(x: 100 + 120 * CGFloat($0), y: 60 + 70 * CGFloat($0), width: 1200, height: 900) }
        let start = Date()
        _ = Tidy.arrange(windows, in: bigScreen)
        #expect(Date().timeIntervalSince(start) < 0.5)
    }

    @Test func edgesEndUpAlignedNotAFewPointsApart() {
        let windows = [CGRect(x: 300, y: 200, width: 500, height: 500), CGRect(x: 600, y: 230, width: 500, height: 500)]
        let tidied = Tidy.arrange(windows, in: screen)
        let gap = tidied[1].minX - tidied[0].maxX
        #expect(abs(gap) < 0.5 || gap >= 12, "gap \(gap)")
    }
}

@Suite struct FillScreen {
    private func coverage(_ rects: [CGRect], _ s: CGRect) -> CGFloat {
        1 - Fill.uncoveredArea(rects, in: s) / (s.width * s.height)
    }

    @Test func uncoveredAreaIsExact() {
        let s = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(Fill.uncoveredArea([], in: s) == 10_000)
        #expect(Fill.uncoveredArea([CGRect(x: 0, y: 0, width: 50, height: 100)], in: s) == 5_000)
        #expect(Fill.uncoveredArea([CGRect(x: 0, y: 0, width: 60, height: 60), CGRect(x: 40, y: 40, width: 60, height: 60)], in: s) == CGFloat(3_200))
    }

    /// Many big windows on a small screen can't all fit: fill may leave some overlap, but it
    /// never crushes a window below the minimum size (found by an audit: 2pt-wide windows).
    @Test func crowdedFillsNeverCrushAWindow() {
        let s = CGRect(x: 0, y: 0, width: 1512, height: 920)
        for seed in UInt64(1)...20 {
            var rng = SplitMix64(seed: seed)
            func uniform(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(rng.unit()) }
            let windows = (0..<14).map { _ in
                CGRect(x: uniform(0, 900), y: uniform(0, 500), width: uniform(300, 900), height: uniform(200, 700))
            }
            var options = Fill.Options()
            options.tidy.seed = seed
            let filled = Fill.arrange(windows, in: s, options: options)
            let smallest = filled.map { min($0.width, $0.height) }.min()!
            #expect(filled.allSatisfy { $0.width >= Fill.minWidth - 0.5 && $0.height >= Fill.minHeight - 0.5 },
                    "seed \(seed): smallest side \(smallest)")
        }
    }

    @Test func coversIsTrueOnlyWhenNothingIsLeftToFill() {
        let s = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let halves = [CGRect(x: 0, y: 0, width: 500, height: 600), CGRect(x: 500, y: 0, width: 500, height: 600)]
        #expect(Fill.covers(halves, s))
        #expect(Fill.covers([halves[0], CGRect(x: 502, y: 0, width: 498, height: 600)], s), "a hairline gap still counts as covered")
        #expect(!Fill.covers([halves[0]], s))
        #expect(!Fill.covers([halves[0], CGRect(x: 500, y: 0, width: 500, height: 500)], s), "a strip along the bottom is left")
    }

    @Test func oneWindowFillsTheScreen() {
        #expect(Fill.arrange([CGRect(x: 300, y: 200, width: 400, height: 300)], in: screen) == [screen])
    }

    @Test func twoWindowsSplitTheScreenWhereTheyMeet() {
        let windows = [CGRect(x: 100, y: 100, width: 500, height: 400), CGRect(x: 800, y: 300, width: 500, height: 400)]
        let filled = Fill.arrange(windows, in: screen)
        #expect(coverage(filled, screen) > 0.999)
        #expect(Tidy.overlapArea(filled) < 1)
        #expect(filled[0].minX < filled[1].minX, "left stays left")
    }

    @Test(arguments: [3, 5, 8, 11, 14])
    func messyDesktopsEndUpCoveredWithoutOverlap(count: Int) {
        var rng = SplitMix64(seed: UInt64(count))
        let windows = (0..<count).map { _ in
            CGRect(x: 2000 * rng.unit(), y: 30 + 1000 * rng.unit(), width: 500 + 1200 * rng.unit(), height: 400 + 800 * rng.unit())
        }
        let filled = Fill.arrange(windows, in: bigScreen)
        #expect(coverage(filled, bigScreen) > 0.97, "covered \(coverage(filled, bigScreen))")
        #expect(Tidy.overlapArea(filled) < 1)
        for rect in filled { #expect(bigScreen.insetBy(dx: -0.5, dy: -0.5).contains(rect)) }
    }

    /// ⌃⌥⌘T rolls a fresh seed each cycle, then fills from the tidied frames with that seed:
    /// every seed must tidy and fill as well, and different seeds may arrange differently.
    @Test func everySeedTidiesAndFillsWell() {
        var rng = SplitMix64(seed: 8)
        let windows = (0..<8).map { _ in
            CGRect(x: 2000 * rng.unit(), y: 30 + 1000 * rng.unit(), width: 500 + 1200 * rng.unit(), height: 400 + 800 * rng.unit())
        }
        var arrangements: [[CGRect]] = []
        for seed in UInt64(1)...8 {
            var tidyOptions = Tidy.Options(); tidyOptions.seed = seed &* 0x9E37_79B9_7F4A_7C15
            var fillOptions = Fill.Options(); fillOptions.tidy.seed = tidyOptions.seed
            let tidied = Tidy.arrange(windows, in: bigScreen, options: tidyOptions)
            #expect(Tidy.overlapArea(tidied) < 1, "seed \(seed) overlap \(Tidy.overlapArea(tidied)) \(tidied)")
            let filled = Fill.arrange(tidied, in: bigScreen, options: fillOptions)
            #expect(coverage(filled, bigScreen) > 0.97, "seed \(seed) covered \(coverage(filled, bigScreen))")
            #expect(Tidy.overlapArea(filled) < 1, "seed \(seed)")
            arrangements.append(tidied)
        }
        #expect(Set(arrangements.map { $0.map { "\($0)" }.joined() }).count > 1, "seeds should vary the tidy")
    }

    @Test func fillingIsRepeatable() {
        let windows = (0..<6).map { CGRect(x: 150 + 90 * CGFloat($0), y: 60 + 45 * CGFloat($0), width: 800, height: 600) }
        #expect(Fill.arrange(windows, in: bigScreen) == Fill.arrange(windows, in: bigScreen))
    }
}

@Suite struct LockedWindows {
    @Test func tidyNeverMovesALockedWindow() {
        var options = Tidy.Options()
        options.locked = [0]
        let windows = [CGRect(x: 300, y: 200, width: 600, height: 500), CGRect(x: 500, y: 300, width: 600, height: 500)]
        let tidied = Tidy.arrange(windows, in: screen, options: options)
        #expect(tidied[0] == windows[0])
        #expect(Tidy.overlapArea(tidied) < 1)
    }

    @Test func fillArrangesAroundALockedWindow() {
        // A window that refused to grow, locked in the top-right corner: the other two can still
        // tile the rest exactly (one takes the left, the other the strip under the locked one).
        var options = Fill.Options()
        options.locked = [1]
        let windows = [CGRect(x: 0, y: 30, width: 1800, height: 2130), CGRect(x: 3040, y: 30, width: 800, height: 600),
                       CGRect(x: 2000, y: 800, width: 1200, height: 900)]
        let filled = Fill.arrange(windows, in: bigScreen, options: options)
        #expect(filled[1] == windows[1])
        #expect(Tidy.overlapArea(filled) < 1)
        #expect(Fill.uncoveredArea(filled, in: bigScreen) < 0.03 * bigScreen.width * bigScreen.height)
    }
}
