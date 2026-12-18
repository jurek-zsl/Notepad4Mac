import Foundation

public enum SyntaxTokenizer {
    /// Longer lines are only tokenized up to here, so one huge line (a minified file) cannot stall the editor.
    public static let maxLineLength = 10_000

    /// Tokens of one line, and the state the next line starts in. Where two rules match, the one that starts first wins, then the one listed first.
    public static func tokenize(line: String, grammar: SyntaxGrammar, state: LineState) -> (tokens: [Token], next: LineState) {
        let ns = line as NSString
        let length = min(ns.length, maxLineLength)
        var tokens: [Token] = []
        var pos = 0
        var open = state.rule.flatMap { $0 < grammar.rules.count ? $0 : nil }
        let options: NSRegularExpression.MatchingOptions = [.withTransparentBounds, .withoutAnchoringBounds]

        /// The first match at or after `from` that is not empty.
        func find(_ regex: NSRegularExpression, from: Int) -> NSRange? {
            var start = from
            while start <= length {
                guard let m = regex.firstMatch(in: line, options: options, range: NSRange(location: start, length: length - start)) else { return nil }
                if m.range.length > 0 { return m.range }
                start = m.range.location + 1
            }
            return nil
        }

        if let index = open, case let .block(_, end) = grammar.rules[index].kind {
            if let e = find(end, from: 0) {
                tokens.append(Token(range: 0..<(e.location + e.length), scope: grammar.rules[index].scope))
                pos = e.location + e.length
                open = nil
            } else {
                if length > 0 { tokens.append(Token(range: 0..<length, scope: grammar.rules[index].scope)) }
                return (tokens, LineState(rule: index))
            }
        } else { open = nil }

        // The next match of each rule, kept until the position passes it.
        var cache = [NSRange?](repeating: nil, count: grammar.rules.count)
        var known = [Bool](repeating: false, count: grammar.rules.count)
        while pos < length {
            var best: (range: NSRange, rule: Int)?
            for (i, rule) in grammar.rules.enumerated() {
                if !known[i] || (cache[i].map { $0.location < pos } ?? false) {
                    switch rule.kind {
                    case let .match(regex): cache[i] = find(regex, from: pos)
                    case let .block(begin, _): cache[i] = find(begin, from: pos)
                    }
                    known[i] = true
                }
                if let r = cache[i], best == nil || r.location < best!.range.location { best = (r, i) }
            }
            guard let hit = best else { break }
            let rule = grammar.rules[hit.rule]
            let start = hit.range.location, afterStart = start + hit.range.length
            switch rule.kind {
            case .match:
                tokens.append(Token(range: start..<afterStart, scope: rule.scope))
                pos = afterStart
            case let .block(_, end):
                if let e = find(end, from: afterStart) {
                    tokens.append(Token(range: start..<(e.location + e.length), scope: rule.scope))
                    pos = e.location + e.length
                } else {
                    tokens.append(Token(range: start..<length, scope: rule.scope))
                    return (tokens, LineState(rule: hit.rule))
                }
            }
        }
        return (tokens, LineState())
    }

    /// Tokens of a whole text with absolute UTF-16 offsets. Line breaks (`\n`, `\r\n`, `\r`) are never part of a token.
    public static func tokenize(text: String, grammar: SyntaxGrammar) -> [Token] {
        let index = LineIndex(text)
        let ns = text as NSString
        var state = LineState()
        var out: [Token] = []
        for line in 1...index.lineCount {
            guard let r = index.range(ofLine: line) else { break }
            let result = tokenize(line: ns.substring(with: NSRange(location: r.lowerBound, length: r.count)), grammar: grammar, state: state)
            for t in result.tokens { out.append(Token(range: (t.range.lowerBound + r.lowerBound)..<(t.range.upperBound + r.lowerBound), scope: t.scope)) }
            state = result.next
        }
        return out
    }
}

/// Colours for scopes. The theme's `syntax` colours win; the rest come from a default set for dark or light pages. A colour that
/// would not be readable on the page (under 3:1) is replaced by the page's text colour.
public enum SyntaxPalette {
    static let aliases: [String: String] = ["heading": "type", "link": "string", "regexp": "string", "escape": "constant", "meta": "attribute"]

    static let dark: [String: UInt32] = [
        "keyword": 0x569CD6, "string": 0xCE9178, "comment": 0x6A9955, "number": 0xB5CEA8, "type": 0x4EC9B0, "function": 0xDCDCAA,
        "operator": 0xD4D4D4, "tag": 0x569CD6, "attribute": 0x9CDCFE, "variable": 0x9CDCFE, "constant": 0x4FC1FF, "punctuation": 0x808080,
        "inserted": 0x6A9955, "deleted": 0xF14C4C,
    ]
    static let light: [String: UInt32] = [
        "keyword": 0x0000FF, "string": 0xA31515, "comment": 0x008000, "number": 0x098658, "type": 0x267F99, "function": 0x795E26,
        "operator": 0x000000, "tag": 0x800000, "attribute": 0xE50000, "variable": 0x001080, "constant": 0x0070C1, "punctuation": 0x6E6E6E,
        "inserted": 0x008000, "deleted": 0xCD3131,
    ]

    /// `keyword.control.swift` is `keyword`; names like `heading` borrow the colour of the nearest standard scope.
    public static func baseScope(_ scope: String) -> String {
        let first = scope.split(separator: ".", maxSplits: 1).first.map(String.init) ?? scope
        return aliases[first] ?? first
    }

    public static func color(scope: String, extras: ThemeExtras, page: RGB, pageText: RGB) -> RGB? {
        let first = scope.split(separator: ".", maxSplits: 1).first.map(String.init) ?? scope
        let base = baseScope(scope)
        let isDark = page.contrastRatio(with: RGB(hex: 0xFFFFFF)) > page.contrastRatio(with: RGB(hex: 0x000000))
        let table = isDark ? dark : light
        guard let color = extras.syntax[first] ?? extras.syntax[base] ?? table[first].map(RGB.init(hex:)) ?? table[base].map(RGB.init(hex:)) else { return nil }
        return color.contrastRatio(with: page) >= 3 ? color : pageText
    }
}
