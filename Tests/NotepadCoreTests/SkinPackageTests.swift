import Foundation
import Testing
@testable import NotepadCore

/// Header-only BMP bytes (all the loader looks at).
enum BMPFixture {
    private static func le32(_ v: Int32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: Int(v) >> (8 * $0)) } }
    private static func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }

    static func make(width: Int, height: Int) -> Data {
        var d: [UInt8] = [0x42, 0x4D] + le32(0) + le32(0) + le32(54)
        d += le32(40) + le32(Int32(width)) + le32(Int32(height)) + le16(1) + le16(24) + [UInt8](repeating: 0, count: 24)
        return Data(d)
    }

    static func makeCoreHeader(width: Int, height: Int) -> Data {
        Data([0x42, 0x4D] + le32(0) + le32(0) + le32(26) + le32(12) + le16(UInt16(width)) + le16(UInt16(height)) + le16(1) + le16(24))
    }
}

@Suite struct BMPInfoTests {
    @Test func readsWidthAndHeight() {
        #expect(BMPInfo.size(of: BMPFixture.make(width: 280, height: 186)) == PixelSize(width: 280, height: 186))
    }

    @Test func topDownBitmapsHaveNegativeHeight() {
        #expect(BMPInfo.size(of: BMPFixture.make(width: 280, height: -186)) == PixelSize(width: 280, height: 186))
    }

    @Test func readsTheOldTwelveByteHeader() {
        #expect(BMPInfo.size(of: BMPFixture.makeCoreHeader(width: 100, height: 50)) == PixelSize(width: 100, height: 50))
    }

    @Test func truncatedOrWrongMagicIsNil() {
        #expect(BMPInfo.size(of: BMPFixture.make(width: 1, height: 1).prefix(20)) == nil)
        #expect(BMPInfo.size(of: Data("PNG not a bmp, long enough to read a header from".utf8)) == nil)
        #expect(BMPInfo.size(of: Data()) == nil)
    }
}

@Suite struct SkinLayoutTests {
    @Test func everyPleditRectFitsBothRealSheetSizes() {
        for size in [PixelSize(width: 280, height: 186), PixelSize(width: 280, height: 190)] {
            for r in SkinLayout.pleditRects { #expect(r.fits(in: size), "\(r) in \(size)") }
        }
    }

    @Test func everyTitlebarRectFitsTheStandardSheet() {
        for r in SkinLayout.titlebarRects { #expect(r.fits(in: PixelSize(width: 344, height: 87)), "\(r)") }
    }

    @Test func noRectIsEmptyAndRectsKnowWhenTheyDoNotFit() {
        for r in SkinLayout.pleditRects + SkinLayout.titlebarRects { #expect(r.width > 0 && r.height > 0) }
        #expect(!SkinLayout.scrollHandle.fits(in: PixelSize(width: 280, height: 60)))
    }

    @Test func backdropArtIsTheTopLeftWindowSizedAreaOfMainAndEqmain() {
        #expect(SkinLayout.mainArt == SpriteRect(x: 0, y: 0, width: 275, height: 116))
        #expect(SkinLayout.eqArt == SpriteRect(x: 0, y: 0, width: 275, height: 116))
        #expect(SkinLayout.mainArt.fits(in: PixelSize(width: 275, height: 116)))
        #expect(SkinLayout.eqArt.fits(in: PixelSize(width: 275, height: 315)))   // eqmain.bmp also holds slider sprites below
        #expect(!SkinLayout.eqArt.fits(in: PixelSize(width: 275, height: 100)))
    }

    @Test func publishedNumbers() {
        #expect(SkinLayout.topLeftActive == SpriteRect(x: 0, y: 0, width: 25, height: 20))
        #expect(SkinLayout.topLeftInactive == SpriteRect(x: 0, y: 21, width: 25, height: 20))
        #expect(SkinLayout.leftTile == SpriteRect(x: 0, y: 42, width: 12, height: 29))
        #expect(SkinLayout.rightTile == SpriteRect(x: 31, y: 42, width: 20, height: 29))
        #expect(SkinLayout.scrollHandle == SpriteRect(x: 52, y: 53, width: 8, height: 18))
        #expect(SkinLayout.minimize == SpriteRect(x: 9, y: 0, width: 9, height: 9))
        #expect(SkinLayout.close == SpriteRect(x: 18, y: 0, width: 9, height: 9))
        #expect(SkinLayout.shade == SpriteRect(x: 0, y: 18, width: 9, height: 9))
    }
}

@Suite struct SkinPackageTests {
    private let ini = Data("[Text]\nNormal=#FFFFFF\nNormalBG=#000080\nSelectedBG=#004080\n".utf8)
    private let bmp = BMPFixture.make(width: 280, height: 186)

    private func package(_ entries: [(String, Data)]) throws -> SkinPackage {
        try SkinPackage(archiveData: ZipFixture.build(entries.map { .init(name: $0.0, data: $0.1) }))
    }

    @Test func findsFilesCaseInsensitively() throws {
        let p = try package([("plEdit.txt", ini), ("PLEDIT.BMP", bmp)])
        #expect(p.pleditIni?.color("NormalBG") == RGB(hex: 0x000080))
        #expect(p.pleditBMP == bmp)
    }

    @Test func findsFilesInsideATopFolder() throws {
        let p = try package([("MySkin/pledit.txt", ini), ("MySkin\\titlebar.bmp", BMPFixture.make(width: 344, height: 87))])
        #expect(p.pleditIni != nil)
        #expect(p.titlebarBMP != nil)
    }

    @Test func shallowestMatchWins() throws {
        let other = Data("NormalBG=#111111\nNormal=#FFFFFF".utf8)
        let p = try package([("deep/er/pledit.txt", other), ("pledit.txt", ini), ("x/pledit.txt", other)])
        #expect(p.pleditIni?.color("NormalBG") == RGB(hex: 0x000080))
    }

    @Test func colourOnlySkinIsValid() throws {
        let p = try package([("pledit.txt", ini)])
        #expect(p.pleditBMP == nil && p.titlebarBMP == nil)
        #expect(p.theme(fallback: .light).page == RGB(hex: 0x000080))
    }

    @Test func notepadTxtAloneIsValid() throws {
        let p = try package([("notepad.txt", Data("MenuBG=#102030".utf8))])
        #expect(p.notepadIni?.color("MenuBG") == RGB(hex: 0x102030))
    }

    @Test func extrasAreLoaded() throws {
        let p = try package([("pledit.txt", ini), ("npmenu.bmp", BMPFixture.make(width: 8, height: 20)), ("npstatus.bmp", BMPFixture.make(width: 8, height: 22))])
        #expect(p.npMenuBMP != nil && p.npStatusBMP != nil)
    }

    @Test func mainAndEqmainBitmapsAreLoadedForTheBackdrop() throws {
        let p = try package([("pledit.txt", ini), ("MAIN.BMP", BMPFixture.make(width: 275, height: 116)), ("eqmain.bmp", BMPFixture.make(width: 275, height: 315))])
        #expect(p.mainBMP != nil && p.eqmainBMP != nil)
        #expect(try package([("pledit.txt", ini)]).mainBMP == nil)
    }

    @Test func oversizedMainBitmapIsBad() {
        #expect(throws: SkinError.badBitmap) { try package([("pledit.txt", ini), ("main.bmp", BMPFixture.make(width: 5000, height: 10))]) }
    }

    @Test func zipWithoutAnySkinFilesIsNotASkin() {
        #expect(throws: SkinError.notASkin) { try package([("readme.txt", Data("hi".utf8)), ("main.bmp", bmp)]) }
    }

    @Test func oversizedBitmapIsBad() {
        #expect(throws: SkinError.badBitmap) { try package([("pledit.bmp", BMPFixture.make(width: 3000, height: 10))]) }
        #expect(throws: SkinError.badBitmap) { try package([("pledit.bmp", BMPFixture.make(width: 10, height: 2049))]) }
    }

    @Test func unreadableBitmapHeaderIsBad() {
        #expect(throws: SkinError.badBitmap) { try package([("titlebar.bmp", Data("garbage that is not a bitmap at all".utf8))]) }
    }

    @Test func zipErrorIsWrapped() {
        #expect(throws: SkinError.zip(.notAZip)) { try SkinPackage(archiveData: Data("nope, not a zip file at all".utf8)) }
    }

    @Test func textFilesDecodeAsLatin1WhenNotUTF8() throws {
        let latin = Data([0x4E, 0x6F, 0x72, 0x6D, 0x61, 0x6C, 0x3D, 0x23, 0x46, 0x46, 0x46, 0x46, 0x46, 0x46, 0x0A, 0x46, 0x6F, 0x6E, 0x74, 0x3D, 0xE9])   // "Normal=#FFFFFF\nFont=é" as Latin-1
        let p = try package([("pledit.txt", latin)])
        #expect(p.pleditIni?.color("Normal") == RGB(hex: 0xFFFFFF))
    }
}

@Suite struct SkinFromFilesTests {
    private let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Skins")

    @Test func aSkinFromFilesEqualsTheZip() throws {
        for skin in ["Amber", "Blueprint", "Midnight", "Paper", "Phosphor", "Sakura"] {
            let data = try Data(contentsOf: folder.appendingPathComponent("\(skin).npsz"))
            let zip = try ZipArchive(data: data)
            let files = Dictionary(uniqueKeysWithValues: try zip.entryNames.filter { !$0.hasSuffix("/") }.map { ($0, try zip.contents(of: $0)) })
            let a = try SkinPackage(archiveData: data, format: .npsz), b = try SkinPackage(files: files)
            #expect(b.format == .npsz && a.name == b.name && a.author == b.author && a.artStrength == b.artStrength, "\(skin)")
            #expect(a.pleditBMP == b.pleditBMP && a.titlebarBMP == b.titlebarBMP && a.npMenuBMP == b.npMenuBMP && a.npStatusBMP == b.npStatusBMP)
            #expect(a.art == b.art && !b.art.isEmpty && a.artPlacements == b.artPlacements && a.fonts == b.fonts, "\(skin)")
            #expect(a.theme(fallback: .light) == b.theme(fallback: .light))
        }
    }

    @Test func filesMatchWithoutCase() throws {
        #expect(try SkinPackage(files: ["Notepad.TXT": Data("Name=X".utf8), "notes.md": Data()]).name == "X")
        #expect(throws: SkinError.notASkin) { try SkinPackage(files: ["notes.md": Data()]) }
        #expect(throws: SkinError.badBitmap) { try SkinPackage(files: ["art-center.png": Data("no".utf8)]) }
    }

    @Test func theShallowestNameWins() {
        let index = SkinFileIndex(names: ["deep/er/Notepad.txt", "skin/notepad.TXT", "folder/", "skin\\PLEDIT.txt"])
        #expect(index["notepad.txt"] == "skin/notepad.TXT")
        #expect(index["pledit.txt"] == "skin\\PLEDIT.txt")
        #expect(index[""] == nil && index["folder"] == nil)
    }
}
