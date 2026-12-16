import Foundation
import Testing
@testable import NotepadCore

private let skinsFolder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/MacAmp/Skins")

private func realSkins() -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: skinsFolder, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension.lowercased() == "wsz" }
}

/// Smoke tests against real Winamp skins if this machine has any. Skipped elsewhere; no skin is ever committed.
@Suite(.enabled(if: !realSkins().isEmpty, "no real .wsz skins on this machine")) struct RealSkinTests {
    @Test func everyRealSkinOpensWithAFittingPlaylistSheet() throws {
        for url in realSkins() {
            let p = try SkinPackage(archiveData: Data(contentsOf: url))
            let sheet = try #require(p.pleditBMP.flatMap(BMPInfo.size(of:)), "\(url.lastPathComponent) has no pledit.bmp")
            #expect(sheet.width == 280 && sheet.height >= 186, "\(url.lastPathComponent) \(sheet)")
            for r in SkinLayout.pleditRects { #expect(r.fits(in: sheet), "\(url.lastPathComponent) \(r)") }
            let title = try #require(p.titlebarBMP.flatMap(BMPInfo.size(of:)))
            for r in SkinLayout.titlebarRects { #expect(r.fits(in: title), "\(url.lastPathComponent) \(r)") }
        }
    }

    @Test func realSkinsHaveReadablePleditColours() throws {
        for url in realSkins() {
            let p = try SkinPackage(archiveData: Data(contentsOf: url))
            #expect(p.pleditIni?.color("NormalBG") != nil, "\(url.lastPathComponent)")
            #expect(p.pleditIni?.color("Normal") != nil, "\(url.lastPathComponent)")
        }
    }

    @Test func realSkinsCarryMainAndEqArtThatFits() throws {
        for url in realSkins() {
            let p = try SkinPackage(archiveData: Data(contentsOf: url))
            let main = try #require(p.mainBMP.flatMap(BMPInfo.size(of:)), "\(url.lastPathComponent) has no main.bmp")
            let eq = try #require(p.eqmainBMP.flatMap(BMPInfo.size(of:)), "\(url.lastPathComponent) has no eqmain.bmp")
            #expect(SkinLayout.mainArt.fits(in: main), "\(url.lastPathComponent) main \(main)")
            #expect(SkinLayout.eqArt.fits(in: eq), "\(url.lastPathComponent) eqmain \(eq)")
        }
    }
}
