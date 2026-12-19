import Foundation

/// Words for the status bar: a run of characters that are not white space and has something in it besides punctuation, so a
/// bullet `-`, a `*` or a dash `—` standing alone is not a word. (`1.` still is: it has a digit.)
public enum WordCount {
    /// White space as the Unicode standard sees it, all in the Basic Multilingual Plane, so UTF-16 units are enough.
    @inline(__always)
    private static func isSpace(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x09...0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: return true
        default: return false
        }
    }

    /// Anything but ASCII punctuation and the General Punctuation block (dashes, bullets, quotes, ellipsis).
    @inline(__always)
    private static func isContent(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x21...0x2F, 0x3A...0x40, 0x5B...0x60, 0x7B...0x7E, 0x2000...0x206F: return false
        default: return true
        }
    }

    public static func count<Units: Sequence>(_ units: Units) -> Int where Units.Element == UInt16 {
        var words = 0
        var counted = false   // the current run of non-space characters already counted as a word
        for unit in units {
            if isSpace(unit) {
                counted = false
            } else if !counted, isContent(unit) {
                counted = true
                words += 1
            }
        }
        return words
    }

    public static func count(_ text: String) -> Int { count(text.utf16) }

    /// "1 word", "12,345 words", or "12 of 120 words" when part of the text is selected and has words.
    public static func label(words: Int, selected: Int?) -> String {
        let format = IntegerFormatStyle<Int>().grouping(.automatic).locale(Locale(identifier: "en_US"))
        let total = words.formatted(format)
        if let selected, selected > 0 { return "\(selected.formatted(format)) of \(total) \(words == 1 ? "word" : "words")" }
        return "\(total) \(words == 1 ? "word" : "words")"
    }
}
