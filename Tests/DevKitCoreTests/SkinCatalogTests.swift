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

/// Shared by the DevKit tests.
enum Repo {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let skinNames = ["Amber", "Blueprint", "Midnight", "Paper", "Phosphor", "Sakura"]

    /// The files of a bundled skin.
    static func skin(_ name: String) throws -> [String: Data] {
        let zip = try ZipArchive(data: Data(contentsOf: root.appendingPathComponent("Resources/Skins/\(name).npsz")))
        return Dictionary(uniqueKeysWithValues: try zip.entryNames.filter { !$0.hasSuffix("/") }.map { ($0, try zip.contents(of: $0)) })
    }

    static func texts(_ files: [String: Data]) -> [SkinTextFile: String] {
        Dictionary(uniqueKeysWithValues: SkinTextFile.allCases.compactMap { file in files[file.rawValue].map { (file, String(decoding: $0, as: UTF8.self)) } })
    }

    static func explain(_ texts: [SkinTextFile: String]) -> ExplainedTheme {
        SkinPalette.explain(pledit: texts[.pledit].map { SkinIni(text: $0) }, notepad: texts[.notepad].map { SkinIni(text: $0) }, fallback: .light)
    }
}

@Suite struct SkinKeysTests {
    /// The keys `docs/making-skins.md` describes: in its samples, its "Key" tables and its paragraph about pledit.txt.
    private func documentedKeys() throws -> Set<String> {
        let text = try String(contentsOf: Repo.root.appendingPathComponent("docs/making-skins.md"), encoding: .utf8)
        var keys: Set<String> = [], inSample = false, inKeyTable = false, inPledit = false
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("```") { inSample.toggle(); continue }
            if line.hasPrefix("#") { inPledit = line.contains("pledit.txt") }
            if inSample {
                if let m = line.firstMatch(of: /^([A-Za-z.]+)=/) { keys.insert(String(m.1)) }
            } else if line.hasPrefix("| Key ") {
                inKeyTable = true
            } else if inKeyTable, line.hasPrefix("| `"), let cell = line.split(separator: "|").first {
                for m in cell.matches(of: /`(\.?)([A-Za-z]+)`/) { keys.insert(m.1.isEmpty ? String(m.2) : "ArtCenter.\(m.2)") }
            } else if inPledit {
                for m in line.matches(of: /`([A-Za-z]+)`/) { keys.insert(String(m.1)) }
            }
            if !line.hasPrefix("|") { inKeyTable = false }
        }
        return keys
    }

    @Test func everyDocumentedKeyIsInTheCatalogue() throws {
        let documented = try documentedKeys(), known = Set(SkinCatalog.keys.map(\.ref.name))
        #expect(documented.isSubset(of: known), "\(documented.subtracting(known))")
        // And the other way round; the five pictures are described once.
        let named = known.filter { !$0.contains(".") || $0.hasPrefix("ArtCenter.") }
        #expect(named.subtracting(documented).isEmpty, "\(named.subtracting(documented))")
    }

    @Test func thereAre45Keys() {
        #expect(SkinCatalog.keys.filter { $0.ref.file == .notepad }.count == 39)
        #expect(SkinCatalog.keys.filter { $0.ref.file == .pledit }.count == 6)
        #expect(Set(SkinCatalog.keys.map(\.ref)).count == 45)
        #expect(SkinCatalog.key(.init(file: .notepad, name: "artcenter.scale"))?.kind == .number(1...4))
        #expect(SkinCatalog.isIgnored(.init(file: .pledit, name: "FONT")) && !SkinCatalog.isIgnored(.init(file: .notepad, name: "Font")))
    }

    @Test func everyKeyIsReachable() {
        let settings = SkinCatalog.parts.flatMap(\.settings) + SkinCatalog.details
        let colors = SkinCatalog.parts.flatMap(\.colors).flatMap { SkinCatalog.ownKeys(for: $0.color) }
        #expect(Set(SkinCatalog.keys.map(\.ref)) == Set(settings + colors))
    }

    @Test func everyColourAndFileBelongsToAPart() {
        #expect(Set(SkinCatalog.parts.flatMap(\.colors).map(\.color)) == Set(ThemeColor.allCases))
        let used = Set(SkinCatalog.parts.flatMap(\.pictures))
        #expect(used == SkinPackage.knownFileNames.subtracting(["notepad.txt", "pledit.txt", "main.bmp", "eqmain.bmp"]))
        #expect(Set(SkinCatalog.parts.map(\.id)).count == SkinCatalog.parts.count)
    }

    @Test func everySpriteTheAppCutsOutBelongsToAPart() {
        let sprites = SkinCatalog.parts.flatMap(\.sprites)
        for r in SkinLayout.pleditRects { #expect(sprites.contains { $0.file == "pledit.bmp" && $0.rect == r }, "\(r)") }
        for r in SkinLayout.titlebarRects { #expect(sprites.contains { $0.file == "titlebar.bmp" && $0.rect == r }, "\(r)") }
    }
}

@Suite struct InspectorTextTests {
    @Test func everyColourHasAName() {
        for color in ThemeColor.allCases { #expect(!SkinCatalog.name(of: color).isEmpty, "\(color)") }
    }

    @Test func sharedColoursAreNamedOnce() {
        #expect(SkinCatalog.names(of: [.titleBar, .activeTab, .menuStrip, .scrollThumb, .scrollThumbHover]) == ["title bar", "tabs", "menu strip", "scroll handle"])
    }
}

@Suite struct PictureDragTests {
    private let art = ArtPicture(width: 96, height: 72, placement: ArtPlacement(anchor: .topRight, offsetX: -10, offsetY: 5))

    private func check(_ art: ArtPicture, _ dx: Int, _ dy: Int, x: Int, y: Int) {
        let area = CGSize(width: 600, height: 400), before = art.placement.frame(spriteWidth: art.width, spriteHeight: art.height, areaWidth: 600, areaHeight: 400)!
        let new = art.offsets(movedBy: dx, dy, in: area)
        var placement = art.placement
        (placement.offsetX, placement.offsetY) = (new.x, new.y)
        let after = placement.frame(spriteWidth: art.width, spriteHeight: art.height, areaWidth: 600, areaHeight: 400)!
        #expect(after.x == before.x + dx || after.x == 0 || after.x + after.width == 600)
        #expect(after.y == before.y + dy || after.y == 0 || after.y + after.height == 400)
        #expect(new.x == x && new.y == y, "\(new)")
    }

    @Test func aDragChangesTheOffsetsByTheSameAmount() { check(art, -30, 12, x: -40, y: 17) }

    @Test func aDragBeyondTheEdgeStopsThere() {
        check(art, 500, -500, x: 8, y: -8)      // the anchor leaves a margin of 8 points
        check(art, -5000, 5000, x: -496, y: 320)
    }

    @Test func aPictureThatJustFitsMovesOnlyWithinItsMargins() {
        check(ArtPicture(width: 584, height: 384, placement: ArtPlacement(anchor: .center)), 20, 20, x: 8, y: 8)
    }

    @Test func aPictureThatIsNotShownKeepsItsOffsets() {
        let new = art.offsets(movedBy: 9, 9, in: CGSize(width: 50, height: 50))
        #expect(new.x == -10 && new.y == 5)
    }

    @Test func enlargedPicturesMoveTheSame() {
        check(ArtPicture(width: 40, height: 40, placement: ArtPlacement(anchor: .bottomLeft, scale: 3)), 7, -9, x: 7, y: -9)
    }
}
