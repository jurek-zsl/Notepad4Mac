import Foundation

/// What is cheap to learn about a file on each check: when it was last written and how big it is.
public struct FileStamp: Equatable, Sendable {
    public var modified: Date
    public var size: Int

    public init(modified: Date, size: Int) {
        self.modified = modified
        self.size = size
    }

    /// nil if the file does not exist or cannot be read. (Not `URL.resourceValues`: that caches per URL object and would
    /// keep reporting the old size and date after the file is rewritten.)
    public init?(url: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attributes[.modificationDate] as? Date, let size = attributes[.size] as? Int else { return nil }
        self.init(modified: modified, size: size)
    }
}

/// Decides when a file that is polled has really changed. A change is acted on only when the same new stamp is seen on two
/// checks in a row, so a file that is still being written (a half-copied skin) is never read. It says "reload" once per
/// change; a file that disappears is ignored (the current copy stays in use).
public struct FileChangeWatcher: Sendable {
    private var applied: FileStamp?
    private var pending: FileStamp?

    public init(initial: FileStamp?) { applied = initial }

    /// Feed the latest stamp (nil if the file is missing). Returns true when the file should be reloaded now.
    public mutating func observe(_ stamp: FileStamp?) -> Bool {
        guard let stamp else { pending = nil; return false }
        if stamp == applied { pending = nil; return false }
        guard pending == stamp else { pending = stamp; return false }
        applied = stamp
        pending = nil
        return true
    }
}
