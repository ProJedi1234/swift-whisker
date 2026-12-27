/// One trackpad gesture, from the first touch to the end of its momentum.
struct ScrollGesture {
    /// The scroll views under the pointer when it began, then only the one it moved.
    /// Holding on to them keeps a removed view's gesture from moving to a neighbour.
    var candidates: [ScrollState]
}

extension Application {
    // MARK: - Terminal support

    /// Ask for wheel and trackpad events only while there is something to scroll,
    /// because mouse reporting takes over the terminal's own text selection.
    func refreshScrollSupport() {
        guard isRunning, let ansi = backend as? ANSIBackend else { return }
        ansi.setScrollReporting(backend.renderMode == .fullscreen && rootNode?.fillsHeight == true)

        var metrics = ScrollMetrics()
        if let cellHeight = ansi.cellPixelHeight {
            metrics.cellHeight = cellHeight
            metrics.maxRegions = smoothScrollRegionLimit
        }
        if metrics != viewBuilder.scrollMetrics {
            viewBuilder.scrollMetrics = metrics
            scheduleUpdate()
        }
    }

    // MARK: - Input

    func handleMouse(_ event: MouseEvent) -> Bool {
        guard case .scroll(let delta) = event.kind else { return false }
        let gesture = delta.phase == .continued ? scrollGesture : nil
        let candidates = gesture?.candidates ?? scrollStates(at: event.position)
        scrollGesture = delta.phase == .none ? nil : ScrollGesture(candidates: candidates)

        let isForward: Bool
        switch delta.amount {
        case .rows(let amount), .pixels(let amount):
            guard amount != 0 else { return false }
            isForward = amount > 0
        }

        // A gesture and its momentum stay with the view they started on, even if
        // the pointer drifts off it.
        guard let node = scrollNode(among: candidates, isForward: isForward),
              let state = node[.scrollState] else { return false }
        scrollGesture?.candidates = [state]

        let pixels: Double
        switch delta.amount {
        case .rows(let rows): pixels = rows * Double(state.cellHeight)
        case .pixels(let value): pixels = value
        }
        guard state.scroll(by: pixels) else { return false }
        node.moveScrolledContent()
        return true
    }

    private func scrollStates(at position: Position) -> [ScrollState] {
        var states: [ScrollState] = []
        rootNode?.traverse { node in
            if let state = node[.scrollState], node.frame.contains(position),
               node.isVisibleInScrollViews(at: position) { states.append(state) }
        }
        return states
    }

    /// The innermost of `states` still on screen that can move that way.
    private func scrollNode(among states: [ScrollState], isForward: Bool) -> Node? {
        var hit: Node?
        rootNode?.traverse { node in
            // Later nodes are deeper or drawn on top.
            if let state = node[.scrollState], states.contains(where: { $0 === state }),
               state.canScroll(by: isForward ? 1 : -1) { hit = node }
        }
        return hit
    }

    /// Bring the focused control into view in every scroll view around it.
    func revealFocusedNode() {
        guard let focused = focusedNode else { return }
        var ancestor = focused.enclosingScrollNode
        while let node = ancestor, let state = node[.scrollState] {
            let frame = focused.frame
            let viewport = state.viewport
            if frame.minY < viewport.minY {
                state.scroll(toRow: state.firstRow + frame.minY - viewport.minY)
            } else if frame.maxY >= viewport.maxY {
                // Keep the top in sight when the control is taller than the viewport.
                let rows = min(frame.maxY - viewport.maxY, frame.minY - viewport.minY)
                state.scroll(toRow: state.firstRow + rows)
            }
            node.moveScrolledContent()
            ancestor = node.enclosingScrollNode
        }
    }

    // MARK: - Rendering

    /// Where the terminal cursor goes, or `nil` when no visible text field has focus.
    var focusedCursor: Position? {
        guard let focused = focusedNode, focused[.getText] != nil else { return nil }
        let cursor = Position(x: focused.frame.x + textInputCursorColumn(for: focused), y: focused.frame.y)
        return focused.isVisibleInScrollViews(at: cursor) ? cursor : nil
    }

    /// Draw `node` and its descendants. `rows` limits the work to what can be seen.
    func renderNode(_ node: Node, rows: Range<Int>, into buffer: inout RenderBuffer) {
        node.render?(node.frame, &buffer)
        if let state = node[.scrollState] {
            renderScrolledContent(of: node, state: state, rows: rows, into: &buffer)
            return
        }
        for child in node.children where child.frame.maxY > rows.lowerBound && child.frame.minY < rows.upperBound {
            renderNode(child, rows: rows, into: &buffer)
        }
    }

    private func renderScrolledContent(
        of node: Node, state: ScrollState, rows: Range<Int>, into buffer: inout RenderBuffer
    ) {
        let viewport = state.viewport
        guard let content = node.children.first, viewport.size.area > 0 else { return }
        let isRegion = state.isSmooth && state.overflows && backend.renderMode == .fullscreen
        let visible = (viewport.minY - (isRegion ? 1 : 0))..<viewport.maxY
        guard visible.overlaps(rows) else { return }

        var drawn = RenderBuffer()
        renderNode(content, rows: visible.clamped(to: rows), into: &drawn)

        var region = ScrollRegion(rect: viewport, position: state.position, cellHeight: state.cellHeight)
        let start = buffer.commands.count
        for command in drawn.commands {
            let point = command.position
            let end = point.x + terminalCellWidth(command.cell.char)
            guard point.x >= viewport.minX, end <= viewport.maxX else { continue }
            if (viewport.minY..<viewport.maxY).contains(point.y) {
                buffer.commands.append(command)
            } else if isRegion, point.y == viewport.minY - 1 {
                region.partialRow[point.x] = command.cell
            }
        }
        region.commands = start..<buffer.commands.count
        if isRegion { buffer.scrollRegions.append(region) }
    }

    /// The regions the terminal can scroll by pixels in this frame. The others
    /// are drawn at whole rows.
    func usableRegions(in buffer: RenderBuffer, bounds: Size) -> [ScrollRegion] {
        let screen = Rect(origin: .zero, size: bounds)
        let usable = buffer.scrollRegions.filter { region in
            guard region.rect.intersection(screen) == region.rect else { return false }
            // Anything drawn over the region would be shifted along with it.
            let others = [buffer.commands[..<region.commands.lowerBound], buffer.commands[region.commands.upperBound...]]
            return !others.joined().contains { command in
                let cells = Rect(origin: command.position, size: Size(width: terminalCellWidth(command.cell.char), height: 1))
                return region.rect.intersection(cells) != nil
            }
        }
        return Array(usable.prefix(viewBuilder.scrollMetrics.maxRegions))
    }
}

extension Node {
    /// Whether every scroll view around this node shows `position`.
    func isVisibleInScrollViews(at position: Position) -> Bool {
        var ancestor = enclosingScrollNode
        while let node = ancestor {
            guard node[.scrollState]?.viewport.contains(position) == true else { return false }
            ancestor = node.enclosingScrollNode
        }
        return true
    }
}
