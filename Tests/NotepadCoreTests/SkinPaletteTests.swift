import Testing
@testable import NotepadCore

@Suite struct SkinPaletteTests {
    private let black = RGB(hex: 0x000000)
    private let white = RGB(hex: 0xFFFFFF)

    private func theme(pledit: String? = nil, notepad: String? = nil, fallback: Theme = .light) -> Theme {
        SkinPalette.theme(pledit: pledit.map { SkinIni(text: $0) }, notepad: notepad.map { SkinIni(text: $0) }, fallback: fallback)
    }

    @Test func blackOnWhiteContrastIs21() {
        #expect(abs(black.contrastRatio(with: white) - 21) < 0.001)
        #expect(abs(white.contrastRatio(with: black) - 21) < 0.001)
    }

    @Test func identicalColoursContrastIs1() {
        #expect(abs(RGB(hex: 0x336699).contrastRatio(with: RGB(hex: 0x336699)) - 1) < 0.001)
    }

    @Test func mixingRoundsEachChannel() {
        #expect(black.mixed(with: white, 0.5) == RGB(hex: 0x808080))
        #expect(black.mixed(with: white, 0) == black)
        #expect(black.mixed(with: white, 1) == white)
    }

    @Test func usesPleditColours() {
        let t = theme(pledit: "[Text]\nNormal=#FFFFFF\nCurrent=#FFFFFF\nNormalBG=#000080\nSelectedBG=#004080\nFont=Mael")
        #expect(t.page == RGB(hex: 0x000080))
        #expect(t.pageText == white)
        #expect(t.selection == RGB(hex: 0x004080))
        #expect(t.caret == white)
        #expect(t.hover == RGB(hex: 0x004080))
        #expect(t.menuStrip == RGB(hex: 0x000080))   // no mbBG, so derived from the page
        #expect(t.statusBar == t.menuStrip && t.statusText == t.menuText)
    }

    @Test func derivedColoursFollowTheMixingRules() {
        let t = theme(pledit: "Normal=#FFFFFF\nNormalBG=#000000")
        #expect(t.scrollTrack == RGB(hex: 0x1A1A1A))
        #expect(t.scrollThumb == RGB(hex: 0x666666))
        #expect(t.scrollThumbHover == RGB(hex: 0x999999))
        #expect(t.border == RGB(hex: 0x595959))
        #expect(t.arrow == white)
    }

    @Test func mbColoursDriveTheMenuStrip() {
        let t = theme(pledit: "Normal=#DECAFF\nNormalBG=#4064B0\nmbBG=#000000\nmbFG=#FFFFFF")
        #expect(t.menuStrip == black)
        #expect(t.menuText == white)
        #expect(t.titleBar == black)
        #expect(t.captionGlyph == white)
        #expect(t.page == RGB(hex: 0x4064B0))
    }

    @Test func notepadTxtOverridesMenuAndStatus() {
        let t = theme(
            pledit: "Normal=#FFFFFF\nNormalBG=#000080\nmbBG=#000000\nmbFG=#FFFFFF",
            notepad: "MenuBG=#102030\nMenuFG=#F0F0F0\nMenuHover=#304050\nStatusBG=#111111\nStatusFG=#EEEEEE\nBorder=#555555")
        #expect(t.menuStrip == RGB(hex: 0x102030))
        #expect(t.menuText == RGB(hex: 0xF0F0F0))
        #expect(t.hover == RGB(hex: 0x304050))
        #expect(t.statusBar == RGB(hex: 0x111111))
        #expect(t.statusText == RGB(hex: 0xEEEEEE))
        #expect(t.border == RGB(hex: 0x555555))
    }

    @Test func lowContrastFallsBackToDefaultPageColours() {
        let t = theme(pledit: "Normal=#808080\nNormalBG=#808080", fallback: .light)
        #expect(t.page == Theme.light.page)
        #expect(t.pageText == Theme.light.pageText)
        let d = theme(pledit: "Normal=#808080\nNormalBG=#808080", fallback: .dark)
        #expect(d.page == Theme.dark.page)
        #expect(d.pageText == Theme.dark.pageText)
    }

    @Test func lowContrastMenuPairFallsBackToPageColours() {
        let t = theme(pledit: "Normal=#FFFFFF\nNormalBG=#000080\nmbBG=#777777\nmbFG=#777777")
        #expect(t.menuStrip == RGB(hex: 0x000080))
        #expect(t.menuText == white)
    }

    @Test func missingEverythingReturnsFallbackColours() {
        let t = theme()
        #expect(t.page == Theme.light.page)
        #expect(t.pageText == Theme.light.pageText)
        #expect(t.selection == Theme.light.selection)
        #expect(t.hover == Theme.light.hover)
        #expect(t.closeHover == Theme.light.closeHover)
    }

    @Test func garbledValuesAreIgnored() {
        let t = theme(pledit: "NormalBG=#12\nNormal=zzz\nSelectedBG=#GGG", fallback: .dark)
        #expect(t.page == Theme.dark.page)
        #expect(t.pageText == Theme.dark.pageText)
        #expect(t.selection == Theme.dark.selection)
    }

    @Test func closeButtonStaysRedUnderAnySkin() {
        let t = theme(pledit: "Normal=#FFFFFF\nNormalBG=#000080")
        #expect(t.closeHover == Theme.light.closeHover)
        #expect(t.closeHoverGlyph == Theme.light.closeHoverGlyph)
    }

    @Test func builtInThemesCarryTheNewFields() {
        for t in [Theme.light, Theme.dark] {
            #expect(t.caret == t.pageText)
            #expect(t.statusBar == t.menuStrip)
            #expect(t.statusText == t.menuText)
        }
    }
}
