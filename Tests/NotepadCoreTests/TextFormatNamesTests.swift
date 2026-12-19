import Foundation
import Testing
@testable import NotepadCore

@Suite struct TextFormatNamesTests {
    @Test func encodingsListedInSaveAsOrderWithTheNamesTheStatusBarShows() {
        #expect(TextEncoding.allCases.map(\.displayName) == ["UTF-8", "UTF-8 with BOM", "UTF-16 LE", "UTF-16 BE", "Mac OS Roman", "Windows-1252"])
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

    @Test func windows1252SaveSaysWhenItHadToFallBackToUTF8() {
        let win = TextFormat(encoding: .windows1252, lineEnding: .lf)
        let lost = TextCodec.encode("snow ☃", format: win)
        #expect(lost.format.encoding == .utf8)
        let kept = TextCodec.encode("café “quoted” €5", format: win)
        #expect(kept.format.encoding == .windows1252)
        #expect(kept.data == Data([0x63, 0x61, 0x66, 0xE9, 0x20, 0x93, 0x71, 0x75, 0x6F, 0x74, 0x65, 0x64, 0x94, 0x20, 0x80, 0x35]))
    }
}
