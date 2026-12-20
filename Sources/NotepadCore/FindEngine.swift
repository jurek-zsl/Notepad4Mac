import Foundation

public struct FindOptions: Equatable, Sendable {
    public var matchCase: Bool
    public var wrapAround: Bool
    public var backwards: Bool

    public init(matchCase: Bool = false, wrapAround: Bool = false, backwards: Bool = false) {
        self.matchCase = matchCase
        self.wrapAround = wrapAround
        self.backwards = backwards
    }
}

/// All offsets are UTF-16 code-unit offsets (the unit NSRange and NSTextView use).
/// Lines and columns are 1-based.
public enum FindEngine {
    /// Forward: first match starting at or after `offset`. Backwards: last match ending at or before `offset`.
    public static func find(_ query: String, in text: String, from offset: Int, options: FindOptions) -> NSRange? {
        guard !query.isEmpty else { return nil }
        let ns = text as NSString
        let start = max(0, min(offset, ns.length))
        var compare: NSString.CompareOptions = options.matchCase ? [] : [.caseInsensitive]
        let first: NSRange
        if options.backwards {
            compare.insert(.backwards)
            first = NSRange(location: 0, length: start)
        } else {
            first = NSRange(location: start, length: ns.length - start)
        }
        var found = ns.range(of: query, options: compare, range: first)
        if found.location == NSNotFound, options.wrapAround {
            found = ns.range(of: query, options: compare, range: NSRange(location: 0, length: ns.length))
        }
        return found.location == NSNotFound ? nil : found
    }

    /// True when `range` (UTF-16 units) is inside `text` and spells exactly `query`.
    public static func selectionMatches(_ query: String, in text: String, range: NSRange, matchCase: Bool) -> Bool {
        let ns = text as NSString
        guard !query.isEmpty, range.location != NSNotFound, range.location >= 0, NSMaxRange(range) <= ns.length else { return false }
        let selected = ns.substring(with: range)
        return matchCase ? selected == query : selected.compare(query, options: .caseInsensitive) == .orderedSame
    }

    public static func replaceAll(_ query: String, with replacement: String, in text: String, matchCase: Bool) -> (text: String, count: Int) {
        guard !query.isEmpty else { return (text, 0) }
        let ns = text as NSString
        let compare: NSString.CompareOptions = matchCase ? [] : [.caseInsensitive]
        var count = 0
        var searchFrom = 0
        while searchFrom <= ns.length {
            let r = ns.range(of: query, options: compare, range: NSRange(location: searchFrom, length: ns.length - searchFrom))
            if r.location == NSNotFound { break }
            count += 1
            searchFrom = r.location + max(r.length, 1)
        }
        if count == 0 { return (text, 0) }
        let replaced = ns.replacingOccurrences(of: query, with: replacement, options: compare,
                                               range: NSRange(location: 0, length: ns.length))
        return (replaced, count)
    }

    public static func lineColumn(in text: String, utf16Offset: Int) -> (line: Int, column: Int) {
        var line = 1
        var lineStart = 0
        eachUnit(of: text, upTo: utf16Offset) { unit, next in
            if unit == 10 { line += 1; lineStart = next }
            return true
        }
        return (line, max(utf16Offset, 0) - lineStart + 1)
    }

    public static func utf16Offset(ofLine line: Int, in text: String) -> Int? {
        guard line >= 1 else { return nil }
        if line == 1 { return 0 }
        var seen = 1
        var found: Int?
        eachUnit(of: text, upTo: .max) { unit, next in
            if unit == 10 {
                seen += 1
                if seen == line { found = next; return false }
            }
            return true
        }
        return found
    }

    /// Calls `body` with each UTF-16 unit before `limit` and the offset after it, until it returns false. The text view's string is an
    /// `NSString`, and going through `String.utf16` of one costs a call per unit, on every key typed; this takes thousands at a time.
    private static func eachUnit(of text: String, upTo limit: Int, _ body: (unichar, Int) -> Bool) {
        let ns = text as NSString, end = min(max(0, limit), ns.length)
        withUnsafeTemporaryAllocation(of: unichar.self, capacity: 8192) { buffer in
            var at = 0
            while at < end {
                let n = min(buffer.count, end - at)
                ns.getCharacters(buffer.baseAddress!, range: NSRange(location: at, length: n))
                for i in 0..<n where !body(buffer[i], at + i + 1) { return }
                at += n
            }
        }
    }
}
