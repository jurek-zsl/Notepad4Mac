import Foundation
import NotepadCore

/// Keeps copies of a project's unsaved text, so a crash does not lose it.
public final class ProjectRecovery {
    /// Text that was still unsaved when the app stopped, by file name.
    public struct Left {
        public let folder: URL
        public let texts: [String: String]
        fileprivate let ids: [String: UUID]
    }

    private let store: RecoveryStore
    private var ids: [String: UUID] = [:]      // by path
    private var written: [String: String] = [:]

    public init(store: RecoveryStore) { self.store = store }

    /// Makes the copies match the project: one for each unsaved file, none for a project that was closed (nil).
    public func update(_ project: SkinProject?) {
        var unsaved: [String: ProjectText] = [:]
        if let project { for name in project.unsaved { unsaved[project.folder.appendingPathComponent(name).path] = project.text(of: name) } }
        for (path, text) in unsaved where written[path] != text.string && RecoveryStore.canSnapshot(text.string) {
            let id = ids[path] ?? UUID()
            ids[path] = id
            let format = TextFormat(encoding: .utf8, lineEnding: .lf)   // the project knows the file's own format
            if (try? store.write(RecoverySnapshot(id: id, path: path, text: text.string, format: format, savedAt: Date()))) != nil { written[path] = text.string }
        }
        for (path, id) in ids where unsaved[path] == nil {
            store.remove(id: id)
            ids[path] = nil; written[path] = nil
        }
    }

    /// What earlier runs left behind, newest first.
    public func left() -> [Left] {
        let snapshots = store.loadAll().reversed().compactMap { s in s.path.map { (url: URL(fileURLWithPath: $0), snapshot: s) } }
        var folders: [URL] = []
        for s in snapshots where !folders.contains(s.url.deletingLastPathComponent()) { folders.append(s.url.deletingLastPathComponent()) }
        return folders.map { folder in
            let own = snapshots.filter { $0.url.deletingLastPathComponent() == folder }
            return Left(folder: folder, texts: Dictionary(own.map { ($0.url.lastPathComponent, $0.snapshot.text) }) { a, _ in a },
                        ids: Dictionary(own.map { ($0.url.lastPathComponent, $0.snapshot.id) }) { a, _ in a })
        }
    }

    /// Puts the text back into the opened project, still unsaved.
    public func restore(_ left: Left, into project: SkinProject) {
        for (name, text) in left.texts {
            project.setText(text, of: name)
            ids[project.folder.appendingPathComponent(name).path] = left.ids[name]
        }
    }

    public func forget(_ left: Left) { left.ids.values.forEach(store.remove(id:)) }
}

/// The list on the welcome window.
public enum RecentProjects {
    public static let limit = 8
    public static func adding(_ path: String, to list: [String]) -> [String] { Array(([path] + list.filter { $0 != path }).prefix(limit)) }
}
