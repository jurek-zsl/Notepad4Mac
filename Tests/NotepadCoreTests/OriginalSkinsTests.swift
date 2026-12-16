import Foundation
import ImageIO
import Testing
@testable import NotepadCore

private let skinsFolder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Resources/Skins")

private func originalSkins() -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: skinsFolder, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "npsz" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
}

@Suite struct OriginalSkinsTests {
    private func packages() throws -> [(String, SkinPackage)] {
        try originalSkins().map { ($0.deletingPathExtension().lastPathComponent, try SkinPackage(archiveData: Data(contentsOf: $0), format: .npsz)) }
    }

    @Test func exactlySixOriginalSkinsShip() {
        #expect(originalSkins().map { $0.deletingPathExtension().lastPathComponent } == ["Amber", "Blueprint", "Midnight", "Paper", "Phosphor", "Sakura"])
    }

    @Test func eachSkinHasEveryFileAndTheStandardSheetSizes() throws {
        for (name, p) in try packages() {
            #expect(p.pleditIni != nil && p.notepadIni != nil, "\(name)")
            #expect(p.pleditBMP.flatMap(BMPInfo.size(of:)) == PixelSize(width: 280, height: 186), "\(name) pledit")
            #expect(p.titlebarBMP.flatMap(BMPInfo.size(of:)) == PixelSize(width: 344, height: 87), "\(name) titlebar")
            #expect(p.npMenuBMP.flatMap(BMPInfo.size(of:)) == PixelSize(width: 8, height: 20), "\(name) npmenu")
            #expect(p.npStatusBMP.flatMap(BMPInfo.size(of:)) == PixelSize(width: 8, height: 22), "\(name) npstatus")
        }
    }

    @Test func everySpriteRectFitsTheSheets() throws {
        for (name, p) in try packages() {
            let pledit = try #require(p.pleditBMP.flatMap(BMPInfo.size(of:)))
            let title = try #require(p.titlebarBMP.flatMap(BMPInfo.size(of:)))
            for r in SkinLayout.pleditRects { #expect(r.fits(in: pledit), "\(name) \(r)") }
            for r in SkinLayout.titlebarRects { #expect(r.fits(in: title), "\(name) \(r)") }
        }
    }

    @Test func bitmapsReallyDecode() throws {
        for (name, p) in try packages() {
            for (label, data) in [("pledit", p.pleditBMP), ("titlebar", p.titlebarBMP), ("npmenu", p.npMenuBMP), ("npstatus", p.npStatusBMP)] {
                let data = try #require(data)
                let image = CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
                let size = try #require(BMPInfo.size(of: data))
                #expect(image?.width == size.width && image?.height == size.height, "\(name) \(label)")
            }
        }
    }

    @Test func eachSkinIsNamedAndShipsTwoPicturesDrawnForTheApp() throws {
        for (name, p) in try packages() {
            #expect(p.name == name && p.author == "Notepad4Mac", "\(name) metadata")
            #expect(Set(p.art.keys) == [.topRight, .bottomRight], "\(name) corners")
            #expect(p.artStrength != nil, "\(name) strength")
            for (corner, data) in p.art {
                let size = try #require(ImageInfo.size(of: data), "\(name) \(corner)")
                #expect(size.width <= SkinPackage.maxArtDimension && size.height <= SkinPackage.maxArtDimension)
                #expect(size.width >= 48 && size.height >= 48, "\(name) \(corner) is a real picture")
                let image = CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
                #expect(image?.width == size.width && image?.height == size.height, "\(name) \(corner) decodes")
            }
        }
    }

    @Test func coloursAreReadableAndTheSkinsOwn() throws {
        for (name, p) in try packages() {
            let light = p.theme(fallback: .light), dark = p.theme(fallback: .dark)
            #expect(light.page == dark.page && light.pageText == dark.pageText, "\(name) falls back instead of using its own colours")
            #expect(light.pageText.contrastRatio(with: light.page) >= 3, "\(name) page")
            #expect(light.menuText.contrastRatio(with: light.menuStrip) >= 3, "\(name) menu")
            #expect(light.statusText.contrastRatio(with: light.statusBar) >= 3, "\(name) status")
        }
    }

    @Test func eachSkinHasItsOwnLook() throws {
        let pages = try packages().map { $0.1.theme(fallback: .light).page }
        #expect(Set(pages.map { "\($0)" }).count == 6)
    }
}
