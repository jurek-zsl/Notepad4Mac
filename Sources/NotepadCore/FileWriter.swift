import Foundation

public enum FileWriter {
    /// Saves `data` to `url`: follows symlinks (the link stays a link), refuses a read-only file instead of
    /// replacing it, writes atomically so a failed save never leaves a half-written file, and keeps the
    /// original permissions.
    public static func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        let target = url.resolvingSymlinksInPath()
        var permissions: NSNumber?
        if fm.fileExists(atPath: target.path) {
            guard fm.isWritableFile(atPath: target.path) else { throw CocoaError(.fileWriteNoPermission) }
            permissions = try fm.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber
        }
        try data.write(to: target, options: .atomic)
        if let permissions { try? fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path) }
    }
}
