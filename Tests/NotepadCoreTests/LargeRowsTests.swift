import Foundation
import Testing
@testable import NotepadCore

@Suite struct LargeRowsTests {
    let scratch = Scratch()
    private static let grid = RowReader.grid

    /// All rows from the top, checked for everything a row promises.
    private func rows(_ bytes: [UInt8], probe: Bool = true, _ place: SourceLocation = #_sourceLocation) throws -> [Row] {
        let text = try LargeText.make(bytes, in: scratch)
        var reader = RowReader(text)
        var rows = [try reader.row(containing: 0)]
        while let next = try reader.row(after: rows.last!) { rows.append(next) }
        #expect(rows[0].start == 0 && rows[0].startsLine, sourceLocation: place)
        #expect(rows.last!.next == bytes.count && !rows.last!.endsLine, sourceLocation: place)
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(a.next == b.start && a.endsLine == b.startsLine, sourceLocation: place)
            #expect(b.start > a.start, sourceLocation: place)
        }
        for r in rows {
            #expect(r.end - r.start <= 2 * Self.grid && r.start <= r.end && r.end <= r.next, sourceLocation: place)
        }
        guard probe else { return rows }
        // Every offset (or a spread of them, with all near the cuts) is in the row that has it, and going back undoes going on.
        for (i, r) in rows.enumerated() {
            #expect(try reader.row(before: r) == (i == 0 ? nil : rows[i - 1]), sourceLocation: place)
            let last = i == rows.count - 1 ? r.next : r.next - 1
            for at in Set([r.start, r.start + 1, r.start + 2, (r.start + last) / 2, last - 4, last - 3, last - 2, last - 1, last]) where (r.start...max(r.start, last)).contains(at) {
                #expect(try reader.row(containing: at) == r, "offset \(at)", sourceLocation: place)
            }
        }
        return rows
    }

    @Test func rowsOfOrdinaryText() throws {
        #expect(try rows([]).count == 1)
        #expect(try rows(Array("a".utf8)).count == 1)
        #expect(try rows(Array("\n".utf8)).count == 2)
        let lf = try rows(Array("one\n\ntwo".utf8))
        #expect(lf.map(\.start) == [0, 4, 5] && lf.map(\.end) == [3, 4, 8])
        let crlf = try rows(Array("one\r\n\r\ntwo\r\n".utf8))
        #expect(crlf.map(\.start) == [0, 5, 7, 12] && crlf.map(\.end) == [3, 5, 10, 12])
        let cr = try rows(Array("one\r\rtwo".utf8))
        #expect(cr.map(\.start) == [0, 4, 5] && cr.map(\.end) == [3, 4, 8])
    }

    @Test func shortLinesAreNeverCut() throws {
        for length in [100, 1000, Self.grid - 1] {
            let all = try rows(Array(repeating: [UInt8](repeating: 97, count: length) + [10], count: 400_000 / length).flatMap { $0 })
            #expect(!all.contains { !$0.startsLine })
        }
    }

    @Test func longLinesAreCutBetweenCharacters() throws {
        let g = Self.grid
        for shift in 0...4 {
            for character in ["é", "日", "👍"] {
                let one = Array(character.utf8)
                let bytes = [UInt8](repeating: 120, count: shift) + Array(repeating: one, count: 5 * g / one.count).flatMap { $0 } + [10] + Array("end".utf8)
                let all = try rows(bytes)
                #expect(all.count > 4)
                for r in all where r.start < bytes.count { #expect(!UTF8Scan.isContinuation(bytes[r.start])) }
            }
        }
        // Stray continuation bytes only: nothing to move back to.
        _ = try rows([UInt8](repeating: 0x80, count: 3 * g))
    }

    @Test func linesThatEndOnTheGrid() throws {
        let g = Self.grid
        let ends: [[UInt8]] = [[], [10], [13, 10], Array("\nx".utf8), Array("\r\nx".utf8), Array("xy\n".utf8)]
        for length in [g - 2, g - 1, g, g + 1, 2 * g - 2, 2 * g - 1, 2 * g, 2 * g + 1, 3 * g, 4 * g - 1, 4 * g] {
            for end in ends {
                let all = try rows([UInt8](repeating: 97, count: length) + end)
                let lines = end.filter { $0 == 10 }.count + 1
                #expect(all.filter(\.startsLine).count == lines)
                // No row is empty but the one after a final line break.
                for r in all.dropLast() { #expect(r.end > r.start) }
            }
        }
    }

    @Test func randomTexts() throws {
        var rng = SeededRandom(3)
        for _ in 0..<40 {
            var bytes: [UInt8] = []
            while bytes.count < 60_000 {
                let run = [1, 50, 9000, 20_000][Int(rng.next() % 4)]
                let what = [Array("a".utf8), Array("é".utf8), Array("日".utf8), [0xFF], [0x80]][Int(rng.next() % 5)]
                for _ in 0..<(1 + Int(rng.next() % UInt64(run))) { bytes += what }
                bytes += [[10], [13, 10], [13], []][Int(rng.next() % 4)]
            }
            _ = try rows(bytes)
        }
    }

    @Test func rowTextMapsOffsets() {
        let bytes = Array("a\té\u{0}".utf8) + [0xFF, 0x0D] + Array("👍".utf8)
        let shown = RowText(bytes: bytes, encoding: .utf8, style: .display)
        #expect(shown.string == "a   é␀\u{FFFD}␍👍")
        for (byte, display) in [(0, 0), (1, 1), (2, 4), (4, 5), (5, 6), (6, 7), (7, 8), (11, 10)] {
            #expect(shown.display(ofByte: byte) == display)
            #expect(shown.byte(ofDisplay: display) == byte)
        }
        #expect(shown.byte(ofDisplay: 2) == 1)            // inside a tab
        #expect(shown.byte(ofDisplay: 9) == 7)            // between the halves of an emoji
        let raw = RowText(bytes: bytes, encoding: .utf8, style: .raw)
        #expect(raw.string == "a\té\u{0}\u{FFFD}\r👍")
        #expect(RowText(bytes: [0x93, 0xE9, 0x81, 0x94], encoding: .windows1252, style: .display).string == "“é\u{FFFD}”")
        #expect(RowText(bytes: [0x8E], encoding: .macRoman, style: .raw).string == "é")
        #expect(RowText(bytes: [], encoding: .utf8, style: .display).byte(ofDisplay: 0) == 0)
    }

    @Test func caretStepsOverCharacters() throws {
        let string = "e\u{301}👨‍👩‍👧\r\nb"
        var reader = RowReader(try LargeText.make(string, in: scratch))
        var forward = [0]
        while forward.last! < string.utf8.count { forward.append(try reader.position(after: forward.last!)) }
        let family = "e\u{301}".utf8.count + "👨‍👩‍👧".utf8.count
        #expect(forward == [0, 3, family, family + 2, family + 3])
        var back = [string.utf8.count]
        while back.last! > 0 { back.append(try reader.position(before: back.last!)) }
        #expect(back == forward.reversed())
        #expect(try reader.position(after: string.utf8.count) == string.utf8.count)
        #expect(try reader.position(before: 0) == 0)
        #expect(try reader.snapped(family + 1) == family)        // between CR and LF
        #expect(try reader.snapped(1) == 0)                       // inside a character
        // Across a cut, where there is no line break to step over.
        var long = RowReader(try LargeText.make([UInt8](repeating: 97, count: 3 * Self.grid), in: scratch))
        #expect(try long.position(before: Self.grid) == Self.grid - 1)
        #expect(try long.position(after: Self.grid - 1) == Self.grid)
    }

    @Test func wordsAndLines() throws {
        let text = try LargeText.make("let  naïve_x = 42;\r\nnext", in: scratch)
        var reader = RowReader(text)
        func s(_ r: Range<Int>) throws -> String { try text.string(in: r) }
        #expect(try s(0..<reader.wordEnd(after: 0)) == "let")
        #expect(try s(3..<reader.wordEnd(after: 3)) == "  naïve_x")
        #expect(try s(reader.wordStart(before: 14)..<14) == "naïve_x ")
        #expect(try reader.wordStart(before: 0) == 0)
        #expect(try s(reader.wordRange(at: 7)) == "naïve_x")
        #expect(try s(reader.wordRange(at: 3)) == "  ")
        #expect(try s(reader.wordRange(at: 14)) == "=")
        #expect(try s(reader.lineRange(at: 7)) == "let  naïve_x = 42;\n")
        #expect(try s(reader.lineRange(at: text.count)) == "next")
        #expect(try reader.wordEnd(after: text.count) == text.count)
        #expect(try s(19..<reader.wordEnd(after: 19)) == "\nnext")   // over the line break
    }

    @Test func columns() throws {
        var reader = RowReader(try LargeText.make("ab\né👍x", in: scratch))
        #expect(try reader.column(at: 2) == 3 && reader.column(at: 3) == 1 && reader.column(at: 10) == 5)
        #expect(try reader.bytes(of: reader.row(containing: 3)) == Array("é👍x".utf8))
        var long = RowReader(try LargeText.make([UInt8](repeating: 97, count: 1_100_000), in: scratch))
        #expect(try long.column(at: 50_000) == 50_001)
        #expect(try long.column(at: 1_099_000) == nil)
    }

    @Test func encodesForTheFile() throws {
        let crlf = try LargeText.make("a\r\nb", in: scratch)
        #expect(crlf.encode("é\nx\r\ny\rz") == Array("é\r\nx\r\ny\r\nz".utf8))
        let windows = try LargeText.make(Array("caf".utf8) + [0xE9, 10], in: scratch)
        #expect(windows.encode("é€") == [0xE9, 0x80])
        #expect(windows.encode("日") == nil)
        #expect(try windows.string(in: 0..<5) == "café\n")
    }

    /// What an input method sees: UTF-16 positions in the caret's row.
    @Test func inputWindowSpeaksUTF16() throws {
        let text = try LargeText.make("first\nかな👍x\nlast", in: scratch)
        var reader = RowReader(text)
        let window = InputWindow(row: try reader.row(containing: 12), text: text)!
        #expect(window.string == "かな👍x")
        #expect(window.range(ofBytes: 6..<12) == NSRange(location: 0, length: 2))
        #expect(window.range(ofBytes: 12..<16) == NSRange(location: 2, length: 2))
        #expect(window.bytes(of: NSRange(location: 1, length: 3)) == 9..<16)
        #expect(window.bytes(of: NSRange(location: 4, length: 99)) == 16..<17)      // clipped
        #expect(window.bytes(of: NSRange(location: NSNotFound, length: 0)) == nil)
        #expect(window.range(ofBytes: 0..<99) == NSRange(location: 0, length: 5))
    }
}
