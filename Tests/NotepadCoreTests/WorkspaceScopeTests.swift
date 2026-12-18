import XCTest
@testable import NotepadCore

final class WorkspaceScopeTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("n4m-scope-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("ws/src"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("ws-evil"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("outside"), withIntermediateDirectories: true)
        try "x".write(to: root.appendingPathComponent("ws/src/a.txt"), atomically: true, encoding: .utf8)
        try "secret".write(to: root.appendingPathComponent("outside/secret.txt"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func scope() -> WorkspaceScope { WorkspaceScope(folders: [root.appendingPathComponent("ws")]) }
    private func path(_ rel: String) -> String { root.appendingPathComponent(rel).path }

    func testAllowsTheFolderItselfAndEverythingInsideIt() {
        let s = scope()
        XCTAssertTrue(s.allows(path("ws")))
        XCTAssertTrue(s.allows(path("ws/src/a.txt")))
        XCTAssertTrue(s.allows(path("ws/src")))
    }

    func testAllowsANewFileInsideEvenThoughItDoesNotExistYet() {
        XCTAssertTrue(scope().allows(path("ws/src/new/deeper/file.txt")))
    }

    func testRefusesASiblingThatSharesTheNamePrefix() {
        XCTAssertFalse(scope().allows(path("ws-evil/x.txt")))
        XCTAssertFalse(scope().allows(path("outside/secret.txt")))
    }

    func testRefusesDotDotThatLeavesTheFolder() {
        XCTAssertFalse(scope().allows(path("ws/../outside/secret.txt")))
        XCTAssertTrue(scope().allows(path("ws/src/../src/a.txt")))
    }

    func testRefusesASymlinkInsideThatPointsOutside() throws {
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("ws/link"), withDestinationURL: root.appendingPathComponent("outside"))
        XCTAssertFalse(scope().allows(path("ws/link/secret.txt")))
        XCTAssertFalse(scope().allows(path("ws/link")))
        XCTAssertFalse(scope().allows(path("ws/link/new.txt")), "a file that does not exist yet is judged by where its parent really is")
    }

    func testAFolderThatIsItselfASymlinkIsJudgedByWhereItPoints() throws {
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: root.appendingPathComponent("ws"))
        let viaAlias = WorkspaceScope(folders: [root.appendingPathComponent("alias")])
        XCTAssertTrue(viaAlias.allows(path("ws/src/a.txt")))
        XCTAssertTrue(viaAlias.allows(path("alias/src/a.txt")))
    }

    func testNothingIsAllowedWithoutFoldersOrForRelativePaths() {
        XCTAssertFalse(WorkspaceScope(folders: []).allows(path("ws/src/a.txt")))
        XCTAssertFalse(scope().allows("ws/src/a.txt"))
        XCTAssertFalse(scope().allows(""))
        XCTAssertFalse(WorkspaceScope(folders: [URL(fileURLWithPath: "/")]).allows("/"), "the whole disk is not a workspace")
    }

    func testFoldersCanBeAddedAndRemoved() {
        var s = WorkspaceScope(folders: [])
        s.add(root.appendingPathComponent("ws"))
        XCTAssertTrue(s.allows(path("ws/src/a.txt")))
        s.add(root.appendingPathComponent("ws"))
        XCTAssertEqual(s.folders.count, 1)
        s.remove(root.appendingPathComponent("ws"))
        XCTAssertFalse(s.allows(path("ws/src/a.txt")))
    }
}
