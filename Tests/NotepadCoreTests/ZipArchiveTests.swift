import Compression
import Foundation
import Testing
@testable import NotepadCore

/// Builds zip files byte by byte so tests can include lying or hostile archives.
enum ZipFixture {
    struct Entry {
        var name: String
        var data: Data
        var method: UInt16 = 0
        /// Overrides the header's uncompressed size (to lie).
        var declaredSize: UInt32?
        /// Overrides the stored body (instead of `data` or its deflated form).
        var body: Data?
    }

    static func deflate(_ data: Data) -> Data {
        guard !data.isEmpty else { return Data() }
        var out = [UInt8](repeating: 0, count: data.count + 1024)
        let n = data.withUnsafeBytes { src in
            compression_encode_buffer(&out, out.count, src.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
        }
        return Data(out[0..<n])
    }

    private static func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    private static func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * UInt32($0))) & 0xFF) } }

    static func build(_ entries: [Entry], truncateCentralDirectory: Bool = false) -> Data {
        var out = [UInt8]()
        var central = [UInt8]()
        for e in entries {
            let name = Array(e.name.utf8)
            let stored = e.body ?? (e.method == 8 ? deflate(e.data) : e.data)
            let size = e.declaredSize ?? UInt32(e.data.count)
            let offset = UInt32(out.count)
            out += le32(0x04034b50) + le16(20) + le16(0) + le16(e.method) + le16(0) + le16(0)
            out += le32(0) + le32(UInt32(stored.count)) + le32(size) + le16(UInt16(name.count)) + le16(0) + name + Array(stored)
            central += le32(0x02014b50) + le16(20) + le16(20) + le16(0) + le16(e.method) + le16(0) + le16(0)
            central += le32(0) + le32(UInt32(stored.count)) + le32(size) + le16(UInt16(name.count))
            central += le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(offset) + name
        }
        let cdOffset = UInt32(out.count)
        if truncateCentralDirectory { central = Array(central.prefix(central.count / 2)) }
        out += central
        out += le32(0x06054b50) + le16(0) + le16(0) + le16(UInt16(entries.count)) + le16(UInt16(entries.count))
        out += le32(UInt32(central.count)) + le32(cdOffset) + le16(0)
        return Data(out)
    }
}

@Suite struct ZipArchiveTests {
    private let hello = Data("hello hello hello hello".utf8)

    @Test func readsStoredEntry() throws {
        let zip = try ZipArchive(data: ZipFixture.build([.init(name: "a.txt", data: hello)]))
        #expect(zip.entryNames == ["a.txt"])
        #expect(try zip.contents(of: "a.txt") == hello)
    }

    @Test func readsDeflatedEntry() throws {
        let zip = try ZipArchive(data: ZipFixture.build([.init(name: "d.txt", data: hello, method: 8)]))
        #expect(try zip.contents(of: "d.txt") == hello)
    }

    @Test func readsEmptyEntry() throws {
        let zip = try ZipArchive(data: ZipFixture.build([.init(name: "e.txt", data: Data())]))
        #expect(try zip.contents(of: "e.txt").isEmpty)
    }

    @Test func readsArchiveMadeBySystemZip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let big = Data(String(repeating: "pledit ", count: 5000).utf8)
        try big.write(to: dir.appendingPathComponent("pledit.txt"))
        try hello.write(to: dir.appendingPathComponent("small.txt"))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        p.currentDirectoryURL = dir
        p.arguments = ["-q", "out.zip", "pledit.txt", "small.txt"]
        try p.run(); p.waitUntilExit()
        let zip = try ZipArchive(data: Data(contentsOf: dir.appendingPathComponent("out.zip")))
        #expect(Set(zip.entryNames) == ["pledit.txt", "small.txt"])
        #expect(try zip.contents(of: "pledit.txt") == big)
        #expect(try zip.contents(of: "small.txt") == hello)
    }

    @Test func rejectsNonZip() {
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: Data("not a zip at all, just text".utf8)) }
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: Data()) }
    }

    @Test func rejectsTruncatedCentralDirectory() {
        let data = ZipFixture.build([.init(name: "a.txt", data: hello), .init(name: "b.txt", data: hello)], truncateCentralDirectory: true)
        #expect(throws: ZipError.truncated) { try ZipArchive(data: data) }
    }

    @Test func rejectsUnsupportedCompression() throws {
        let zip = try ZipArchive(data: ZipFixture.build([.init(name: "x", data: hello, method: 12)]))
        #expect(throws: ZipError.unsupportedCompression) { try zip.contents(of: "x") }
    }

    @Test func rejectsEntryOverLimit() {
        let data = ZipFixture.build([.init(name: "big", data: hello, declaredSize: 9 * 1024 * 1024)])
        #expect(throws: ZipError.tooLarge) { try ZipArchive(data: data) }
    }

    @Test func rejectsTotalOverLimit() {
        let entries = (0..<5).map { ZipFixture.Entry(name: "f\($0)", data: hello, declaredSize: 7 * 1024 * 1024) }
        #expect(throws: ZipError.tooLarge) { try ZipArchive(data: ZipFixture.build(entries)) }
    }

    @Test func rejectsMoreEntriesThanLimit() {
        let entries = (0..<257).map { ZipFixture.Entry(name: "f\($0)", data: Data()) }
        #expect(throws: ZipError.tooManyEntries) { try ZipArchive(data: ZipFixture.build(entries)) }
    }

    @Test func rejectsZip64Marker() {
        let data = ZipFixture.build([.init(name: "z", data: hello, declaredSize: 0xFFFFFFFF)])
        #expect(throws: ZipError.self) { try ZipArchive(data: data) }
    }

    @Test func lyingUncompressedSizeIsCorrupt() throws {
        let twenty = Data(repeating: 0x41, count: 20)
        let zip = try ZipArchive(data: ZipFixture.build([.init(name: "l", data: twenty, method: 8, declaredSize: 10)]))
        #expect(throws: ZipError.corruptEntry) { try zip.contents(of: "l") }
    }

    @Test func missingEntryIsCorrupt() throws {
        let zip = try ZipArchive(data: ZipFixture.build([.init(name: "a", data: hello)]))
        #expect(throws: ZipError.corruptEntry) { try zip.contents(of: "nope") }
    }

    @Test func traversalNameIsJustAName() throws {
        let zip = try ZipArchive(data: ZipFixture.build([.init(name: "../../evil.txt", data: hello)]))
        #expect(zip.entryNames == ["../../evil.txt"])
        #expect(try zip.contents(of: "../../evil.txt") == hello)
        #expect(!FileManager.default.fileExists(atPath: "/evil.txt"))
    }
}
