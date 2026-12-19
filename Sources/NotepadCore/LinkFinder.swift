import Foundation

public struct FoundLink: Equatable, Sendable {
    public let range: NSRange
    public let url: URL
}

/// Finds web and mail addresses in text. Only a few safe schemes are ever reported or opened.
public enum LinkFinder {
    public static let openableSchemes: Set<String> = ["http", "https", "mailto", "ftp"]

    public static func isOpenable(_ url: URL) -> Bool {
        url.scheme.map { openableSchemes.contains($0.lowercased()) } ?? false
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let explicitPrefixes = ["http://", "https://", "ftp://", "mailto:", "www."]
    private static let trailing = CharacterSet(charactersIn: ".,;:!?)]}>'\"")

    /// The addresses inside `range` (UTF-16 offsets of `text`). A bare word such as `main.py` is not an address: it needs a scheme,
    /// a `www.` start, or to be an e-mail address.
    public static func links(in text: String, range: NSRange) -> [FoundLink] { links(in: text as NSString, range: range) }

    /// Only the slice inside `range` is copied out of `text`, so a huge document costs no more than the part being looked at.
    public static func links(in text: NSString, range: NSRange) -> [FoundLink] {
        let range = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        guard range.length > 0 else { return [] }
        return scan(text.substring(with: range)).map { FoundLink(range: NSRange(location: $0.range.location + range.location, length: $0.range.length), url: $0.url) }
    }

    private static func scan(_ text: String) -> [FoundLink] {
        guard let detector else { return [] }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        var found: [FoundLink] = []
        detector.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let match, match.resultType == .link, var url = match.url else { return }
            var r = match.range
            var shown = ns.substring(with: r)
            // The detector can swallow closing punctuation that belongs to the sentence.
            while let last = shown.unicodeScalars.last, trailing.contains(last), !(last == ")" && shown.contains("(")) {
                shown.removeLast()
                r.length -= 1
                if let trimmed = URL(string: shown) { url = trimmed.scheme == nil ? url : trimmed }
            }
            let lower = shown.lowercased()
            let explicit = explicitPrefixes.contains { lower.hasPrefix($0) }
            let isMail = url.scheme?.lowercased() == "mailto"
            guard r.length > 0, explicit || isMail, isOpenable(url) else { return }
            found.append(FoundLink(range: r, url: url))
        }
        return found
    }
}
