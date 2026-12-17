import CoreGraphics

/// ⌃⌥⌘T: tidy the windows on a screen into a clean grid, each window taking the cell nearest
/// where it already is.
public enum Tidy {
    /// At most this many windows are tidied: the frontmost ones.
    public static let maxWindows = 14

    /// The distance any window counts as at most: further than any two points on a screen.
    static let farAway: CGFloat = 1_000

    /// How many windows go in each row, top row first: one row up to 3 windows, two up to 8,
    /// three up to 14, split as evenly as possible with the extra ones in the top rows.
    public static func rowCounts(for count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let rows = count <= 3 ? 1 : count <= 8 ? 2 : 3
        return (0..<rows).map { row in count / rows + (row < count % rows ? 1 : 0) }
    }

    /// The grid's cells in normalized screen coordinates, row by row, left to right.
    public static func cells(for count: Int) -> [CGRect] {
        let rows = rowCounts(for: count)
        let height = 1 / CGFloat(rows.count)
        return rows.enumerated().flatMap { row, columns in
            let width = 1 / CGFloat(columns)
            return (0..<columns).map { column in
                CGRect(x: CGFloat(column) * width, y: CGFloat(row) * height, width: width, height: height)
            }
        }
    }

    /// The cell index for each window (normalized rects), chosen so the total distance between
    /// window centres and their cells' centres is as small as possible. Exact: a dynamic program
    /// over subsets of cells, which is instant for up to `maxWindows` windows.
    public static func assign(_ windows: [CGRect], to cells: [CGRect]) -> [Int] {
        precondition(windows.count == cells.count && windows.count <= 20)
        let n = windows.count
        guard n > 0 else { return [] }
        // A window with a nonsensical frame (NaN, infinite) counts as far from every cell, so it
        // still gets one: every cost stays finite and every assignment is reachable.
        func distance(_ w: Int, _ c: Int) -> CGFloat {
            let dx = windows[w].midX - cells[c].midX, dy = windows[w].midY - cells[c].midY
            let d = (dx * dx + dy * dy).squareRoot()
            return d.isFinite ? min(d, farAway) : farAway
        }
        // best[mask] = least cost of placing windows 0..<popcount(mask) into the cells in mask.
        let full = 1 << n
        var best = [CGFloat](repeating: .infinity, count: full)
        var choice = [Int](repeating: -1, count: full)
        best[0] = 0
        for mask in 0..<full where best[mask] < .infinity {
            let w = mask.nonzeroBitCount
            guard w < n else { continue }
            for c in 0..<n where mask & (1 << c) == 0 {
                let next = mask | (1 << c)
                let cost = best[mask] + distance(w, c)
                if cost < best[next] {
                    best[next] = cost
                    choice[next] = c
                }
            }
        }
        var result = [Int](repeating: 0, count: n)
        var mask = full - 1
        for w in stride(from: n - 1, through: 0, by: -1) {
            let c = choice[mask]
            guard cells.indices.contains(c) else { return Array(0..<n) }  // unreachable; fail safe
            result[w] = c
            mask &= ~(1 << c)
        }
        return result
    }

    /// Where each window goes: the tidy layout for windows now at `windows` (normalized).
    public static func layout(_ windows: [CGRect]) -> [CGRect] {
        let grid = cells(for: windows.count)
        return assign(windows, to: grid).map { grid[$0] }
    }
}
