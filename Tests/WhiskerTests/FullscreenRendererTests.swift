import Foundation
import XCTest
@testable import Whisker

final class FullscreenRendererTests: XCTestCase {
    private var renderer = FullscreenRenderer()

    private func line(_ text: String, style: Style = .default) -> RenderBuffer {
        var buffer = RenderBuffer()
        buffer.draw(text, at: .zero, style: style)
        return buffer
    }

    private func output(_ draw: (ANSIBackend) -> Void) -> String {
        let pipe = Pipe()
        draw(ANSIBackend(output: pipe.fileHandleForWriting))
        pipe.fileHandleForWriting.closeFile()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }

    func testUnchangedFrameIsSilentAndOneDigitOnlyRewritesOneCell() {
        let bytes = output { backend in
            renderer.render(line("Sync 42%"), bounds: backend.size, backend: backend, cursor: nil)
            renderer.render(line("Sync 42%"), bounds: backend.size, backend: backend, cursor: nil)
            renderer.render(line("Sync 43%"), bounds: backend.size, backend: backend, cursor: nil)
        }
        XCTAssertEqual(bytes, ANSI.reset + ANSI.clearScreen + ANSI.moveTo(.zero) + ANSI.moveTo(.zero)
                       + ANSI.style(.default) + "Sync 42%" + ANSI.cursorHide
                       + ANSI.moveTo(Position(x: 6)) + ANSI.style(.default) + "3")
    }

    func testErasePrecedesWideReplacement() {
        let bytes = output { backend in
            renderer.render(line("AB!"), bounds: backend.size, backend: backend, cursor: nil)
            renderer.render(line("東!"), bounds: backend.size, backend: backend, cursor: nil)
        }
        XCTAssertTrue(bytes.hasSuffix(ANSI.moveTo(Position(x: 1)) + ANSI.style(.default) + " "
                                     + ANSI.moveTo(.zero) + ANSI.style(.default) + "東"))
    }

    func testNarrowReplacementDoesNotColorTheTrailingCell() {
        let blue = Style().background(.blue)
        let bytes = output { backend in
            renderer.render(line("東"), bounds: backend.size, backend: backend, cursor: nil)
            renderer.render(line("a", style: blue), bounds: backend.size, backend: backend, cursor: nil)
        }
        XCTAssertTrue(bytes.hasSuffix(ANSI.moveTo(.zero) + ANSI.style(.default) + " "
                                     + ANSI.moveTo(.zero) + ANSI.style(blue) + "a"))
    }

    func testCursorMovesWithoutChangingTextAndRestoresAfterPaint() {
        let backend = TestBackend()
        renderer.render(line("abc"), bounds: backend.size, backend: backend, cursor: nil)
        XCTAssertFalse(backend.cursorVisible)
        renderer.render(line("abc"), bounds: backend.size, backend: backend, cursor: .zero)
        XCTAssertTrue(backend.cursorVisible)
        let end = Position(x: 3)
        renderer.render(line("abc"), bounds: backend.size, backend: backend, cursor: end)
        XCTAssertEqual(backend.cursorPosition, end)
        let bytes = output { terminal in
            var fresh = FullscreenRenderer()
            fresh.render(line("abc"), bounds: terminal.size, backend: terminal, cursor: end)
            fresh.render(line("xyz"), bounds: terminal.size, backend: terminal, cursor: end)
        }
        XCTAssertTrue(bytes.hasSuffix("xyz" + ANSI.moveTo(end)))
        renderer.render(line("abc"), bounds: backend.size, backend: backend, cursor: nil)
        XCTAssertFalse(backend.cursorVisible)
    }

    func testResizeBetweenLayoutAndPaintStaysPending() {
        let backend = TestBackend(size: Size(width: 5, height: 1))
        let app = Application(backend: backend) { Text("0123456789") }
        defer { Application.shared = nil }
        app.rebuild()
        backend.resize(to: Size(width: 10, height: 1))
        app.render()
        XCTAssertNotEqual(app.fullscreenRenderer.size, backend.size)
        app.rebuild()
        app.render()
        XCTAssertEqual(backend.text(atLine: 0), "0123456789")
    }

    func testWideGlyphAndOverlappingTextRepaintTogether() {
        let bytes = output { backend in
            for text in ["東", "西"] {
                var frame = line(text)
                frame.draw("!", at: Position(x: 1))
                renderer.render(frame, bounds: backend.size, backend: backend, cursor: nil)
            }
            renderer.render(line("西"), bounds: backend.size, backend: backend, cursor: nil)
        }
        XCTAssertTrue(bytes.contains("西" + ANSI.moveTo(Position(x: 1)) + "!"))
        XCTAssertTrue(bytes.hasSuffix("西"))
    }

    func testResizeRestoresUnchangedCellsAndClipsWideText() {
        let backend = TestBackend(size: Size(width: 4, height: 1))
        for width in [4, 2, 0, 4] {
            backend.resize(to: Size(width: width, height: 1))
            renderer.render(line("a東b"), bounds: backend.size, backend: backend, cursor: nil)
            XCTAssertEqual(backend.text(atLine: 0), width == 4 ? "a東 b" : width == 2 ? "a" : "")
        }
    }

    func testIncrementalFramesMatchFullRepaints() {
        let size = Size(width: 40, height: 8)
        let actual = TestBackend(size: size)
        let reference = TestBackend(size: size)
        for tick in 0..<200 {
            var frame = line("Status", style: tick.isMultiple(of: 2) ? .default : Style().bold())
            for row in 1..<(2 + tick % 7) {
                let count = (row * 17 + tick) % 35
                frame.draw(String(repeating: "x", count: count), at: Position(x: tick % 4, y: row))
                frame.draw("!", at: Position(x: 5, y: row))
            }
            reference.clearScreen()
            reference.write(frame.commands)
            renderer.render(frame, bounds: actual.size, backend: actual, cursor: nil)
            XCTAssertEqual(actual.snapshot(), reference.snapshot(), "Frame \(tick)")
        }
    }
}
