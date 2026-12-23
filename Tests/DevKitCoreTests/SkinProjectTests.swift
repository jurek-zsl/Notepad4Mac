import Foundation
import NotepadCore
import Testing
@testable import DevKitCore

@Suite struct ProjectTextTests {
    @Test func bytesSurviveARoundTrip() {
        for bytes in [Data([0xEF, 0xBB, 0xBF] + "A=1\r\nB=2\r\n".utf8), Data("Name=Caf".utf8) + Data([0xE9, 0x0A]), Data("no line break".utf8), Data(), Data("a\rb\r".utf8)] {
            #expect(ProjectText(data: bytes).data == bytes)
        }
        #expect(ProjectText(data: Data([0xE9])).encoding == .latin1 && ProjectText(data: Data([0xE9])).string == "é")
        #expect(ProjectText(data: Data([0xEF, 0xBB, 0xBF, 0x41])).string == "\u{FEFF}A")
    }

    @Test func latin1TextWithAnEmojiIsSavedAsUTF8() {
        var text = ProjectText(data: Data([0xE9]))
        text.string += "🎨"
        #expect(text.data == Data("é🎨".utf8))
        text.string = "é"
        #expect(text.data == Data([0xE9]))
        text.string = "Ã©"   // as Latin-1 these bytes would be read back as a UTF-8 é
        #expect(ProjectText(data: text.data).string == "Ã©")
    }
}

/// A project in a temporary folder, removed afterwards.
private final class Folder {
    let url: URL
    init(_ files: [String: String]) throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("devkit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (name, text) in files { try write(name, text) }
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    func write(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: url.appendingPathComponent(name)) }
    func read(_ name: String) throws -> String { String(decoding: try Data(contentsOf: url.appendingPathComponent(name)), as: UTF8.self) }
    func remove(_ name: String) throws { try FileManager.default.removeItem(at: url.appendingPathComponent(name)) }
}

@Suite struct SkinProjectTests {
    /// Outside changes count once they are the same on two checks in a row, so a half-written file is never read.
    private func settle(_ project: SkinProject) -> [ExternalChange] { project.refresh() + project.refresh() }

    @Test func readsTheFolder() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n", "notes.md": "hi", ".DS_Store": "x"])
        let project = try SkinProject(folder: folder.url)
        #expect(Set(project.files.keys) == ["notepad.txt"] && project.unused == ["notes.md"])
        #expect(project.name == folder.url.lastPathComponent && project.unsaved.isEmpty)
        #expect(throws: (any Error).self) { try SkinProject(folder: folder.url.appendingPathComponent("missing")) }
    }

    @Test func unsavedTextIsInFiles() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        project.setText("Name=Y\n", of: "notepad.txt")
        #expect(project.files["notepad.txt"] == Data("Name=Y\n".utf8) && project.unsaved == ["notepad.txt"])
        #expect(try folder.read("notepad.txt") == "Name=X\n")
        project.setText("Name=X\n", of: "notepad.txt")
        #expect(project.unsaved.isEmpty)   // back to what is saved
        project.setText("Name=Z\n", of: "notepad.txt")
        try project.save("notepad.txt")
        #expect(try folder.read("notepad.txt") == "Name=Z\n" && project.unsaved.isEmpty)
    }

    @Test func anOutsideSaveIsReloaded() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        #expect(settle(project).isEmpty)
        try folder.write("notepad.txt", "Name=Longer\n")
        #expect(project.refresh().isEmpty)
        #expect(project.refresh() == [.reloaded("notepad.txt")])
        #expect(project.text(of: "notepad.txt")?.string == "Name=Longer\n")
        #expect(settle(project).isEmpty)
    }

    @Test func anOutsideSaveNeverReplacesUnsavedText() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        for keep in [true, false] {
            project.setText("Name=Mine\n", of: "notepad.txt")
            try folder.write("notepad.txt", "Name=Theirs \(keep)\n")
            #expect(settle(project) == [.conflict("notepad.txt")])
            #expect(settle(project).isEmpty)   // asked once
            #expect(project.text(of: "notepad.txt")?.string == "Name=Mine\n")
            project.resolve("notepad.txt", keepMine: keep)
            #expect(project.text(of: "notepad.txt")?.string == (keep ? "Name=Mine\n" : "Name=Theirs false\n"))
            #expect(project.unsaved.isEmpty == !keep)
        }
    }

    @Test func ownSavesAreNotOutsideChanges() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        project.setText("Name=Saved here\n", of: "notepad.txt")
        try project.save("notepad.txt")
        #expect(settle(project).isEmpty)
    }

    @Test func savingOverAnUnseenOutsideChangeIsRefused() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        project.setText("Name=Mine\n", of: "notepad.txt")
        try folder.write("notepad.txt", "Name=Theirs, just now\n")
        #expect(throws: SkinProject.SaveError.changedOutside("notepad.txt")) { try project.save("notepad.txt") }
        #expect(try folder.read("notepad.txt") == "Name=Theirs, just now\n")
        project.resolve("notepad.txt", keepMine: true)
        try project.save("notepad.txt")
        #expect(try folder.read("notepad.txt") == "Name=Mine\n")
    }

    @Test func aNewPictureAppears() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        try folder.write("art-center.png", "png")
        #expect(settle(project) == [.reloaded("art-center.png")])
        #expect(project.files["art-center.png"] == Data("png".utf8))
    }

    @Test func aDeletedFileIsRemovedUnlessUnsaved() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n", "pledit.txt": "Normal=#FFFFFF\n"])
        let project = try SkinProject(folder: folder.url)
        project.setText("Name=Mine\n", of: "notepad.txt")
        try folder.remove("notepad.txt"); try folder.remove("pledit.txt")
        #expect(settle(project) == [.removed("pledit.txt")])
        #expect(Set(project.files.keys) == ["notepad.txt"] && project.unsaved == ["notepad.txt"])
        try project.save("notepad.txt")
        #expect(try folder.read("notepad.txt") == "Name=Mine\n")
    }

    @Test func aMissingFolderKeepsEverythingInMemory() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        try FileManager.default.removeItem(at: folder.url)
        #expect(settle(project) == [.folderMissing])
        #expect(settle(project).isEmpty)
        #expect(project.files["notepad.txt"] == Data("Name=X\n".utf8))
        // Writing the project somewhere else brings every file along.
        let other = try Folder([:])
        try project.move(to: other.url)
        #expect(try other.read("notepad.txt") == "Name=X\n" && project.folder == other.url && project.unsaved.isEmpty)
        #expect(settle(project).isEmpty)
    }

    @Test func withoutItsFolderTheProjectNeedsSaving() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        #expect(!project.needsSaving && !project.folderIsMissing)
        try FileManager.default.removeItem(at: folder.url)
        #expect(settle(project) == [.folderMissing])
        #expect(project.needsSaving && project.folderIsMissing && project.unsaved.isEmpty)
        let other = try Folder([:])
        try project.move(to: other.url)
        #expect(!project.needsSaving && !project.folderIsMissing)
        // Saving finds out as well, and then it is not reported a second time.
        try FileManager.default.removeItem(at: other.url)
        project.setText("Name=Y\n", of: "notepad.txt")
        #expect(throws: SkinProject.SaveError.folderMissing) { try project.save("notepad.txt") }
        #expect(project.folderIsMissing && settle(project).isEmpty)
    }

    @Test func anOpenConflictIsAskedAboutAgainWhenSaving() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        project.setText("Name=Mine\n", of: "notepad.txt")
        project.markChangedOutside("notepad.txt")
        #expect(throws: SkinProject.SaveError.changedOutside("notepad.txt")) { try project.save("notepad.txt") }
        #expect(try folder.read("notepad.txt") == "Name=X\n")
        project.resolve("notepad.txt", keepMine: true)
        try project.save("notepad.txt")
        #expect(try folder.read("notepad.txt") == "Name=Mine\n")
    }

    @Test func linksAndFoldersAreSkipped() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        try FileManager.default.createSymbolicLink(at: folder.url.appendingPathComponent("pledit.txt"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        try FileManager.default.createDirectory(at: folder.url.appendingPathComponent("backup"), withIntermediateDirectories: true)
        let project = try SkinProject(folder: folder.url)
        #expect(Set(project.files.keys) == ["notepad.txt"] && project.skipped == ["backup", "pledit.txt"])
    }

    @Test func saveNeverReplacesALink() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"]), other = try Folder(["target.txt": "untouched"])
        try FileManager.default.createSymbolicLink(at: folder.url.appendingPathComponent("pledit.txt"), withDestinationURL: other.url.appendingPathComponent("target.txt"))
        let project = try SkinProject(folder: folder.url)
        project.setText("Normal=#FFFFFF\n", of: "pledit.txt")
        #expect(throws: SkinProject.SaveError.notAFile("pledit.txt")) { try project.save("pledit.txt") }
        #expect(try other.read("target.txt") == "untouched")
    }

    @Test func aHugeFileIsNotRead() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let size = ZipLimits().maxEntryBytes + 1
        FileManager.default.createFile(atPath: folder.url.appendingPathComponent("art-center.png").path, contents: nil)
        let handle = try FileHandle(forWritingTo: folder.url.appendingPathComponent("art-center.png"))
        try handle.truncate(atOffset: UInt64(size)); try handle.close()
        let project = try SkinProject(folder: folder.url)
        #expect(project.oversized == ["art-center.png": size] && project.files["art-center.png"] == nil)
        try folder.write("art-center.png", "small")
        #expect(settle(project) == [.reloaded("art-center.png")] && project.oversized.isEmpty)
    }

    @Test func writingAMissingFileCreatesIt() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        #expect(project.text(of: "pledit.txt") == nil && project.fileName(for: .pledit) == "pledit.txt")
        project.setText("Normal=#FFFFFF\n", of: "pledit.txt")
        try project.saveAll()
        #expect(try folder.read("pledit.txt") == "Normal=#FFFFFF\n")
        #expect(settle(project).isEmpty)
    }

    @Test func keepsTheNameOnDisk() throws {
        let folder = try Folder(["Notepad.TXT": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        #expect(project.fileName(for: .notepad) == "Notepad.TXT")
        #expect(project.texts[.notepad] == "Name=X\n" && project.texts[.pledit] == nil)
    }

    @Test func aFileIsBroughtInUnderANewName() throws {
        let folder = try Folder(["notepad.txt": "Name=X\n"])
        let project = try SkinProject(folder: folder.url)
        try project.addFile(Data("png".utf8), named: "art-center.png")
        #expect(try folder.read("art-center.png") == "png" && project.files["art-center.png"] != nil && settle(project).isEmpty)
    }
}
