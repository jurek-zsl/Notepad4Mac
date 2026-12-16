import Foundation
import Testing
@testable import NotepadCore

@Suite struct TextFormatNamesTests {
    @Test func encodingsListedInSaveAsOrderWithTheNamesTheStatusBarShows() {
        #expect(TextEncoding.allCases.map(\.displayName) == ["UTF-8", "UTF-8 with BOM", "UTF-16 LE", "UTF-16 BE", "Mac OS Roman"])
    }

    @Test func lineEndingsAreNamedLikeWindowsNotepad() {
        #expect(LineEnding.allCases.map(\.displayName) == ["Windows (CRLF)", "Unix (LF)"])
    }

    @Test func formatSurvivesAJSONRoundTrip() throws {
        let format = TextFormat(encoding: .utf16BE, lineEnding: .crlf)
        let data = try JSONEncoder().encode(format)
        #expect(try JSONDecoder().decode(TextFormat.self, from: data) == format)
    }

    @Test func macRomanSaveSaysWhenItHadToFallBackToUTF8() {
        let encoded = TextCodec.encode("snow ☃", format: TextFormat(encoding: .macRoman, lineEnding: .lf))
        #expect(encoded.format.encoding == .utf8)
        #expect(TextCodec.encode("café", format: TextFormat(encoding: .macRoman, lineEnding: .lf)).format.encoding == .macRoman)
    }
}
