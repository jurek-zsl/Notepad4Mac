import Testing
@testable import NotepadCore

@Suite struct ListContinuationTests {
    private func press(_ line: String, caret: Int? = nil) -> ListContinuation.Action {
        ListContinuation.newline(line: line, caret: caret ?? line.utf16.count)
    }

    @Test func dashAndStarItemsContinueWithTheSameMarker() {
        #expect(press("- milk") == .insert("\n- "))
        #expect(press("* eggs") == .insert("\n* "))
    }

    @Test func numberedItemsCountUp() {
        #expect(press("1. first") == .insert("\n2. "))
        #expect(press("9. ninth") == .insert("\n10. "))
        #expect(press("99. big") == .insert("\n100. "))
    }

    @Test func indentationAndSpacingAreKept() {
        #expect(press("  - nested") == .insert("\n  - "))
        #expect(press("\t* tabbed") == .insert("\n\t* "))
        #expect(press("-   wide") == .insert("\n-   "))
        #expect(press("    3. deep") == .insert("\n    4. "))
    }

    @Test func anEmptyItemClearsItsMarker() {
        #expect(press("- ") == .clear(length: 2))
        #expect(press("* ") == .clear(length: 2))
        #expect(press("1. ") == .clear(length: 3))
        #expect(press("  - ") == .clear(length: 4))
        #expect(press("-   \t") == .clear(length: 5))
    }

    @Test func enterInTheMiddleOfAnItemSplitsIt() {
        #expect(press("- hello world", caret: 7) == .insert("\n- "))
        #expect(press("2. alpha beta", caret: 8) == .insert("\n3. "))
    }

    @Test func enterInsideTheMarkerOrIndentIsAnOrdinaryNewline() {
        #expect(press("- milk", caret: 0) == .none)
        #expect(press("- milk", caret: 1) == .none)
        #expect(press("  - milk", caret: 1) == .none)
        #expect(press("12. x", caret: 2) == .none)
    }

    @Test func linesThatAreNotListItemsAreLeftAlone() {
        for line in ["", "plain text", "-no space", "*bold*", "---", "***", "1.5 is a number", "1) one", "a. letter", "-", "x - y"] {
            #expect(press(line) == .none, "\(line)")
        }
    }

    @Test func aHugeNumberIsNotContinued() {
        #expect(press("1234567890. x") == .none)
    }

    @Test func textBetweenCaretAndMarkerOnlyWhitespaceCountsAsEmptyAtLineEnd() {
        #expect(press("- ", caret: 2) == .clear(length: 2))
        #expect(press("- ", caret: 1) == .none)
    }

    @Test func nonBMPTextDoesNotConfuseOffsets() {
        let line = "- 🙂 smile"
        #expect(press(line) == .insert("\n- "))
        #expect(press(line, caret: 4) == .insert("\n- "))   // between the emoji's two UTF-16 units is still after the marker
    }
}
