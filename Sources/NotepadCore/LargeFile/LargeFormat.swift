import Foundation

/// Which files open in the large-file editor: big ones, and ones with a line so long that the ordinary text view takes seconds to lay it out.
public enum LargeFilePolicy {
    public static let threshold = 16_000_000
    static let longLine = 200_000
    /// How much of the start of a file is looked at before it is opened.
    public static let sampleSize = 1_000_000

    public static func isLarge(size: Int, head: [UInt8], threshold: Int = LargeFilePolicy.threshold) -> Bool {
        if size >= threshold { return true }
        guard size > longLine else { return false }
        var run = 0
        for byte in head {
            if byte == 10 || byte == 13 { run = 0 } else { run += 1; if run > longLine { return true } }
        }
        return false
    }
}

/// How the bytes of a large file are text. They are never converted as a whole: what is not edited is written back as it was.
public struct LargeFormat: Codable, Equatable, Sendable {
    public var encoding: TextEncoding
    /// The byte that ends a line: LF (also in CRLF files), or CR in a file without any LF.
    public var breakByte: UInt8
    /// What Return types.
    public var newline: [UInt8]
    /// Bytes at the start of the file that are not text.
    public var bomLength: Int

    /// From the start of a file of `size` bytes. nil for UTF-16, whose line breaks and characters cannot be found by looking at single bytes.
    public static func detect(head: [UInt8], size: Int) -> LargeFormat? {
        if head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) { return nil }
        let bom = head.starts(with: [0xEF, 0xBB, 0xBF])
        var format = LargeFormat(encoding: bom ? .utf8BOM : .utf8, breakByte: 10, newline: [10], bomLength: bom ? 3 : 0)
        if let lf = head.firstIndex(of: 10) {
            if lf > 0, head[lf - 1] == 13 { format.newline = [13, 10] }
        } else if head.contains(13) {
            format.breakByte = 13
            format.newline = [13]
        }
        guard !bom else { return format }
        var count = head.withUnsafeBufferPointer { UTF8Scan.count($0, starting: 0..<$0.count) }
        if size > head.count { count.invalid -= UTF8Scan.cutCharacter(atEndOf: head) }
        if !count.looksLikeUTF8 { format.encoding = head.contains(where: ByteTable.undefinedIn1252.contains) ? .macRoman : .windows1252 }
        return format
    }

    public var isUTF8: Bool { encoding == .utf8 || encoding == .utf8BOM }

    public var lineEndingName: String {
        switch newline {
        case [13, 10]: return LineEnding.crlf.displayName
        case [13]: return "Classic Mac (CR)"
        default: return LineEnding.lf.displayName
        }
    }

    /// The nearest thing the rest of the app knows.
    public var textFormat: TextFormat { TextFormat(encoding: encoding, lineEnding: newline == [13, 10] ? .crlf : .lf) }
}

/// The characters of the one-byte encodings.
enum ByteTable {
    static let undefinedIn1252: Set<UInt8> = [0x81, 0x8D, 0x8F, 0x90, 0x9D]

    private static func table(_ encoding: String.Encoding) -> [UInt16] {
        (0..<256).map { byte in
            String(bytes: [UInt8(byte)], encoding: encoding)?.utf16.first ?? 0xFFFD   // a byte with no meaning must not blank the text around it
        }
    }
    private static let windows1252 = table(.windowsCP1252)
    private static let macRoman = table(.macOSRoman)

    static func units(_ encoding: TextEncoding) -> [UInt16] { encoding == .macRoman ? macRoman : windows1252 }
}

/// Finding the characters in UTF-8 bytes that may be damaged.
enum UTF8Scan {
    struct Count: Equatable, Sendable {
        /// Characters of two to four bytes.
        var valid = 0
        /// Bytes that are not part of any character.
        var invalid = 0
        /// A file with a few damaged characters is still UTF-8; an old Windows or Mac file has accents that are wrong almost every time.
        var looksLikeUTF8: Bool { invalid == 0 || valid >= invalid }
    }

    @inline(__always) static func isContinuation(_ b: UInt8) -> Bool { b & 0xC0 == 0x80 }

    /// The character at `i` and its length in bytes, or nil for the scalar (and 1) when there is none.
    @inline(__always) static func decode(_ p: UnsafeBufferPointer<UInt8>, _ i: Int) -> (scalar: UInt32?, length: Int) {
        let a = p[i]
        if a < 0x80 { return (UInt32(a), 1) }
        let n = p.count
        guard i + 1 < n else { return (nil, 1) }
        let b = p[i + 1]
        switch a {
        case 0xC2...0xDF:
            return isContinuation(b) ? (UInt32(a & 0x1F) << 6 | UInt32(b & 0x3F), 2) : (nil, 1)
        case 0xE0...0xEF:
            guard i + 2 < n, isContinuation(b), isContinuation(p[i + 2]), !(a == 0xE0 && b < 0xA0), !(a == 0xED && b > 0x9F) else { return (nil, 1) }
            return (UInt32(a & 0x0F) << 12 | UInt32(b & 0x3F) << 6 | UInt32(p[i + 2] & 0x3F), 3)
        case 0xF0...0xF4:
            guard i + 3 < n, isContinuation(b), isContinuation(p[i + 2]), isContinuation(p[i + 3]), !(a == 0xF0 && b < 0x90), !(a == 0xF4 && b > 0x8F) else { return (nil, 1) }
            return (UInt32(a & 0x07) << 18 | UInt32(b & 0x3F) << 12 | UInt32(p[i + 2] & 0x3F) << 6 | UInt32(p[i + 3] & 0x3F), 4)
        default:
            return (nil, 1)
        }
    }

    /// Counts the characters and stray bytes that start inside `range`. The buffer should have 3 more bytes on each side where the file does, so that one
    /// that lies across an end is seen whole.
    static func count(_ p: UnsafeBufferPointer<UInt8>, starting range: Range<Int>) -> Count {
        var result = Count()
        var i = range.lowerBound
        // Continuation bytes here belong to a character that started before the range, if there is one that reaches this far.
        for back in 1...3 where i - back >= 0 && i < range.upperBound && isContinuation(p[i]) {
            if !isContinuation(p[i - back]) {
                let length = decode(p, i - back).length
                if length > back { i += length - back }
                break
            }
        }
        while i < range.upperBound {
            if p[i] < 0x80 {
                // Skip plain ASCII eight bytes at a time.
                while i + 8 <= range.upperBound, UnsafeRawPointer(p.baseAddress! + i).loadUnaligned(as: UInt64.self) & 0x8080_8080_8080_8080 == 0 { i += 8 }
                while i < range.upperBound, p[i] < 0x80 { i += 1 }
                continue
            }
            let (scalar, length) = decode(p, i)
            if scalar == nil { result.invalid += 1 } else { result.valid += 1 }
            i += length
        }
        return result
    }

    /// How many bytes at the end are the beginning of a character whose rest is missing.
    static func cutCharacter(atEndOf bytes: [UInt8]) -> Int {
        for back in 1...3 where bytes.count >= back {
            let b = bytes[bytes.count - back]
            if isContinuation(b) { continue }
            let length = b >= 0xF0 && b <= 0xF4 ? 4 : b >= 0xE0 && b < 0xF0 ? 3 : b >= 0xC2 && b < 0xE0 ? 2 : 1
            return length > back ? back : 0
        }
        return 0
    }
}
