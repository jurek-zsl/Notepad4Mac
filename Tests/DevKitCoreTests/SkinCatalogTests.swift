import Foundation
import NotepadCore
import Testing
@testable import DevKitCore

@Suite struct SkinCatalogTests {
    @Test func aKeyKnowsEveryColourItChanges() {
        let x = SkinPalette.explain(pledit: SkinIni(text: "Normal=#FFFFFF\nNormalBG=#000000\nSelectedBG=#004080"),
                                    notepad: SkinIni(text: "MenuBG=#202020\nMenuFG=#FFFFFF"), fallback: .light)
        #expect(x.colors(from: .init(file: .notepad, name: "MenuBG")) == [.titleBar, .inactiveTab, .activeTab, .menuStrip, .statusBar])
        #expect(x.colors(from: .init(file: .pledit, name: "SelectedBG")) == [.hover, .selection])
        #expect(x.colors(from: .init(file: .pledit, name: "NormalBG")) == [.page, .border, .scrollTrack, .scrollThumb, .scrollThumbHover])
        #expect(x.colors(from: .init(file: .notepad, name: "StatusBG")).isEmpty)
    }

    @Test func theLoaderReadsEveryKnownFile() {
        #expect(SkinPackage.knownFileNames.count == 18)
        for name in SkinPackage.knownFileNames where !name.hasSuffix(".txt") {
            #expect(throws: SkinError.badBitmap, "\(name)") { try SkinPackage(files: ["notepad.txt": Data(), name: Data("no picture".utf8)]) }
        }
        for name in ["notepad.txt", "pledit.txt"] { #expect(throws: Never.self) { try SkinPackage(files: [name: Data()]) } }
    }
}
