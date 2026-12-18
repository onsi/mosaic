import CoreGraphics
import Foundation

/// ⌃⌥⌘T: tidy the windows on a screen by getting rid of their overlap while moving them as
/// little as possible. There is no grid: the windows start where they are, and simulated
/// annealing searches for an arrangement that trades overlap against movement (and, if allowed,
/// against shrinking).
///
/// Every arrangement has a cost, in units of the screen so it doesn't depend on its size:
///
///     cost = overlapWeight × Σ overlap area of each pair / screen area
///          + moveWeight    × Σ (Δx / screen width)² + (Δy / screen height)²
///          + shrinkWeight  × Σ area lost / original area
///
/// Each step changes one window: a slide, a snap of one of its edges against a neighbour's or the
/// screen's, or (when shrinking is allowed) a resize. Worse arrangements are kept now and then
/// while the temperature is high, so a jam can be escaped; the best arrangement seen wins. A
/// last pass snaps edges that ended up a few points apart, so the result looks deliberate. The
/// random generator is seeded, so the same windows always tidy the same way.
public enum Tidy {
    /// At most this many windows are tidied: the frontmost ones.
    public static let maxWindows = 14

    public struct Options: Sendable {
        /// Whether windows may shrink (never grow) when they can't all fit without overlap.
        public var allowShrink = true
        /// The smallest a window may shrink to, as a fraction of its width and of its height.
        public var minScale: CGFloat = 0.5
        /// Whether the last pass lines up edges that ended up nearly touching.
        public var snapEdges = true
        /// Edges closer than this, in points, are lined up by the last pass.
        public var snapDistance: CGFloat = 12
        public var overlapWeight: Double = 40
        public var moveWeight: Double = 1
        public var shrinkWeight: Double = 1
        public var iterations = 60_000
        public var seed: UInt64 = 0x6D6F_7361_6963  // "mosaic"
        /// Windows that stay exactly where they are: ones that refused the frame they were
        /// given last time. The others are arranged around them.
        public var locked: Set<Int> = []

        public init() {}
    }

    /// Where each window goes. `windows` and `screen` are in the same coordinates (points); the
    /// result keeps every window inside `screen`.
    public static func arrange(_ windows: [CGRect], in screen: CGRect, options: Options = Options()) -> [CGRect] {
        guard !windows.isEmpty, screen.width > 0, screen.height > 0 else { return windows }
        var annealer = Annealer(originals: windows.map { fit($0, in: screen) }, screen: screen, options: options)
        annealer.run()
        if options.allowShrink { annealer.trimRemainingOverlap() }
        if options.snapEdges { annealer.snapNearbyEdges() }
        return annealer.best
    }

    /// The total area where windows overlap, pair by pair.
    public static func overlapArea(_ windows: [CGRect]) -> CGFloat {
        var total: CGFloat = 0
        for i in windows.indices {
            for j in windows.indices where j > i { total += area(windows[i].intersection(windows[j])) }
        }
        return total
    }

    static func area(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }

    /// `rect`, no bigger than `screen` and moved inside it.
    static func fit(_ rect: CGRect, in screen: CGRect) -> CGRect {
        let width = min(rect.width, screen.width), height = min(rect.height, screen.height)
        let x = min(max(rect.minX, screen.minX), screen.maxX - width)
        let y = min(max(rect.minY, screen.minY), screen.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

/// The search itself. A step only recomputes the cost of the window it changes.
struct Annealer {
    let originals: [CGRect]
    let screen: CGRect
    let options: Tidy.Options
    private(set) var current: [CGRect]
    private(set) var best: [CGRect]
    private var rng: SplitMix64

    init(originals: [CGRect], screen: CGRect, options: Tidy.Options) {
        self.originals = originals
        self.screen = screen
        self.options = options
        current = originals
        best = originals
        rng = SplitMix64(seed: options.seed)
    }

    var screenArea: Double { Double(screen.width * screen.height) }

    /// The cost of the whole arrangement.
    func cost(_ rects: [CGRect]) -> Double {
        var total = options.overlapWeight * Double(Tidy.overlapArea(rects)) / screenArea
        for i in rects.indices { total += ownCost(rects[i], of: i) }
        return total
    }

    /// Window `i`'s cost apart from overlap: how far it moved and how much it shrank.
    func ownCost(_ rect: CGRect, of i: Int) -> Double {
        let original = originals[i]
        let dx = Double((rect.midX - original.midX) / screen.width)
        let dy = Double((rect.midY - original.midY) / screen.height)
        let lost = 1 - Double(Tidy.area(rect) / max(Tidy.area(original), 1))
        return options.moveWeight * (dx * dx + dy * dy) + options.shrinkWeight * max(lost, 0)
    }

    /// Window `i`'s share of the cost: its overlap with every other window, plus its own cost.
    func costOf(_ rect: CGRect, at i: Int, among rects: [CGRect]) -> Double {
        var overlap: CGFloat = 0
        for j in rects.indices where j != i { overlap += Tidy.area(rect.intersection(rects[j])) }
        return options.overlapWeight * Double(overlap) / screenArea + ownCost(rect, of: i)
    }

    mutating func run() {
        let movable = originals.indices.filter { !options.locked.contains($0) }
        guard originals.count > 1, !movable.isEmpty, Tidy.overlapArea(originals) > 0 else { return }
        var currentCost = cost(current)
        var bestCost = currentCost
        let hot = 0.05, cold = 1e-6
        let steps = max(options.iterations, 1)
        for step in 0..<steps {
            let progress = Double(step) / Double(steps)
            let temperature = hot * pow(cold / hot, progress)
            let i = movable[Int(rng.next() % UInt64(movable.count))]
            let candidate = Tidy.fit(propose(for: i, progress: progress), in: screen)
            let delta = costOf(candidate, at: i, among: current) - costOf(current[i], at: i, among: current)
            if delta <= 0 || rng.unit() < exp(-delta / temperature) {
                current[i] = candidate
                currentCost += delta
                if currentCost < bestCost - 1e-12 {
                    bestCost = currentCost
                    best = current
                }
            }
        }
    }

    /// A changed version of window `i`. Steps shrink as the search cools.
    mutating func propose(for i: Int, progress: Double) -> CGRect {
        let rect = current[i]
        let scale = 0.25 * (1 - progress) + 0.005  // of the screen
        switch rng.next() % 10 {
        case 0..<5:  // slide
            return rect.offsetBy(dx: CGFloat(rng.gaussian() * scale) * screen.width,
                                 dy: CGFloat(rng.gaussian() * scale) * screen.height)
        case 5..<8:  // snap an edge against another window's edge, or the screen's
            return snap(rect, against: snapTarget(excluding: i))
        default:
            guard options.allowShrink else {
                return rect.offsetBy(dx: CGFloat(rng.gaussian() * scale) * screen.width, dy: 0)
            }
            return resize(rect, of: i, by: scale)
        }
    }

    mutating func snapTarget(excluding i: Int) -> CGRect? {
        let j = Int(rng.next() % UInt64(current.count + 1))
        return j == current.count || j == i ? nil : current[j]
    }

    /// `rect` moved so one of its edges meets the opposite edge of `other` (or, with nil, the
    /// same edge of the screen).
    mutating func snap(_ rect: CGRect, against other: CGRect?) -> CGRect {
        var r = rect
        switch rng.next() % 4 {
        case 0: r.origin.x = other.map { $0.maxX } ?? screen.minX                  // left edge
        case 1: r.origin.x = (other.map { $0.minX } ?? screen.maxX) - r.width      // right edge
        case 2: r.origin.y = other.map { $0.maxY } ?? screen.minY                  // top edge
        default: r.origin.y = (other.map { $0.minY } ?? screen.maxY) - r.height    // bottom edge
        }
        return r
    }

    /// `rect` with its width or height changed, between `minScale` of the original and the
    /// original, from a random corner.
    mutating func resize(_ rect: CGRect, of i: Int, by scale: Double) -> CGRect {
        let original = originals[i]
        var r = rect
        let factor = CGFloat(1 + rng.gaussian() * scale)
        if rng.next() % 2 == 0 {
            let width = min(max(r.width * factor, original.width * options.minScale), original.width)
            if rng.next() % 2 == 0 { r.origin.x = r.maxX - width }
            r.size.width = width
        } else {
            let height = min(max(r.height * factor, original.height * options.minScale), original.height)
            if rng.next() % 2 == 0 { r.origin.y = r.maxY - height }
            r.size.height = height
        }
        return r
    }

    /// Annealing leaves slivers of overlap that a step can't quite close. Close each one by
    /// pulling in one edge of one of the two windows, the cheaper of the choices, when that is
    /// within `minScale`.
    mutating func trimRemainingOverlap() {
        var rects = best
        for _ in 0..<3 {
            var changed = false
            for i in rects.indices {
                for j in rects.indices where j != i {
                    let overlap = rects[i].intersection(rects[j])
                    guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { continue }
                    var options: [(Int, CGRect)] = []
                    for (k, other) in [(i, rects[j]), (j, rects[i])] {
                        let r = rects[k]
                        // Pull in whichever edge of r lies inside the other window.
                        if other.minX > r.minX && other.minX < r.maxX { options.append((k, CGRect(x: r.minX, y: r.minY, width: other.minX - r.minX, height: r.height))) }
                        if other.maxX < r.maxX && other.maxX > r.minX { options.append((k, CGRect(x: other.maxX, y: r.minY, width: r.maxX - other.maxX, height: r.height))) }
                        if other.minY > r.minY && other.minY < r.maxY { options.append((k, CGRect(x: r.minX, y: r.minY, width: r.width, height: other.minY - r.minY))) }
                        if other.maxY < r.maxY && other.maxY > r.minY { options.append((k, CGRect(x: r.minX, y: other.maxY, width: r.width, height: r.maxY - other.maxY))) }
                    }
                    // Overlap is what tidying is for, so a trim happens even when the cost says
                    // a small sliver of overlap is cheaper than the area it takes: the cheapest
                    // trim wins.
                    var bestTrial: [CGRect]? = nil, bestCost = CGFloat.infinity
                    for (k, trimmed) in options
                    where !self.options.locked.contains(k)
                        && trimmed.width >= originals[k].width * self.options.minScale - 0.5
                        && trimmed.height >= originals[k].height * self.options.minScale - 0.5 {
                        var trial = rects
                        trial[k] = trimmed
                        let c = cost(trial)
                        if c < bestCost - 1e-9 { bestCost = c; bestTrial = trial }
                    }
                    if let bestTrial { rects = bestTrial; changed = true }
                }
            }
            if !changed { break }
        }
        best = rects
        current = rects
    }

    /// Lines up edges of the best arrangement that are within `snapDistance` of another window's
    /// edge or the screen's, whenever that adds no overlap.
    mutating func snapNearbyEdges() {
        guard best != originals else { return }  // nothing was tidied: leave the windows alone
        var rects = best
        let d = options.snapDistance
        for _ in 0..<2 {
            for i in rects.indices where rects[i] != originals[i] && !options.locked.contains(i) {
                var xs: [CGFloat] = [screen.minX, screen.maxX], ys: [CGFloat] = [screen.minY, screen.maxY]
                for j in rects.indices where j != i {
                    xs += [rects[j].minX, rects[j].maxX]
                    ys += [rects[j].minY, rects[j].maxY]
                }
                let r = rects[i]
                var candidates: [CGRect] = []
                if let x = xs.first(where: { abs($0 - r.minX) < d && $0 != r.minX }) { candidates.append(r.with(x: x)) }
                if let x = xs.first(where: { abs($0 - r.maxX) < d && $0 != r.maxX }) { candidates.append(r.with(x: x - r.width)) }
                if let y = ys.first(where: { abs($0 - r.minY) < d && $0 != r.minY }) { candidates.append(r.with(y: y)) }
                if let y = ys.first(where: { abs($0 - r.maxY) < d && $0 != r.maxY }) { candidates.append(r.with(y: y - r.height)) }
                for candidate in candidates {
                    var trial = rects
                    trial[i] = Tidy.fit(candidate, in: screen)
                    if Tidy.overlapArea(trial) <= Tidy.overlapArea(rects) + 0.5 { rects = trial }
                }
            }
        }
        best = rects
        current = rects
    }
}

extension CGRect {
    func with(x: CGFloat) -> CGRect { CGRect(x: x, y: minY, width: width, height: height) }
    func with(y: CGFloat) -> CGRect { CGRect(x: minX, y: y, width: width, height: height) }
}

/// A small, fast, seedable random generator (SplitMix64), so tidying is repeatable.
struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in [0, 1).
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }

    /// Standard normal (Box–Muller).
    mutating func gaussian() -> Double {
        let u = max(unit(), .leastNonzeroMagnitude)
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * unit())
    }
}
