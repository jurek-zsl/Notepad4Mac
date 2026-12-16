import Foundation
import Testing
@testable import NotepadCore

@Suite struct FindEngineTests {
    @Test func emptyQueryFindsNothing() {
        #expect(FindEngine.find("", in: "abc", from: 0, options: FindOptions()) == nil)
    }

    @Test func forwardIsCaseInsensitiveByDefault() {
        let r = FindEngine.find("abc", in: "Abc abc", from: 1, options: FindOptions())
        #expect(r == NSRange(location: 4, length: 3))
    }

    @Test func matchCaseRespected() {
        let r = FindEngine.find("abc", in: "Abc abc", from: 0, options: FindOptions(matchCase: true))
        #expect(r == NSRange(location: 4, length: 3))
        #expect(FindEngine.find("ABC", in: "Abc abc", from: 0, options: FindOptions(matchCase: true)) == nil)
    }

    @Test func wrapAroundFindsEarlierMatch() {
        #expect(FindEngine.find("abc", in: "abc xyz", from: 3, options: FindOptions()) == nil)
        let r = FindEngine.find("abc", in: "abc xyz", from: 3, options: FindOptions(wrapAround: true))
        #expect(r == NSRange(location: 0, length: 3))
    }

    @Test func backwardsFindsPrevious() {
        let opts = FindOptions(backwards: true)
        #expect(FindEngine.find("abc", in: "abc abc", from: 7, options: opts) == NSRange(location: 4, length: 3))
        #expect(FindEngine.find("abc", in: "abc abc", from: 4, options: opts) == NSRange(location: 0, length: 3))
        #expect(FindEngine.find("abc", in: "abc abc", from: 0, options: opts) == nil)
        let wrap = FindOptions(wrapAround: true, backwards: true)
        #expect(FindEngine.find("abc", in: "abc abc", from: 0, options: wrap) == NSRange(location: 4, length: 3))
    }

    @Test func emojiOffsetsAreUTF16() {
        let r = FindEngine.find("a", in: "😀 a", from: 0, options: FindOptions())
        #expect(r == NSRange(location: 3, length: 1))
    }

    @Test func replaceAllCountsAndReplaces() {
        let r = FindEngine.replaceAll("a", with: "x", in: "a b A", matchCase: false)
        #expect(r.text == "x b x"); #expect(r.count == 2)
        let c = FindEngine.replaceAll("a", with: "x", in: "a b A", matchCase: true)
        #expect(c.text == "x b A"); #expect(c.count == 1)
    }

    @Test func replaceAllWithEmptyQueryChangesNothing() {
        let r = FindEngine.replaceAll("", with: "x", in: "abc", matchCase: false)
        #expect(r.text == "abc"); #expect(r.count == 0)
    }

    @Test func lineColumnAtStartMiddleEnd() {
        #expect(FindEngine.lineColumn(in: "ab\ncd", utf16Offset: 0) == (1, 1))
        #expect(FindEngine.lineColumn(in: "ab\ncd", utf16Offset: 2) == (1, 3))
        #expect(FindEngine.lineColumn(in: "ab\ncd", utf16Offset: 4) == (2, 2))
        #expect(FindEngine.lineColumn(in: "ab\ncd", utf16Offset: 5) == (2, 3))
    }

    @Test func goToLine() {
        #expect(FindEngine.utf16Offset(ofLine: 1, in: "ab\ncd") == 0)
        #expect(FindEngine.utf16Offset(ofLine: 2, in: "ab\ncd") == 3)
        #expect(FindEngine.utf16Offset(ofLine: 3, in: "ab\ncd") == nil)
        #expect(FindEngine.utf16Offset(ofLine: 0, in: "ab\ncd") == nil)
        #expect(FindEngine.utf16Offset(ofLine: 2, in: "a\n") == 2)
    }
}
