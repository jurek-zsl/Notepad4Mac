import Foundation

public enum PluginInstallError: Error, Equatable, Sendable {
    case unsafeName(String)
    case noManifest
    case manifest(ManifestError)
    case exists(String)
    case tooLarge
    case notAnArchive
}

/// A plugin's files held in memory. Plugins are untrusted: nothing here is run, and names from an archive are only
/// dictionary keys until `PluginInstaller` re-checks them before writing.
public struct PluginPackage: Sendable {
    public static let manifestName = "plugin.json"
    public static let maxFiles = 256
    public static let maxTotalBytes = 32 * 1024 * 1024

    public let manifest: PluginManifest
    /// Path inside the plugin (forward slashes, never absolute) to contents. Directories are not listed.
    public let files: [String: Data]

    /// Reads a `.n4mplugin` (a zip of the plugin folder, with or without one enclosing folder).
    public init(zip data: Data) throws {
        let archive: ZipArchive
        do { archive = try ZipArchive(data: data) } catch let e as ZipError {
            throw (e == .tooLarge || e == .tooManyEntries) ? PluginInstallError.tooLarge : PluginInstallError.notAnArchive
        }
        let names = archive.entryNames.filter { !Self.isJunk($0) }
        for name in names where !Self.isSafe(name: name) { throw PluginInstallError.unsafeName(name) }
        let fileNames = names.filter { !$0.hasSuffix("/") }

        var prefix = ""
        if !fileNames.contains(Self.manifestName) {
            let nested = fileNames.filter { $0.hasSuffix("/" + Self.manifestName) && $0.split(separator: "/").count == 2 }
            guard nested.count == 1, let found = nested.first else { throw PluginInstallError.noManifest }
            prefix = String(found.dropLast(Self.manifestName.count))
        }
        var files: [String: Data] = [:]
        for name in fileNames where name.hasPrefix(prefix) {
            do { files[String(name.dropFirst(prefix.count))] = try archive.contents(of: name) } catch { throw PluginInstallError.notAnArchive }
        }
        try self.init(files: files)
    }

    /// Reads a plugin folder. Symbolic links and hidden files are skipped.
    public init(folder: URL) throws {
        let base = folder.standardizedFileURL
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            throw PluginInstallError.noManifest
        }
        var files: [String: Data] = [:]
        var total = 0
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true { walker.skipDescendants(); continue }
            guard values?.isRegularFile == true else { continue }
            let relative = url.standardizedFileURL.pathComponents.dropFirst(base.pathComponents.count).joined(separator: "/")
            guard Self.isSafe(name: relative) else { throw PluginInstallError.unsafeName(relative) }
            total += values?.fileSize ?? 0
            guard files.count < Self.maxFiles, total <= Self.maxTotalBytes else { throw PluginInstallError.tooLarge }
            guard let data = try? Data(contentsOf: url) else { continue }
            files[relative] = data
        }
        try self.init(files: files)
    }

    private init(files: [String: Data]) throws {
        guard let manifestData = files[Self.manifestName] else { throw PluginInstallError.noManifest }
        let manifest: PluginManifest
        do { manifest = try PluginManifest.parse(manifestData) } catch let e as ManifestError { throw PluginInstallError.manifest(e) }
        if let main = manifest.main, files[main] == nil { throw PluginInstallError.manifest(.invalid("main")) }
        self.manifest = manifest
        self.files = files
    }

    /// A name that stays inside the plugin: not empty or too long, no leading `/`, no `..` part, no backslash or NUL.
    /// A trailing `/` (a directory entry) is allowed.
    public static func isSafe(name: String) -> Bool {
        let trimmed = name.hasSuffix("/") ? String(name.dropLast()) : name
        return PluginManifest.isSafeRelativePath(trimmed)
    }

    private static func isJunk(_ name: String) -> Bool {
        if name.hasPrefix("__MACOSX/") { return true }
        let last = name.split(separator: "/").last.map(String.init) ?? name
        return last == ".DS_Store" || last.hasPrefix("._")
    }
}

public enum PluginInstaller {
    /// Unpacks a `.n4mplugin` into `<folder>/<plugin id>` and returns the id. Without `replace`, an installed plugin with the
    /// same id is left alone and `.exists` is thrown.
    @discardableResult
    public static func install(_ zip: Data, into folder: URL, replace: Bool = false) throws -> String {
        let package = try PluginPackage(zip: zip)
        let id = package.manifest.id
        let fm = FileManager.default
        let destination = folder.appendingPathComponent(id, isDirectory: true)
        if fm.fileExists(atPath: destination.path), !replace { throw PluginInstallError.exists(id) }

        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let stage = folder.appendingPathComponent(".install-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: stage) }
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        let stageRoot = stage.standardizedFileURL.path + "/"
        for (name, data) in package.files {
            guard PluginPackage.isSafe(name: name) else { throw PluginInstallError.unsafeName(name) }
            let target = stage.appendingPathComponent(name)
            guard target.standardizedFileURL.path.hasPrefix(stageRoot) else { throw PluginInstallError.unsafeName(name) }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.moveItem(at: stage, to: destination)
        return id
    }
}
