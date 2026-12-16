import Testing
@testable import NotepadCore

@Suite struct ThemeTests {
    @Test func darkMatchesSpecValues() {
        #expect(Theme.dark.page == RGB(hex: 0x1F1F1F))
        #expect(Theme.dark.hover == RGB(hex: 0x3A3A3A))
        #expect(Theme.dark.titleBar == RGB(hex: 0x2B2B2B))
        #expect(Theme.dark.inactiveTab == RGB(hex: 0x2B2B2B))
    }

    @Test func lightPageIsWhite() {
        #expect(Theme.light.page == RGB(hex: 0xFFFFFF))
        #expect(Theme.light.pageText == RGB(hex: 0x000000))
    }

    @Test func activeTabMenuStripAndPageShareOneColourInBothThemes() {
        for t in [Theme.light, Theme.dark] {
            #expect(t.activeTab == t.menuStrip)
            #expect(t.menuStrip == t.page)
        }
    }

    @Test func closeHoverRedInBothThemes() {
        for t in [Theme.light, Theme.dark] {
            #expect(t.closeHover == RGB(hex: 0xE81123))
            #expect(t.closeHoverGlyph == RGB(hex: 0xFFFFFF))
        }
    }

    @Test(arguments: [
        (AppearancePreference.system, false, false), (.system, true, true),
        (.light, false, false), (.light, true, false),
        (.dark, false, true), (.dark, true, true),
    ])
    func resolveFollowsSystemOnlyForSystemPreference(pref: AppearancePreference, systemIsDark: Bool, expectDark: Bool) {
        let t = Theme.resolve(pref, systemIsDark: systemIsDark)
        #expect(t == (expectDark ? Theme.dark : Theme.light))
    }

    @Test func lightAndDarkDifferOnEveryBackgroundToken() {
        #expect(Theme.light.page != Theme.dark.page)
        #expect(Theme.light.titleBar != Theme.dark.titleBar)
        #expect(Theme.light.inactiveTab != Theme.dark.inactiveTab)
        #expect(Theme.light.activeTab != Theme.dark.activeTab)
        #expect(Theme.light.menuStrip != Theme.dark.menuStrip)
        #expect(Theme.light.hover != Theme.dark.hover)
        #expect(Theme.light.scrollTrack != Theme.dark.scrollTrack)
        #expect(Theme.light.scrollThumb != Theme.dark.scrollThumb)
    }
}
