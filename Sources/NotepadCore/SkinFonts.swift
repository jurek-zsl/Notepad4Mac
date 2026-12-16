import Foundation

/// The fonts a skin asks for in `notepad.txt`. Skins only *name* a font that is installed on the Mac; they cannot carry
/// one, because font files are complicated to parse and a skin is untrusted input.
///
///     Font=Monaco            interface text: menus, status bar, dialogs
///     FontSize=11            points, 9 to 16
///     EditorFont=Courier     the text area, until the user picks a font themselves
///     EditorFontSize=12      points, 8 to 36
///     FontSmooth=off         turn text smoothing off for a hard-edged, bitmap look
///
/// Anything missing, garbled or not an installed font is ignored and the normal look is used.
public struct SkinFonts: Equatable, Sendable {
    public static let interfaceSizes = 9...16
    public static let editorSizes = 8...36
    static let maxNameLength = 64

    public var interfaceName: String?
    public var editorName: String?
    public var interfaceSize: Int?
    public var editorSize: Int?
    public var smoothing = true

    public init() {}

    public init(ini: SkinIni?) {
        guard let ini else { return }
        interfaceName = Self.name(ini.value("Font"))
        editorName = Self.name(ini.value("EditorFont"))
        interfaceSize = Self.size(ini.value("FontSize"), Self.interfaceSizes)
        editorSize = Self.size(ini.value("EditorFontSize"), Self.editorSizes)
        smoothing = ini.value("FontSmooth")?.lowercased() != "off"
    }

    private static func name(_ raw: String?) -> String? {
        guard let name = raw?.trimmingCharacters(in: .whitespaces), !name.isEmpty, name.count <= maxNameLength,
              !name.contains("/"), !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return name
    }

    private static func size(_ raw: String?, _ range: ClosedRange<Int>) -> Int? {
        guard let raw, let n = Int(raw) else { return nil }
        return min(max(n, range.lowerBound), range.upperBound)
    }
}
