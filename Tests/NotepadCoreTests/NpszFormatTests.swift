import Foundation
import Testing
@testable import NotepadCore

/// A PNG that is only a signature and an IHDR chunk: enough for header-level checks, never decoded here.
enum PNGFixture {
    static func make(width: Int, height: Int) -> Data {
        func be32(_ v: Int) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * (3 - $0))) & 255) } }
        var d: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        d += be32(13) + Array("IHDR".utf8) + be32(width) + be32(height) + [8, 6, 0, 0, 0] + [0, 0, 0, 0]
        return Data(d)
    }
}

@Suite struct SkinFormatTests {
    @Test func extensionsMapToFormatsCaseInsensitively() {
        #expect(SkinFormat(fileExtension: "wsz") == .wsz)
        #expect(SkinFormat(fileExtension: "NPSZ") == .npsz)
        #expect(SkinFormat(fileExtension: "zip") == nil)
        #expect(SkinFormat.npsz.fileExtension == "npsz" && SkinFormat.wsz.fileExtension == "wsz")
    }

    @Test func fileNamesSplitIntoNameAndFormat() {
        #expect(SkinFormat.format(ofFileName: "Phosphor.npsz") == .npsz)
        #expect(SkinFormat.format(ofFileName: "spider5.WSZ") == .wsz)
        #expect(SkinFormat.format(ofFileName: "README") == nil)
    }
}

@Suite struct ImageInfoTests {
    @Test func readsPNGSize() { #expect(ImageInfo.size(of: PNGFixture.make(width: 96, height: 64)) == PixelSize(width: 96, height: 64)) }
    @Test func readsBMPSize() { #expect(ImageInfo.size(of: BMPFixture.make(width: 30, height: 20)) == PixelSize(width: 30, height: 20)) }
    @Test func otherOrTruncatedDataIsNil() {
        #expect(ImageInfo.size(of: Data("GIF89a......................".utf8)) == nil)
        #expect(ImageInfo.size(of: PNGFixture.make(width: 4, height: 4).prefix(20)) == nil)
        #expect(ImageInfo.size(of: Data()) == nil)
    }
    @Test func zeroSizedPNGIsNil() { #expect(ImageInfo.size(of: PNGFixture.make(width: 0, height: 5)) == nil) }
}

@Suite struct NpszPackageTests {
    private let ini = Data("[Notepad]\nName=Test Skin\nAuthor=Someone\nMenuBG=#102030\nMenuFG=#FFFFFF\n".utf8)

    private func package(_ entries: [(String, Data)], format: SkinFormat = .npsz) throws -> SkinPackage {
        try SkinPackage(archiveData: ZipFixture.build(entries.map { .init(name: $0.0, data: $0.1) }), format: format)
    }

    @Test func cornerArtIsLoadedFromPNGOrBMPAnywhereInTheZipCaseInsensitively() throws {
        let p = try package([("notepad.txt", ini), ("ART-TOP-RIGHT.PNG", PNGFixture.make(width: 96, height: 64)),
                             ("images/art-bottom-left.bmp", BMPFixture.make(width: 40, height: 40))])
        #expect(p.art[.topRight] != nil && p.art[.bottomLeft] != nil)
        #expect(p.art[.topLeft] == nil && p.art[.bottomRight] == nil)
        #expect(p.format == .npsz)
    }

    @Test func pngIsPreferredOverBMPForTheSameCorner() throws {
        let png = PNGFixture.make(width: 10, height: 10)
        let p = try package([("notepad.txt", ini), ("art-top-left.bmp", BMPFixture.make(width: 20, height: 20)), ("art-top-left.png", png)])
        #expect(p.art[.topLeft] == png)
    }

    @Test func aWinampSkinIgnoresArtFiles() throws {
        let p = try package([("notepad.txt", ini), ("art-top-right.png", PNGFixture.make(width: 96, height: 64))], format: .wsz)
        #expect(p.art.isEmpty && p.format == .wsz)
    }

    @Test func artLargerThanFiveHundredTwelvePixelsIsRejected() {
        #expect(throws: SkinError.badBitmap) { try package([("notepad.txt", ini), ("art-top-right.png", PNGFixture.make(width: 513, height: 10))]) }
        #expect(throws: SkinError.badBitmap) { try package([("notepad.txt", ini), ("art-top-right.png", PNGFixture.make(width: 10, height: 600))]) }
    }

    @Test func artWithAnUnreadableHeaderIsRejected() {
        #expect(throws: SkinError.badBitmap) { try package([("notepad.txt", ini), ("art-top-right.png", Data("not an image".utf8))]) }
    }

    @Test func aZipWithOnlyArtIsStillASkin() throws {
        let p = try package([("art-bottom-right.png", PNGFixture.make(width: 32, height: 32))])
        #expect(p.art[.bottomRight] != nil)
    }

    @Test func nameAuthorAndStrengthComeFromNotepadTxt() throws {
        let p = try package([("notepad.txt", Data("Name=Neat\nAuthor=Me\nArtStrength=55\n".utf8))])
        #expect(p.name == "Neat" && p.author == "Me" && p.artStrength == 55)
    }

    @Test func strengthIsClampedAndJunkIsIgnored() throws {
        #expect(try package([("notepad.txt", Data("ArtStrength=150\n".utf8))]).artStrength == 100)
        #expect(try package([("notepad.txt", Data("ArtStrength=-5\n".utf8))]).artStrength == 0)
        #expect(try package([("notepad.txt", Data("ArtStrength=lots\n".utf8))]).artStrength == nil)
        #expect(try package([("notepad.txt", Data("MenuBG=#000000\n".utf8))]).artStrength == nil)
    }
}

@Suite struct SkinDisplayNameTests {
    @Test func dropsTheExtensionWhenTheNameIsUnique() {
        let all = ["Amber.npsz", "spider5.wsz"]
        #expect(SkinFormat.displayName(ofFileName: "Amber.npsz", among: all) == "Amber")
        #expect(SkinFormat.displayName(ofFileName: "spider5.wsz", among: all) == "spider5")
    }

    @Test func keepsTheExtensionWhenTwoFormatsShareAName() {
        let all = ["Blueprint.npsz", "Blueprint.wsz", "Amber.npsz"]
        #expect(SkinFormat.displayName(ofFileName: "Blueprint.npsz", among: all) == "Blueprint.npsz")
        #expect(SkinFormat.displayName(ofFileName: "blueprint.WSZ", among: all) == "blueprint.WSZ")
        #expect(SkinFormat.displayName(ofFileName: "Amber.npsz", among: all) == "Amber")
    }

    @Test func leavesUnknownExtensionsAlone() {
        #expect(SkinFormat.displayName(ofFileName: "notes.txt", among: ["notes.txt"]) == "notes.txt")
    }
}
