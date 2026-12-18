import AppKit
import NotepadCore

/// The fonts a skin asks for (`Font=`, `EditorFont=` ... in `notepad.txt`), resolved against what is installed.
/// A name that is not installed is ignored, so a skin never breaks text.
enum SkinFont {
    private static var spec: SkinFonts { SkinStore.shared.package?.fonts ?? SkinFonts() }
    private static var cache: [String: NSFont?] = [:]

    /// Interface text (menus, status bar, dialogs): the skin's font if installed, else the system font.
    /// `size` is the normal size; a skin's `FontSize` replaces it.
    static func interface(_ size: CGFloat = 12) -> NSFont {
        let spec = Self.spec
        let points = spec.interfaceSize.map(CGFloat.init) ?? size
        if let name = spec.interfaceName, let font = installed(name, size: points) { return font }
        // A plugin theme's font, unless a skin set its own size (a skin without a font name still rules the sizes).
        if spec.interfaceSize == nil, let name = AppearanceManager.shared.extras.uiFont, let font = installed(name, size: points) { return font }
        return .systemFont(ofSize: points)
    }

    /// The text area's font a skin asks for, or nil (the window keeps its own choice).
    static var editor: NSFont? {
        let spec = Self.spec
        guard let name = spec.editorName else { return nil }
        return installed(name, size: CGFloat(spec.editorSize ?? 13))
    }

    static var smoothing: Bool { spec.smoothing }

    /// Draws with text smoothing switched off when the skin asks for it (a hard-edged, bitmap look).
    static func render(_ body: () -> Void) {
        guard !smoothing, let context = NSGraphicsContext.current else { body(); return }
        context.saveGraphicsState()
        context.shouldAntialias = false
        context.cgContext.setShouldSmoothFonts(false)
        context.cgContext.setShouldAntialias(false)
        body()
        context.restoreGraphicsState()
    }

    static func installed(_ name: String, size: CGFloat) -> NSFont? {
        let key = "\(name.lowercased())@\(size)"
        if let hit = cache[key] { return hit }
        var found = NSFont(name: name, size: size)
        if found == nil, NSFontManager.shared.availableFontFamilies.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            found = NSFontManager.shared.font(withFamily: name, traits: [], weight: 5, size: size)
        }
        cache[key] = found
        return found
    }
}
