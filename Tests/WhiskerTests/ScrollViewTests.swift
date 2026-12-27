import Foundation
import XCTest
@testable import Whisker

final class ScrollViewTests: XCTestCase {
    private let cellHeight = 20

    override func tearDown() {
        Application.shared = nil
    }

    private func app<V: View>(
        width: Int = 20, height: Int = 5, smooth: Bool = false, @ViewBuilder _ view: @escaping () -> V
    ) -> (Application, TestBackend) {
        let backend = TestBackend(size: Size(width: width, height: height))
        let app = Application(backend: backend, rootView: view)
        if smooth { app.viewBuilder.scrollMetrics = ScrollMetrics(cellHeight: cellHeight, maxRegions: 4) }
        app.rebuild()
        app.render()
        return (app, backend)
    }

    private func scroll(
        _ app: Application,
        _ amount: MouseEvent.ScrollDelta.Amount,
        phase: MouseEvent.ScrollDelta.Phase = .none,
        at position: Position = .zero
    ) -> Bool {
        let handled = app.handleMouse(MouseEvent(
            kind: .scroll(.init(amount: amount, phase: phase)), position: position, modifiers: []))
        app.render()
        return handled
    }

    // MARK: Layout

    func testTakesTheHeightLeftByItsSiblings() {
        let (_, backend) = app {
            VStack(alignment: .leading) {
                Text("top")
                ScrollView { numbered(9) }
                Text("bottom")
            }
        }
        XCTAssertEqual(backend.allText(), "top\nrow 0┃\nrow 1│\nrow 2│\nbottom")
    }

    func testNestedStacksPassTheLeftoverHeightDown() {
        let (_, backend) = app(height: 4) {
            VStack(alignment: .leading) {
                VStack(alignment: .leading) {
                    Text("title")
                    ScrollView(showsIndicators: false) { numbered(9) }
                }
                Text("bottom")
            }
        }
        XCTAssertEqual(backend.allText(), "title\nrow 0\nrow 1\nbottom")
    }

    func testTwoScrollViewsShareTheHeight() {
        let (_, backend) = app(height: 5) {
            VStack(alignment: .leading) {
                ScrollView(showsIndicators: false) { numbered(9, "a") }
                ScrollView(showsIndicators: false) { numbered(9, "b") }
            }
        }
        XCTAssertEqual(backend.allText(), "a 0\na 1\nb 0\nb 1\nb 2")
    }

    func testMaxHeightLimitsInlineOutput() {
        let backend = TestBackend(size: Size(width: 20, height: 24))
        let app = Application(mode: .inline, backend: backend) {
            ScrollView(maxHeight: 3) { ForEach(0..<9) { Text("row \($0)") } }
        }
        app.rebuild()
        XCTAssertEqual(app.rootNode?.frame.height, 3)
    }

    func testShortContentDrawsNoIndicatorAndIgnoresTheWheel() {
        let (app, backend) = app { ScrollView { numbered(2) } }
        XCTAssertFalse(scroll(app, .rows(1)))
        XCTAssertEqual(backend.text(atLine: 0), "row 0")
    }

    // MARK: Trackpad and wheel

    func testWheelRowsScrollAndStopAtBothEnds() {
        let (app, backend) = app { ScrollView(showsIndicators: false) { numbered(9) } }
        XCTAssertFalse(scroll(app, .rows(-1)))
        XCTAssertTrue(scroll(app, .rows(1)))
        XCTAssertEqual(backend.text(atLine: 0), "row 1")
        XCTAssertTrue(scroll(app, .rows(50)))
        XCTAssertEqual(backend.text(atLine: 4), "row 8")
        XCTAssertFalse(scroll(app, .rows(1)))
    }

    func testSmallPixelDeltasAddUp() {
        let (app, backend) = app { ScrollView(showsIndicators: false) { numbered(9) } }
        for _ in 0..<40 { _ = scroll(app, .pixels(0.5), phase: .continued) }
        XCTAssertEqual(backend.text(atLine: 0), "row 1")
    }

    func testPositionSurvivesRebuildAndClampsWhenContentShrinks() {
        var count = 20
        let (app, backend) = app { ScrollView(showsIndicators: false) { ForEach(0..<count) { Text("row \($0)") } } }
        _ = scroll(app, .rows(10))
        app.rebuild()
        app.render()
        XCTAssertEqual(backend.text(atLine: 0), "row 10")
        count = 8
        app.rebuild()
        app.render()
        XCTAssertEqual(backend.text(atLine: 0), "row 3")
    }

    func testGestureStaysWithTheViewItStartedOn() {
        let (app, backend) = app(height: 6) {
            VStack(alignment: .leading) {
                ScrollView(showsIndicators: false) { numbered(20, "a") }
                ScrollView(showsIndicators: false) { numbered(20, "b") }
            }
        }
        let lower = Position(x: 0, y: 4)
        XCTAssertFalse(scroll(app, .pixels(0), phase: .began))
        XCTAssertTrue(scroll(app, .pixels(20), phase: .continued))
        // Momentum arrives after the pointer has moved to the other view.
        XCTAssertTrue(scroll(app, .pixels(20), phase: .continued, at: lower))
        XCTAssertEqual(backend.text(atLine: 0), "a 2")
        XCTAssertEqual(backend.text(atLine: 3), "b 0")
        _ = scroll(app, .pixels(0), phase: .began, at: lower)
        XCTAssertTrue(scroll(app, .pixels(20), phase: .continued, at: lower))
        XCTAssertEqual(backend.text(atLine: 3), "b 1")
    }

    func testNestedScrollViewHandsOverAtItsEnd() {
        let (app, backend) = app(height: 5) {
            ScrollView(showsIndicators: false) {
                ScrollView(maxHeight: 2, showsIndicators: false) { ForEach(0..<3) { Text("in \($0)") } }
                ForEach(0..<9) { Text("out \($0)") }
            }
        }
        _ = scroll(app, .rows(1))
        XCTAssertEqual(backend.allText(), "in 1\nin 2\nout 0\nout 1\nout 2")
        _ = scroll(app, .rows(1))
        XCTAssertEqual(backend.allText(), "in 2\nout 0\nout 1\nout 2\nout 3")
    }

    // MARK: Keyboard and focus

    func testKeysScrollAFocusedScrollView() {
        let (app, backend) = app { ScrollView(showsIndicators: false) { numbered(20) } }
        for (key, top) in [(Key.down, 1), (.pageDown, 5), (.up, 4), (.end, 15), (.home, 0)] {
            XCTAssertTrue(app.handleKey(KeyEvent(key: key)))
            app.render()
            XCTAssertEqual(backend.text(atLine: 0), "row \(top)", "\(key)")
        }
    }

    func testMovingFocusRevealsTheControl() {
        let (app, backend) = app(height: 3) {
            ScrollView(showsIndicators: false) { ForEach(0..<6) { Button("b\($0)") {} } }
        }
        for _ in 0..<4 { _ = app.handleKey(KeyEvent(key: .tab)) }
        app.render()
        XCTAssertTrue(backend.text(atLine: 2).contains("b4"), backend.allText())
        _ = app.handleKey(KeyEvent(key: .tab))
        _ = app.handleKey(KeyEvent(key: .tab))
        app.render()
        XCTAssertTrue(backend.text(atLine: 0).contains("b0"), backend.allText())
    }

    func testCursorHidesWhenItsFieldScrollsAway() {
        let (app, backend) = app(height: 3) {
            ScrollView(showsIndicators: false) {
                TextField(get: { "" }, set: { _ in })
                ForEach(0..<9) { Text("row \($0)") }
            }
        }
        XCTAssertTrue(backend.cursorVisible)
        _ = scroll(app, .rows(2))
        XCTAssertFalse(backend.cursorVisible)
    }

    // MARK: Mouse encodings

    private func parse(_ text: String) -> [MouseEvent] {
        var parser = InputParser()
        return parser.feed(Array(text.utf8), at: ContinuousClock().now).compactMap {
            if case .mouse(let event) = $0 { return event }
            XCTFail("Unexpected \($0)")
            return nil
        }
    }

    private func delta(_ event: MouseEvent?) -> MouseEvent.ScrollDelta? {
        guard case .scroll(let delta) = event?.kind else { return nil }
        return delta
    }

    func testSGRWheelReports() {
        let events = parse("\u{1b}[<64;3;4M\u{1b}[<69;1;1M\u{1b}[<0;1;1M\u{1b}[<0;1;1m\u{1b}[<66;1;1M")
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(delta(events[0]), .init(amount: .rows(-1), phase: .none))
        XCTAssertEqual(events[0].position, Position(x: 2, y: 3))
        XCTAssertEqual(delta(events[1])?.amount, .rows(1))
        XCTAssertEqual(events[1].modifiers, .shift)
    }

    func testDetailedReportsFromTheKittySpec() {
        let deltas = [
            "4:109;10;5;95;83;0;1;9:520000;0;120;1:5000;1;0;0",
            "4:112;10;5;95;83;0;1;9:830000;0;30:1;1:5000;1;0;0",
            "4:113;10;5;95;83;0;1;12:0;0;0;2:1000;2;1;0",
            "4:114;10;5;95;83;0;1;12:8000;0;42:1;2:1000;2;2;0",
            "4:116;10;5;95;83;0;1;12:17000;0;35:1;2:1000;2;1;1"
        ].map { delta(parse("\u{1b}[>\($0)M").first) }
        XCTAssertEqual(deltas, [
            .init(amount: .rows(5), phase: .none),
            .init(amount: .rows(-1.25), phase: .none),
            .init(amount: .pixels(0), phase: .began),
            .init(amount: .pixels(-42), phase: .continued),
            .init(amount: .pixels(-35), phase: .continued)
        ])
        XCTAssertTrue(parse("\u{1b}[>1:101;10;5;95;83;1;1;4:16000;1;1M").isEmpty)
        XCTAssertTrue(parse("\u{1b}[>4;1M\u{1b}[>M\u{1b}[<M").isEmpty)
    }

    func testSmoothScrollingNeedsBothReplies() {
        var parser = InputParser()
        let now = ContinuousClock().now
        for byte in "\u{1b}]2254;a=q:n=4\u{1b}\\".utf8 { XCTAssertTrue(parser.feed([byte], at: now).isEmpty) }
        XCTAssertEqual(parser.smoothScrollSupport.regionLimit, 0)
        let events = parser.feed(Array("\u{1b}]2254;P=0:a=q:e=s\u{7}q".utf8), at: now)
        XCTAssertEqual(parser.smoothScrollSupport.regionLimit, 4)
        guard events.count == 1, case .text("q") = events[0] else { return XCTFail("Lost adjacent input") }
    }

    // MARK: Smooth regions

    /// Renders an app's frames into the model terminal.
    private func show(
        _ app: Application, renderer: inout FullscreenRenderer, on terminal: SmoothScrollTerminal
    ) {
        let pipe = Pipe()
        let backend = ANSIBackend(output: pipe.fileHandleForWriting)
        var buffer = RenderBuffer()
        app.renderNode(app.rootNode!, rows: Int.min..<Int.max, into: &buffer)
        renderer.render(
            buffer, regions: app.usableRegions(in: buffer, bounds: terminal.size),
            bounds: terminal.size, backend: backend, cursor: nil)
        pipe.fileHandleForWriting.closeFile()
        terminal.feed(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    func testRandomScrollingAlwaysShowsTheRightContent() {
        var generator = SystemRandomNumberGenerator()
        var version = 0
        let height = 6
        let (app, _) = app(width: 24, height: height + 2, smooth: true) {
            VStack(alignment: .leading) {
                Text("header")
                ScrollView { ForEach(0..<40) { Text("\($0) 東 " + String(repeating: "x", count: $0.isMultiple(of: 3) ? version : 9)) } }
                Text("footer")
            }
        }
        let terminal = SmoothScrollTerminal(size: Size(width: 24, height: height + 2), cellHeight: cellHeight)
        var renderer = FullscreenRenderer()
        var history: [Int] = []

        for step in 0..<1500 {
            let range = step.isMultiple(of: 20) ? -400...400 : -25...25
            _ = app.handleMouse(MouseEvent(
                kind: .scroll(.init(amount: .pixels(Double(Int.random(in: range, using: &generator))), phase: .none)),
                position: Position(x: 0, y: 2), modifiers: []))
            if step.isMultiple(of: 7) {
                version = step % 10
                app.rebuild()
            }
            show(app, renderer: &renderer, on: terminal)

            let state = app.rootNode!.children[1][.scrollState]!
            history.append(state.position)
            func expected(_ row: Int) -> String {
                let text = "\(row) 東  " + String(repeating: "x", count: row.isMultiple(of: 3) ? version : 9)
                return text.padding(toLength: state.viewport.width, withPad: " ", startingAt: 0)
            }
            let context = "step \(step), positions \(history.suffix(3))"
            guard let region = terminal.regions[1] else { return XCTFail("No region at \(context)") }
            XCTAssertEqual(region.position, state.position, context)
            let columns = region.rect.minX..<region.rect.maxX
            for row in 0..<height {
                XCTAssertEqual(terminal.text(row + 1, columns: columns), expected(region.firstRow + row), context)
            }
            if region.offset(cellHeight) != 0 {
                XCTAssertGreaterThan(region.offset(cellHeight), 0, context)
                XCTAssertEqual(terminal.partialRow(above: 1), expected(region.firstRow - 1), context)
            }
            XCTAssertTrue(terminal.text(0, columns: 0..<6) == "header", context)
            XCTAssertTrue(terminal.text(height + 1, columns: 0..<6) == "footer", context)
            if testRun?.failureCount ?? 0 > 0 { return }
        }
        XCTAssertEqual(terminal.unsynchronizedScrolls, 0)
        XCTAssertFalse(terminal.isSynchronized)
    }

    func testForwardScrollWithinARowSendsNoCells() {
        let (app, _) = app(smooth: true) { ScrollView(showsIndicators: false) { numbered(40) } }
        var renderer = FullscreenRenderer()
        var buffers: [String] = []
        for _ in 0..<3 {
            _ = scroll(app, .pixels(3), phase: .continued)
            let pipe = Pipe()
            var buffer = RenderBuffer()
            app.renderNode(app.rootNode!, rows: Int.min..<Int.max, into: &buffer)
            let bounds = Size(width: 20, height: 5)
            renderer.render(
                buffer, regions: app.usableRegions(in: buffer, bounds: bounds), bounds: bounds,
                backend: ANSIBackend(output: pipe.fileHandleForWriting), cursor: nil)
            pipe.fileHandleForWriting.closeFile()
            buffers.append(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        }
        XCTAssertEqual(buffers[2], "\u{1b}[?2026h\u{1b}]2254;a=s:i=1:P=9\u{1b}\\\u{1b}[?2026l")
    }

    func testSomethingDrawnOverTheRegionFallsBackToRows() {
        let (app, _) = app(smooth: true) {
            ZStack {
                ScrollView(showsIndicators: false) { numbered(40) }
                Text("popup")
            }
        }
        var buffer = RenderBuffer()
        app.renderNode(app.rootNode!, rows: Int.min..<Int.max, into: &buffer)
        XCTAssertEqual(buffer.scrollRegions.count, 1)
        XCTAssertTrue(app.usableRegions(in: buffer, bounds: Size(width: 20, height: 5)).isEmpty)
    }

    func testRegionsAreRedefinedAfterMovingAndResizing() {
        var header = 1
        let size = Size(width: 20, height: 8)
        let (app, _) = app(width: 20, height: 8, smooth: true) {
            VStack(alignment: .leading) {
                ForEach(0..<header) { Text("h\($0)") }
                ScrollView(showsIndicators: false) { ForEach(0..<40) { Text("row \($0)") } }
            }
        }
        let terminal = SmoothScrollTerminal(size: size, cellHeight: cellHeight)
        var renderer = FullscreenRenderer()
        _ = scroll(app, .pixels(30), at: Position(x: 0, y: 3))
        show(app, renderer: &renderer, on: terminal)
        header = 3
        app.rebuild()
        show(app, renderer: &renderer, on: terminal)
        XCTAssertEqual(terminal.regions.count, 1)
        XCTAssertEqual(terminal.regions[1]?.rect.y, 3)
        XCTAssertEqual(terminal.regions[1]?.position, 30)
        XCTAssertEqual(terminal.partialRow(above: 1)?.trimmingCharacters(in: .whitespaces), "row 1")
        XCTAssertTrue(terminal.text(3, columns: 0..<6).hasPrefix("row 2"))
        XCTAssertTrue(terminal.text(2, columns: 0..<6).hasPrefix("h2"))
    }
}

private func numbered(_ count: Int, _ name: String = "row") -> some View {
    ForEach(0..<count) { Text("\(name) \($0)") }
}
