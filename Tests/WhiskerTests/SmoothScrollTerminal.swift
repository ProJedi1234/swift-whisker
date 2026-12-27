import Foundation
@testable import Whisker

/// A small terminal that follows kitty's smooth scrolling spec, for checking what
/// the user would see. Rows a region hasn't kept come back blank, as the spec allows.
final class SmoothScrollTerminal {
    struct Region {
        var rect: Rect
        var position: Int
        var firstRow: Int
        var above: [Character]?
        var below: [Character]?

        func offset(_ cellHeight: Int) -> Int { firstRow * cellHeight - position }
    }

    let size: Size
    var cellHeight: Int
    private(set) var rows: [[Character]]
    private(set) var regions: [Int: Region] = [:]
    /// Region commands sent outside a synchronized update, which would flash.
    private(set) var unsynchronizedScrolls = 0
    private(set) var isSynchronized = false
    private var cursor = Position.zero

    init(size: Size, cellHeight: Int) {
        self.size = size
        self.cellHeight = cellHeight
        rows = Array(repeating: Array(repeating: " ", count: size.width), count: size.height)
    }

    /// The rows a region shows, from the partly visible one above it down.
    func partialRow(above id: Int) -> String? {
        regions[id]?.above.map { String($0) }
    }

    func text(_ row: Int, columns: Range<Int>) -> String { String(rows[row][columns]) }

    func feed(_ output: String) {
        var rest = Substring(output)
        while let character = rest.first {
            if rest.hasPrefix("\u{1b}]") {
                let end = rest.range(of: "\u{1b}\\")!
                osc(rest[rest.index(rest.startIndex, offsetBy: 2)..<end.lowerBound])
                rest = rest[end.upperBound...]
            } else if rest.hasPrefix("\u{1b}[") {
                let body = rest.dropFirst(2)
                let end = body.firstIndex { ("@"..."~").contains($0) }!
                csi(body[..<end], final: body[end])
                rest = body[body.index(after: end)...]
            } else {
                put(character)
                rest = rest.dropFirst()
            }
        }
    }

    private func put(_ character: Character) {
        let width = terminalCellWidth(character)
        rows[cursor.y][cursor.x] = character
        if width == 2 { rows[cursor.y][cursor.x + 1] = " " }
        cursor.x += width
    }

    private func csi(_ parameters: Substring, final: Character) {
        switch (parameters, final) {
        case (_, "H"):
            let parts = parameters.split(separator: ";").compactMap { Int($0) }
            cursor = Position(x: parts[1] - 1, y: parts[0] - 1)
        case ("2", "J"):
            rows = Array(repeating: Array(repeating: " ", count: size.width), count: size.height)
        case ("?2026", "h"): isSynchronized = true
        case ("?2026", "l"): isSynchronized = false
        default: break
        }
    }

    private func osc(_ body: Substring) {
        guard body.hasPrefix("2254;") else { return }
        var keys: [Substring: Substring] = [:]
        for pair in body.dropFirst(5).split(separator: ":") { keys[pair.prefix(1)] = pair.dropFirst(2) }
        func int(_ key: Substring) -> Int? { keys[key].flatMap { Int($0) } }

        switch keys["a"] {
        case "d":
            let rect = Rect(x: int("x")! - 1, y: int("y")! - 1, width: int("w")!, height: int("h")!)
            let position = int("P") ?? 0
            let overlaps = regions.contains { $0.key != int("i")! && $0.value.rect.intersection(rect) != nil }
            guard position.isMultiple(of: cellHeight), !overlaps, rect.maxX <= size.width, rect.maxY <= size.height else { return }
            regions[int("i")!] = Region(rect: rect, position: position, firstRow: position / cellHeight)
        case "s":
            if !isSynchronized { unsynchronizedScrolls += 1 }
            scroll(int("i")!, to: int("P")!)
        case "r":
            if let id = int("i") { regions[id] = nil } else { regions = [:] }
        default: break
        }
    }

    private func scroll(_ id: Int, to position: Int) {
        guard var region = regions[id] else { return }
        let floor = position / cellHeight
        let ceiling = (position + cellHeight - 1) / cellHeight
        let target: Int
        if position > region.position {
            target = ceiling
        } else if position < region.position {
            target = floor
        } else {
            target = region.firstRow >= ceiling ? ceiling : floor
        }
        let blank = [Character](repeating: " ", count: region.rect.width)
        while region.firstRow < target {
            var content = visible(region)
            content.append(region.below ?? blank)
            region.below = nil
            region.above = content.removeFirst()
            show(content, in: region)
            region.firstRow += 1
        }
        while region.firstRow > target {
            var content = visible(region)
            content.insert(region.above ?? blank, at: 0)
            region.above = nil
            region.below = content.removeLast()
            show(content, in: region)
            region.firstRow -= 1
        }
        region.position = position
        regions[id] = region
    }

    private func visible(_ region: Region) -> [[Character]] {
        (region.rect.minY..<region.rect.maxY).map { Array(rows[$0][region.rect.minX..<region.rect.maxX]) }
    }

    private func show(_ content: [[Character]], in region: Region) {
        for (index, line) in content.enumerated() {
            rows[region.rect.minY + index].replaceSubrange(region.rect.minX..<region.rect.maxX, with: line)
        }
    }
}
