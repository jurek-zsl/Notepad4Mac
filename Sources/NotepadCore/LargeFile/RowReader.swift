import Darwin
import Foundation

/// What is laid out as one unit: a line, or a part of a very long one.
public struct Row: Equatable, Sendable {
    public var start: Int
    /// The end of the text, before any line break.
    public var end: Int
    /// Where the next row starts (the end of the document for the last one).
    public var next: Int
    /// False for the later parts of a long line.
    public var startsLine: Bool
    /// There is a line break at the end.
    public var endsLine: Bool
}

/// Finds rows by looking only at the bytes around a place, so it costs the same anywhere in a file of any size.
///
/// A row starts at the beginning of a line, and also at a multiple of `grid` when the `grid` bytes before it have no line break and the line goes on
/// after it (moved back to the start of a character). So a line shorter than `grid` is never cut, and no row is longer than twice that.
public struct RowReader {
    public static let grid = 8192
    private static let reach = 4 * grid

    public let text: LargeText
    private var window: [UInt8] = []
    private var base = 0

    public init(_ text: LargeText) { self.text = text }

    /// Makes sure the bytes of `range` (cut to the document) are in the window.
    private mutating func load(_ range: Range<Int>) throws {
        let low = max(0, range.lowerBound), high = min(text.count, range.upperBound)
        if low >= base, high <= base + window.count { return }
        let from = max(0, low - Self.grid), to = min(text.count, high + 2 * Self.grid)
        window = try text.bytes(in: from..<to)
        base = from
    }

    private func byte(_ i: Int) -> UInt8 { window[i - base] }
    private var breakByte: UInt8 { text.format.breakByte }

    private func firstBreak(_ range: Range<Int>) -> Int? {
        guard !range.isEmpty else { return nil }
        return window.withUnsafeBytes { w in
            memchr(w.baseAddress! + (range.lowerBound - base), Int32(breakByte), range.count).map { UnsafeRawPointer($0) - w.baseAddress! + base }
        }
    }

    private func lastBreak(_ range: Range<Int>) -> Int? {
        window.withUnsafeBufferPointer { w in
            var i = range.upperBound - base
            let stop = range.lowerBound - base
            while i > stop { i -= 1; if w[i] == breakByte { return i + base } }
            return nil
        }
    }

    /// Where a long line is cut at grid multiple `m`, if it is.
    private func cut(_ m: Int) -> Int? {
        guard m > 0, m < text.count, firstBreak((m - Self.grid)..<m) == nil else { return nil }
        let b = byte(m)
        if b == breakByte || (breakByte == 10 && b == 13 && m + 1 < text.count && byte(m + 1) == 10) { return nil }   // the line ends here anyway
        guard text.format.isUTF8, UTF8Scan.isContinuation(b) else { return m }
        for back in 1...3 where !UTF8Scan.isContinuation(byte(m - back)) {
            let end = min(text.count, m + 4)
            let length = window.withUnsafeBufferPointer { UTF8Scan.decode(UnsafeBufferPointer(rebasing: $0[(m - back - base)..<(end - base)]), 0).length }
            return length > back ? m - back : m
        }
        return m
    }

    /// The row that has the byte at `offset`; the last row for the end of the document.
    public mutating func row(containing offset: Int) throws -> Row {
        let x = min(max(0, offset), text.count), g = Self.grid
        try load((x - Self.reach - g)..<(x + Self.reach + 4))

        let low = max(0, x - Self.reach)
        var start = lastBreak(low..<x).map { $0 + 1 } ?? 0
        var m = (x / g + 1) * g
        while m > low {
            if let c = cut(m), c <= x { start = max(start, c); break }
            m -= g
        }

        let high = min(text.count, x + Self.reach)
        var next = firstBreak(x..<high).map { $0 + 1 } ?? text.count
        m = (x / g + 1) * g
        while m < next {
            if let c = cut(m), c > x { next = min(next, c); break }
            m += g
        }

        var end = next
        let ends = next > start && byte(next - 1) == breakByte
        if ends {
            end -= 1
            if breakByte == 10, end > start, byte(end - 1) == 13 { end -= 1 }
        }
        return Row(start: start, end: end, next: next, startsLine: start == 0 || byte(start - 1) == breakByte, endsLine: ends)
    }

    public mutating func row(after row: Row) throws -> Row? {
        if row.next < text.count || row.endsLine { return try self.row(containing: row.next) }
        return nil
    }

    public mutating func row(before row: Row) throws -> Row? { row.start == 0 ? nil : try self.row(containing: row.start - 1) }

    /// The text of a row, without its line break.
    public mutating func bytes(of row: Row) throws -> [UInt8] {
        try load(row.start..<row.end)
        return Array(window[(row.start - base)..<(row.end - base)])
    }

    /// The column, counting UTF-16 units from 1 as the status bar does. nil in a line so long that counting would take time.
    public mutating func column(at offset: Int) throws -> Int? {
        var row = try self.row(containing: offset), start = row.start
        while !row.startsLine, offset - start < 1_000_000, let before = try self.row(before: row) { row = before; start = row.start }
        guard row.startsLine else { return nil }
        return RowText(bytes: try text.bytes(in: start..<offset), encoding: text.format.encoding, style: .raw).length + 1
    }

    // MARK: moving the caret

    private func content(_ row: Row) throws -> RowText { RowText(bytes: try text.bytes(in: row.start..<row.end), encoding: text.format.encoding, style: .raw) }

    /// The nearest place at or before `offset` where a caret can stand: not inside a character, and not between CR and LF.
    public mutating func snapped(_ offset: Int) throws -> Int {
        let row = try self.row(containing: offset)
        if offset >= row.next { return row.next }
        if offset >= row.end { return row.end }
        let t = try content(row)
        let i = t.string.utf16.index(t.string.startIndex, offsetBy: t.unit(containingByte: offset - row.start))
        return row.start + t.byte(ofDisplay: t.string.rangeOfCharacter(at: i).lowerBound.utf16Offset(in: t.string))
    }

    public mutating func position(after offset: Int) throws -> Int {
        let row = try self.row(containing: offset)
        if offset >= row.end { return row.next }
        let t = try content(row)
        let i = t.string.utf16.index(t.string.startIndex, offsetBy: t.display(ofByte: offset - row.start))
        return row.start + t.byte(ofDisplay: t.string.rangeOfCharacter(at: i).upperBound.utf16Offset(in: t.string))
    }

    public mutating func position(before offset: Int) throws -> Int {
        guard offset > 0 else { return 0 }
        let row = try self.row(containing: offset - 1)     // the row of what is being stepped over
        if offset > row.end { return row.end }              // its line break
        let t = try content(row)
        let i = t.string.utf16.index(t.string.startIndex, offsetBy: t.unit(containingByte: offset - 1 - row.start))
        return row.start + t.byte(ofDisplay: t.string.rangeOfCharacter(at: i).lowerBound.utf16Offset(in: t.string))
    }

    // MARK: words and lines

    private enum Kind { case word, space, other }
    private func kind(_ c: Character) -> Kind {
        if c == "_" || c.isLetter || c.isNumber { return .word }
        return c.isWhitespace ? .space : .other
    }

    /// The character starting at `offset`, nil for a line break or the end.
    private mutating func character(at offset: Int) throws -> Character? {
        let row = try self.row(containing: offset)
        guard offset < row.end else { return nil }
        let end = min(row.end, offset + 64)
        return RowText(bytes: try text.bytes(in: offset..<end), encoding: text.format.encoding, style: .raw).string.first
    }

    /// Words longer than this are stepped through in parts.
    private static let wordLimit = 10_000

    public mutating func wordEnd(after offset: Int) throws -> Int {
        var at = offset, inWord = false
        for _ in 0..<Self.wordLimit where at < text.count {
            let isWord = try character(at: at).map { kind($0) == .word } ?? false
            if inWord, !isWord { break }
            inWord = isWord
            at = try position(after: at)
        }
        return at
    }

    public mutating func wordStart(before offset: Int) throws -> Int {
        var at = offset, inWord = false
        for _ in 0..<Self.wordLimit where at > 0 {
            let before = try position(before: at)
            let isWord = try character(at: before).map { kind($0) == .word } ?? false
            if inWord, !isWord { break }
            inWord = isWord
            at = before
        }
        return at
    }

    /// What a double click selects: the word, the run of spaces, or the single character there.
    public mutating func wordRange(at offset: Int) throws -> Range<Int> {
        let row = try self.row(containing: offset)
        guard row.end > row.start else { return row.start..<row.start }
        let t = try content(row), s = t.string
        var low = s.rangeOfCharacter(at: s.utf16.index(s.startIndex, offsetBy: t.unit(containingByte: min(offset, row.end - 1) - row.start))).lowerBound
        var high = s.index(after: low)
        let wanted = kind(s[low])
        if wanted != .other {
            while low > s.startIndex, kind(s[s.index(before: low)]) == wanted { low = s.index(before: low) }
            while high < s.endIndex, kind(s[high]) == wanted { high = s.index(after: high) }
        }
        return (row.start + t.byte(ofDisplay: low.utf16Offset(in: s)))..<(row.start + t.byte(ofDisplay: high.utf16Offset(in: s)))
    }

    /// The line at `offset` with its line break; of an enormous line at most 1 MB each way.
    public mutating func lineRange(at offset: Int) throws -> Range<Int> {
        let limit = 1_000_000
        var first = try row(containing: offset), last = first
        while !first.startsLine, offset - first.start < limit, let before = try row(before: first) { first = before }
        while !last.endsLine, last.next - offset < limit, let after = try row(after: last) { last = after }
        return first.start..<last.next
    }
}

private extension String {
    /// The whole character (as the user sees it) around `index`.
    func rangeOfCharacter(at index: String.Index) -> Range<String.Index> {
        guard index < endIndex else { return endIndex..<endIndex }
        return rangeOfComposedCharacterSequence(at: index)
    }
}
