import Foundation

public enum TextEncoding: String, CaseIterable, Codable, Equatable, Sendable {
    case utf8, utf8BOM, utf16LE, utf16BE, macRoman, windows1252

    /// The name the status bar and the Save As encoding menu show.
    public var displayName: String {
        switch self {
        case .utf8: return "UTF-8"
        case .utf8BOM: return "UTF-8 with BOM"
        case .utf16LE: return "UTF-16 LE"
        case .utf16BE: return "UTF-16 BE"
        case .macRoman: return "Mac OS Roman"
        case .windows1252: return "Windows-1252"
        }
    }
}

public enum LineEnding: String, CaseIterable, Codable, Equatable, Sendable {
    case crlf, lf

    public var displayName: String { self == .crlf ? "Windows (CRLF)" : "Unix (LF)" }
}

public struct TextFormat: Codable, Equatable, Sendable {
    public var encoding: TextEncoding
    public var lineEnding: LineEnding

    public init(encoding: TextEncoding, lineEnding: LineEnding) {
        self.encoding = encoding
        self.lineEnding = lineEnding
    }

    public static let newFile = TextFormat(encoding: .utf8, lineEnding: .lf)
}

public struct DecodedText: Equatable, Sendable {
    public var text: String
    public var format: TextFormat

    public init(text: String, format: TextFormat) {
        self.text = text
        self.format = format
    }
}

public struct EncodedText: Equatable, Sendable {
    public var data: Data
    public var format: TextFormat
}

public enum TextCodec {
    private static let utf8BOM: [UInt8] = [0xEF, 0xBB, 0xBF]
    private static let utf16LEBOM: [UInt8] = [0xFF, 0xFE]
    private static let utf16BEBOM: [UInt8] = [0xFE, 0xFF]

    /// Decodes file bytes. The returned text always uses "\n" line breaks.
    public static func decode(_ data: Data) -> DecodedText {
        if data.isEmpty { return DecodedText(text: "", format: .newFile) }

        let (raw, encoding) = decodeRaw(data)
        let (text, lineEnding) = normalizeLineEndings(raw)
        return DecodedText(text: text, format: TextFormat(encoding: encoding, lineEnding: lineEnding))
    }

    /// Encodes text ("\n" breaks) for saving. Falls back to UTF-8 when Mac OS Roman cannot
    /// represent the text; the returned format says what was actually written.
    public static func encode(_ text: String, format: TextFormat) -> EncodedText {
        let body = format.lineEnding == .crlf ? text.replacingOccurrences(of: "\n", with: "\r\n") : text
        switch format.encoding {
        case .utf8:
            return EncodedText(data: Data(body.utf8), format: format)
        case .utf8BOM:
            return EncodedText(data: Data(utf8BOM) + Data(body.utf8), format: format)
        case .utf16LE:
            let bytes = body.data(using: .utf16LittleEndian) ?? Data()
            return EncodedText(data: Data(utf16LEBOM) + bytes, format: format)
        case .utf16BE:
            let bytes = body.data(using: .utf16BigEndian) ?? Data()
            return EncodedText(data: Data(utf16BEBOM) + bytes, format: format)
        case .macRoman:
            if let bytes = body.data(using: .macOSRoman) {
                return EncodedText(data: bytes, format: format)
            }
            return utf8Fallback(body, format)
        case .windows1252:
            if let bytes = body.data(using: .windowsCP1252) {
                return EncodedText(data: bytes, format: format)
            }
            return utf8Fallback(body, format)
        }
    }

    private static func utf8Fallback(_ body: String, _ format: TextFormat) -> EncodedText {
        var fallback = format
        fallback.encoding = .utf8
        return EncodedText(data: Data(body.utf8), format: fallback)
    }

    private static func decodeRaw(_ data: Data) -> (String, TextEncoding) {
        let head = Array(data.prefix(3))
        if head == utf8BOM, let s = String(data: data.dropFirst(3), encoding: .utf8) {
            return (s, .utf8BOM)
        }
        if head.starts(with: utf16LEBOM), let s = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) {
            return (s, .utf16LE)
        }
        if head.starts(with: utf16BEBOM), let s = String(data: data.dropFirst(2), encoding: .utf16BigEndian) {
            return (s, .utf16BE)
        }
        if let s = String(data: data, encoding: .utf8) { return (s, .utf8) }
        // Not UTF-8: most such files come from Windows. Windows-1252 leaves five bytes undefined, so it can refuse a file;
        // Mac OS Roman maps every byte, so the last resort never fails. Both write the same bytes back.
        if let s = String(data: data, encoding: .windowsCP1252) { return (s, .windows1252) }
        return (String(data: data, encoding: .macOSRoman) ?? "", .macRoman)
    }

    /// Line ending is CRLF when the first line break in the file is "\r\n"; every CRLF and lone CR becomes "\n".
    private static func normalizeLineEndings(_ text: String) -> (String, LineEnding) {
        guard text.utf8.contains(13) else { return (text, .lf) }
        var ending = LineEnding.lf
        var sawCR = false
        for byte in text.utf8 {
            if sawCR { ending = byte == 10 ? .crlf : .lf; break }
            if byte == 10 { break }
            if byte == 13 { sawCR = true }
        }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return (normalized, ending)
    }
}
