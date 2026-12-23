import NotepadCore

/// Every key, part and file of a skin, and how they relate.
public enum SkinCatalog {}

public extension ExplainedTheme {
    /// The colours a key changes, including those worked out from them.
    func colors(from key: SkinKeyRef) -> [ThemeColor] {
        func comes(_ color: ThemeColor) -> Bool {
            switch origins[color] {
            case .key(let own): return own == key
            case .derived(let sources): return sources.contains(where: comes)
            case .base, nil: return false
            }
        }
        return ThemeColor.allCases.filter(comes)
    }
}

public extension SkinPackage {
    /// The names of every file the app reads from a skin, in lower case. Anything else is ignored.
    static let knownFileNames: Set<String> = Set(
        ["notepad.txt", "pledit.txt", "pledit.bmp", "titlebar.bmp", "npmenu.bmp", "npstatus.bmp", "main.bmp", "eqmain.bmp"]
            + ArtCorner.allCases.flatMap { ["\($0.rawValue).png", "\($0.rawValue).bmp"] })
}
