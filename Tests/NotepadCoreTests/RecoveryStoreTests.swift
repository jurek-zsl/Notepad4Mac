import Foundation
import Testing
@testable import NotepadCore

@Suite struct RecoveryStoreTests {
    private func makeStore() -> (RecoveryStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("recovery-\(UUID().uuidString)")
        return (RecoveryStore(directory: dir), dir)
    }

    private func snapshot(_ text: String, id: UUID = UUID(), at seconds: TimeInterval = 0, path: String? = "/tmp/a.txt") -> RecoverySnapshot {
        RecoverySnapshot(id: id, path: path, text: text, format: TextFormat(encoding: .utf16LE, lineEnding: .crlf),
                         savedAt: Date(timeIntervalSince1970: seconds))
    }

    @Test func aWrittenSnapshotComesBackUnchanged() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = snapshot("héllo\nwörld ☃")
        try store.write(s)
        #expect(store.loadAll() == [s])
    }

    @Test func writingTheSameIdAgainReplacesIt() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let id = UUID()
        try store.write(snapshot("one", id: id))
        try store.write(snapshot("two", id: id))
        #expect(store.loadAll().map(\.text) == ["two"])
    }

    @Test func removeDeletesOnlyThatSnapshotAndIgnoresUnknownIds() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let keep = snapshot("keep"), drop = snapshot("drop")
        try store.write(keep); try store.write(drop)
        store.remove(id: drop.id)
        store.remove(id: UUID())
        #expect(store.loadAll() == [keep])
    }

    @Test func snapshotsLoadOldestFirst() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try store.write(snapshot("late", at: 300)); try store.write(snapshot("early", at: 100)); try store.write(snapshot("mid", at: 200))
        #expect(store.loadAll().map(\.text) == ["early", "mid", "late"])
    }

    @Test func damagedAndForeignFilesAreSkippedNotFatal() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try store.write(snapshot("good"))
        try Data("{ not json".utf8).write(to: dir.appendingPathComponent("\(UUID().uuidString).json"))
        try Data("hello".utf8).write(to: dir.appendingPathComponent("notes.txt"))
        #expect(store.loadAll().map(\.text) == ["good"])
    }

    @Test func aMissingFolderMeansNothingToRecover() {
        let (store, _) = makeStore()
        #expect(store.loadAll().isEmpty)
    }

    @Test func snapshotFilesAreReadableOnlyByTheOwner() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = snapshot("private")
        try store.write(s)
        let file = dir.appendingPathComponent("\(s.id.uuidString).json")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func hugeTextsAreNotSnapshotted() {
        #expect(RecoveryStore.canSnapshot("small"))
        #expect(!RecoveryStore.canSnapshot(String(repeating: "x", count: RecoveryStore.maxTextBytes + 1)))
    }
}
