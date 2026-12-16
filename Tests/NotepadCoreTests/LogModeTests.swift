import Testing
@testable import NotepadCore

@Suite struct LogModeTests {
    @Test func aFileWhoseFirstLineIsDotLogIsALog() {
        #expect(LogMode.stampSuffix(for: ".LOG\nfirst entry\n", stamp: "T") != nil)
        #expect(LogMode.stampSuffix(for: ".LOG", stamp: "T") != nil)
        #expect(LogMode.stampSuffix(for: ".LOG\r\nentry", stamp: "T") != nil)
    }

    @Test func otherFilesAreLeftAlone() {
        #expect(LogMode.stampSuffix(for: "", stamp: "T") == nil)
        #expect(LogMode.stampSuffix(for: "hello", stamp: "T") == nil)
        #expect(LogMode.stampSuffix(for: "\n.LOG\n", stamp: "T") == nil)         // not the first line
        #expect(LogMode.stampSuffix(for: "x\n.LOG\n", stamp: "T") == nil)
        #expect(LogMode.stampSuffix(for: ".LOGGING\n", stamp: "T") == nil)        // a longer word
        #expect(LogMode.stampSuffix(for: ".log\n", stamp: "T") == nil)            // Notepad only knows upper case
        #expect(LogMode.stampSuffix(for: " .LOG\n", stamp: "T") == nil)
    }

    @Test func trailingSpacesOnTheFirstLineAreAllowed() {
        #expect(LogMode.stampSuffix(for: ".LOG  \nentry\n", stamp: "T") != nil)
    }

    @Test func theStampGoesOnItsOwnLineAfterTheText() {
        #expect(LogMode.stampSuffix(for: ".LOG\nentry\n", stamp: "9:41 AM") == "9:41 AM\n")
    }

    @Test func aMissingFinalNewlineIsAdded() {
        #expect(LogMode.stampSuffix(for: ".LOG\nentry", stamp: "9:41 AM") == "\n9:41 AM\n")
        #expect(LogMode.stampSuffix(for: ".LOG", stamp: "9:41 AM") == "\n9:41 AM\n")
    }
}
