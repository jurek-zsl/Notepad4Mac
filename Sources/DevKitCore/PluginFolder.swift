import Foundation
import NotepadCore

/// The files of a plugin or theme as they are on disk. Hidden files are left out, as the app does.
public struct PluginFolder {
    public let files: [String: Data]
    /// Links, which a plugin may not use.
    public let links: [String]

    public init(_ folder: URL) throws {
        // Names relative to the folder: absolute paths come back in another form for folders like /tmp.
        guard let walker = FileManager.default.enumerator(atPath: folder.path) else { throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path]) }
        var files: [String: Data] = [:], links: [String] = [], total = 0
        for case let name as String in walker {
            let type = walker.fileAttributes?[.type] as? FileAttributeType
            if name.split(separator: "/").last?.hasPrefix(".") == true { if type == .typeDirectory { walker.skipDescendants() }; continue }
            if type == .typeSymbolicLink { links.append(name); continue }
            guard type == .typeRegular else { continue }
            total += walker.fileAttributes?[.size] as? Int ?? 0
            // Past the limits there is no point in reading on: the checks say what is wrong with what is here.
            files[name] = total <= PluginPackage.maxTotalBytes ? try Data(contentsOf: folder.appendingPathComponent(name)) : Data()
            if files.count > PluginPackage.maxFiles { break }
        }
        self.files = files
        self.links = links.sorted()
        isTooLarge = total > PluginPackage.maxTotalBytes
    }

    public let isTooLarge: Bool
}

public enum PluginPacker {
    /// The `.n4mplugin` of a plugin's files, read back with the app's own loader. Check for errors first.
    public static func pack(_ files: [String: Data]) throws -> Data {
        let data = try ZipWriter.archive(files.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
        guard (try? PluginPackage(zip: data))?.files == files else { throw PackError.unreadable }
        return data
    }
}
