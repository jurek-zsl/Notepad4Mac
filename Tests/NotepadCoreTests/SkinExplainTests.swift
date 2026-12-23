import Foundation
import Testing
@testable import NotepadCore

/// `SkinPalette.theme` as it was before colours could say where they come from; `explain` must never give another look.
private func plainTheme(pledit: SkinIni?, notepad: SkinIni?, fallback: Theme) -> Theme {
    var bg = fallback.page, fg = fallback.pageText
    if let b = pledit?.color("NormalBG"), let f = pledit?.color("Normal"), f.contrastRatio(with: b) >= 3 { bg = b; fg = f }
    var menuBG = notepad?.color("MenuBG") ?? pledit?.color("mbBG") ?? bg
    var menuFG = notepad?.color("MenuFG") ?? pledit?.color("mbFG") ?? fg
    if menuFG.contrastRatio(with: menuBG) < 3 { menuBG = bg; menuFG = fg }
    return Theme(
        page: bg, pageText: fg, titleBar: menuBG, inactiveTab: menuBG, activeTab: menuBG, menuStrip: menuBG, menuText: menuFG,
        hover: notepad?.color("MenuHover") ?? pledit?.color("SelectedBG") ?? fallback.hover,
        border: notepad?.color("Border") ?? bg.mixed(with: fg, 0.35),
        scrollTrack: bg.mixed(with: fg, 0.10), scrollThumb: bg.mixed(with: fg, 0.40), scrollThumbHover: bg.mixed(with: fg, 0.60), arrow: fg,
        captionGlyph: menuFG, closeHover: fallback.closeHover, closeHoverGlyph: fallback.closeHoverGlyph,
        selection: pledit?.color("SelectedBG") ?? fallback.selection, caret: pledit?.color("Current") ?? fg,
        statusBar: notepad?.color("StatusBG") ?? menuBG, statusText: notepad?.color("StatusFG") ?? menuFG)
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Suite struct SkinExplainTests {
    private let normal = SkinKeyRef(file: .pledit, name: "Normal"), normalBG = SkinKeyRef(file: .pledit, name: "NormalBG")

    private func explain(pledit: String? = nil, notepad: String? = nil) -> ExplainedTheme {
        SkinPalette.explain(pledit: pledit.map { SkinIni(text: $0) }, notepad: notepad.map { SkinIni(text: $0) }, fallback: .light)
    }

    // MARK: entries

    @Test func entriesPointAtTheValue() {
        let text = "\u{FEFF}[Notepad]\r\n; note\r\n  MenuBG = #0B140B  \r\nName=\r\n"
        let e = SkinIni.entries(in: text)
        #expect(e.map(\.key) == ["MenuBG", "Name"])
        #expect((text as NSString).substring(with: NSRange(e[0].valueRange)) == "#0B140B")
        #expect((text as NSString).substring(with: NSRange(e[0].keyRange)) == "MenuBG")
        #expect(e[1].value == "" && e[1].valueRange.isEmpty)
        #expect((text as NSString).substring(to: e[1].valueRange.lowerBound).hasSuffix("Name="))
    }

    @Test func entriesCountInUTF16AndKeepRepeatedKeys() {
        let text = "Name=Café 🎨\nA=1\nA=2"
        let e = SkinIni.entries(in: text)
        #expect(e.map(\.value) == ["Café 🎨", "1", "2"])
        #expect((text as NSString).substring(with: NSRange(e[2].valueRange)) == "2")
    }

    // MARK: colours

    @Test func saysWhereEachColourCameFrom() {
        let x = explain(pledit: "Normal=#FFFFFF\nNormalBG=#000000\nSelectedBG=#004080", notepad: "MenuBG=#202020\nMenuFG=#FFFFFF")
        #expect(x.origins[.menuStrip] == .key(.init(file: .notepad, name: "MenuBG")))
        #expect(x.origins[.titleBar] == .key(.init(file: .notepad, name: "MenuBG")))
        #expect(x.origins[.hover] == .key(.init(file: .pledit, name: "SelectedBG")))
        #expect(x.origins[.scrollThumb] == .derived(from: [.page, .pageText]))
        #expect(x.origins[.closeHover] == .base)
        #expect(x.colors(from: .init(file: .notepad, name: "MenuBG")).contains(.statusBar))
        #expect(x.colors(from: .init(file: .pledit, name: "SelectedBG")) == [.hover, .selection])
        #expect(x.notes.isEmpty)
    }

    @Test func saysWhyAColourWasReplaced() {
        let faint = explain(pledit: "Normal=#111111\nNormalBG=#000000")
        #expect(faint.theme.page == Theme.light.page)
        #expect(faint.origins[.page] == .base)
        #expect(faint.notes == [.tooFaint(text: .pageText, background: .page, keys: [normal, normalBG])])
        #expect(explain(pledit: "NormalBG=#000000").notes == [.needsPartner(normalBG, missing: normal)])
        #expect(explain(pledit: "Normal=#000000").notes == [.needsPartner(normal, missing: normalBG)])
    }

    @Test func aFaintMenuNamesOnlyTheKeysThatWereSet() {
        // White menu text on the light page: MenuBG is not set, so only MenuFG can be at fault.
        let x = explain(notepad: "MenuFG=#FFFFFF")
        #expect(x.notes == [.tooFaint(text: .menuText, background: .menuStrip, keys: [.init(file: .notepad, name: "MenuFG")])])
        #expect(x.origins[.menuText] == .derived(from: [.pageText]))
    }

    @Test func everyColourHasAnOrigin() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Skins")
        for name in ["Amber", "Blueprint", "Midnight", "Paper", "Phosphor", "Sakura"] {
            let p = try SkinPackage(archiveData: Data(contentsOf: folder.appendingPathComponent("\(name).npsz")), format: .npsz)
            let x = SkinPalette.explain(pledit: p.pleditIni, notepad: p.notepadIni, fallback: .light)
            #expect(x.origins.count == ThemeColor.allCases.count && x.notes.isEmpty, "\(name)")
            #expect(x.theme == p.theme(fallback: .light))
        }
        #expect(explain().origins.count == ThemeColor.allCases.count)
        #expect(explain().theme.page == Theme.light.page)
    }

    @Test func explainingNeverChangesTheTheme() {
        var random = Seeded(state: 7)
        let keys = ["Normal", "NormalBG", "Current", "SelectedBG", "mbBG", "mbFG", "MenuBG", "MenuFG", "MenuHover", "StatusBG", "StatusFG", "Border"]
        func ini() -> SkinIni? {
            guard Int.random(in: 0..<8, using: &random) > 0 else { return nil }
            var lines: [String] = []
            for key in keys where Bool.random(using: &random) {
                let value: String
                switch Int.random(in: 0..<6, using: &random) {
                case 0: value = ["", "red", "#12", "#GGGGGG", "=#000000"].randomElement(using: &random)!
                case 1: value = ["#000000", "#FFFFFF", "777777"].randomElement(using: &random)!
                default: value = String(format: "#%06X", UInt32.random(in: 0...0xFFFFFF, using: &random))
                }
                lines.append("\(key)\(Bool.random(using: &random) ? " = " : "=")\(value)")
            }
            return SkinIni(text: lines.joined(separator: Bool.random(using: &random) ? "\r\n" : "\n"))
        }
        for _ in 0..<500 {
            let pledit = ini(), notepad = ini(), base = Bool.random(using: &random) ? Theme.light : .dark
            let x = SkinPalette.explain(pledit: pledit, notepad: notepad, fallback: base)
            #expect(x.theme == plainTheme(pledit: pledit, notepad: notepad, fallback: base))
            #expect(SkinPalette.theme(pledit: pledit, notepad: notepad, fallback: base) == x.theme)
        }
    }

    @Test func aColourTakenFromAKeyHasThatKeysValue() {
        let pledit = SkinIni(text: "Normal=#FFFFFF\nNormalBG=#000010\nCurrent=#FF0000"), notepad = SkinIni(text: "StatusBG=#101010\nBorder=#445566")
        let x = SkinPalette.explain(pledit: pledit, notepad: notepad, fallback: .light)
        for (color, origin) in x.origins {
            if case .key(let ref) = origin { #expect((ref.file == .pledit ? pledit : notepad).color(ref.name) == x.theme[color], "\(color)") }
        }
        #expect(x.theme[.border] == RGB(hex: 0x445566))
    }

    @Test func pluginThemesUseTheSameNames() {
        #expect(PluginTheme.themeColorKeys == ThemeColor.allCases.map(\.rawValue))
        #expect(ThemeColor.allCases.count == 20)
    }
}
