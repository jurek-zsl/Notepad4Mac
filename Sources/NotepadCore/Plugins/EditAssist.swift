import Foundation

/// Finds the bracket that pairs with the one next to the caret. Works on UTF-16 offsets through `unit(at:)`, so it can read
/// straight from a text view's storage without copying a large document.
public enum BracketMatcher {
    private static let pairs: [UInt16: UInt16] = [0x28: 0x29, 0x5B: 0x5D, 0x7B: 0x7D]   // ( ) [ ] { }
    private static let closers: [UInt16: UInt16] = [0x29: 0x28, 0x5D: 0x5B, 0x7D: 0x7B]

    /// (bracket next to the caret, its partner). The bracket before the caret wins over the one after it.
    /// The search gives up after `limit` units so a missing partner in a huge file costs little.
    public static func match(length: Int, caret: Int, limit: Int = 20_000, unit: (Int) -> UInt16) -> (Int, Int)? {
        for index in [caret - 1, caret] where index >= 0 && index < length {
            let c = unit(index)
            if let closer = pairs[c], let found = scan(from: index, step: 1, open: c, close: closer, length: length, limit: limit, unit: unit) { return (index, found) }
            if let opener = closers[c], let found = scan(from: index, step: -1, open: c, close: opener, length: length, limit: limit, unit: unit) { return (index, found) }
        }
        return nil
    }

    /// `open` is the bracket at `from` (the kind that raises the depth); `close` the kind that lowers it.
    private static func scan(from: Int, step: Int, open: UInt16, close: UInt16, length: Int, limit: Int, unit: (Int) -> UInt16) -> Int? {
        var depth = 0, i = from, steps = 0
        while i >= 0, i < length, steps <= limit {
            let c = unit(i)
            if c == open { depth += 1 } else if c == close { depth -= 1; if depth == 0 { return i } }
            i += step; steps += 1
        }
        return nil
    }
}

/// What the editor adds by itself when a plugin turns on auto-indent and auto-close.
public enum AutoEdit {
    public enum Typed: Equatable, Sendable {
        case insertPair(String), skipOver, nothing
    }

    private static let openers: [Character: Character] = ["(": ")", "[": "]", "{": "}"]
    private static let closers: Set<Character> = [")", "]", "}"]
    private static let quotes: Set<Character> = ["\"", "'", "`"]

    private static func isWord(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false }

    /// What to do when `typed` is typed with `before` and `after` the characters next to the caret.
    public static func typed(_ typed: Character, before: Character?, after: Character?) -> Typed {
        if closers.contains(typed) { return after == typed ? .skipOver : .nothing }
        if quotes.contains(typed) {
            if after == typed { return .skipOver }
            if isWord(before) || isWord(after) { return .nothing }
            return .insertPair(String([typed, typed]))
        }
        if let closer = openers[typed] {
            let calm = after == nil || after!.isWhitespace || closers.contains(after!)
            return calm ? .insertPair(String([typed, closer])) : .nothing
        }
        return .nothing
    }

    /// Backspace between `(` and `)` (or a pair of quotes) removes both.
    public static func deletesPair(before: Character?, after: Character?) -> Bool {
        guard let before, let after else { return false }
        if let closer = openers[before] { return closer == after }
        return quotes.contains(before) && before == after
    }

    /// One indent level for a line that starts with `line`: a tab if the line is indented with tabs, otherwise four spaces.
    public static func indentUnit(forLine line: String) -> String { line.first == "\t" ? "\t" : "    " }

    /// What Return inserts: a line break and the indent of the current line (one level deeper after an opener).
    /// Between a pair like `{|}` it opens a block and leaves the caret on the middle line (`caretFromEnd` units from the end).
    public static func newline(linePrefix: String, before: Character?, after: Character?, unit: String) -> (text: String, caretFromEnd: Int) {
        let indent = String(linePrefix.prefix { $0 == " " || $0 == "\t" })
        guard let before, let closer = openers[before] else { return ("\n" + indent, 0) }
        if after == closer { return ("\n" + indent + unit + "\n" + indent, 1 + indent.utf16.count) }
        return ("\n" + indent + unit, 0)
    }
}
