// MARK: - Scroll View

extension NodeViewBuilder {
    private static let stateKey = "_scroll_state"

    func buildScrollViewNode(_ node: Node, scrollView: any _ScrollViewProtocol, existing: Node?) {
        let state = node.persistentState[Self.stateKey] as? ScrollState ?? ScrollState()
        node.persistentState[Self.stateKey] = state
        node[.scrollState] = state

        node.addChild(buildNode(from: scrollView._content, existing: existing?.children.first))
        node.fillsHeight = true
        // Controls inside bring the content into view as focus reaches them.
        node.isFocusable = node.findFirstFocusable() == nil
        node[.keyHandler] = { [weak node] event in
            guard let node = node else { return false }
            return NodeViewBuilder.scroll(node, state: state, for: event.key)
        }

        let gutter = scrollView._showsIndicators ? 1 : 0
        layoutScrollView(node, state: state, maxHeight: scrollView._maxHeight, gutter: gutter)

        node.render = { [weak node] frame, buffer in
            guard let node = node, gutter > 0, state.overflows, frame.width > 0 else { return }
            NodeViewBuilder.renderIndicator(
                state, x: frame.maxX - 1, isFocused: node.isFocused, buffer: &buffer)
        }
    }

    private func layoutScrollView(_ node: Node, state: ScrollState, maxHeight: Int?, gutter: Int) {
        let limit = maxHeight ?? .max
        let metrics = scrollMetrics

        node.layout = { [weak node] proposal, _ in
            guard let content = node?.children.first else { return (.zero, []) }
            let size = LayoutChild(node: content).sizeThatFits(ProposedSize(
                width: proposal.width.value.map { .atMost(max(0, $0 - gutter)) } ?? .unconstrained,
                height: .unconstrained
            ))
            let height: Int
            switch proposal.height {
            case .exactly(let value): height = value
            case .atMost(let value): height = min(value, limit)
            case .unconstrained: height = min(size.height, limit)
            }
            return (Size(width: proposal.width.resolve(with: size.width + gutter), height: height), [])
        }

        node[.placeChildren] = { [weak node] bounds in
            guard let node = node, let content = node.children.first else { return }
            // A root view is placed in the whole screen without being measured first.
            let height = min(bounds.height, limit)
            node.frame.size.height = height
            let viewport = Rect(x: bounds.x, y: bounds.y, width: max(0, bounds.width - gutter), height: height)
            let size = LayoutChild(node: content).sizeThatFits(ProposedSize(
                width: .atMost(viewport.width),
                height: .unconstrained
            ))
            // The terminal can't scroll one region inside another.
            let isNested = node.enclosingScrollNode != nil
            state.update(
                contentRows: size.height,
                viewport: viewport,
                cellHeight: metrics.cellHeight,
                isSmooth: metrics.isSmooth && !isNested
            )
            content.frame = Rect(
                x: viewport.x, y: viewport.y - state.firstRow, width: size.width, height: size.height)
        }
    }

    private static func scroll(_ node: Node, state: ScrollState, for key: Key) -> Bool {
        let page = max(1, state.viewport.height - 1)
        let scrolled: Bool
        switch key {
        // Arrows belong to focus traversal while a control inside has focus.
        case .up where node.isFocused: scrolled = state.scroll(by: Double(-state.cellHeight))
        case .down where node.isFocused: scrolled = state.scroll(by: Double(state.cellHeight))
        case .pageUp: scrolled = state.scroll(by: Double(-page * state.cellHeight))
        case .pageDown: scrolled = state.scroll(by: Double(page * state.cellHeight))
        case .home: scrolled = state.scroll(toRow: 0)
        case .end: scrolled = state.scroll(toRow: state.contentRows)
        default: return false
        }
        if scrolled { node.moveScrolledContent() }
        return scrolled
    }

    private static func renderIndicator(
        _ state: ScrollState, x: Int, isFocused: Bool, buffer: inout RenderBuffer
    ) {
        let height = state.viewport.height
        guard height > 0, state.maxPosition > 0 else { return }
        let thumb = max(1, height * height / state.contentRows)
        let start = (state.position * (height - thumb) + state.maxPosition / 2) / state.maxPosition
        for row in 0..<height {
            let isThumb = (start..<(start + thumb)).contains(row)
            let color: Color = isThumb && isFocused ? .default : .brightBlack
            buffer.draw(
                isThumb ? "┃" : "│",
                at: Position(x: x, y: state.viewport.y + row),
                style: Style(foreground: color, attributes: isThumb ? [] : .dim)
            )
        }
    }
}

extension Node {
    var enclosingScrollNode: Node? {
        var node = parent
        while let candidate = node, candidate[.scrollState] == nil { node = candidate.parent }
        return node
    }

    /// Shift the laid-out content to match the scroll position, without a new layout pass.
    func moveScrolledContent() {
        guard let state = self[.scrollState], let content = children.first else { return }
        let delta = state.viewport.y - state.firstRow - content.frame.y
        guard delta != 0 else { return }
        content.traverse { node in
            node.frame.origin.y += delta
            node[.scrollState]?.moveViewport(by: delta)
        }
    }
}
