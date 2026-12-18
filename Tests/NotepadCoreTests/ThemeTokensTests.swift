import XCTest
@testable import NotepadCore

final class ThemeTokensTests: XCTestCase {
    private func parse(_ json: String, fallback: Theme = .light) throws -> PluginTheme {
        try PluginTheme.parse(Data(json.utf8), fallback: fallback)
    }

    func testThemeParsesColoursAndExtras() throws {
        let t = try parse("""
        {"id":"night","label":"Night","base":"dark","page":"#101820","pageText":"#e0e8f0","selection":"#335577",
         "editorFont":"Menlo","editorFontSize":13,"uiFont":"Helvetica Neue","lineHighlight":"#182430","gutter":"#0c121a","gutterText":"#607080",
         "bracketMatch":"#445566","accent":"#ff8800","activityBar":"#080c10","sideBar":"#0c1218","panel":"#0e151c","tabActive":"#101820","tabInactive":"#0c1218",
         "syntax":{"keyword":"#ff79c6","string":"#f1fa8c","comment":"#6272a4"},
         "menuHeight":26,"titleBarHeight":34,"borderWidth":2,"crisp":true}
        """)
        XCTAssertEqual(t.id, "night")
        XCTAssertEqual(t.label, "Night")
        XCTAssertEqual(t.base.page, RGB(hex: 0x101820))
        XCTAssertEqual(t.base.selection, RGB(hex: 0x335577))
        XCTAssertEqual(t.extras.editorFont, "Menlo")
        XCTAssertEqual(t.extras.editorFontSize, 13)
        XCTAssertEqual(t.extras.uiFont, "Helvetica Neue")
        XCTAssertEqual(t.extras.lineHighlight, RGB(hex: 0x182430))
        XCTAssertEqual(t.extras.gutter, RGB(hex: 0x0c121a))
        XCTAssertEqual(t.extras.accent, RGB(hex: 0xff8800))
        XCTAssertEqual(t.extras.tabInactive, RGB(hex: 0x0c1218))
        XCTAssertEqual(t.extras.syntax["keyword"], RGB(hex: 0xff79c6))
        XCTAssertEqual(t.extras.syntax.count, 3)
        XCTAssertEqual(t.extras.menuHeight, 26)
        XCTAssertEqual(t.extras.titleBarHeight, 34)
        XCTAssertEqual(t.extras.borderWidth, 2)
        XCTAssertTrue(t.extras.crisp)
    }

    func testMissingTokensFallBackToBase() throws {
        let t = try parse(##"{"id":"x","label":"X","page":"#fafafa","pageText":"#111111"}"##, fallback: .dark)
        XCTAssertEqual(t.base.page, RGB(hex: 0xfafafa))
        XCTAssertEqual(t.base.titleBar, Theme.dark.titleBar)
        XCTAssertEqual(t.base.scrollThumb, Theme.dark.scrollThumb)
        XCTAssertNil(t.extras.editorFont)
        XCTAssertNil(t.extras.gutter)
        XCTAssertTrue(t.extras.syntax.isEmpty)
        XCTAssertFalse(t.extras.crisp)
    }

    func testBaseKeyChoosesTheFallbackTheme() throws {
        XCTAssertEqual(try parse(##"{"id":"x","label":"X","base":"dark"}"##, fallback: .light).base, Theme.dark)
        XCTAssertEqual(try parse(##"{"id":"x","label":"X","base":"light"}"##, fallback: .dark).base, Theme.light)
        XCTAssertEqual(try parse(##"{"id":"x","label":"X"}"##, fallback: .dark).base, Theme.dark)
    }

    func testLowContrastTextIgnored() throws {
        // Text almost the colour of the page: falls back to the base theme's text.
        let t = try parse(##"{"id":"x","label":"X","page":"#ffffff","pageText":"#f4f4f4","menuText":"#fefefe"}"##, fallback: .light)
        XCTAssertEqual(t.base.pageText, Theme.light.pageText)
        XCTAssertEqual(t.base.menuText, Theme.light.menuText)
        // The base's own text would be unreadable on the new page: black or white is chosen instead.
        let u = try parse(##"{"id":"x","label":"X","page":"#101010","pageText":"#141414"}"##, fallback: .light)
        XCTAssertGreaterThanOrEqual(u.base.pageText.contrastRatio(with: u.base.page), 3)
    }

    func testBadHexIsError() {
        XCTAssertThrowsError(try parse(##"{"id":"x","label":"X","page":"#12345"}"##)) { XCTAssertEqual($0 as? ThemeError, .badColor("page")) }
        XCTAssertThrowsError(try parse(##"{"id":"x","label":"X","syntax":{"keyword":"red"}}"##)) { XCTAssertEqual($0 as? ThemeError, .badColor("syntax.keyword")) }
        XCTAssertThrowsError(try parse(##"{"id":"x","label":"X","accent":12}"##)) { XCTAssertEqual($0 as? ThemeError, .badColor("accent")) }
    }

    func testShortHexAndBareHexAreAccepted() throws {
        let t = try parse(##"{"id":"x","label":"X","page":"fff","pageText":"#000"}"##)
        XCTAssertEqual(t.base.page, RGB(hex: 0xffffff))
        XCTAssertEqual(t.base.pageText, RGB(hex: 0x000000))
    }

    func testRequiredFieldsAndShape() {
        XCTAssertThrowsError(try parse("[]")) { XCTAssertEqual($0 as? ThemeError, .notObject) }
        XCTAssertThrowsError(try parse("{nope")) { XCTAssertEqual($0 as? ThemeError, .notJSON) }
        XCTAssertThrowsError(try parse(##"{"label":"X"}"##)) { XCTAssertEqual($0 as? ThemeError, .missing("id")) }
        XCTAssertThrowsError(try parse(##"{"id":"x"}"##)) { XCTAssertEqual($0 as? ThemeError, .missing("label")) }
        XCTAssertThrowsError(try PluginTheme.parse(Data(repeating: 0x20, count: 300 * 1024), fallback: .light)) { XCTAssertEqual($0 as? ThemeError, .tooLarge) }
    }

    func testMetricsAreClampedAndUnknownKeysIgnored() throws {
        let t = try parse(##"{"id":"x","label":"X","menuHeight":500,"titleBarHeight":2,"borderWidth":-3,"editorFontSize":1000,"futureThing":true,"syntax":{"keyword":"#fff","madeUp":"#000"}}"##)
        XCTAssertEqual(t.extras.menuHeight, 64)
        XCTAssertEqual(t.extras.titleBarHeight, 16)
        XCTAssertEqual(t.extras.borderWidth, 0)
        XCTAssertEqual(t.extras.editorFontSize, 96)
        XCTAssertEqual(t.extras.syntax.keys.sorted(), ["keyword"])
    }

    func testChromeParseAndMergeLastWins() {
        let a = ChromeSettings.parse(.object(["titleBar": .string("hidden"), "statusBar": .string("top")]))
        let b = ChromeSettings.parse(.object(["statusBar": .string("hidden"), "windowFrame": .string("borderless")]))
        XCTAssertEqual(a.titleBar, .hidden)
        XCTAssertEqual(a.statusBar, .top)
        let merged = a.merging(b)
        XCTAssertEqual(merged.titleBar, .hidden)           // only a set it
        XCTAssertEqual(merged.statusBar, .hidden)          // b is later
        XCTAssertEqual(merged.windowFrame, .borderless)
        XCTAssertEqual(merged.menuStrip, .default)
    }

    func testChromeUnknownValueKeepsDefault() {
        let c = ChromeSettings.parse(.object(["titleBar": .string("sideways"), "menuStrip": .number(3), "statusBar": .string("bottom"), "extra": .bool(true)]))
        XCTAssertEqual(c.titleBar, .default)
        XCTAssertEqual(c.menuStrip, .default)
        XCTAssertEqual(c.statusBar, .bottom)
        XCTAssertEqual(ChromeSettings.parse(.string("hidden")), ChromeSettings())
    }

    func testChromeConflictsAreReported() {
        let a = ChromeSettings.parse(.object(["titleBar": .string("hidden")]))
        let b = ChromeSettings.parse(.object(["titleBar": .string("native"), "menuStrip": .string("hidden")]))
        XCTAssertEqual(a.conflicts(with: b), ["titleBar"])
        XCTAssertEqual(a.conflicts(with: a), [])
    }

    func testManifestThemesAndChromeAreRead() throws {
        let m = try PluginManifest.parse(Data(##"""
        {"id":"dev.t.x","name":"X","version":"1","apiVersion":1,"permissions":["window"],
         "contributes":{"themes":[{"id":"night","label":"Night","file":"themes/night.json"},
                                  {"id":"bad","label":"Bad","file":"../escape.json"},
                                  {"label":"No id","file":"a.json"}],
                        "chrome":{"titleBar":"hidden","statusBar":"top"}}}
        """##.utf8))
        XCTAssertEqual(m.contributes.themes, [ThemeSpec(id: "night", label: "Night", file: "themes/night.json")])
        XCTAssertEqual(m.contributes.chrome.titleBar, .hidden)
        XCTAssertEqual(m.contributes.chrome.statusBar, .top)
    }

    func testManifestWithoutThemesHasNone() throws {
        let m = try PluginManifest.parse(Data(##"{"id":"dev.t.x","name":"X","version":"1","apiVersion":1}"##.utf8))
        XCTAssertTrue(m.contributes.themes.isEmpty)
        XCTAssertEqual(m.contributes.chrome, ChromeSettings())
    }
}
