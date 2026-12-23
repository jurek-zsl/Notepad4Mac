import Foundation
import NotepadCore

/// Text put in place of a range of UTF-16 offsets.
public struct TextEdit: Equatable, Sendable {
    public let range: Range<Int>
    public let replacement: String

    public init(range: Range<Int>, replacement: String) {
        self.range = range
        self.replacement = replacement
    }
}

public extension RGB {
    /// The way colours are written into a skin: `#01ABFF`.
    var hexText: String { String(format: "#%02X%02X%02X", r, g, b) }
}

/// Changes one value in a skin's text file and leaves every other character as it is.
public enum SkinValueEditor {
    /// The first line with this key gets the value, because that is the one that counts. A key that is not there is added at the end.
    public static func set(_ name: String, to value: String, in text: String) -> TextEdit {
        let clean = value.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
        if let entry = SkinIni.entries(in: text).first(where: { $0.key.lowercased() == name.lowercased() }) {
            return TextEdit(range: entry.valueRange, replacement: clean)
        }
        let units = text.utf16
        let newline = text.unicodeScalars.contains("\r") ? (units.contains(0x0A) ? "\r\n" : "\r") : "\n"
        let startsLine = units.last.map { [0x0A, 0x0D, 0xFEFF].contains($0) } ?? true
        return TextEdit(range: units.count..<units.count, replacement: (startsLine ? "" : newline) + "\(name)=\(clean)" + newline)
    }

    /// Applies edits one after the other: each counts in the text the one before it left.
    public static func apply(_ edits: [TextEdit], to text: String) -> String {
        let result = NSMutableString(string: text)
        for edit in edits { result.replaceCharacters(in: NSRange(edit.range), with: edit.replacement) }
        return result as String
    }

    /// The edits, per file, that give one colour of the look a new value. A colour that has no key of its own yet gets one, so others that shared its
    /// old key stay as they are. Empty when a skin cannot set the colour.
    public static func edits(setting color: ThemeColor, to value: RGB, texts: [SkinTextFile: String], explained: ExplainedTheme) -> [SkinTextFile: [TextEdit]] {
        let keys = SkinCatalog.ownKeys(for: color)
        func isSet(_ key: SkinKeyRef) -> Bool { texts[key.file].map { SkinIni(text: $0).value(key.name) != nil } ?? false }
        guard let key = keys.first(where: isSet) ?? keys.first else { return [:] }

        var text = texts[key.file] ?? ""
        var edits = [set(key.name, to: value.hexText, in: text)]
        // The app ignores a page colour without a text colour and the other way round, so the one that is missing is written too, as it looks now.
        for (own, partner) in [(ThemeColor.page, ThemeColor.pageText), (.pageText, .page)] where own == color {
            let name = SkinCatalog.ownKeys(for: partner)[0].name
            guard SkinIni(text: text).color(name) == nil else { continue }
            text = apply(edits, to: text)
            edits.append(set(name, to: explained.theme[partner].hexText, in: text))
        }
        return [key.file: edits]
    }
}
