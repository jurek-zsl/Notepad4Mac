import Testing
@testable import NotepadCore

@Suite struct ZenChromeTests {
    @Test func zenIsANativeTitleBarWithNoMenuStripAndTheStatusBarOnTop() {
        #expect(ChromeSettings.zen.titleBar == .native)
        #expect(ChromeSettings.zen.menuStrip == .hidden)
        #expect(ChromeSettings.zen.statusBar == .top)
        #expect(ChromeSettings.zen.windowFrame == .default)
    }

    @Test func aPluginsOwnChromeWinsOverZenWhereItSetsSomething() {
        var plugin = ChromeSettings()
        plugin.titleBar = .hidden
        let merged = ChromeSettings.zen.merging(plugin)
        #expect(merged.titleBar == .hidden)
        #expect(merged.menuStrip == .hidden)
        #expect(ChromeSettings.zen.merging(ChromeSettings()) == .zen)
    }
}
