import Foundation

/// One unsaved document, as written while the user types so a crash or power loss does not lose it.
public struct RecoverySnapshot: Codable, Equatable, Sendable {
    public var id: UUID
    /// The file the document belongs to; nil for an untitled one.
    public var path: String?
    public var text: String
    public var format: TextFormat
    public var savedAt: Date

    public init(id: UUID, path: String?, text: String, format: TextFormat, savedAt: Date) {
        self.id = id
        self.path = path
        self.text = text
        self.format = format
        self.savedAt = savedAt
    }
}

/// A folder of `<id>.json` snapshots. A snapshot exists only while its document has unsaved changes and its window is
/// open; closing, saving or choosing Don't Save removes it, so whatever is found at launch was left by a crash.
public struct RecoveryStore: Sendable {
    public let directory: URL

    /// Larger texts are not snapshotted: writing them on every pause would stall typing.
    public static let maxTextBytes = 32 * 1024 * 1024

    public init(directory: URL) { self.directory = directory }

    public static func canSnapshot(_ text: String) -> Bool { text.utf8.count <= maxTextBytes }

    public func write(_ snapshot: RecoverySnapshot) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = url(for: snapshot.id)
        try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    public func remove(id: UUID) { try? FileManager.default.removeItem(at: url(for: id)) }

    /// Every readable snapshot, oldest first. Damaged files and anything else in the folder are skipped.
    public func loadAll() -> [RecoverySnapshot] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(RecoverySnapshot.self, from: Data(contentsOf: $0)) }
            .sorted { $0.savedAt < $1.savedAt }
    }

    private func url(for id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }
}
