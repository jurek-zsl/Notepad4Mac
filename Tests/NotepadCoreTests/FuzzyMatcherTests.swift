import XCTest
@testable import NotepadCore

final class FuzzyMatcherTests: XCTestCase {
    func testSubsequenceMatches() {
        XCTAssertNotNil(FuzzyMatcher.score(query: "mnt", candidate: "main.txt"))
        XCTAssertNotNil(FuzzyMatcher.score(query: "src/m", candidate: "src/main.swift"))
    }

    func testNonSubsequenceIsNil() {
        XCTAssertNil(FuzzyMatcher.score(query: "xyz", candidate: "main.txt"))
        XCTAssertNil(FuzzyMatcher.score(query: "tm", candidate: "mt"))   // order matters
        XCTAssertNil(FuzzyMatcher.score(query: "aa", candidate: "a"))
    }

    func testConsecutiveBeatsScattered() {
        let together = FuzzyMatcher.score(query: "abc", candidate: "abcdef")!
        let apart = FuzzyMatcher.score(query: "abc", candidate: "axbxcx")!
        XCTAssertGreaterThan(together, apart)
    }

    func testWordStartBeatsMiddle() {
        let camel = FuzzyMatcher.score(query: "fm", candidate: "FileManager")!
        let middle = FuzzyMatcher.score(query: "fm", candidate: "chaffxmore")!
        XCTAssertGreaterThan(camel, middle)
        let path = FuzzyMatcher.score(query: "ut", candidate: "src/utils.swift")!
        let inside = FuzzyMatcher.score(query: "ut", candidate: "src/mutable.swift")!
        XCTAssertGreaterThan(path, inside)
    }

    func testCaseInsensitive() {
        XCTAssertNotNil(FuzzyMatcher.score(query: "FILE", candidate: "filemanager"))
        XCTAssertNotNil(FuzzyMatcher.score(query: "file", candidate: "FILEMANAGER"))
    }

    func testEmptyQueryKeepsOrder() {
        let ranked = FuzzyMatcher.rank(query: "", candidates: ["b", "a", "c"])
        XCTAssertEqual(ranked.map(\.index), [0, 1, 2])
        XCTAssertEqual(FuzzyMatcher.score(query: "", candidate: "anything"), 0)
    }

    func testRankSortsBestFirstAndDropsNonMatches() {
        let ranked = FuzzyMatcher.rank(query: "ma", candidates: ["zebra", "main.swift", "Format", "amazing"])
        XCTAssertEqual(ranked.first?.index, 1)
        XCTAssertEqual(Set(ranked.map(\.index)), [1, 2, 3])   // "zebra" has no m before an a
    }

    func testRankReturnsPositionsForHighlight() {
        let ranked = FuzzyMatcher.rank(query: "fm", candidates: ["FileManager"])
        XCTAssertEqual(ranked.first?.positions, [0, 4])
    }

    func testEmojiAndLongInputDoNotCrash() {
        XCTAssertNotNil(FuzzyMatcher.score(query: "a", candidate: "🙂a🙂"))
        XCTAssertNil(FuzzyMatcher.score(query: String(repeating: "a", count: 100), candidate: "a"))
        _ = FuzzyMatcher.score(query: "zz", candidate: String(repeating: "ab", count: 20_000))
    }
}
