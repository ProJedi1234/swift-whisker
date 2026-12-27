/// The terminal's answers to `ANSI.smoothScrollQuery`.
struct SmoothScrollSupport {
    private var reportedRegions = 0
    private var scrollsToPositions = false

    /// How many regions can scroll at once. Zero until both answers arrive.
    var regionLimit: Int { scrollsToPositions ? reportedRegions : 0 }

    mutating func accept(_ reply: String) {
        let keys = Set(reply.split(separator: ":"))
        guard keys.contains("a=q") else { return }
        if keys.isSuperset(of: ["e=s", "P=0"]) {
            scrollsToPositions = true
        } else if let limit = keys.first(where: { $0.hasPrefix("n=") }).flatMap({ Int($0.dropFirst(2)) }) {
            reportedRegions = max(0, limit)
        }
    }
}

/// What the terminal offers for scrolling, shared by every scroll view.
struct ScrollMetrics: Equatable {
    /// Used for pixel arithmetic when the terminal doesn't report its cell size.
    static let nominalCellHeight = 20

    var cellHeight = ScrollMetrics.nominalCellHeight
    /// How many regions the terminal can scroll by pixels at once. Zero means none.
    var maxRegions = 0

    var isSmooth: Bool { maxRegions > 0 }
}

/// Where a scroll view is scrolled to. Lives in the node's persistent state, so
/// it survives rebuilds.
final class ScrollState {
    private var exactPosition: Double = 0
    private(set) var cellHeight = ScrollMetrics.nominalCellHeight
    private(set) var isSmooth = false
    private(set) var contentRows = 0
    private(set) var viewport = Rect.zero

    /// Pixels between the top of the content and the top of the viewport.
    var position: Int { Int(exactPosition.rounded()) }
    var maxPosition: Int { max(0, contentRows - viewport.height) * cellHeight }
    var overflows: Bool { contentRows > viewport.height }

    /// The content row in the viewport's first row. While a smooth position sits
    /// between two rows, the row before this one is partly visible above it.
    var firstRow: Int {
        isSmooth ? (position + cellHeight - 1) / cellHeight : (position + cellHeight / 2) / cellHeight
    }

    func update(contentRows: Int, viewport: Rect, cellHeight: Int, isSmooth: Bool) {
        exactPosition *= Double(cellHeight) / Double(self.cellHeight)
        self.contentRows = contentRows
        self.viewport = viewport
        self.cellHeight = cellHeight
        self.isSmooth = isSmooth
        exactPosition = clamp(exactPosition)
    }

    func moveViewport(by rows: Int) {
        viewport.origin.y += rows
    }

    func canScroll(by delta: Double) -> Bool {
        delta < 0 ? exactPosition > 0 : exactPosition < Double(maxPosition)
    }

    /// Returns whether the position changed.
    @discardableResult
    func scroll(by delta: Double) -> Bool {
        let target = clamp(exactPosition + delta)
        guard target != exactPosition else { return false }
        exactPosition = target
        return true
    }

    @discardableResult
    func scroll(toRow row: Int) -> Bool {
        scroll(by: Double(row * cellHeight) - exactPosition)
    }

    private func clamp(_ value: Double) -> Double {
        min(max(0, value), Double(maxPosition))
    }
}
