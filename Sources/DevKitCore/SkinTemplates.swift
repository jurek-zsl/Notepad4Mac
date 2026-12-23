import Foundation
import NotepadCore

/// What a new skin starts from.
public enum SkinTemplates {
    /// A skin that sets every colour and explains itself.
    public static func blank(name: String, author: String) -> [String: Data] {
        let notepad = """
            ; The skin's name, colours, pictures and fonts.
            ; Colours are #RRGGBB. Lines that start with ; are notes.

            [Notepad]
            Name=
            Author=

            ; The menu strip, and the colour behind the item under the pointer
            MenuBG=#1C2330
            MenuFG=#E6EAF2
            MenuHover=#2E3A50

            ; The status bar at the bottom
            StatusBG=#1C2330
            StatusFG=#E6EAF2

            ; Thin lines and frames
            Border=#3B4860

            ; Pictures: add art-top-left.png, art-top-right.png, art-bottom-left.png,
            ; art-bottom-right.png or art-center.png, up to 512 x 512.
            ; ArtStrength is how strongly they show, 0 to 100.
            ArtStrength=60
            ; ArtTopRight.Anchor=center-right
            ; ArtTopRight.Scale=2

            ; Fonts that are installed on the Mac
            ; Font=Monaco
            ; EditorFont=Monaco

            """
        let pledit = """
            ; The colours of the text area.

            [Text]
            ; Text and page. They only count together.
            Normal=#E6EAF2
            NormalBG=#141A24

            ; The caret
            Current=#FFFFFF

            ; Selected text, which is always white
            SelectedBG=#35507A

            """
        return renamed(["notepad.txt": Data(notepad.utf8), "pledit.txt": Data(pledit.utf8)], name: name, author: author)
    }

    /// The same skin under a new name.
    public static func renamed(_ files: [String: Data], name: String, author: String) -> [String: Data] {
        let file = SkinFileIndex(names: files.keys.sorted())["notepad.txt"] ?? "notepad.txt"
        var text = ProjectText(data: files[file] ?? Data())
        for (key, value) in [("Name", name), ("Author", author)] {
            text.string = SkinValueEditor.apply([SkinValueEditor.set(key, to: value, in: text.string)], to: text.string)
        }
        return files.merging([file: text.data]) { $1 }
    }

    /// Writes the files into a folder that is new or empty.
    public static func create(_ files: [String: Data], in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard try FileManager.default.contentsOfDirectory(atPath: folder.path).allSatisfy({ $0.hasPrefix(".") }) else { throw SkinProject.SaveError.folderNotEmpty }
        for (name, data) in files { try data.write(to: folder.appendingPathComponent(name), options: .atomic) }
    }
}
