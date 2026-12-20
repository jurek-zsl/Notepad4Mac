import Foundation

/// The text of some bytes, and which byte every UTF-16 unit of it came from.
public struct RowText: Sendable {
    public enum Style: Sendable {
        /// As stored.
        case raw
        /// Tabs become spaces up to the next stop, and control characters their pictures, so nothing is invisible and every unit has a width.
        case display
    }
    static let tabWidth = 4

    public let string: String
    /// sources[i]: the byte where the character with unit i starts; one more entry for the end. nil when it is i itself (plain ASCII).
    private let sources: [Int32]?
    /// The number of UTF-16 units.
    public let length: Int

    public init(bytes: [UInt8], encoding: TextEncoding, style: Style) {
        if bytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) {
            string = String(decoding: bytes, as: UTF8.self)
            sources = nil
            length = bytes.count
            return
        }
        var units: [UInt16] = [], from: [Int32] = []
        units.reserveCapacity(bytes.count + 16)
        from.reserveCapacity(bytes.count + 17)
        func add(_ scalar: UInt32, _ at: Int) {
            switch scalar {
            case 9 where style == .display:
                for _ in 0..<(RowText.tabWidth - units.count % RowText.tabWidth) { units.append(32); from.append(Int32(at)) }
                return
            case 0..<0x20 where style == .display: units.append(UInt16(0x2400 + scalar))
            case 0x7F where style == .display: units.append(0x2421)
            case 0x10000...:
                units.append(UInt16(0xD800 + (scalar - 0x10000) >> 10)); from.append(Int32(at))
                units.append(UInt16(0xDC00 + (scalar - 0x10000) & 0x3FF))
            default: units.append(UInt16(scalar))
            }
            from.append(Int32(at))
        }
        if encoding == .macRoman || encoding == .windows1252 {
            let table = ByteTable.units(encoding)
            for (i, b) in bytes.enumerated() { add(UInt32(table[Int(b)]), i) }
        } else {
            bytes.withUnsafeBufferPointer { p in
                var i = 0
                while i < p.count {
                    let (scalar, n) = UTF8Scan.decode(p, i)
                    add(scalar ?? 0xFFFD, i)
                    i += n
                }
            }
        }
        from.append(Int32(bytes.count))
        string = String(decoding: units, as: UTF16.self)
        sources = from
        length = units.count
    }

    /// The first unit that comes from `byte` or after it.
    public func display(ofByte byte: Int) -> Int {
        guard let sources else { return min(max(0, byte), length) }
        var low = 0, high = sources.count - 1
        while low < high {
            let middle = (low + high) / 2
            if Int(sources[middle]) < byte { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The unit of the character that `byte` is a part of.
    func unit(containingByte byte: Int) -> Int {
        let i = display(ofByte: byte)
        return i > 0 && self.byte(ofDisplay: i) > byte ? display(ofByte: self.byte(ofDisplay: i - 1)) : i
    }

    public func byte(ofDisplay unit: Int) -> Int {
        let i = min(max(0, unit), length)
        return sources.map { Int($0[i]) } ?? i
    }
}

extension LargeText {
    /// A part of the text as a string with "\n" line breaks, for the clipboard.
    public func string(in range: Range<Int>) throws -> String {
        let raw = RowText(bytes: try bytes(in: range), encoding: format.encoding, style: .raw).string
        guard raw.utf8.contains(13) else { return raw }
        return raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// The bytes to add for `string`, with the file's own line breaks. nil if its encoding lacks one of the characters.
    public func encode(_ string: String) -> [UInt8]? {
        var s = string
        if s.utf8.contains(13) { s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }
        if format.newline != [10], s.utf8.contains(10) { s = s.replacingOccurrences(of: "\n", with: String(decoding: format.newline, as: UTF8.self)) }
        if format.isUTF8 { return Array(s.utf8) }
        return s.data(using: format.encoding == .macRoman ? .macOSRoman : .windowsCP1252).map { Array($0) }
    }
}

/// The row with the caret as an input method sees the document: text in UTF-16 units. Byte offsets never reach it.
public struct InputWindow: Sendable {
    private let row: Row
    private let content: RowText
    public var string: String { content.string }

    public init?(row: Row, text: LargeText) {
        guard let bytes = try? text.bytes(in: row.start..<row.end) else { return nil }
        self.row = row
        content = RowText(bytes: bytes, encoding: text.format.encoding, style: .raw)
    }

    private func unit(_ offset: Int) -> Int { content.display(ofByte: min(max(row.start, offset), row.end) - row.start) }

    /// Document bytes to UTF-16 units of `string`, cut to it.
    public func range(ofBytes range: Range<Int>) -> NSRange {
        let a = unit(range.lowerBound)
        return NSRange(location: a, length: unit(range.upperBound) - a)
    }

    /// And back; nil for "no range".
    public func bytes(of range: NSRange) -> Range<Int>? {
        guard range.location != NSNotFound, range.location >= 0, range.length >= 0 else { return nil }
        let a = min(range.location, content.length), b = min(a + min(range.length, content.length), content.length)
        return (row.start + content.byte(ofDisplay: a))..<(row.start + content.byte(ofDisplay: b))
    }
}
