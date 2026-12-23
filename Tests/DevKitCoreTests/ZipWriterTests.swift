import Foundation
import NotepadCore
import Testing
@testable import DevKitCore

@Suite struct ZipWriterTests {
    private var samples: [(name: String, data: Data)] {
        [("empty.txt", Data()), ("one.txt", Data([65])), ("random.bin", Data((0..<1_000_000).map { _ in UInt8.random(in: 0...255) })),
         ("same.bin", Data(repeating: 7, count: 1_000_000)), ("é.txt", Data("ü".utf8))]
    }

    @Test func crcOfTheStandardSample() { #expect(ZipWriter.crc32(Data("123456789".utf8)) == 0xCBF43926) }

    @Test func readsBackWithZipArchive() throws {
        let files = samples, zip = try ZipWriter.archive(files), archive = try ZipArchive(data: zip)
        #expect(archive.entryNames == files.map(\.name))
        for file in files { #expect(try archive.contents(of: file.name) == file.data, "\(file.name)") }
        #expect(zip.count < 1_020_000)   // the repetitive one is compressed, the random one stored
        #expect(try ZipArchive(data: ZipWriter.archive([])).entryNames.isEmpty)
    }

    @Test func systemUnzipAccepts() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("devkit-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: url) }
        try ZipWriter.archive(samples).write(to: url)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-tq", url.path]
        unzip.standardOutput = FileHandle.nullDevice
        try unzip.run(); unzip.waitUntilExit()
        #expect(unzip.terminationStatus == 0)
    }

    @Test func sameInputSameBytes() throws {
        let files = samples
        #expect(try ZipWriter.archive(files) == ZipWriter.archive(files))
    }
}
