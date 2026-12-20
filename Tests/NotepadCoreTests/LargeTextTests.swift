import Foundation
import Testing
@testable import NotepadCore

extension LargeText {
    /// A document over a file with these bytes; indexed unless told otherwise.
    static func make(_ bytes: [UInt8], in scratch: Scratch, indexed: Bool = true) throws -> LargeText {
        let file = try FileBytes(url: scratch.file(bytes, "\(UUID().uuidString).txt"))
        let format = LargeFormat.detect(head: Array(bytes.prefix(LargeFilePolicy.sampleSize)), size: bytes.count)!
        let index = BlockIndex(file: file, breakByte: format.breakByte)
        if indexed { try index.build() }
        return LargeText(file: file, index: index, format: format)
    }
    static func make(_ text: String, in scratch: Scratch, indexed: Bool = true) throws -> LargeText { try make(Array(text.utf8), in: scratch, indexed: indexed) }
    var all: [UInt8] { get throws { try bytes(in: 0..<count) } }
}

@Suite struct LargeTextTests {
    let scratch = Scratch()

    private func check(_ text: LargeText, _ model: [UInt8], _ rng: inout SeededRandom) throws {
        #expect(try text.all == model)
        let breaks = model.indices.filter { model[$0] == 10 }
        #expect(text.lineCount == breaks.count + 1)
        for _ in 0..<5 {
            let at = Int.random(in: 0...model.count, using: &rng)
            #expect(try text.line(at: at) == breaks.filter { $0 < at }.count + 1)
            let line = Int.random(in: 1...(breaks.count + 1), using: &rng)
            #expect(try text.offset(ofLine: line) == (line == 1 ? 0 : breaks[line - 2] + 1))
        }
        #expect(try text.offset(ofLine: breaks.count + 2) == nil)
    }

    @Test func editsMatchAModel() throws {
        var rng = SeededRandom(42)
        func random(_ n: Int) -> [UInt8] { (0..<n).map { _ in [97, 98, 10, 99][Int(rng.next() % 4)] } }
        let original = random(200_000)
        var text = try LargeText.make(original, in: scratch), model = original
        var inverses: [LargeEdit] = []
        for step in 1...2000 {
            let at = Int.random(in: 0...model.count, using: &rng)
            let removed = at..<min(model.count, at + Int.random(in: 0...(step % 100 == 0 ? 20_000 : 12), using: &rng))
            let added = random(Int.random(in: 0...15, using: &rng))
            let edit = try text.replace(removed, with: added)
            inverses.append(edit)
            model.replaceSubrange(removed, with: added)
            if step % 50 == 0 { try check(text, model, &rng) }
        }
        for edit in inverses.reversed() { _ = try text.revert(edit) }
        try check(text, original, &rng)
    }

    @Test func revertingTwiceIsTheEdit() throws {
        var text = try LargeText.make("one two three", in: scratch)
        let edit = try text.replace(4..<7, with: Array("2".utf8))
        let redo = try text.revert(edit)
        #expect(try text.string(in: 0..<text.count) == "one two three")
        _ = try text.revert(redo)
        #expect(try text.string(in: 0..<text.count) == "one 2 three")
    }

    @Test func deletingEverythingLeavesAnEmptyText() throws {
        var text = try LargeText.make("one\ntwo", in: scratch)
        _ = try text.replace(0..<7, with: [])
        #expect(text.count == 0 && text.lineCount == 1 && text.pieces.isEmpty)
        #expect(try text.line(at: 0) == 1)
        _ = try text.replace(0..<0, with: Array("x".utf8))
        #expect(try text.all == Array("x".utf8))
    }

    @Test func typingExtendsOnePiece() throws {
        var text = try LargeText.make("hello world", in: scratch)
        for i in 0..<1000 { _ = try text.replace((5 + i)..<(5 + i), with: [120]) }
        #expect(text.pieces.count <= 3)
        #expect(text.count == 1011)
    }

    @Test func snapshotIsUnaffectedByLaterEdits() throws {
        var text = try LargeText.make("hello", in: scratch)
        _ = try text.replace(5..<5, with: Array(" a".utf8))
        let snapshot = text
        _ = try text.replace(7..<7, with: Array("b".utf8))
        _ = try text.replace(0..<3, with: [])
        #expect(try snapshot.all == Array("hello a".utf8))
        #expect(try text.all == Array("lo ab".utf8))
        #expect(snapshot.version != text.version)
    }

    @Test func theByteOrderMarkIsNotText() throws {
        let text = try LargeText.make("\u{FEFF}ab\nc", in: scratch)
        #expect(try text.all == Array("ab\nc".utf8))
        #expect(try text.offset(ofLine: 2) == 3)
    }

    @Test func linesAreUnknownUntilIndexed() throws {
        let line = Array("0123456789\n".utf8)
        let bytes = Array(repeating: line, count: 40_000).flatMap { $0 }
        var text = try LargeText.make(bytes, in: scratch, indexed: false)
        #expect(text.lineCount == nil)
        #expect(try text.line(at: 22) == 3)                // near the top it can just look
        #expect(try text.line(at: bytes.count) == nil)
        #expect(try text.offset(ofLine: 30_000) == nil)
        let first = try text.replace(0..<200_000, with: Array("x\ny".utf8))   // cuts the file's one piece while nothing is known about it
        _ = try text.replace(0..<1, with: Array("z".utf8))
        #expect(try text.line(at: text.count) == nil)
        let edited = text
        try text.index.build()
        try text.indexFinished()
        let left = bytes.dropFirst(200_000).filter { $0 == 10 }.count
        #expect(text.lineCount == left + 2)
        #expect(try text.line(at: text.count) == left + 2)
        // Undone after the index finished: the pieces that come back were never counted.
        var undone = edited
        let restored = try undone.replace(0..<3, with: [])
        #expect(restored.removedLength == 3)
        _ = try undone.revert(LargeEdit(offset: 0, removed: first.removed, inserted: []))
        try undone.indexFinished()
        #expect(undone.lineCount == 40_001)
        var late = edited
        try late.indexFinished()
        _ = try late.replace(0..<3, with: [])
        _ = try late.revert(LargeEdit(offset: 0, removed: first.removed, inserted: []))
        #expect(late.lineCount == 40_001)
    }
}
