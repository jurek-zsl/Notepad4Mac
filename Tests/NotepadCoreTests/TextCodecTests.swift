import Foundation
import Testing
@testable import NotepadCore

@Suite struct TextCodecTests {
    @Test func emptyFileIsEmptyUTF8LF() {
        #expect(TextCodec.decode(Data()) == DecodedText(text: "", format: .newFile))
        #expect(TextCodec.encode("", format: .newFile).data.isEmpty)
    }

    @Test func decodesPlainUTF8() {
        let d = TextCodec.decode(Data("héllo".utf8))
        #expect(d.text == "héllo")
        #expect(d.format.encoding == .utf8)
    }

    @Test func detectsBOMs() {
        let a = TextCodec.decode(Data([0xEF, 0xBB, 0xBF, 0x61]))
        #expect(a.format.encoding == .utf8BOM); #expect(a.text == "a")
        let b = TextCodec.decode(Data([0xFF, 0xFE, 0x61, 0x00]))
        #expect(b.format.encoding == .utf16LE); #expect(b.text == "a")
        let c = TextCodec.decode(Data([0xFE, 0xFF, 0x00, 0x61]))
        #expect(c.format.encoding == .utf16BE); #expect(c.text == "a")
    }

    @Test func invalidUTF8FallsBackToWindows1252() {
        let d = TextCodec.decode(Data([0x80, 0x41, 0xE9]))
        #expect(d.format.encoding == .windows1252)
        #expect(d.text == "€Aé")
    }

    @Test func windows1252SmartQuotesAndDashesDecode() {
        let d = TextCodec.decode(Data([0x93, 0x68, 0x69, 0x94, 0x20, 0x96, 0x20, 0x97]))
        #expect(d.format.encoding == .windows1252)
        #expect(d.text == "“hi” – —")
    }

    @Test func bytesWindows1252LeavesUndefinedFallBackToMacRoman() {
        let d = TextCodec.decode(Data([0x81, 0x41]))
        #expect(d.format.encoding == .macRoman)
        #expect(d.text == "ÅA")
    }

    @Test func plainASCIIIsStillUTF8() {
        #expect(TextCodec.decode(Data("plain".utf8)).format.encoding == .utf8)
    }

    @Test func crlfIsDetectedAndNormalized() {
        let a = TextCodec.decode(Data("a\r\nb".utf8))
        #expect(a.text == "a\nb"); #expect(a.format.lineEnding == .crlf)
        let b = TextCodec.decode(Data("a\rb".utf8))
        #expect(b.text == "a\nb")
        let c = TextCodec.decode(Data("a\nb".utf8))
        #expect(c.format.lineEnding == .lf)
    }

    @Test(arguments: [
        Data("a\r\nb".utf8),
        Data([0xEF, 0xBB, 0xBF] + Array("a\r\nb".utf8)),
        Data([0xFF, 0xFE, 0x61, 0x00, 0x0D, 0x00, 0x0A, 0x00, 0x62, 0x00]),
        Data([0xFE, 0xFF, 0x00, 0x61, 0x00, 0x0A, 0x00, 0x62]),
        Data([0x80, 0x41, 0x0A]),
        Data([0x81, 0x41, 0x0A]),
        Data([0xE9, 0x93, 0x94, 0x0D, 0x0A]),
    ])
    func roundTripReproducesBytes(_ data: Data) {
        let d = TextCodec.decode(data)
        #expect(TextCodec.encode(d.text, format: d.format).data == data)
    }

    @Test func unrepresentableMacRomanFallsBackToUTF8() {
        let e = TextCodec.encode("日本", format: TextFormat(encoding: .macRoman, lineEnding: .lf))
        #expect(e.format.encoding == .utf8)
        #expect(String(data: e.data, encoding: .utf8) == "日本")
    }

    @Test func twentyMegabyteFileDecodesInUnderTwoSeconds() {
        let data = Data(String(repeating: "line\n", count: 4_000_000).utf8)
        let clock = ContinuousClock()
        let elapsed = clock.measure { _ = TextCodec.decode(data) }
        #expect(elapsed < .seconds(2))
    }
}
