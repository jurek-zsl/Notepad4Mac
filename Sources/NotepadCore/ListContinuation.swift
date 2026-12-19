import Foundation

/// What Return does on a bullet or numbered list line: `- item`, `* item` or `1. item` (indentation allowed).
public enum ListContinuation {
    public enum Action: Equatable, Sendable {
        /// Not a list line, or the caret is not after the marker: Return behaves as usual.
        case none
        /// Insert this text (a line break, the indentation and the next marker) at the caret.
        case insert(String)
        /// The item has no text: delete this many UTF-16 units from the start of the line instead of starting another item.
        case clear(length: Int)
    }

    private static let maxDigits = 9

    /// `line` is the text of the caret's line without its line break and `caret` the caret's UTF-16 offset in it.
    public static func newline(line: String, caret: Int) -> Action {
        let units = Array(line.utf16)
        var i = 0
        while i < units.count, units[i] == 0x20 || units[i] == 0x09 { i += 1 }
        let indent = i
        var next: String
        let markerStart = i
        if i < units.count, units[i] == 0x2D || units[i] == 0x2A {          // - or *
            next = String(UnicodeScalar(UInt8(units[i])))
            i += 1
        } else {
            var number = 0
            while i < units.count, (0x30...0x39).contains(units[i]), i - markerStart < maxDigits + 1 { number = number * 10 + Int(units[i] - 0x30); i += 1 }
            let digits = i - markerStart
            guard (1...maxDigits).contains(digits), i < units.count, units[i] == 0x2E else { return .none }   // N.
            i += 1
            next = "\(number + 1)."
        }
        let spaceStart = i
        while i < units.count, units[i] == 0x20 || units[i] == 0x09 { i += 1 }
        guard i > spaceStart else { return .none }                           // the marker needs a space after it
        let prefixLength = i
        guard caret >= prefixLength, caret <= units.count else { return .none }
        let leading = String(utf16CodeUnits: Array(units[0..<indent]), count: indent)
        let spacing = String(utf16CodeUnits: Array(units[spaceStart..<prefixLength]), count: prefixLength - spaceStart)
        if prefixLength == units.count, caret == units.count { return .clear(length: prefixLength) }
        return .insert("\n" + leading + next + spacing)
    }
}
