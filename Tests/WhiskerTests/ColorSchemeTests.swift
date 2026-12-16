import XCTest
@testable import Whisker

final class ColorSchemeTests: XCTestCase {
    func testSplitReportsAndAdjacentText() {
        var parser = InputParser()
        let now = ContinuousClock().now
        for byte in "\u{1b}]11;rgb:ffff/fff/f\u{1b}\\\u{1b}[?997;1n".utf8 {
            XCTAssertTrue(parser.feed([byte], at: now).isEmpty)
        }
        XCTAssertEqual(parser.backgroundScheme, .light)
        XCTAssertEqual(parser.reportedScheme, .dark)
        let events = parser.feed(Array("\u{1b}]11;rgb:10/20/30\u{7}q".utf8), at: now)
        XCTAssertEqual(parser.backgroundScheme, .dark)
        XCTAssertEqual(events.count, 1)
        guard case .text("q") = events.first else { return XCTFail("Lost adjacent input") }
    }

    func testPasteDoesNotChangeScheme() {
        var parser = InputParser()
        let report = "\u{1b}[?997;2n"
        let events = parser.feed(Array("\u{1b}[200~\(report)\u{1b}[201~".utf8), at: ContinuousClock().now)
        guard case .paste(let text) = events.first else { return XCTFail("Expected paste") }
        XCTAssertEqual(text, report)
        XCTAssertNil(parser.reportedScheme)
    }

    func testAltBracketFollowedByDigitsSurvivesTimeout() {
        var parser = InputParser()
        let now = ContinuousClock().now
        XCTAssertTrue(parser.feed(Array("\u{1b}]11".utf8), at: now).isEmpty)
        let events = parser.flushExpired(at: now.advanced(by: .seconds(1)))
        XCTAssertEqual(events.count, 2)
        guard case .text("11") = events.last else { return XCTFail("Lost typed digits") }
    }

    func testAltBracketWithNonRGBText() {
        var parser = InputParser()
        let now = ContinuousClock().now
        XCTAssertTrue(parser.feed(Array("\u{1b}]11;".utf8), at: now).isEmpty)
        let events = parser.feed(Array("hello".utf8), at: now)
        guard case .key(let key) = events.first, case .text("11;hello") = events.last else {
            return XCTFail("Lost input following Alt-]")
        }
        XCTAssertEqual(key.key, .char("]"))
        XCTAssertEqual(key.modifiers, .alt)
    }

    func testMalformedBackgroundAndAltBracket() {
        var parser = InputParser()
        let now = ContinuousClock().now
        for rgb in ["rgb:ff//ff", "rgb:12345/f/f", "rgb:zz/f/f", "rgb:1/2"] {
            XCTAssertTrue(parser.feed(Array("\u{1b}]11;\(rgb)\u{7}".utf8), at: now).isEmpty)
            XCTAssertNil(parser.backgroundScheme)
        }
        XCTAssertTrue(parser.feed([27, 93], at: now).isEmpty)
        let events = parser.flushExpired(at: now.advanced(by: .seconds(1)))
        guard case .key(let key) = events.first else { return XCTFail("Expected Alt-]") }
        XCTAssertEqual(key.key, .char("]"))
        XCTAssertEqual(key.modifiers, .alt)
    }
}
