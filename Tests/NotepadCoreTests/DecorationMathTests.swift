import XCTest
@testable import NotepadCore

final class DecorationMathTests: XCTestCase {
    // MARK: RangeMapper.shift(range, edit:, newLength:)

    func testInsertBeforeShiftsTheRange() {
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 2..<2, newLength: 3), 13..<18)
    }

    func testInsertAtTheStartPushesTheRangeAlong() {
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 10..<10, newLength: 4), 14..<19)
    }

    func testInsertInsideGrowsTheRange() {
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 12..<12, newLength: 2), 10..<17)
    }

    func testInsertAtTheEndLeavesTheRange() {
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 15..<15, newLength: 5), 10..<15)
    }

    func testEditAfterLeavesTheRange() {
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 20..<25, newLength: 1), 10..<15)
    }

    func testDeleteBeforeShiftsBack() {
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 2..<5, newLength: 0), 7..<12)
    }

    func testReplaceInsideKeepsTheRangeEnds() {
        XCTAssertEqual(RangeMapper.shift(10..<20, edit: 12..<14, newLength: 5), 10..<23)
    }

    func testDeleteOverlappingTheStartKeepsTheSurvivingTail() {
        // Deleting 8..<12 removes the first two characters of 10..<15; what is left is the old 12..<15, now at 8..<11.
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 8..<12, newLength: 0), 8..<11)
    }

    func testDeleteOverlappingTheEndKeepsTheSurvivingHead() {
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 13..<18, newLength: 0), 10..<13)
    }

    func testReplacingOverlapKeepsTheSurvivorOutsideTheNewText() {
        // 8..<12 replaced by 6 characters: the survivor (old 12..<15) follows the new text.
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 8..<12, newLength: 6), 14..<17)
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 13..<18, newLength: 6), 10..<13)
    }

    func testDeletingTheWholeRangeRemovesIt() {
        XCTAssertNil(RangeMapper.shift(10..<15, edit: 10..<15, newLength: 0))
        XCTAssertNil(RangeMapper.shift(10..<15, edit: 5..<20, newLength: 3))
    }

    func testAnEmptyRangeNeverSurvives() {
        XCTAssertNil(RangeMapper.shift(10..<10, edit: 0..<0, newLength: 1))
    }

    func testAstralCharactersCountAsTwoUnits() {
        let smile = "😀"
        XCTAssertEqual(smile.utf16.count, 2)
        // Typing one emoji before a range moves it by two UTF-16 units, not one.
        XCTAssertEqual(RangeMapper.shift(10..<15, edit: 0..<0, newLength: smile.utf16.count), 12..<17)
        // Deleting that emoji moves it back.
        XCTAssertEqual(RangeMapper.shift(12..<17, edit: 0..<2, newLength: 0), 10..<15)
    }

    func testShiftAllDropsRangesThatDisappear() {
        XCTAssertEqual(RangeMapper.shiftAll([0..<3, 10..<15, 20..<22], edit: 9..<16, newLength: 0), [0..<3, 13..<15])
    }

    // MARK: LineIndex

    func testLinesAreOneBasedAndLFSplits() {
        let index = LineIndex("ab\ncd\n\nef")
        XCTAssertEqual(index.lineCount, 4)
        XCTAssertEqual(index.line(at: 0), 1)
        XCTAssertEqual(index.line(at: 2), 1)   // the newline belongs to the line it ends
        XCTAssertEqual(index.line(at: 3), 2)
        XCTAssertEqual(index.line(at: 6), 3)
        XCTAssertEqual(index.line(at: 9), 4)
        XCTAssertEqual(index.range(ofLine: 2), 3..<5)
        XCTAssertEqual(index.range(ofLine: 4), 7..<9)
        XCTAssertNil(index.range(ofLine: 5))
        XCTAssertNil(index.range(ofLine: 0))
    }

    func testCRLFIsOneLineBreak() {
        let index = LineIndex("ab\r\ncd\r\nef")
        XCTAssertEqual(index.lineCount, 3)
        XCTAssertEqual(index.line(at: 3), 1)   // between \r and \n is still line 1
        XCTAssertEqual(index.line(at: 4), 2)
        XCTAssertEqual(index.range(ofLine: 2), 4..<6)   // without the line break
        XCTAssertEqual(index.range(ofLine: 3), 8..<10)
    }

    func testLoneCRCountsAsABreakToo() {
        XCTAssertEqual(LineIndex("a\rb").lineCount, 2)
    }

    func testEmojiTakeTwoUnitsInLineOffsets() {
        let index = LineIndex("😀😀\nx")
        XCTAssertEqual(index.range(ofLine: 1), 0..<4)
        XCTAssertEqual(index.range(ofLine: 2), 5..<6)
        XCTAssertEqual(index.line(at: 5), 2)
    }

    func testEmptyTextHasOneLine() {
        let index = LineIndex("")
        XCTAssertEqual(index.lineCount, 1)
        XCTAssertEqual(index.range(ofLine: 1), 0..<0)
        XCTAssertEqual(index.line(at: 0), 1)
    }

    func testTrailingNewlineStartsAnEmptyLine() {
        let index = LineIndex("a\n")
        XCTAssertEqual(index.lineCount, 2)
        XCTAssertEqual(index.range(ofLine: 2), 2..<2)
    }

    func testOffsetsPastTheEndClampToTheLastLine() {
        XCTAssertEqual(LineIndex("a\nb").line(at: 99), 2)
    }

    // MARK: change coalescing

    func testChangeBatchMergesAdjacentEditsIntoOneSpan() {
        var batch = ChangeBatch()
        batch.add(start: 5, removed: 0, inserted: 1)    // typed "a" at 5
        batch.add(start: 6, removed: 0, inserted: 1)    // typed "b" at 6
        XCTAssertEqual(batch.take(version: 7), ChangeBatch.Summary(start: 5, removed: 0, inserted: 2, version: 7))
        XCTAssertNil(batch.take(version: 8), "taking empties the batch")
    }

    func testChangeBatchCoversDistantEditsWithOneSpan() {
        var batch = ChangeBatch()
        batch.add(start: 2, removed: 1, inserted: 0)    // deleted one at 2
        batch.add(start: 20, removed: 0, inserted: 3)   // typed three at 20
        // The span covers old 2..<(20 - (-1)) ... it must include both edits.
        let s = batch.take(version: 3)!
        XCTAssertEqual(s.start, 2)
        XCTAssertEqual(s.inserted - s.removed, 2, "net growth is kept")
        XCTAssertGreaterThanOrEqual(s.removed, 19)
    }
}
