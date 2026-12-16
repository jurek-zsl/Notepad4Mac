import Testing
@testable import NotepadCore

@Suite struct SkinIniTests {
    @Test func parsesColoursCaseInsensitively() {
        let ini = SkinIni(text: "[Text]\nnormalbg=#000080\nNormal=#FFFFFF\n")
        #expect(ini.color("NormalBG") == RGB(hex: 0x000080))
        #expect(ini.color("normal") == RGB(hex: 0xFFFFFF))
    }

    @Test func acceptsColourWithoutHash() {
        #expect(SkinIni(text: "Normal=DECAFF").color("Normal") == RGB(hex: 0xDECAFF))
    }

    @Test func rejectsGarbledColours() {
        for bad in ["#12", "#GGGGGG", "", "#1234567", "red", "#12 456"] {
            #expect(SkinIni(text: "Normal=\(bad)").color("Normal") == nil, "\(bad)")
        }
    }

    @Test func firstOccurrenceWins() {
        let ini = SkinIni(text: "Normal=#111111\n[Other]\nNormal=#222222\n")
        #expect(ini.color("Normal") == RGB(hex: 0x111111))
    }

    @Test func ignoresSectionHeadersAndComments() {
        let ini = SkinIni(text: "; a comment\n[Text]\n# another\nNormal=#FFFFFF\nnot a pair\n")
        #expect(ini.color("Normal") == RGB(hex: 0xFFFFFF))
        #expect(ini.value("not a pair") == nil)
    }

    @Test func handlesCRLFAndSpaces() {
        let ini = SkinIni(text: "\u{FEFF}[Text]\r\nNormal = #FFFFFF \r\nFont=Arial\r\n")
        #expect(ini.color("Normal") == RGB(hex: 0xFFFFFF))
        #expect(ini.value("Font") == "Arial")
    }

    @Test func missingKeyIsNil() {
        #expect(SkinIni(text: "").value("Normal") == nil)
        #expect(SkinIni(text: "Normal=#FFFFFF").color("Current") == nil)
    }
}
