import Foundation

/// How far a plugin's file access reaches (`"fileScope"` in plugin.json). `any` is every file the user can open; `workspace` is only
/// the folders the user picked for that plugin (`n4m.workspace.openFolder()`).
public enum FileScope: String, Sendable { case any, workspace }

/// The folders one plugin may touch. A path is judged by where it really is: `..` is followed, symbolic links are resolved (also for
/// a file that does not exist yet, by its closest folder that does), so a link inside a workspace cannot lead out of it.
public struct WorkspaceScope: Equatable, Sendable {
    public private(set) var folders: [URL]

    public init(folders: [URL]) {
        self.folders = []
        folders.forEach { add($0) }
    }

    /// Adds a folder (its real location). The whole disk cannot be a workspace.
    public mutating func add(_ folder: URL) {
        guard let real = Self.resolve(folder.path), real != "/" else { return }
        let url = URL(fileURLWithPath: real, isDirectory: true)
        if !folders.contains(url) { folders.append(url) }
    }

    public mutating func remove(_ folder: URL) {
        guard let real = Self.resolve(folder.path) else { return }
        folders.removeAll { $0.path == real }
    }

    public func allows(_ path: String) -> Bool {
        guard path.hasPrefix("/"), let real = Self.resolve(path) else { return false }
        return folders.contains { real == $0.path || real.hasPrefix($0.path + "/") }
    }

    /// The real path of an absolute path, walking it one piece at a time so `..` after a link goes where the link leads. A link is followed
    /// by hand (Foundation's own resolver rewrites `/var` as `/private/var`); one that leads nowhere is judged by where it would lead, which is
    /// where a write through it would land. Nil for a loop of links.
    static func resolve(_ path: String, depth: Int = 0) -> String? {
        guard depth < 32 else { return nil }
        let fm = FileManager.default
        var current = "/"
        for piece in path.split(separator: "/", omittingEmptySubsequences: true) {
            if piece == "." { continue }
            if piece == ".." { current = (current as NSString).deletingLastPathComponent; if current.isEmpty { current = "/" }; continue }
            let next = (current as NSString).appendingPathComponent(String(piece))
            if let target = try? fm.destinationOfSymbolicLink(atPath: next) {
                let absolute = target.hasPrefix("/") ? target : (current as NSString).appendingPathComponent(target)
                guard let resolved = resolve(absolute, depth: depth + 1) else { return nil }
                current = resolved
            } else {
                current = next
            }
        }
        return current
    }
}
