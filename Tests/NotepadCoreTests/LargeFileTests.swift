import Foundation
import Testing
@testable import NotepadCore

/// The same numbers on every run, so a failure can be repeated.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A folder that is removed with the test.
final class Scratch {
    let url: URL
    init() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("n4m-large-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    func file(_ bytes: [UInt8], _ name: String = "file.txt") -> URL {
        let f = url.appendingPathComponent(name)
        try! Data(bytes).write(to: f)
        return f
    }
    func file(_ text: String, _ name: String = "file.txt") -> URL { file(Array(text.utf8), name) }
    var listing: [String] { try! FileManager.default.contentsOfDirectory(atPath: url.path).sorted() }
}

@Suite struct LargeFileTests {
    let scratch = Scratch()

    @Test func readsAndThrowsWhenTruncated() throws {
        let url = scratch.file("0123456789")
        let file = try FileBytes(url: url)
        #expect(file.size == 10)
        #expect(try file.read(at: 3, count: 4) == Array("3456".utf8))
        #expect(try file.read(at: 10, count: 0) == [])
        truncate(url.path, 5)
        #expect(throws: LargeFileError.truncated) { try file.read(at: 3, count: 4) }
        #expect(throws: LargeFileError.notRegular) { try FileBytes(url: scratch.url) }
    }

    @Test func detectsFormats() {
        func detect(_ bytes: [UInt8], size: Int? = nil) -> LargeFormat? { LargeFormat.detect(head: bytes, size: size ?? bytes.count) }
        func detect(_ text: String) -> LargeFormat? { detect(Array(text.utf8)) }
        #expect(detect("plain\ntext") == LargeFormat(encoding: .utf8, breakByte: 10, newline: [10], bomLength: 0))
        #expect(detect("") == LargeFormat(encoding: .utf8, breakByte: 10, newline: [10], bomLength: 0))
        #expect(detect("\u{FEFF}é\n") == LargeFormat(encoding: .utf8BOM, breakByte: 10, newline: [10], bomLength: 3))
        #expect(detect(Array("caf".utf8) + [0xE9])?.encoding == .windows1252)
        #expect(detect(Array("caf".utf8) + [0xE9, 0x81])?.encoding == .macRoman)
        #expect(detect(Array("né né ".utf8) + [0xE9])?.encoding == .utf8)          // one bad byte does not turn a UTF-8 file into gibberish
        #expect(detect("a\r\nb\nc")?.newline == [13, 10])
        #expect(detect("a\nb\r\nc")?.newline == [10])
        #expect(detect("a\rb") == LargeFormat(encoding: .utf8, breakByte: 13, newline: [13], bomLength: 0))
        #expect(detect([0xFF, 0xFE, 0x61, 0]) == nil)
        #expect(detect([0xFE, 0xFF, 0, 0x61]) == nil)
        #expect(detect(Array("ab".utf8) + [0xE6, 0x97], size: 100)?.encoding == .utf8)   // a character cut by the end of the sample
        #expect(detect(Array("ab".utf8) + [0xE6, 0x97], size: 4)?.encoding == .windows1252)
    }

    @Test func policyPicksLargeFiles() {
        let short = Array("line\n".utf8)
        func line(_ n: Int) -> [UInt8] { [UInt8](repeating: 97, count: n) + [10] }
        #expect(!LargeFilePolicy.isLarge(size: 15_999_999, head: short))
        #expect(LargeFilePolicy.isLarge(size: 16_000_000, head: short))
        #expect(LargeFilePolicy.isLarge(size: 300_000, head: short + line(200_001)))
        #expect(!LargeFilePolicy.isLarge(size: 300_000, head: short + line(200_000)))
        #expect(LargeFilePolicy.isLarge(size: 100, head: short, threshold: 100))
    }

    private func naiveBreaks(_ b: ArraySlice<UInt8>) -> Int { b.reduce(0) { $0 + ($1 == 10 ? 1 : 0) } }

    @Test(arguments: [1, 65_535, 65_536, 65_537, 5_000_000]) func indexMatchesNaiveCount(size: Int) throws {
        var rng = SeededRandom(UInt64(size))
        let bytes = (0..<size).map { _ in UInt8(truncatingIfNeeded: rng.next()) % 40 }   // a 10 about every 40 bytes
        let index = BlockIndex(file: try FileBytes(url: scratch.file(bytes)), breakByte: 10)
        #expect(index.covered == 0 && !index.isComplete)
        try index.build()
        #expect(index.covered == size && index.isComplete)
        var prefix = [0]
        prefix.reserveCapacity(size + 1)
        for b in bytes { prefix.append(prefix.last! + (b == 10 ? 1 : 0)) }
        for _ in 0..<200 {
            let a = Int.random(in: 0...size, using: &rng), b = Int.random(in: a...size, using: &rng)
            #expect(try index.breaks(in: a..<b) == prefix[b] - prefix[a])
        }
        let total = prefix.last!
        for _ in 0..<200 where total > 0 {
            let n = Int.random(in: 1...total, using: &rng)
            let at = try #require(try index.offset(afterBreak: n))
            #expect(bytes[at - 1] == 10 && prefix[at] == n)
        }
        #expect(try index.offset(afterBreak: total + 1) == nil)
    }

    @Test func indexAnswersOnlyForWhatItCovers() throws {
        let index = BlockIndex(file: try FileBytes(url: scratch.file([UInt8](repeating: 10, count: 400_000))), breakByte: 10)
        #expect(try index.breaks(in: 0..<400_000) == nil)
        #expect(try index.breaks(in: 5..<50) == 45)              // short enough to just look
        #expect(try index.offset(afterBreak: 3) == nil)
        #expect(throws: CancellationError.self) { try index.build(isCancelled: { true }) }
        #expect(!index.isComplete)
    }

    @Test func indexContinuesAfterAppend() throws {
        var rng = SeededRandom(7)
        func random(_ n: Int) -> [UInt8] { (0..<n).map { _ in UInt8(truncatingIfNeeded: rng.next()) % 60 } }
        let first = random(300_001), more = random(200_000)
        let url = scratch.file(first)
        let old = try FileBytes(url: url), oldIndex = BlockIndex(file: old, breakByte: 10)
        try oldIndex.build()
        let handle = try FileHandle(forWritingTo: url)
        handle.seekToEndOfFile(); handle.write(Data(more)); try handle.close()
        let grown = try FileBytes(url: url)
        #expect(grown.isAppended(since: old))
        let continued = BlockIndex(file: grown, breakByte: 10, continuing: oldIndex), fresh = BlockIndex(file: grown, breakByte: 10)
        #expect(continued.covered > 200_000)
        try continued.build(); try fresh.build()
        #expect(try continued.breaks(in: 0..<grown.size) == fresh.breaks(in: 0..<grown.size))
        #expect(continued.utf8 == fresh.utf8)
        try Data(random(600_000)).write(to: url)                  // rewritten, not appended to
        #expect(try !FileBytes(url: url).isAppended(since: old))
    }

    @Test func indexCountsUTF8() throws {
        // A three-byte character across every place the work is divided, and the same with its middle byte damaged.
        for boundary in [65_536, BlockIndex.chunkSize] {
            for shift in 1...2 {
                var bytes = [UInt8](repeating: 97, count: boundary + 1000)
                bytes.replaceSubrange((boundary - shift)..<(boundary - shift + 3), with: [0xE6, 0x97, 0xA5])
                let good = BlockIndex(file: try FileBytes(url: scratch.file(bytes)), breakByte: 10)
                try good.build()
                #expect(good.utf8 == BlockIndex.UTF8Count(valid: 1, invalid: 0))
                bytes[boundary - shift + 1] = 97
                let bad = BlockIndex(file: try FileBytes(url: scratch.file(bytes)), breakByte: 10)
                try bad.build()
                #expect(bad.utf8 == BlockIndex.UTF8Count(valid: 0, invalid: 2))
            }
        }
    }
}
