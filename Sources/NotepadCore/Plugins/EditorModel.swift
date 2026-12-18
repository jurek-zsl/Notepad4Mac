import Foundation

/// Moves ranges (UTF-16 offsets) when the text is edited. An astral character such as an emoji is two units, so callers
/// pass `String.utf16.count` as the new length.
public enum RangeMapper {
    /// `edit` is the replaced span in the old text and `newLength` the length of what replaced it.
    /// Returns where `range` is afterwards, or nil if it is gone (all of it was replaced, or it was empty).
    public static func shift(_ range: Range<Int>, edit: Range<Int>, newLength: Int) -> Range<Int>? {
        guard !range.isEmpty else { return nil }
        let delta = newLength - edit.count
        if edit.upperBound <= range.lowerBound { return finish(range.lowerBound + delta, range.upperBound + delta) }
        if edit.lowerBound >= range.upperBound { return range }
        let startsBefore = edit.lowerBound <= range.lowerBound, endsAfter = edit.upperBound >= range.upperBound
        switch (startsBefore, endsAfter) {
        case (true, true): return nil                                                       // everything was replaced
        case (false, false): return finish(range.lowerBound, range.upperBound + delta)    // edit inside: ends stay, middle changes
        case (true, false): return finish(edit.lowerBound + newLength, range.upperBound + delta)   // the survivor is the tail
        case (false, true): return finish(range.lowerBound, edit.lowerBound)                // the survivor is the head
        }
    }

    public static func shiftAll(_ ranges: [Range<Int>], edit: Range<Int>, newLength: Int) -> [Range<Int>] {
        ranges.compactMap { shift($0, edit: edit, newLength: newLength) }
    }

    private static func finish(_ lower: Int, _ upper: Int) -> Range<Int>? { upper > lower ? lower..<upper : nil }
}

/// Where lines start, in UTF-16 offsets. `\r\n`, `\n` and a lone `\r` are each one line break, as in the text system.
public struct LineIndex: Equatable, Sendable {
    public let starts: [Int]
    public let length: Int
    private let breakLengths: [Int]

    public init(_ text: String) {
        var starts = [0], breaks: [Int] = []
        var offset = 0
        var previousCR = false
        for unit in text.utf16 {
            offset += 1
            if unit == 0x0A {
                if previousCR { breaks[breaks.count - 1] = 2; starts[starts.count - 1] = offset } else { breaks.append(1); starts.append(offset) }
                previousCR = false
            } else if unit == 0x0D {
                breaks.append(1); starts.append(offset); previousCR = true
            } else { previousCR = false }
        }
        self.starts = starts
        length = offset
        breakLengths = breaks
    }

    public var lineCount: Int { starts.count }

    /// The 1-based line holding `offset` (the break that ends a line belongs to it); past the end it is the last line.
    public func line(at offset: Int) -> Int {
        let target = min(max(offset, 0), length)
        var low = 0, high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= target { low = mid } else { high = mid - 1 }
        }
        // Between the CR and the LF of a CRLF break is still the line the break ends.
        if low > 0, breakLengths[low - 1] == 2, target == starts[low] - 1 { return low }
        return low + 1
    }

    /// The text of a 1-based line, without its line break; nil outside the text.
    public func range(ofLine line: Int) -> Range<Int>? {
        guard line >= 1, line <= starts.count else { return nil }
        let start = starts[line - 1]
        let end = line < starts.count ? starts[line] - breakLengths[line - 1] : length
        return start..<end
    }
}

/// Edits seen since the last time they were reported, folded into one span so a plugin gets a few events instead of one per key.
public struct ChangeBatch: Equatable, Sendable {
    public struct Summary: Equatable, Sendable {
        public var start, removed, inserted, version: Int
        public init(start: Int, removed: Int, inserted: Int, version: Int) { self.start = start; self.removed = removed; self.inserted = inserted; self.version = version }
    }

    private var span: (start: Int, oldEnd: Int, newEnd: Int)?

    public init() {}

    public static func == (a: ChangeBatch, b: ChangeBatch) -> Bool { a.span?.start == b.span?.start && a.span?.oldEnd == b.span?.oldEnd && a.span?.newEnd == b.span?.newEnd }

    /// An edit in the text as it is now: `removed` characters at `start` were replaced by `inserted` characters.
    public mutating func add(start s: Int, removed r: Int, inserted i: Int) {
        guard let current = span else { span = (s, s + r, s + i); return }
        let endBefore = max(current.newEnd, s + r)
        span = (min(current.start, s), current.oldEnd + (endBefore - current.newEnd), endBefore + (i - r))
    }

    /// The span covering everything since the last `take`, in the old text (start, removed) and the new (inserted).
    public mutating func take(version: Int) -> Summary? {
        defer { span = nil }
        guard let span else { return nil }
        return Summary(start: span.start, removed: span.oldEnd - span.start, inserted: span.newEnd - span.start, version: version)
    }
}

// MARK: what a plugin may ask of the editor

public enum EditorError: Error, Equatable, Sendable {
    case invalid(String)
    case tooMany
}

/// The toggles a plugin can switch with `n4m.editor.setOption(name, bool)`.
public enum EditorOption: String, CaseIterable, Sendable {
    case lineNumbers, highlightCurrentLine, matchBrackets, autoIndent, autoCloseBrackets, syntaxHighlighting
}

extension RGB {
    /// `#rrggbb`, `rrggbb`, `#rgb` or `rgb`.
    public init?(css: String) {
        var text = css
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6, text.allSatisfy(\.isHexDigit), let n = UInt32(text, radix: 16) else { return nil }
        self.init(hex: n)
    }
}

public struct DecorationStyle: Equatable, Sendable {
    public var background, foreground, underline: RGB?
    public var strikethrough = false
    public init(background: RGB? = nil, foreground: RGB? = nil, underline: RGB? = nil, strikethrough: Bool = false) {
        self.background = background; self.foreground = foreground; self.underline = underline; self.strikethrough = strikethrough
    }
}

/// `n4m.editor.decorate(id, ranges, style)`: coloured ranges (UTF-16 offsets) that stay put while the text is edited.
public struct DecorationSpec: Equatable, Sendable {
    public static let maxRanges = 20_000
    public var id: String
    public var ranges: [Range<Int>]
    public var style: DecorationStyle

    public static func parse(id: JSONValue?, ranges: JSONValue?, style: JSONValue?) throws -> DecorationSpec {
        guard let id = id?.string, !id.isEmpty, id.count <= 100 else { throw EditorError.invalid("id") }
        guard let list = ranges?.array else { throw EditorError.invalid("ranges") }
        if list.count > maxRanges { throw EditorError.tooMany }
        var out: [Range<Int>] = []
        for item in list {
            let start: Double?, end: Double?
            if let pair = item.array, pair.count == 2 { start = pair[0].number; end = pair[1].number }
            else if let o = item.object { start = o["start"]?.number; end = o["end"]?.number }
            else { start = nil; end = nil }
            guard let s = start, let e = end, s >= 0, e >= s, s.rounded() == s, e.rounded() == e, e < 1e12 else { throw EditorError.invalid("ranges") }
            if e > s { out.append(Int(s)..<Int(e)) }
        }
        var parsed = DecorationStyle()
        if let o = style?.object {
            func color(_ key: String) throws -> RGB? {
                guard let v = o[key] else { return nil }
                guard let s = v.string, let c = RGB(css: s) else { throw EditorError.invalid(key) }
                return c
            }
            parsed = DecorationStyle(background: try color("background"), foreground: try color("foreground"), underline: try color("underline"),
                                     strikethrough: o["strikethrough"]?.bool ?? false)
        } else if let style, style != .null { throw EditorError.invalid("style") }
        return DecorationSpec(id: id, ranges: out, style: parsed)
    }
}

/// A short mark in the gutter next to a line (`n4m.editor.gutter.set`).
public struct GutterMark: Equatable, Sendable {
    public static let maxMarks = 10_000
    public var text: String
    public var color: RGB?
    public init(text: String, color: RGB?) { self.text = text; self.color = color }

    /// `{ "12": {text, color?} }` or `[{line, text, color?}]`: marks by 1-based line number. Text is cut to 4 characters.
    public static func parseAll(_ value: JSONValue) throws -> [Int: GutterMark] {
        var entries: [(Int, JSONValue)] = []
        if let o = value.object {
            for (key, v) in o { guard let n = Int(key), n >= 1 else { throw EditorError.invalid("line") }; entries.append((n, v)) }
        } else if let list = value.array {
            for v in list { guard let n = v.object?["line"]?.number, n >= 1, n.rounded() == n, n < 1e9 else { throw EditorError.invalid("line") }; entries.append((Int(n), v)) }
        } else { throw EditorError.invalid("marks") }
        if entries.count > maxMarks { throw EditorError.tooMany }
        var out: [Int: GutterMark] = [:]
        for (line, v) in entries {
            guard let o = v.object, let text = o["text"]?.string else { throw EditorError.invalid("text") }
            var color: RGB?
            if let c = o["color"] { guard let s = c.string, let parsed = RGB(css: s) else { throw EditorError.invalid("color") }; color = parsed }
            out[line] = GutterMark(text: String(text.prefix(4)), color: color)
        }
        return out
    }
}
