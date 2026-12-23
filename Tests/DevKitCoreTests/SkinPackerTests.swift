import Foundation
import NotepadCore
import Testing
@testable import DevKitCore

@Suite struct SkinPackerTests {
    private func temporaryFolder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("devkit-\(UUID().uuidString)", isDirectory: true) }

    @Test func packThenLoadGivesTheSameSkin() throws {
        for skin in Repo.skinNames {
            let files = try Repo.skin(skin), packed = try SkinPacker.pack(files: files)
            #expect(Set(packed.included) == Set(files.keys) && packed.leftOut.isEmpty)
            #expect(try SkinPacker.unpack(packed.data) == files, "\(skin)")
            let a = try SkinPackage(files: files), b = try SkinPackage(archiveData: packed.data, format: .npsz)
            #expect(a.art == b.art && a.artPlacements == b.artPlacements && a.fonts == b.fonts && a.theme(fallback: .dark) == b.theme(fallback: .dark))
        }
    }

    @Test func errorsStopPackingWarningsDoNot() throws {
        #expect(throws: PackError.self) { try SkinPacker.pack(files: ["art-center.png": Data("no".utf8)]) }
        #expect(throws: PackError.self) { try SkinPacker.pack(files: ["notepad.txt": Data()], oversized: ["art-center.png": 9_000_000]) }
        #expect(throws: PackError.self) { try SkinPacker.pack(files: [:]) }
        #expect(try SkinPacker.pack(files: ["notepad.txt": Data("MenuBG=red".utf8)]).included == ["notepad.txt"])
    }

    @Test func leftOutFilesAreListed() throws {
        let packed = try SkinPacker.pack(files: ["Notepad.txt": Data("Name=A".utf8), "art-center.png": Picture.make(8, 8), "art-center.bmp": Picture.bmp(8, 8)],
                                         unused: ["notes.md"], skipped: ["backup"])
        #expect(packed.included == ["Notepad.txt", "art-center.png"])
        #expect(packed.leftOut == ["art-center.bmp", "backup", "notes.md"])
    }

    @Test func unpackKeepsOnlyKnownNames() throws {
        let zip = try ZipWriter.archive([("../notepad.txt", Data("Name=A".utf8)), ("sub/PLEDIT.txt", Data("Normal=#000000".utf8)), ("evil.sh", Data("x".utf8)), ("/etc/hosts", Data())])
        #expect(try SkinPacker.unpack(zip) == ["notepad.txt": Data("Name=A".utf8), "pledit.txt": Data("Normal=#000000".utf8)])
    }

    @Test func aDamagedArchiveIsRefused() throws {
        let zip = try SkinPacker.pack(files: try Repo.skin("Amber")).data
        #expect(throws: (any Error).self) { try SkinPacker.unpack(zip.prefix(zip.count / 2)) }
        #expect(throws: (any Error).self) { try SkinPacker.unpack(ZipWriter.archive([("readme.md", Data())])) }
    }

    @Test func badNamesAreRefused() throws {
        for name in ["", "  ", "a/b", "a:b", ".hidden", "a\nb", String(repeating: "x", count: 201)] {
            #expect(throws: PackError.badName(name), "\(name)") { try SkinPacker.fileName(for: name) }
        }
        #expect(try SkinPacker.fileName(for: " My Skin ") == "My Skin.npsz")
    }

    @Test func installAsksBeforeReplacing() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let one = try SkinPacker.pack(files: ["notepad.txt": Data("Name=One".utf8)]), two = try SkinPacker.pack(files: ["notepad.txt": Data("Name=Two".utf8)])
        let url = try SkinInstaller.install(one, name: "Mine", into: folder, replace: false)
        #expect(url.lastPathComponent == "Mine.npsz")
        #expect { try SkinInstaller.install(two, name: "Mine", into: folder, replace: false) } throws: { ($0 as? CocoaError)?.code == .fileWriteFileExists }
        #expect(try Data(contentsOf: url) == one.data)
        _ = try SkinInstaller.install(two, name: "Mine", into: folder, replace: true)
        #expect(try Data(contentsOf: url) == two.data)
        #expect(throws: PackError.badName("../x")) { try SkinInstaller.install(one, name: "../x", into: folder, replace: true) }
    }
}

@Suite struct SkinTemplatesTests {
    @Test func theBlankSkinHasNoProblemsAndSetsEveryColour() throws {
        let files = SkinTemplates.blank(name: "My Skin", author: "Me\nMenuBG=red")
        #expect(SkinChecks.check(files: files, context: SkinCheckContext(base: .light, art: [:], isFontInstalled: { _ in true })).isEmpty)
        let skin = try SkinPackage(files: files)
        #expect(skin.name == "My Skin" && skin.author == "Me MenuBG=red" && skin.artStrength == 60)
        let explained = Repo.explain(Repo.texts(files))
        for color in ThemeColor.allCases where !SkinCatalog.ownKeys(for: color).isEmpty {
            #expect(explained.origins[color] == .key(SkinCatalog.ownKeys(for: color)[0]), "\(color)")
        }
        #expect(explained.theme.page == RGB(hex: 0x141A24))
    }

    @Test func aCopyGetsTheNewName() throws {
        let files = try Repo.skin("Sakura"), copy = SkinTemplates.renamed(files, name: "Mine", author: "")
        #expect(try SkinPackage(files: copy).name == "Mine")
        #expect(try SkinPackage(files: copy).author == nil)
        #expect(copy.filter { $0.key != "notepad.txt" } == files.filter { $0.key != "notepad.txt" })
    }

    @Test func createRefusesAFullFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("devkit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = SkinTemplates.blank(name: "A", author: "B")
        try SkinTemplates.create(files, in: folder)
        #expect(try SkinProject(folder: folder).files == files)
        #expect(throws: SkinProject.SaveError.folderNotEmpty) { try SkinTemplates.create(files, in: folder) }
    }
}
