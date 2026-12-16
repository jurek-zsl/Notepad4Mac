import Foundation
import Testing
@testable import NotepadCore

@Suite struct FileWriterTests {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fw-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func createsNewFile() throws {
        let url = try tempDir().appendingPathComponent("new.txt")
        try FileWriter.write(Data("hi".utf8), to: url)
        #expect(try Data(contentsOf: url) == Data("hi".utf8))
    }

    @Test func savingThroughSymlinkKeepsTheLink() throws {
        let dir = try tempDir()
        let target = dir.appendingPathComponent("target.txt")
        let link = dir.appendingPathComponent("link.txt")
        try Data("old".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try FileWriter.write(Data("new".utf8), to: link)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == target.path)
        #expect(try Data(contentsOf: target) == Data("new".utf8))
    }

    @Test func permissionsSurviveASave() throws {
        let url = try tempDir().appendingPathComponent("private.txt")
        try Data("old".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        try FileWriter.write(Data("new".utf8), to: url)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func readOnlyFileThrowsAndIsUntouched() throws {
        let url = try tempDir().appendingPathComponent("ro.txt")
        try Data("old".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        #expect(throws: (any Error).self) { try FileWriter.write(Data("new".utf8), to: url) }
        #expect(try Data(contentsOf: url) == Data("old".utf8))
    }
}
