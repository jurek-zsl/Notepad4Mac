import Foundation
import Testing
@testable import NotepadCore

@Suite struct WordCountTests {
    @Test func emptyAndBlankTextsHaveNoWords() {
        #expect(WordCount.count("") == 0)
        #expect(WordCount.count(" \n\t  \n") == 0)
    }

    @Test func wordsAreRunsOfNonWhitespace() {
        #expect(WordCount.count("one") == 1)
        #expect(WordCount.count("one two  three\nfour\tfive") == 5)
        #expect(WordCount.count("  leading and trailing  ") == 3)
        #expect(WordCount.count("well-known don't 3.14 a/b") == 4)
    }

    @Test func bulletsDashesAndLonePunctuationAreNotWords() {
        #expect(WordCount.count("- milk\n* eggs\n— a dash – and • a bullet") == 7)
        #expect(WordCount.count("... -- ** ??") == 0)
        #expect(WordCount.count("1. one\n2. two") == 4)   // a number counts: it has a digit
        #expect(WordCount.count("(hello) [world] \"quoted\"") == 3)
    }

    @Test func lineBreaksOfEveryKindSeparateWords() {
        #expect(WordCount.count("a\r\nb\rc\u{2028}d\u{2029}e") == 5)
    }

    @Test func unicodeSpacesSeparateWords() {
        #expect(WordCount.count("a\u{00A0}b\u{2003}c\u{3000}d") == 4)
    }

    @Test func emojiAndAccentsCountAsPartsOfWords() {
        #expect(WordCount.count("café 🙂 日本語") == 3)
    }

    @Test func countsAUTF16Slice() {
        let text = "alpha beta gamma delta"
        #expect(WordCount.count(text.utf16.dropFirst(6).prefix(10)) == 2)   // "beta gamma"
    }

    @Test func formatsWithThousandsSeparatorsAndSingular() {
        #expect(WordCount.label(words: 1, selected: nil) == "1 word")
        #expect(WordCount.label(words: 0, selected: nil) == "0 words")
        #expect(WordCount.label(words: 12_345, selected: nil) == "12,345 words")
        #expect(WordCount.label(words: 120, selected: 12) == "12 of 120 words")
        #expect(WordCount.label(words: 120, selected: 0) == "120 words")
    }

    @Test func tenMegabytesCountInUnderAHalfSecond() {
        let text = String(repeating: "lorem ipsum dolor\n", count: 600_000)
        // The time this thread worked, not the time that passed: other tests keep all the cores busy meanwhile.
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let words = WordCount.count(text)
        let milliseconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6
        #expect(words == 1_800_000)
        #expect(milliseconds < 500)
    }
}
