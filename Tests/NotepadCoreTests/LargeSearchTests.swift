import Foundation
import Testing
@testable import NotepadCore

@Suite struct LargeSearchTests {
    let scratch = Scratch()

    private func search(_ query: String, _ text: LargeText, matchCase: Bool = false, chunk: Int = LargeSearch.chunkSize) -> LargeSearch? {
        LargeSearch(query: query, matchCase: matchCase, format: text.format, chunkSize: chunk)
    }

    /// The same text cut into pieces of 7 bytes, alternately from the file and from added bytes.
    private func shredded(_ string: String) throws -> LargeText {
        var text = try LargeText.make(string, in: scratch)
        let bytes = Array(string.utf8)
        for at in stride(from: 0, to: bytes.count - 7, by: 14) { _ = try text.replace(at..<(at + 7), with: Array(bytes[at..<(at + 7)])) }
        #expect(text.pieces.count >= bytes.count / 14)
        return text
    }

    @Test func agreesWithFindEngine() throws {
        var rng = SeededRandom(11)
        for round in 0..<60 {
            let alphabet: [Character] = round % 3 == 0 ? ["a", "A"] : ["a", "b", "A", "B", " ", "\n"]
            let string = String((0..<Int.random(in: 1...400, using: &rng)).map { _ in alphabet.randomElement(using: &rng)! })
            let text = round % 2 == 0 ? try LargeText.make(string, in: scratch) : try shredded(string)
            let query = String((0..<Int.random(in: 1...4, using: &rng)).map { _ in alphabet.filter { $0 != "\n" }.randomElement(using: &rng)! })
            for matchCase in [true, false] {
                let s = try #require(search(query, text, matchCase: matchCase, chunk: 64))
                for backwards in [true, false] {
                    for wrap in [true, false] {
                        let from = Int.random(in: 0...string.utf8.count, using: &rng)
                        let expected = FindEngine.find(query, in: string, from: from, options: FindOptions(matchCase: matchCase, wrapAround: wrap, backwards: backwards))
                        let found = try s.first(in: text, from: from, backwards: backwards, wrap: wrap)
                        #expect(found.map { NSRange(location: $0.lowerBound, length: $0.count) } == expected, "\(query) in \(string) from \(from) back \(backwards) wrap \(wrap)")
                    }
                }
                let all = try s.all(in: text, limit: 1000)
                let expected = FindEngine.replaceAll(query, with: "<x>", in: string, matchCase: matchCase)
                #expect(all.count == expected.count)
                #expect(try text.replacing(all, with: Array("<x>".utf8)).text.string(in: 0..<(string.utf8.count + all.count * (3 - query.utf8.count))) == expected.text)
            }
        }
    }

    @Test func replacingIsOneStepBack() throws {
        let string = String(repeating: "one two\nthree ", count: 500)
        let text = try shredded(string)
        let matches = try #require(search("two\nthree", text)).all(in: text, limit: 1000)
        #expect(matches.count == 500)
        var (replaced, edit) = try text.replacing(matches, with: [33])
        #expect(try replaced.string(in: 0..<replaced.count) == String(repeating: "one ! ", count: 500))
        #expect(replaced.lineCount == 1)
        _ = try replaced.revert(edit)
        #expect(try replaced.string(in: 0..<replaced.count) == string)
        #expect(replaced.lineCount == 501)
        // Replacing with nothing can leave nothing.
        edit = try text.replacing([0..<text.count], with: []).edit
        #expect(edit.insertedLength == 0)
    }

    @Test func foldsLettersOfAnyLength() throws {
        let text = try LargeText.make("Über ÿ ø Ÿ Ⱥ STRASSE É", in: scratch)
        func found(_ q: String, _ matchCase: Bool = false) throws -> String? {
            try search(q, text, matchCase: matchCase)?.first(in: text, from: 0, backwards: false, wrap: false).map { try text.string(in: $0) }
        }
        #expect(try found("über") == "Über")
        #expect(try found("über", true) == nil)
        #expect(try found("ø Ÿ") == "ø Ÿ")
        #expect(try found("Ø ÿ") == "ø Ÿ")              // lower and upper case share no byte positions: C3 BF and C5 B8
        #expect(try found("ⱥ") == "Ⱥ")                  // two bytes in upper case, three in lower
        #expect(try found("straße") == nil)
        #expect(try found("é") == "É")
        let windows = try LargeText.make(Array("CAF".utf8) + [0xC9], in: scratch)
        #expect(try search("café", windows)?.first(in: windows, from: 0, backwards: false, wrap: false) == 0..<4)
        #expect(search("日", windows) == nil)
        #expect(search("", text) == nil)
    }

    @Test func aLineBreakInTheQueryIsTheFiles() throws {
        let text = try LargeText.make("x a\r\nb", in: scratch)
        #expect(try search("a\nb", text)?.first(in: text, from: 0, backwards: false, wrap: false) == 2..<6)
    }

    @Test func checksASelection() throws {
        let text = try LargeText.make("Foo foo food", in: scratch)
        let s = try #require(search("foo", text)), exact = try #require(search("foo", text, matchCase: true))
        #expect(try s.matches(text, 0..<3) && !exact.matches(text, 0..<3) && exact.matches(text, 4..<7))
        #expect(try !s.matches(text, 8..<12) && !s.matches(text, 0..<0))
    }

    @Test func limitsAndCancels() throws {
        let text = try LargeText.make(String(repeating: "ab", count: 1000), in: scratch)
        let s = try #require(search("a", text, chunk: 64))
        #expect(throws: LargeFileError.tooManyMatches(999)) { try s.all(in: text, limit: 999) }
        #expect(try s.all(in: text, limit: 1000).count == 1000)
        #expect(throws: CancellationError.self) { try s.all(in: text, limit: 1000, isCancelled: { true }) }
        #expect(throws: CancellationError.self) { try s.first(in: text, from: 9, backwards: true, wrap: false, isCancelled: { true }) }
    }
}
