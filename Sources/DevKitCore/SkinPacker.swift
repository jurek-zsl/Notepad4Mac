import Foundation
import NotepadCore

public struct PackedSkin: Sendable {
    public let data: Data
    public let included: [String]
    /// Files of the folder that a skin does not use.
    public let leftOut: [String]
}

public enum PackError: Error, Equatable {
    case problems([Problem]), badName(String)
    /// The finished package did not read back as the same skin.
    case unreadable
}

public enum SkinPacker {
    /// Packs a skin's files into an `.npsz` and reads the result back with the app's own loader. Throws the errors if there are any.
    public static func pack(files: [String: Data], oversized: [String: Int] = [:], unused: [String] = [], skipped: [String] = []) throws -> PackedSkin {
        let context = SkinCheckContext(base: .light, art: [:], isFontInstalled: { _ in true })
        let errors = SkinChecks.check(files: files, oversized: oversized, context: context).filter { $0.severity == .error }
        guard errors.isEmpty else { throw PackError.problems(errors) }

        let (used, rest) = SkinCatalog.usedFiles(among: files.keys)
        let names = used.values.sorted()
        let data = try ZipWriter.archive(names.map { ($0, files[$0]!) })
        guard let archive = try? ZipArchive(data: data), (try? SkinPackage(archiveData: data, format: .npsz)) != nil,
              names.allSatisfy({ (try? archive.contents(of: $0)) == files[$0] }) else { throw PackError.unreadable }
        return PackedSkin(data: data, included: names, leftOut: (rest + unused + skipped).sorted())
    }

    /// The files of an `.npsz`, under the names the app knows. Whatever else is inside is dropped, so a name from the package never becomes a path.
    public static func unpack(_ data: Data) throws -> [String: Data] {
        let archive = try ZipArchive(data: data), index = SkinFileIndex(names: archive.entryNames)
        var files: [String: Data] = [:]
        for name in SkinPackage.knownFileNames { if let stored = index[name] { files[name] = try archive.contents(of: stored) } }
        guard !files.isEmpty else { throw SkinError.notASkin }
        return files
    }

    /// `My Skin.npsz`, or an error for a name that cannot be a file name or could not be chosen in the app.
    public static func fileName(for name: String) throws -> String {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty, clean.count <= 200, !clean.hasPrefix("."), !clean.contains(where: { $0 == "/" || $0 == ":" || $0.isNewline }) else { throw PackError.badName(name) }
        return "\(clean).\(SkinFormat.npsz.fileExtension)"
    }
}

public enum SkinInstaller {
    /// Puts a packed skin into a skins folder. Throws `CocoaError.fileWriteFileExists` if one with that name is there and may not be replaced.
    public static func install(_ skin: PackedSkin, name: String, into folder: URL, replace: Bool) throws -> URL {
        let url = folder.appendingPathComponent(try SkinPacker.fileName(for: name))
        guard replace || !FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: url]) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try skin.data.write(to: url, options: .atomic)
        return url
    }
}
