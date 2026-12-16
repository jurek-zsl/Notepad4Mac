import Foundation
import Testing
@testable import NotepadCore

@Suite struct FileChangeWatcherTests {
    /// `#expect` cannot call a mutating method, so tests drive the watcher through this.
    private final class Probe {
        var watcher: FileChangeWatcher
        init(initial: FileStamp?) { watcher = FileChangeWatcher(initial: initial) }
        func observe(_ s: FileStamp?) -> Bool { watcher.observe(s) }
    }

    private func stamp(_ t: Double, _ size: Int = 100) -> FileStamp { FileStamp(modified: Date(timeIntervalSince1970: t), size: size) }

    @Test func anUnchangedFileNeverTriggersAReload() {
        let w = Probe(initial: stamp(1))
        #expect(!w.observe(stamp(1)))
        #expect(!w.observe(stamp(1)))
    }

    @Test func aChangeReloadsOnlyOnceItHasStoppedChanging() {
        let w = Probe(initial: stamp(1))
        #expect(!w.observe(stamp(2)))   // first sight of the new file: it may still be being written
        #expect(w.observe(stamp(2)))    // same again: settled, reload
        #expect(!w.observe(stamp(2)))   // and only once
    }

    @Test func aFileStillGrowingKeepsWaiting() {
        let w = Probe(initial: stamp(1, 10))
        #expect(!w.observe(stamp(2, 50)))
        #expect(!w.observe(stamp(2, 90)))
        #expect(!w.observe(stamp(2, 120)))
        #expect(w.observe(stamp(2, 120)))
    }

    @Test func aSizeChangeWithTheSameTimeStillCounts() {
        let w = Probe(initial: stamp(1, 10))
        #expect(!w.observe(stamp(1, 11)))
        #expect(w.observe(stamp(1, 11)))
    }

    @Test func aMissingFileKeepsTheCurrentSkinAndForgetsAHalfSeenChange() {
        let w = Probe(initial: stamp(1))
        #expect(!w.observe(nil))
        #expect(!w.observe(stamp(2)))
        #expect(!w.observe(nil))        // vanished mid-save
        #expect(!w.observe(stamp(2)))   // back: starts the wait again
        #expect(w.observe(stamp(2)))
    }

    @Test func aFileThatChangesBackBeforeSettlingNeedsNoReload() {
        let w = Probe(initial: stamp(1))
        #expect(!w.observe(stamp(2)))
        #expect(!w.observe(stamp(1)))
        #expect(!w.observe(stamp(1)))
    }

    @Test func aFileThatAppearsAfterStartingWithoutOneReloadsWhenSettled() {
        let w = Probe(initial: nil)
        #expect(!w.observe(stamp(5)))
        #expect(w.observe(stamp(5)))
    }

    @Test func stampsReadFromARealFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stamp-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(FileStamp(url: url) == nil)
        try Data("abc".utf8).write(to: url)
        let first = try #require(FileStamp(url: url))
        #expect(first.size == 3)
        try Data("abcdef".utf8).write(to: url)
        #expect(try #require(FileStamp(url: url)).size == 6)
    }
}
