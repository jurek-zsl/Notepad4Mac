import Foundation

/// Minimal reader for the ini files inside skins (`pledit.txt`, `notepad.txt`). Section headers and comments
/// are ignored, keys are case-insensitive, the first occurrence of a key wins, and colours must be `#RRGGBB`.
public struct SkinIni: Sendable {
    /// One `key=value` line. The ranges are UTF-16 offsets into the text, so an editor can point at the line or change only the value;
    /// an empty value has an empty range right after the `=`.
    public struct Entry: Equatable, Sendable {
        public let key, value: String
        public let keyRange, valueRange: Range<Int>
    }

    private var values: [String: String] = [:]

    public init(text: String) {
        for entry in Self.entries(in: text) where values[entry.key.lowercased()] == nil { values[entry.key.lowercased()] = entry.value }
    }

    /// Every `key=value` line in order, repeated keys included.
    public static func entries(in text: String) -> [Entry] {
        let units = Array(text.utf16)
        // A byte order mark counts for nothing wherever it is.
        func isBlank(_ u: UInt16) -> Bool {
            if u < 0x80 { return u == 0x20 || u == 0x09 }
            return u == 0xFEFF || Unicode.Scalar(u).map(CharacterSet.whitespaces.contains) ?? false
        }
        func isNewline(_ u: UInt16) -> Bool { (0x0A...0x0D).contains(u) || u == 0x85 || u == 0x2028 || u == 0x2029 }
        func trimmed(_ range: Range<Int>) -> Range<Int> {
            var low = range.lowerBound, high = range.upperBound
            while low < high, isBlank(units[low]) { low += 1 }
            while high > low, isBlank(units[high - 1]) { high -= 1 }
            return low..<high
        }
        func string(_ range: Range<Int>) -> String { String(decoding: units[range].filter { $0 != 0xFEFF }, as: UTF16.self) }

        var entries: [Entry] = []
        var start = 0
        while start < units.count {
            let end = units[start...].firstIndex(where: isNewline) ?? units.count
            let line = trimmed(start..<end)
            if let first = line.first.map({ units[$0] }), first != 0x3B, first != 0x23, first != 0x5B,   // ; # [
               let equals = units[line].firstIndex(of: 0x3D) {
                let key = trimmed(line.lowerBound..<equals)
                var value = trimmed(equals + 1..<line.upperBound)
                if value.isEmpty { value = equals + 1..<equals + 1 }
                if !key.isEmpty { entries.append(Entry(key: string(key), value: string(value), keyRange: key, valueRange: value)) }
            }
            start = end + 1
        }
        return entries
    }

    public func value(_ key: String) -> String? { values[key.lowercased()] }

    public func color(_ key: String) -> RGB? { value(key).flatMap(Self.color(from:)) }

    /// `#RRGGBB`, with or without the `#`; nil for anything else.
    public static func color(from value: String) -> RGB? {
        let digits = value.hasPrefix("#") ? value.dropFirst() : value[...]
        guard digits.count == 6, let n = UInt32(digits, radix: 16) else { return nil }
        return RGB(hex: n)
    }
}
