import CoreGraphics
import Foundation

/// The second press of ⌃⌥⌘T: tidy, then grow the windows until they fill the screen.
///
/// Two passes, because they want different things: tidy keeps windows near where they were,
/// and fill then moves and grows them into the space left over. The fill pass
///
/// 1. grows greedily: every window pushes each edge out until it meets a neighbour or the
///    screen's edge (left and right for all windows, then up and down, until nothing grows);
/// 2. where gaps remain (an L-shaped hole no single window can take), anneals to maximise the
///    area covered, without overlap and with a small pull toward where tidy put each window;
/// 3. grows greedily again and trims any sliver of overlap.
public enum Fill {
    public struct Options: Sendable {
        public var tidy = Tidy.Options()
        /// Gaps smaller than this fraction of the screen are left to the greedy passes.
        public var gapTolerance: CGFloat = 0.002
        public var overlapWeight: Double = 40
        public var uncoveredWeight: Double = 10
        public var moveWeight: Double = 0.5
        public var iterations = 30_000
        /// Windows that stay exactly where they are (see `Tidy.Options.locked`).
        public var locked: Set<Int> {
            get { tidy.locked }
            set { tidy.locked = newValue }
        }

        public init() {}
    }

    public static func arrange(_ windows: [CGRect], in screen: CGRect, options: Options = Options()) -> [CGRect] {
        guard !windows.isEmpty, screen.width > 0, screen.height > 0 else { return windows }
        let tidied = Tidy.arrange(windows, in: screen, options: options.tidy)
        let locked = options.locked
        var rects = grow(tidied, in: screen, locked: locked)
        if uncoveredArea(rects, in: screen) > options.gapTolerance * screen.width * screen.height {
            var annealer = FillAnnealer(anchors: tidied, start: rects, screen: screen, options: options)
            annealer.run()
            rects = grow(trimOverlap(annealer.best, locked: locked), in: screen, locked: locked)
        }
        return trimOverlap(rects, locked: locked)
    }

    /// Every window grown, edge by edge, until it meets a neighbour or the screen's edge.
    public static func grow(_ windows: [CGRect], in screen: CGRect, locked: Set<Int> = []) -> [CGRect] {
        var rects = windows
        for _ in 0..<8 {
            let before = rects
            for i in rects.indices where !locked.contains(i) { rects[i] = growHorizontally(i, rects, in: screen) }
            for i in rects.indices where !locked.contains(i) { rects[i] = growVertically(i, rects, in: screen) }
            if rects == before { break }
        }
        return rects
    }

    static let eps: CGFloat = 0.5

    static func growHorizontally(_ i: Int, _ rects: [CGRect], in screen: CGRect) -> CGRect {
        let r = rects[i]
        var left = screen.minX, right = screen.maxX
        for (j, o) in rects.enumerated() where j != i && o.minY < r.maxY - eps && o.maxY > r.minY + eps {
            if o.maxX <= r.minX + eps { left = max(left, o.maxX) }
            if o.minX >= r.maxX - eps { right = min(right, o.minX) }
        }
        return CGRect(x: min(left, r.minX), y: r.minY, width: max(right, r.maxX) - min(left, r.minX), height: r.height)
    }

    static func growVertically(_ i: Int, _ rects: [CGRect], in screen: CGRect) -> CGRect {
        let r = rects[i]
        var top = screen.minY, bottom = screen.maxY
        for (j, o) in rects.enumerated() where j != i && o.minX < r.maxX - eps && o.maxX > r.minX + eps {
            if o.maxY <= r.minY + eps { top = max(top, o.maxY) }
            if o.minY >= r.maxY - eps { bottom = min(bottom, o.minY) }
        }
        return CGRect(x: r.minX, y: min(top, r.minY), width: r.width, height: max(bottom, r.maxY) - min(top, r.minY))
    }

    /// Whether these windows already cover the screen, all but `tolerance` of it: then a fill
    /// has nothing to do, and ⌃⌥⌘T skips straight from tidy to undo.
    public static func covers(_ windows: [CGRect], _ screen: CGRect, tolerance: CGFloat = 0.005) -> Bool {
        guard screen.width > 0, screen.height > 0 else { return true }
        return uncoveredArea(windows, in: screen) <= tolerance * screen.width * screen.height
    }

    /// The screen area no window covers, exactly (by splitting the screen at every window edge).
    public static func uncoveredArea(_ windows: [CGRect], in screen: CGRect) -> CGFloat {
        let clipped = windows.map { $0.intersection(screen) }.filter { !$0.isNull }
        let xs = Array(Set([screen.minX, screen.maxX] + clipped.flatMap { [$0.minX, $0.maxX] })).sorted()
        let ys = Array(Set([screen.minY, screen.maxY] + clipped.flatMap { [$0.minY, $0.maxY] })).sorted()
        var uncovered: CGFloat = 0
        for a in 0..<(xs.count - 1) {
            for b in 0..<(ys.count - 1) {
                let cx = (xs[a] + xs[a + 1]) / 2, cy = (ys[b] + ys[b + 1]) / 2
                if !clipped.contains(where: { $0.contains(CGPoint(x: cx, y: cy)) }) {
                    uncovered += (xs[a + 1] - xs[a]) * (ys[b + 1] - ys[b])
                }
            }
        }
        return uncovered
    }

    /// The smallest window fill makes: narrower or shorter is useless, and apps refuse it anyway.
    static let minWidth: CGFloat = 100, minHeight: CGFloat = 80

    /// Removes overlap by pulling in one edge of one window of each overlapping pair: whichever
    /// loses the least area. A trim that would leave a window under `minWidth` × `minHeight` (or
    /// smaller than it already was) is never made: a sliver of overlap beats a crushed window.
    static func trimOverlap(_ windows: [CGRect], locked: Set<Int> = []) -> [CGRect] {
        var rects = windows
        for _ in 0..<4 {
            var changed = false
            for i in rects.indices {
                for j in rects.indices where j > i {
                    let overlap = rects[i].intersection(rects[j])
                    guard !overlap.isNull, overlap.width > eps, overlap.height > eps else { continue }
                    var choices: [(Int, CGRect)] = []
                    for (k, other) in [(i, rects[j]), (j, rects[i])] where !locked.contains(k) {
                        let r = rects[k]
                        if other.minX > r.minX, other.minX < r.maxX { choices.append((k, CGRect(x: r.minX, y: r.minY, width: other.minX - r.minX, height: r.height))) }
                        if other.maxX < r.maxX, other.maxX > r.minX { choices.append((k, CGRect(x: other.maxX, y: r.minY, width: r.maxX - other.maxX, height: r.height))) }
                        if other.minY > r.minY, other.minY < r.maxY { choices.append((k, CGRect(x: r.minX, y: r.minY, width: r.width, height: other.minY - r.minY))) }
                        if other.maxY < r.maxY, other.maxY > r.minY { choices.append((k, CGRect(x: r.minX, y: other.maxY, width: r.width, height: r.maxY - other.maxY))) }
                    }
                    choices.removeAll { c in
                        c.1.width < min(minWidth, rects[c.0].width) || c.1.height < min(minHeight, rects[c.0].height)
                    }
                    let lost = { (c: (Int, CGRect)) in Tidy.area(rects[c.0]) - Tidy.area(c.1) }
                    if let best = choices.min(by: { lost($0) < lost($1) }) {
                        rects[best.0] = best.1
                        changed = true
                    }
                }
            }
            if !changed { break }
        }
        return rects
    }
}

/// Anneals toward covering the screen: the cost rewards area covered (screen area minus the
/// windows' areas plus their overlap, exact when no three windows overlap), punishes overlap,
/// and pulls a little toward where tidy put each window.
struct FillAnnealer {
    let anchors: [CGRect]
    let screen: CGRect
    let options: Fill.Options
    private(set) var current: [CGRect]
    private(set) var best: [CGRect]
    private var rng: SplitMix64

    init(anchors: [CGRect], start: [CGRect], screen: CGRect, options: Fill.Options) {
        self.anchors = anchors
        self.screen = screen
        self.options = options
        current = start
        best = start
        rng = SplitMix64(seed: options.tidy.seed &+ 1)
    }

    var screenArea: Double { Double(screen.width * screen.height) }

    func costOf(_ rect: CGRect, at i: Int, among rects: [CGRect]) -> Double {
        var overlap: CGFloat = 0
        for j in rects.indices where j != i { overlap += Tidy.area(rect.intersection(rects[j])) }
        let a = anchors[i]
        let dx = Double((rect.midX - a.midX) / screen.width), dy = Double((rect.midY - a.midY) / screen.height)
        return (options.overlapWeight + options.uncoveredWeight) * Double(overlap) / screenArea
            - options.uncoveredWeight * Double(Tidy.area(rect)) / screenArea
            + options.moveWeight * (dx * dx + dy * dy)
    }

    func cost(_ rects: [CGRect]) -> Double {
        var total = options.uncoveredWeight
        for i in rects.indices {
            let a = anchors[i]
            let dx = Double((rects[i].midX - a.midX) / screen.width), dy = Double((rects[i].midY - a.midY) / screen.height)
            total += options.moveWeight * (dx * dx + dy * dy) - options.uncoveredWeight * Double(Tidy.area(rects[i])) / screenArea
        }
        return total + (options.overlapWeight + options.uncoveredWeight) * Double(Tidy.overlapArea(rects)) / screenArea
    }

    mutating func run() {
        let movable = current.indices.filter { !options.locked.contains($0) }
        guard !movable.isEmpty else { return }
        var currentCost = cost(current), bestCost = currentCost
        let hot = 0.02, cold = 1e-6
        let steps = max(options.iterations, 1)
        for step in 0..<steps {
            let progress = Double(step) / Double(steps)
            let temperature = hot * pow(cold / hot, progress)
            let i = movable[Int(rng.next() % UInt64(movable.count))]
            // A third of the steps slide a shared edge: every window with an edge on that line
            // moves with it, so one side shrinks while the other grows and coverage holds.
            if rng.next() % 3 == 0, let slid = slideSharedEdge(of: i, progress: progress) {
                let newCost = cost(slid)
                let delta = newCost - currentCost
                if delta <= 0 || rng.unit() < exp(-delta / temperature) {
                    current = slid
                    currentCost = newCost
                    if currentCost < bestCost - 1e-12 { bestCost = currentCost; best = current }
                }
                continue
            }
            let candidate = Tidy.fit(propose(for: i, progress: progress), in: screen)
            guard candidate.width >= Fill.minWidth, candidate.height >= Fill.minHeight else { continue }
            let delta = costOf(candidate, at: i, among: current) - costOf(current[i], at: i, among: current)
            if delta <= 0 || rng.unit() < exp(-delta / temperature) {
                current[i] = candidate
                currentCost += delta
                if currentCost < bestCost - 1e-12 { bestCost = currentCost; best = current }
            }
        }
    }

    /// Every window moved with one edge of window `i`: the windows whose same edge, or whose
    /// opposite edge, lies on that line and beside it. Nil when a locked window is on the line,
    /// or the slide would make a window too small.
    mutating func slideSharedEdge(of i: Int, progress: Double) -> [CGRect]? {
        let r = current[i]
        let vertical = rng.next() % 2 == 0  // a vertical line: a left or right edge
        let line = vertical ? (rng.next() % 2 == 0 ? r.minX : r.maxX) : (rng.next() % 2 == 0 ? r.minY : r.maxY)
        let span = vertical ? (screen.maxX - screen.minX) : (screen.maxY - screen.minY)
        let shift = CGFloat(rng.gaussian() * (0.1 * (1 - progress) + 0.003)) * span
        let eps = Fill.eps
        var rects = current
        var moved = false
        for (k, o) in current.enumerated() {
            let near = { (v: CGFloat) in abs(v - line) < eps }
            if vertical {
                guard near(o.minX) || near(o.maxX) else { continue }
                if options.locked.contains(k) { return nil }
                var minX = o.minX, maxX = o.maxX
                if near(minX) { minX += shift }
                if near(maxX) { maxX += shift }
                guard maxX - minX >= Fill.minWidth, minX >= screen.minX - eps, maxX <= screen.maxX + eps else { return nil }
                rects[k] = CGRect(x: minX, y: o.minY, width: maxX - minX, height: o.height)
            } else {
                guard near(o.minY) || near(o.maxY) else { continue }
                if options.locked.contains(k) { return nil }
                var minY = o.minY, maxY = o.maxY
                if near(minY) { minY += shift }
                if near(maxY) { maxY += shift }
                guard maxY - minY >= Fill.minHeight, minY >= screen.minY - eps, maxY <= screen.maxY + eps else { return nil }
                rects[k] = CGRect(x: o.minX, y: minY, width: o.width, height: maxY - minY)
            }
            moved = true
        }
        return moved ? rects : nil
    }

    /// Moves one edge of window `i`: to a neighbour's edge or the screen's, or by a random step.
    mutating func propose(for i: Int, progress: Double) -> CGRect {
        var r = current[i]
        let edge = rng.next() % 4
        let target: CGFloat
        if rng.next() % 3 != 0 {
            let j = Int(rng.next() % UInt64(current.count + 1))
            let o = j == current.count || j == i ? screen : current[j]
            let fromScreen = j == current.count || j == i
            switch edge {
            case 0: target = fromScreen ? o.minX : o.maxX
            case 1: target = fromScreen ? o.maxX : o.minX
            case 2: target = fromScreen ? o.minY : o.maxY
            default: target = fromScreen ? o.maxY : o.minY
            }
        } else {
            let step = CGFloat(rng.gaussian() * (0.15 * (1 - progress) + 0.005))
            switch edge {
            case 0: target = r.minX + step * screen.width
            case 1: target = r.maxX + step * screen.width
            case 2: target = r.minY + step * screen.height
            default: target = r.maxY + step * screen.height
            }
        }
        switch edge {
        case 0: if target < r.maxX { r = CGRect(x: target, y: r.minY, width: r.maxX - target, height: r.height) }
        case 1: if target > r.minX { r.size.width = target - r.minX }
        case 2: if target < r.maxY { r = CGRect(x: r.minX, y: target, width: r.width, height: r.maxY - target) }
        default: if target > r.minY { r.size.height = target - r.minY }
        }
        return r
    }
}
