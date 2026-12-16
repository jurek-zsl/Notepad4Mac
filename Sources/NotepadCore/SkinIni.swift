import Foundation

/// Minimal reader for the ini files inside skins (`pledit.txt`, `notepad.txt`). Section headers and comments
/// are ignored, keys are case-insensitive, the first occurrence of a key wins, and colours must be `#RRGGBB`.
public struct SkinIni: Sendable {
    private var values: [String: String] = [:]

    public init(text: String) {
        let cleaned = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        // Split on scalars: "\r\n" is a single Character in Swift, so a Character split would miss Windows line endings.
        for raw in cleaned.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix(";"), !line.hasPrefix("#"), !line.hasPrefix("["),
                  let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty, values[key] == nil { values[key] = value }
        }
    }

    public func value(_ key: String) -> String? { values[key.lowercased()] }

    public func color(_ key: String) -> RGB? {
        guard var v = value(key) else { return nil }
        if v.hasPrefix("#") { v.removeFirst() }
        guard v.count == 6, let n = UInt32(v, radix: 16) else { return nil }
        return RGB(hex: n)
    }
}
