import CoreGraphics
import Testing
@testable import MosaicCore

private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

@Suite struct TidyGrid {
    @Test(arguments: [
        (1, [1]), (2, [2]), (3, [3]),
        (4, [2, 2]), (5, [3, 2]), (7, [4, 3]), (8, [4, 4]),
        (9, [3, 3, 3]), (10, [4, 3, 3]), (14, [5, 5, 4]),
    ])
    func rowsSplitEvenlyTopRowsTakingTheExtra(count: Int, rows: [Int]) {
        #expect(Tidy.rowCounts(for: count) == rows)
    }

    @Test func cellsTileTheScreenExactly() {
        for count in 1...Tidy.maxWindows {
            let cells = Tidy.cells(for: count)
            #expect(cells.count == count)
            let area = cells.reduce(0) { $0 + $1.width * $1.height }
            #expect(abs(area - 1) < 1e-9, "count \(count) covers \(area)")
            #expect(cells.allSatisfy { r(0, 0, 1, 1).insetBy(dx: -1e-9, dy: -1e-9).contains($0) })
        }
    }

    @Test func fiveWindowsMakeThreeOverTwo() {
        #expect(Tidy.cells(for: 5) == [
            r(0, 0, 1/3, 0.5), r(1/3, 0, 1/3, 0.5), r(2/3, 0, 1/3, 0.5),
            r(0, 0.5, 0.5, 0.5), r(0.5, 0.5, 0.5, 0.5),
        ])
    }
}

@Suite struct TidyAssignment {
    @Test func windowsKeepTheirRoughArrangement() {
        // Four windows roughly in the four corners, listed in a scrambled order.
        let windows = [r(0.55, 0.6, 0.3, 0.3), r(0.05, 0.05, 0.4, 0.3), r(0.6, 0.1, 0.3, 0.2), r(0.1, 0.55, 0.3, 0.35)]
        #expect(Tidy.layout(windows) == [r(0.5, 0.5, 0.5, 0.5), r(0, 0, 0.5, 0.5), r(0.5, 0, 0.5, 0.5), r(0, 0.5, 0.5, 0.5)])
    }

    @Test func threeOverlappingWindowsSpreadByHorizontalOrder() {
        let windows = [r(0.4, 0.1, 0.5, 0.8), r(0.0, 0.1, 0.5, 0.8), r(0.2, 0.1, 0.5, 0.8)]
        #expect(Tidy.layout(windows) == [r(2/3, 0, 1/3, 1), r(0, 0, 1/3, 1), r(1/3, 0, 1/3, 1)])
    }

    @Test func assignmentIsOptimalNotGreedy() {
        // Greedy (first window takes its nearest cell) would give window 0 the left cell and
        // strand window 1 far right; the optimum shifts window 0 right instead.
        let cells = [r(0, 0, 0.5, 1), r(0.5, 0, 0.5, 1)]
        let windows = [r(0.26, 0, 0, 1), r(0.0, 0, 0, 1)]
        #expect(Tidy.assign(windows, to: cells) == [1, 0])
    }

    @Test func fourteenWindowsAssignEveryCellOnce() {
        let windows = (0..<14).map { i in r(CGFloat(i % 5) / 5, CGFloat(i / 5) / 3, 0.2, 0.3) }
        let assignment = Tidy.assign(windows, to: Tidy.cells(for: 14))
        #expect(Set(assignment) == Set(0..<14))
    }
}

@Suite struct TidyMalformedFrames {
    @Test("A window reporting NaN or infinite geometry still gets a cell, without crashing")
    func nonFiniteFrames() {
        let windows = [
            CGRect(x: CGFloat.nan, y: 0, width: 0.3, height: 0.3),
            CGRect(x: 0.6, y: 0.1, width: 0.3, height: 0.3),
            CGRect(x: CGFloat.infinity, y: -CGFloat.infinity, width: 0.3, height: 0.3),
            CGRect(x: 0.1, y: 0.6, width: 0.3, height: 0.3),
        ]
        let cells = Tidy.assign(windows, to: Tidy.cells(for: windows.count))
        #expect(Set(cells) == Set(0..<windows.count))
        #expect(Tidy.layout(windows).count == windows.count)
    }
}
