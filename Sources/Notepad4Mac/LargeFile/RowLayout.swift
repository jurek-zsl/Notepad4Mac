import AppKit
import CoreText
import NotepadCore

/// One row of a large file laid out: where its characters are and how it is wrapped. It depends only on the row's bytes, the font and the wrap
/// width, not on where the row is, so it stays good while text above it is edited.
final class RowLayout {
    struct Style: Equatable {
        var font: NSFont
        var encoding: TextEncoding
        /// nil: not wrapped.
        var wrapWidth: CGFloat?
    }

    /// One line on screen, in UTF-16 units of `text.string`.
    struct Line { var start: Int, end: Int, width: CGFloat }

    let text: RowText
    private(set) var lines: [Line] = []
    var width: CGFloat { lines.reduce(0) { max($0, $1.width) } }
    /// Addresses in the row, once they have been looked for.
    var links: [FoundLink]?

    private let font: NSFont
    private let string: NSString
    /// Set when every character is as wide as the next: places are then a multiplication, and only what is on screen is ever drawn.
    private let advance: CGFloat?
    private let typesetter: CTTypesetter?
    private var drawn: [Int: CTLine] = [:]

    init(bytes: [UInt8], style: Style) {
        text = RowText(bytes: bytes, encoding: style.encoding, style: .display)
        string = text.string as NSString
        font = style.font
        // Shorter rows go through Core Text as a whole, which also draws ligatures.
        if text.length > 400, style.font.isFixedPitch, text.string.utf8.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) {
            advance = ("0" as NSString).size(withAttributes: [.font: style.font]).width
            typesetter = nil
        } else {
            advance = nil
            typesetter = CTTypesetterCreateWithAttributedString(Self.attributed(text.string, style.font))
        }
        if let wrap = style.wrapWidth, text.length > 0 { breakLines(wrap) } else {
            lines = [Line(start: 0, end: text.length, width: 0)]
            lines[0].width = measure(0)
        }
    }

    private static func attributed(_ s: String, _ font: NSFont) -> NSAttributedString {
        // The colour comes from the context, so a theme change or a selection needs no new layout.
        NSAttributedString(string: s, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])
    }

    private func breakLines(_ width: CGFloat) {
        var units = [unichar](repeating: 0, count: text.length)
        string.getCharacters(&units, range: NSRange(location: 0, length: units.count))
        var start = 0
        while start < units.count {
            let fits = advance.map { max(1, Int(width / $0)) } ?? max(1, CTTypesetterSuggestClusterBreak(typesetter!, start, Double(width)))
            var end = min(units.count, start + fits)
            if end < units.count {
                if units[end] == 32 { end += 1 } else {
                    // Back to the last space, or after a character of a script that is written without them.
                    var k = end
                    while k > start, units[k - 1] != 32, units[k - 1] < 0x2E80 { k -= 1 }
                    if k > start { end = k }
                }
            }
            lines.append(Line(start: start, end: end, width: 0))
            lines[lines.count - 1].width = min(width, measure(lines.count - 1))
            start = end
        }
    }

    /// Asking for the place of the last character instead would walk through all of them: 10 ms for 8,000.
    private func measure(_ i: Int) -> CGFloat {
        let l = lines[i]
        if let advance { return CGFloat(l.end - l.start) * advance }
        return l.end > l.start ? CGFloat(CTLineGetTypographicBounds(line(i), nil, nil, nil)) : 0
    }

    private func line(_ i: Int) -> CTLine {
        if let known = drawn[i] { return known }
        let l = lines[i], made = CTTypesetterCreateLine(typesetter!, CFRange(location: l.start, length: l.end - l.start))
        drawn[i] = made
        return made
    }

    /// The line a unit is on. Between two lines it is the start of the second, unless `upstream`.
    func lineIndex(of unit: Int, upstream: Bool) -> Int {
        var low = 0, high = lines.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lines[middle].start <= unit { low = middle } else { high = middle - 1 }
        }
        return upstream && low > 0 && lines[low].start == unit ? low - 1 : low
    }

    func x(of unit: Int, in i: Int) -> CGFloat {
        let l = lines[i], unit = min(max(unit, l.start), l.end)
        if let advance { return CGFloat(unit - l.start) * advance }
        guard l.end > l.start else { return 0 }
        return CTLineGetOffsetForStringIndex(line(i), unit, nil)
    }

    /// The byte (from the start of the row) whose left edge is nearest to `x`.
    func byte(atX x: CGFloat, in i: Int) -> Int {
        let l = lines[i]
        guard l.end > l.start, x > 0 else { return text.byte(ofDisplay: l.start) }
        var unit: Int
        if let advance { unit = l.start + Int((x / advance).rounded()) } else { unit = CTLineGetStringIndexForPosition(line(i), CGPoint(x: x, y: 0)) }
        unit = min(max(unit, l.start), l.end)
        let byte = text.byte(ofDisplay: unit), first = text.display(ofByte: byte)
        guard first < unit, unit < l.end else { return byte }
        // Inside a tab: the nearer of its two ends.
        var last = unit
        while last < l.end, text.byte(ofDisplay: last) == byte { last += 1 }
        return x - self.x(of: first, in: i) > self.x(of: last, in: i) - x ? text.byte(ofDisplay: last) : byte
    }

    /// Draws line `i` with its left end at `point` (on the baseline) in the context's fill colour; parts outside `visible` may be left out.
    func draw(_ i: Int, at point: CGPoint, visible: ClosedRange<CGFloat>, in context: CGContext) {
        let l = lines[i]
        guard l.end > l.start else { return }
        if let advance {
            let from = l.start + min(l.end - l.start, max(0, Int((visible.lowerBound - point.x) / advance) - 1))
            let to = min(l.end, l.start + max(0, Int((visible.upperBound - point.x) / advance) + 2))
            guard from < to else { return }
            let part = CTLineCreateWithAttributedString(Self.attributed(string.substring(with: NSRange(location: from, length: to - from)), font))
            context.textPosition = CGPoint(x: point.x + CGFloat(from - l.start) * advance, y: point.y)
            CTLineDraw(part, context)
        } else {
            context.textPosition = point
            CTLineDraw(line(i), context)
        }
    }
}
