import Foundation
import NotepadCore

/// A text file of the project. It is read by the app's own rule, UTF-8 or else Latin-1, and keeps its byte order mark and line endings, so
/// writing it back unchanged gives the same bytes.
public struct ProjectText: Equatable, Sendable {
    public enum Encoding: Sendable { case utf8, latin1 }

    public var string: String
    public let encoding: Encoding

    public init(_ string: String, encoding: Encoding = .utf8) {
        self.string = string
        self.encoding = encoding
    }

    public init(data: Data) {
        // Not String(data:encoding:), which drops a byte order mark.
        let text = String(decoding: data, as: UTF8.self)
        if Data(text.utf8) == data {
            self.init(text)
        } else {
            self.init(String(data: data, encoding: .isoLatin1) ?? "", encoding: .latin1)
        }
    }

    public var data: Data {
        // Latin-1 bytes that would be read back as something else are written as UTF-8, and so is text Latin-1 has no letters for.
        if encoding == .latin1, let data = string.data(using: .isoLatin1), ProjectText(data: data).string == string { return data }
        return Data(string.utf8)
    }
}

/// What another program did to the project folder.
public enum ExternalChange: Equatable, Sendable {
    case reloaded(String), removed(String)
    /// The file changed on disk and has unsaved text here; `resolve` settles it.
    case conflict(String)
    case folderMissing
}

/// The open skin: a folder on disk, held in memory. `files` is what the preview shows, unsaved text included.
public final class SkinProject {
    public enum SaveError: Error, Equatable {
        case changedOutside(String), notAFile(String), folderMissing, folderNotEmpty
    }

    public private(set) var folder: URL
    public var name: String { folder.lastPathComponent }
    /// The files a skin uses that are too big to load, with their size.
    public private(set) var oversized: [String: Int] = [:]
    /// Files a skin has no use for. They are never read.
    public private(set) var unused: [String] = []
    /// Folders and links, which are left alone.
    public private(set) var skipped: [String] = []

    private var saved: [String: Data] = [:]
    private var edited: [String: ProjectText] = [:]
    private var outside: [String: Data] = [:]   // what is on disk for a file with a conflict
    private var watchers: [String: FileChangeWatcher] = [:]
    private var missing: Set<String> = []
    private var otherFiles: [String: Bool] = [:]   // names a skin does not use, and whether they are files
    /// Seen by `refresh` or when saving. Nothing of the project is on disk then.
    public private(set) var folderIsMissing = false

    public init(folder: URL) throws {
        self.folder = folder
        for (name, stamp) in try scan() {
            watchers[name] = FileChangeWatcher(initial: stamp)
            try load(name, stamp)
        }
    }

    public var files: [String: Data] { saved.merging(edited.mapValues(\.data)) { $1 } }
    public var unsaved: Set<String> { Set(edited.keys) }
    /// Whether closing the project now would lose something.
    public var needsSaving: Bool { folderIsMissing || !edited.isEmpty }

    // MARK: text

    public func text(of name: String) -> ProjectText? { edited[name] ?? saved[name].map(ProjectText.init(data:)) }

    public func setText(_ string: String, of name: String) {
        let text = ProjectText(string, encoding: text(of: name)?.encoding ?? .utf8)
        edited[name] = text.data == saved[name] ? nil : text
    }

    /// The file's name as it is on disk (`Notepad.TXT`), or the usual one if there is no such file yet.
    public func fileName(for file: SkinTextFile) -> String { SkinFileIndex(names: files.keys.sorted())[file.rawValue] ?? file.rawValue }

    /// The skin's text files as they are now.
    public var texts: [SkinTextFile: String] {
        Dictionary(uniqueKeysWithValues: SkinTextFile.allCases.compactMap { file in text(of: fileName(for: file)).map { (file, $0.string) } })
    }

    // MARK: saving

    public func save(_ name: String) throws {
        guard let text = edited[name] else { return }
        try write(text.data, to: name)
        edited[name] = nil
    }

    public func saveAll() throws { for name in edited.keys.sorted() { try save(name) } }

    /// Adds or replaces a file, such as a picture chosen from somewhere else.
    public func addFile(_ data: Data, named name: String) throws {
        try write(data, to: name)
        edited[name] = nil
    }

    private func write(_ data: Data, to name: String) throws {
        guard isFolder(folder) else { folderIsMissing = true; throw SaveError.folderMissing }
        let url = folder.appendingPathComponent(name)
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
            guard attributes[.type] as? FileAttributeType == .typeRegular else { throw SaveError.notAFile(name) }
            // Another program may have saved it since the last look.
            if oversized[name] == nil, let current = try? Data(contentsOf: url), current != saved[name] || outside[name] != nil, current != data {
                outside[name] = current
                throw SaveError.changedOutside(name)
            }
        }
        try data.write(to: url, options: .atomic)
        saved[name] = data
        oversized[name] = nil
        outside[name] = nil
        missing.remove(name)
        watchers[name] = FileChangeWatcher(initial: FileStamp(url: url))
    }

    /// Writes the whole project to another, empty folder and goes on there.
    public func move(to destination: URL) throws {
        let all = files
        try SkinTemplates.create(all, in: destination)
        folder = destination
        saved = all
        edited = [:]; outside = [:]; missing = []; oversized = [:]; unused = []; skipped = []; otherFiles = [:]
        folderIsMissing = false
        watchers = all.keys.reduce(into: [:]) { $0[$1] = FileChangeWatcher(initial: FileStamp(url: destination.appendingPathComponent($1))) }
    }

    // MARK: changes made by other programs

    /// Looks at the folder again; call it every now and then. A change counts once two looks in a row see the same, so a file that is still being
    /// written is not read.
    public func refresh() -> [ExternalChange] {
        guard let found = try? scan() else {
            defer { folderIsMissing = true }
            return folderIsMissing ? [] : [.folderMissing]
        }
        folderIsMissing = false
        var changes: [ExternalChange] = []
        for (name, stamp) in found.sorted(by: { $0.key < $1.key }) {
            missing.remove(name)
            guard watchers[name, default: FileChangeWatcher(initial: nil)].observe(stamp) else { continue }
            let old = saved[name]
            if stamp.size <= ZipLimits().maxEntryBytes, let mine = edited[name] {
                guard let theirs = try? Data(contentsOf: folder.appendingPathComponent(name)), theirs != old else { continue }
                if theirs == mine.data { saved[name] = theirs; edited[name] = nil } else { outside[name] = theirs; changes.append(.conflict(name)) }
                continue
            }
            let wasOversized = oversized[name]
            guard (try? load(name, stamp)) != nil else { continue }
            if saved[name] != old || oversized[name] != wasOversized { changes.append(.reloaded(name)) }
        }
        for name in Set(saved.keys).union(oversized.keys).subtracting(found.keys).sorted() {
            // Programs that save by replacing a file can leave it missing for a moment.
            guard !missing.insert(name).inserted else { continue }
            missing.remove(name)
            watchers[name] = nil; saved[name] = nil; oversized[name] = nil; outside[name] = nil
            if edited[name] == nil { changes.append(.removed(name)) }
        }
        return changes
    }

    /// The file on disk is newer than the text here, which `resolve` settles.
    public func markChangedOutside(_ name: String) { outside[name] = saved[name] }

    /// Settles a conflict: keep the text here (still unsaved), or take what the other program wrote.
    public func resolve(_ name: String, keepMine: Bool) {
        guard let theirs = outside.removeValue(forKey: name) else { return }
        saved[name] = theirs
        if !keepMine { edited[name] = nil }
    }

    // MARK: reading

    private func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// The files a skin uses, right inside the folder. Also notes which others are there.
    private func scan() throws -> [String: FileStamp] {
        var found: [String: FileStamp] = [:], unused: [String] = [], skipped: [String] = [], others: [String: Bool] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where !name.hasPrefix(".") {
            let isKnown = SkinCatalog.fileNames.contains(name.lowercased())
            // A big folder can hold thousands of these, and this runs all the time: only new ones are looked at.
            if !isKnown, let isFile = otherFiles[name] { others[name] = isFile; if isFile { unused.append(name) } else { skipped.append(name) }; continue }
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path) else { continue }
            let isFile = attributes[.type] as? FileAttributeType == .typeRegular
            if !isKnown { others[name] = isFile }
            guard isFile else { skipped.append(name); continue }
            guard isKnown, let modified = attributes[.modificationDate] as? Date, let size = attributes[.size] as? Int else { unused.append(name); continue }
            found[name] = FileStamp(modified: modified, size: size)
        }
        otherFiles = others
        self.unused = unused.sorted()
        self.skipped = skipped.sorted()
        return found
    }

    private func load(_ name: String, _ stamp: FileStamp) throws {
        if stamp.size > ZipLimits().maxEntryBytes {
            oversized[name] = stamp.size
            saved[name] = nil
        } else {
            saved[name] = try Data(contentsOf: folder.appendingPathComponent(name))
            oversized[name] = nil
        }
    }
}
