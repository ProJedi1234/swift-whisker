/// Tracks the cells in the alternate screen for one terminal session.
struct FullscreenRenderer {
    private var previous: [Position: Cell] = [:]
    private(set) var size: Size?
    private var cursor: Position?
    private var scrollRegions = ScrollRegionRenderer()

    mutating func render(
        _ buffer: RenderBuffer,
        regions: [ScrollRegion] = [],
        bounds: Size,
        backend: TerminalBackend,
        cursor target: Position?
    ) {
        let repaint = size != bounds
        let scrolls = repaint ? !regions.isEmpty : scrollRegions.needsUpdate(regions)
        // The terminal must never show a region after it moves but before its new rows are drawn.
        if scrolls { backend.writeRaw(ANSI.synchronizedUpdateOn) }
        if repaint {
            scrollRegions.removeAll(backend: backend)
            size = bounds
            previous.removeAll(keepingCapacity: true)
            backend.clearScreen()
        }

        if scrolls {
            scrollRegions.reconcile(regions, backend: backend)
            scrollRegions.update(regions, screen: &previous, backend: backend)
        }

        var frame: [Position: Cell] = [:]
        var wide: [Position] = []
        frame.reserveCapacity(buffer.commands.count)
        for command in buffer.commands {
            let point = command.position
            let width = terminalCellWidth(command.cell.char)
            guard (0..<bounds.height).contains(point.y), (0..<bounds.width).contains(point.x),
                  point.x + width <= bounds.width else { continue }
            if width > 1 { wide.append(point) }
            frame[point] = command.cell
        }

        // The backend sorts each batch. Erase first so an old trailing cell can't
        // overwrite the right half of a new wide glyph.
        let removed = erasures(before: frame)
        let replayRows = overlappingRows(wide, in: frame)
        let changed = frame.compactMap { point, cell -> RenderCommand? in
            guard previous[point] != cell || replayRows.contains(point.y) else { return nil }
            return RenderCommand(position: point, cell: cell)
        }
        guard repaint || scrolls || !removed.isEmpty || !changed.isEmpty || cursor != target else { return }
        if !removed.isEmpty { backend.write(removed) }
        if !changed.isEmpty { backend.write(changed) }
        previous = frame

        if let target { backend.moveCursor(to: target) }
        if repaint || (cursor == nil) != (target == nil) {
            backend.setCursorVisible(target != nil)
        }
        cursor = target
        if scrolls { backend.writeRaw(ANSI.synchronizedUpdateOff) }
        backend.flush()
    }

    private func erasures(before frame: [Position: Cell]) -> [RenderCommand] {
        previous.compactMap { point, old -> RenderCommand? in
            // A narrow overwrite can give the trailing half the new background.
            if let new = frame[point] {
                guard old.char != new.char, terminalCellWidth(old.char) > terminalCellWidth(new.char) else { return nil }
            }
            return RenderCommand(position: point, cell: .empty)
        }
    }

    private func overlappingRows(_ wide: [Position], in frame: [Position: Cell]) -> Set<Int> {
        // A ZStack can put text on the trailing half of a wide glyph. Replay the
        // row in terminal order when either layer changes, including removal.
        var replayRows = Set<Int>()
        for point in wide {
            let next = Position(x: point.x + 1, y: point.y)
            let glyphChanged = previous[point] != frame[point]
            if glyphChanged ? frame[next] != nil : previous[next] != frame[next] {
                replayRows.insert(point.y)
            }
        }
        return replayRows
    }
}
