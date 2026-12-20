import Darwin
import Foundation

/// Crash recovery for large documents, in the same folder as `RecoveryStore`. A document has up to three files there:
/// `<id>.base`, a copy of the file as it was opened (made before the first edit; locked while the document is open),
/// `<id>.added`, the bytes typed or pasted since, only ever appended to, and
/// `<id>.large`, the list of pieces of those two that make up the text. Only this one says there is something to recover.
public struct LargeRecoveryStore: Sendable {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    private static let magic = Array("N4ML1\n".utf8)

    func base(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).base") }
    func added(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).added") }
    func list(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).large") }

    func makeDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    struct Header: Codable {
        var path: String
        var format: LargeFormat
        var addedCount: Int
        var baseSize: Int
        var savedAt: Date
    }

    func write(id: UUID, header: Header, pieces: [Piece]) throws {
        let json = try JSONEncoder().encode(header)
        var data = Data(Self.magic)
        withUnsafeBytes(of: UInt64(json.count).littleEndian) { data.append(contentsOf: $0) }
        data.append(json)
        var numbers = [Int64]()
        numbers.reserveCapacity(pieces.count * 2)
        for p in pieces { numbers.append(Int64(p.isAdded ? ~p.start : p.start).littleEndian); numbers.append(Int64(p.length).littleEndian) }
        numbers.withUnsafeBytes { data.append(contentsOf: $0) }
        try data.write(to: list(id), options: .atomic)
        chmod(list(id).path, 0o600)
    }

    private func read(_ id: UUID) -> (Header, [Piece])? {
        guard let data = try? Data(contentsOf: list(id)), data.count >= Self.magic.count + 8, data.starts(with: Self.magic) else { return nil }
        let length = data.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: Self.magic.count, as: UInt64.self)) }
        let start = Self.magic.count + 8
        guard length <= data.count - start, case let body = start + Int(length), (data.count - body) % 16 == 0,
              let header = try? JSONDecoder().decode(Header.self, from: data.subdata(in: start..<body)) else { return nil }
        let pieces = data.withUnsafeBytes { p in
            (0..<((data.count - body) / 16)).map { i -> Piece in
                let position = Int(Int64(littleEndian: p.loadUnaligned(fromByteOffset: body + i * 16, as: Int64.self)))
                let length = Int(Int64(littleEndian: p.loadUnaligned(fromByteOffset: body + i * 16 + 8, as: Int64.self)))
                return Piece(isAdded: position < 0, start: position < 0 ? ~position : position, length: length, breaks: nil)
            }
        }
        return (header, pieces)
    }

    private func ids(_ suffix: String) -> [UUID] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter { $0.hasSuffix(suffix) }.compactMap { UUID(uuidString: String($0.dropLast(suffix.count))) }
    }

    /// What a crash left, oldest first. Damaged journals, and documents another running copy of the app has open, are skipped.
    public func loadAll() -> [LargeJournal] {
        ids(".large").compactMap { id -> LargeJournal? in
            guard let (header, pieces) = read(id), let base = try? FileBytes(url: base(id)), base.lock(), base.size == header.baseSize,
                  let added = try? Data(contentsOf: added(id)), added.count >= header.addedCount else { return nil }
            let index = BlockIndex(file: base, breakByte: header.format.breakByte)
            guard let text = LargeText(file: base, index: index, format: header.format, pieces: pieces, added: Array(added.prefix(header.addedCount))) else { return nil }
            return LargeJournal(id: id, path: header.path, savedAt: header.savedAt, text: text)
        }.sorted { $0.savedAt < $1.savedAt }
    }

    func discardJournal(id: UUID) { unlink(list(id).path) }

    /// The list goes first: without it the rest means nothing.
    func remove(id: UUID) { for url in [list(id), added(id), base(id)] { unlink(url.path) } }

    /// Copies a crash left behind without anything to recover. They can be as big as the files they were made from.
    public func removeOrphans() {
        let journals = Set(ids(".large"))
        for id in Set(ids(".base") + ids(".added")).subtracting(journals) {
            if let base = try? FileBytes(url: base(id)), !base.lock() { continue }       // open in another copy of the app
            remove(id: id)
        }
    }
}

/// A large document as a crash left it.
public struct LargeJournal: Sendable {
    public let id: UUID
    public let path: String
    public let savedAt: Date
    let text: LargeText
}

/// Writes one document's journal. Use it from one queue.
public final class LargeJournalWriter: @unchecked Sendable {
    private let store: LargeRecoveryStore
    private let id: UUID
    private var written: Int
    private let lock = NSLock()
    private var epoch = 0
    var currentEpoch: Int { lock.withLock { epoch } }
    /// What was recorded up to now is not wanted any more, also what is still waiting to be written. Can be called from any thread.
    func discard() { lock.withLock { epoch += 1; store.discardJournal(id: id) } }

    init(store: LargeRecoveryStore, id: UUID, written: Int) { self.store = store; self.id = id; self.written = written }

    /// First the added bytes, on the disk for sure, then the list that points at them: a crash in between leaves the older list, which is still true.
    func write(_ text: LargeText, path: String, epoch: Int) throws {
        guard epoch == currentEpoch else { return }
        let fd = open(store.added(id).path, O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw LargeFileError.io(errno) }
        defer { close(fd) }
        if written < text.added.count || written == 0 {
            guard lseek(fd, off_t(written), SEEK_SET) >= 0 else { throw LargeFileError.io(errno) }
            try text.added.withUnsafeBytes { try LargeSaver.write(UnsafeRawBufferPointer(rebasing: $0[written...]), to: fd) }
            guard fsync(fd) == 0 else { throw LargeFileError.io(errno) }
            written = text.added.count
        }
        try lock.withLock {
            guard epoch == self.epoch else { return }
            try store.write(id: id, header: .init(path: path, format: text.format, addedCount: text.added.count, baseSize: text.file.size, savedAt: Date()), pieces: text.pieces)
        }
    }
}
