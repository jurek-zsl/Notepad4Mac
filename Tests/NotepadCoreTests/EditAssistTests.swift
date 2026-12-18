import XCTest
@testable import NotepadCore

final class EditAssistTests: XCTestCase {
    private func match(_ text: String, caret: Int) -> [Int]? {
        let units = Array(text.utf16)
        return BracketMatcher.match(length: units.count, caret: caret) { units[$0] }.map { [$0.0, $0.1] }
    }

    func testMatchesTheBracketBeforeTheCaret() {
        XCTAssertEqual(match("f(a, b)", caret: 7), [6, 1])   // after the closing paren
        XCTAssertEqual(match("f(a, b)", caret: 2), [1, 6])   // after the opening paren
    }

    func testMatchesTheBracketAfterTheCaretWhenNothingIsBefore() {
        XCTAssertEqual(match("(x)", caret: 0), [0, 2])
    }

    func testNestedBracketsPairUpCorrectly() {
        XCTAssertEqual(match("a[(b)[c]]", caret: 9), [8, 1])
        XCTAssertEqual(match("a[(b)[c]]", caret: 5), [4, 2])   // after the ")" at 4, which closes the "(" at 2
    }

    func testDifferentBracketKindsDoNotMatchEachOther() {
        XCTAssertNil(match("(]", caret: 1))
        XCTAssertNil(match("(x", caret: 1))
    }

    func testNoBracketNearTheCaretMeansNoMatch() {
        XCTAssertNil(match("abc", caret: 1))
        XCTAssertNil(match("", caret: 0))
    }

    func testTheScanStopsAtTheLimit() {
        let text = "(" + String(repeating: "x", count: 100) + ")"
        let units = Array(text.utf16)
        XCTAssertNil(BracketMatcher.match(length: units.count, caret: 1, limit: 50) { units[$0] })
        XCTAssertNotNil(BracketMatcher.match(length: units.count, caret: 1, limit: 500) { units[$0] })
    }

    func testEmojiBetweenBracketsKeepsUTF16Offsets() {
        XCTAssertEqual(match("(😀)", caret: 1), [0, 3])
    }

    // MARK: new line

    func testNewLineKeepsTheIndentOfTheCurrentLine() {
        let r = AutoEdit.newline(linePrefix: "    let a = 1", before: "1", after: nil, unit: "    ")
        XCTAssertEqual(r.text, "\n    ")
        XCTAssertEqual(r.caretFromEnd, 0)
    }

    func testNewLineAfterAnOpenerAddsOneLevel() {
        let r = AutoEdit.newline(linePrefix: "  if x {", before: "{", after: nil, unit: "  ")
        XCTAssertEqual(r.text, "\n    ")
    }

    func testNewLineBetweenAPairOpensABlock() {
        let r = AutoEdit.newline(linePrefix: "  f(", before: "(", after: ")", unit: "  ")
        XCTAssertEqual(r.text, "\n    \n  ")
        XCTAssertEqual(r.caretFromEnd, 3, "the caret ends on the middle line")
    }

    func testTabsAreKept() {
        let r = AutoEdit.newline(linePrefix: "\t\tx", before: "x", after: nil, unit: "\t")
        XCTAssertEqual(r.text, "\n\t\t")
    }

    func testIndentUnitFollowsTheLineWhenItUsesTabs() {
        XCTAssertEqual(AutoEdit.indentUnit(forLine: "\tfoo"), "\t")
        XCTAssertEqual(AutoEdit.indentUnit(forLine: "  foo"), "    ")
        XCTAssertEqual(AutoEdit.indentUnit(forLine: "foo"), "    ")
    }

    // MARK: typing a bracket or quote

    func testOpenerInsertsItsPairBeforeNothingOrSpace() {
        XCTAssertEqual(AutoEdit.typed("(", before: nil, after: nil), .insertPair("()"))
        XCTAssertEqual(AutoEdit.typed("{", before: "x", after: " "), .insertPair("{}"))
        XCTAssertEqual(AutoEdit.typed("[", before: " ", after: ")"), .insertPair("[]"))
    }

    func testOpenerBeforeAWordIsLeftAlone() {
        XCTAssertEqual(AutoEdit.typed("(", before: nil, after: "x"), .nothing)
    }

    func testTypingTheCloserThatIsAlreadyThereSkipsIt() {
        XCTAssertEqual(AutoEdit.typed(")", before: "x", after: ")"), .skipOver)
        XCTAssertEqual(AutoEdit.typed("\"", before: "x", after: "\""), .skipOver)
        XCTAssertEqual(AutoEdit.typed(")", before: "x", after: "y"), .nothing)
    }

    func testQuotesPairOnlyAwayFromWords() {
        XCTAssertEqual(AutoEdit.typed("\"", before: " ", after: nil), .insertPair("\"\""))
        XCTAssertEqual(AutoEdit.typed("'", before: "n", after: nil), .nothing, "an apostrophe after a letter is not a quote")
        XCTAssertEqual(AutoEdit.typed("\"", before: nil, after: "a"), .nothing)
    }

    func testBackspaceBetweenAPairRemovesBoth() {
        XCTAssertTrue(AutoEdit.deletesPair(before: "(", after: ")"))
        XCTAssertTrue(AutoEdit.deletesPair(before: "\"", after: "\""))
        XCTAssertFalse(AutoEdit.deletesPair(before: "(", after: "]"))
        XCTAssertFalse(AutoEdit.deletesPair(before: nil, after: ")"))
    }
}
