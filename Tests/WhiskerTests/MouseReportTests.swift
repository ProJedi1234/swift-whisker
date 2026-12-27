import XCTest
@testable import Whisker

final class MouseReportTests: XCTestCase {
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

    func testOversizedNumbersAreRejected() {
        let min = "\(Int.min)"
        let detailed = ["4;1;1;0;0;0;1;0;0;5;2;1;0;0"].map { $0.split(separator: ";").map(String.init) }[0]
        XCTAssertEqual(parse("\u{1b}[>\(detailed.joined(separator: ";"))M").count, 1)
        for field in [1, 2, 6, 9] {
            var fields = detailed
            fields[field] = field == 9 ? min + ":1" : min
            XCTAssertTrue(parse("\u{1b}[>\(fields.joined(separator: ";"))M").isEmpty, "field \(field)")
        }
        XCTAssertTrue(parse("\u{1b}[<65;\(min);1M\u{1b}[<65;1;\(min)M").isEmpty)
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
}
