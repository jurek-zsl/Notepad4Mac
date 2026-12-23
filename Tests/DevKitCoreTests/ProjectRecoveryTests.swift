import Foundation
import NotepadCore
import Testing
@testable import DevKitCore

@Suite struct ProjectRecoveryTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("devkit-\(UUID().uuidString)", isDirectory: true)
    private var store: RecoveryStore { RecoveryStore(directory: root.appendingPathComponent("Recovery")) }

    private func project(_ name: String = "Mine") throws -> SkinProject {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        try SkinTemplates.create(SkinTemplates.blank(name: name, author: "Me"), in: folder)
        return try SkinProject(folder: folder)
    }

    @Test func unsavedTextComesBackAfterACrash() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try project()
        first.setText("; é\r\nName=New", of: "notepad.txt")
        ProjectRecovery(store: store).update(first)

        let recovery = ProjectRecovery(store: store)   // the next start
        let left = try #require(recovery.left().first)
        #expect(left.folder.path == first.folder.path && left.texts == ["notepad.txt": "; é\r\nName=New"])
        let second = try SkinProject(folder: left.folder)
        recovery.restore(left, into: second)
        #expect(second.unsaved == ["notepad.txt"] && second.text(of: "notepad.txt")?.string == "; é\r\nName=New")
        recovery.update(second)
        #expect(recovery.left().count == 1 && store.loadAll().count == 1)   // still one copy, not two
        try second.saveAll()
        recovery.update(second)
        #expect(store.loadAll().isEmpty)
    }

    @Test func onlyUnsavedFilesAreCopied() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try project(), recovery = ProjectRecovery(store: store)
        recovery.update(project)
        #expect(!FileManager.default.fileExists(atPath: store.directory.path))
        project.setText("a", of: "notepad.txt"); project.setText("b", of: "pledit.txt")
        recovery.update(project)
        #expect(store.loadAll().count == 2)
        try project.save("pledit.txt")
        recovery.update(project)
        #expect(store.loadAll().map(\.text) == ["a"])
        recovery.update(nil)   // closed, and the user chose Don't Save
        #expect(store.loadAll().isEmpty)
    }

    @Test func copiesOfOtherProjectsAreLeftAlone() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let one = try project("One"), two = try project("Two")
        one.setText("1", of: "notepad.txt")
        ProjectRecovery(store: store).update(one)
        let recovery = ProjectRecovery(store: store)
        two.setText("2", of: "notepad.txt")
        recovery.update(two)
        recovery.update(nil)
        #expect(recovery.left().map(\.folder.lastPathComponent) == ["One"])
        recovery.forget(recovery.left()[0])
        #expect(recovery.left().isEmpty)
    }

    @Test func recentProjectsAreNewestFirstAndAtMostEight() {
        var list: [String] = []
        for i in 0..<10 { list = RecentProjects.adding("/p\(i)", to: list) }
        #expect(list == (2..<10).reversed().map { "/p\($0)" })
        #expect(RecentProjects.adding("/p4", to: list).prefix(3) == ["/p4", "/p9", "/p8"])
    }
}
