import Foundation
import NotepadCore
import Testing
@testable import DevKitCore

@Suite struct SkinValueEditorTests {
    private func applied(_ key: String, _ value: String, _ text: String) -> String {
        SkinValueEditor.apply([SkinValueEditor.set(key, to: value, in: text)], to: text)
    }

    /// The files after setting one colour the way the inspector does.
    private func setting(_ color: ThemeColor, to value: RGB, in texts: [SkinTextFile: String]) -> [SkinTextFile: String] {
        var result = texts
        for (file, edits) in SkinValueEditor.edits(setting: color, to: value, texts: texts, explained: Repo.explain(texts)) {
            result[file] = SkinValueEditor.apply(edits, to: texts[file] ?? "")
        }
        return result
    }

    @Test func changesOnlyTheValue() {
        let text = "\u{FEFF}[Notepad]\r\n; my menu\r\nMenuBG = #0B140B   \r\nName=Caf\u{E9}\r\n"
        #expect(applied("menubg", "#112233", text) == text.replacingOccurrences(of: "#0B140B", with: "#112233"))
    }

    @Test func anEmptyValueIsFilledIn() {
        #expect(applied("Name", "X", "Name=\r\nAuthor=me\r\n") == "Name=X\r\nAuthor=me\r\n")
    }

    @Test func theFirstOfARepeatedKeyIsChanged() { #expect(applied("A", "9", "A=1\nA=2") == "A=9\nA=2") }

    @Test func aMissingKeyIsAddedAtTheEnd() {
        #expect(applied("Border", "#010203", "Name=X") == "Name=X\nBorder=#010203\n")
        #expect(applied("Border", "#010203", "Name=X\r\n") == "Name=X\r\nBorder=#010203\r\n")
        #expect(applied("Border", "#010203", "A=1\r\nName=X") == "A=1\r\nName=X\r\nBorder=#010203\r\n")
        #expect(applied("Border", "#010203", "") == "Border=#010203\n")
        #expect(applied("Border", "#010203", "\u{FEFF}") == "\u{FEFF}Border=#010203\n")
    }

    @Test func aCommentedOutKeyIsNotTheKey() {
        #expect(applied("Border", "#010203", ";Border=#FFFFFF\n") == ";Border=#FFFFFF\nBorder=#010203\n")
    }

    @Test func aValueCannotStartANewLine() {
        #expect(applied("Name", "Two\r\nMenuBG=#000000", "Name=X\n") == "Name=Two MenuBG=#000000\n")
    }

    @Test func colourValuesAreWrittenAsUppercaseHex() { #expect(RGB(r: 1, g: 171, b: 255).hexText == "#01ABFF") }

    @Test func aSharedColourIsNotChangedByAccident() {
        let texts: [SkinTextFile: String] = [.pledit: "Normal=#FFFFFF\nNormalBG=#000000\nSelectedBG=#004080\n", .notepad: "Name=X\n"]
        let after = setting(.hover, to: RGB(hex: 0x112233), in: texts)
        #expect(after[.pledit] == texts[.pledit])
        #expect(after[.notepad] == "Name=X\nMenuHover=#112233\n")
    }

    @Test func theKeyThatIsAlreadyThereIsUsed() {
        let texts: [SkinTextFile: String] = [.pledit: "Normal=#FFFFFF\nNormalBG=#000000\nmbBG=#101010\n"]
        let after = setting(.menuStrip, to: RGB(hex: 0x202020), in: texts)
        #expect(after == [.pledit: "Normal=#FFFFFF\nNormalBG=#000000\nmbBG=#202020\n"])
    }

    @Test func thePageColourBringsItsPartner() {
        let after = setting(.page, to: RGB(hex: 0xEEEEEE), in: [.notepad: "Name=X"])
        #expect(after[.pledit] == "NormalBG=#EEEEEE\nNormal=#000000\n")
        #expect(after[.notepad] == "Name=X")
        #expect(Repo.explain(after).theme.page == RGB(hex: 0xEEEEEE))
        let text = setting(.pageText, to: RGB(hex: 0x202020), in: [.pledit: "Current=#FF0000"])
        #expect(text[.pledit] == "Current=#FF0000\nNormal=#202020\nNormalBG=#FFFFFF\n")
    }

    @Test func settingAColourReallyShows() throws {
        for skin in Repo.skinNames {
            let texts = Repo.texts(try Repo.skin(skin)), before = Repo.explain(texts).theme
            for color in ThemeColor.allCases where !SkinCatalog.ownKeys(for: color).isEmpty {
                // One step away from today's colour, so it stays readable.
                let old = before[color], new = RGB(r: old.r ^ 1, g: old.g, b: old.b)
                let after = Repo.explain(setting(color, to: new, in: texts))
                #expect(after.theme[color] == new, "\(skin) \(color)")
                #expect(after.notes.isEmpty)
            }
        }
    }

    @Test func aColourASkinCannotSetGivesNoEdits() {
        for color in [ThemeColor.scrollThumb, .arrow, .closeHover] {
            #expect(SkinValueEditor.edits(setting: color, to: RGB(hex: 0), texts: [:], explained: Repo.explain([:])).isEmpty)
        }
    }
}
