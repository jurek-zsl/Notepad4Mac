import XCTest
@testable import NotepadCore

final class EditorSpecTests: XCTestCase {
    private func json(_ text: String) throws -> JSONValue { JSONValue(any: try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])) }

    func testColorsParseAsCSSHex() {
        XCTAssertEqual(RGB(css: "#ff8000"), RGB(hex: 0xFF8000))
        XCTAssertEqual(RGB(css: "f80"), RGB(hex: 0xFF8800))
        XCTAssertNil(RGB(css: "red"))
        XCTAssertNil(RGB(css: "#12345"))
    }

    func testDecorationAcceptsPairsAndObjects() throws {
        let spec = try DecorationSpec.parse(id: try json(##""errors""##), ranges: try json(##"[[0,3],{"start":5,"end":9}]"##),
                                            style: try json(##"{"background":"#ff0000","foreground":"#fff","underline":"#00ff00","strikethrough":true}"##))
        XCTAssertEqual(spec.id, "errors")
        XCTAssertEqual(spec.ranges, [0..<3, 5..<9])
        XCTAssertEqual(spec.style.background, RGB(hex: 0xFF0000))
        XCTAssertEqual(spec.style.foreground, RGB(hex: 0xFFFFFF))
        XCTAssertEqual(spec.style.underline, RGB(hex: 0x00FF00))
        XCTAssertTrue(spec.style.strikethrough)
    }

    func testEmptyRangesAreDropped() throws {
        let spec = try DecorationSpec.parse(id: try json(##""x""##), ranges: try json("[[2,2],[3,4]]"), style: try json(##"{"background":"#000"}"##))
        XCTAssertEqual(spec.ranges, [3..<4])
    }

    func testBadRangesAreRefused() throws {
        for bad in ["[[5,2]]", "[[-1,2]]", "[[1]]", ##"[["a","b"]]"##, "3"] {
            XCTAssertThrowsError(try DecorationSpec.parse(id: try json(##""x""##), ranges: try json(bad), style: try json("{}")), bad)
        }
    }

    func testTooManyRangesAreRefused() throws {
        let many = "[" + (0..<(DecorationSpec.maxRanges + 1)).map { "[\($0),\($0 + 1)]" }.joined(separator: ",") + "]"
        XCTAssertThrowsError(try DecorationSpec.parse(id: try json(##""x""##), ranges: try json(many), style: try json("{}"))) { XCTAssertEqual($0 as? EditorError, .tooMany) }
    }

    func testBadColorAndMissingIdAreRefused() throws {
        XCTAssertThrowsError(try DecorationSpec.parse(id: try json(##""x""##), ranges: try json("[]"), style: try json(##"{"background":"nope"}"##)))
        XCTAssertThrowsError(try DecorationSpec.parse(id: nil, ranges: try json("[]"), style: try json("{}")))
    }

    func testGutterMarksFromAnObjectOrAnArray() throws {
        let a = try GutterMark.parseAll(try json(##"{"3":{"text":"●","color":"#ff0000"},"10":{"text":"!"}}"##))
        XCTAssertEqual(a[3], GutterMark(text: "●", color: RGB(hex: 0xFF0000)))
        XCTAssertEqual(a[10], GutterMark(text: "!", color: nil))
        let b = try GutterMark.parseAll(try json(##"[{"line":2,"text":"x"}]"##))
        XCTAssertEqual(b[2]?.text, "x")
    }

    func testGutterRefusesBadLinesAndLongText() throws {
        XCTAssertThrowsError(try GutterMark.parseAll(try json(##"{"0":{"text":"x"}}"##)))
        XCTAssertThrowsError(try GutterMark.parseAll(try json(##"{"abc":{"text":"x"}}"##)))
        let long = try GutterMark.parseAll(try json(##"{"1":{"text":"abcdefghij"}}"##))
        XCTAssertEqual(long[1]?.text, "abcd", "marks are short: text is cut to 4 characters")
    }

    func testEditorOptionNames() {
        XCTAssertEqual(EditorOption(rawValue: "highlightCurrentLine"), .highlightCurrentLine)
        XCTAssertNil(EditorOption(rawValue: "wordWrap"))
        XCTAssertEqual(EditorOption.allCases.count, 6)
        XCTAssertEqual(EditorOption(rawValue: "syntaxHighlighting"), .syntaxHighlighting)
    }
}
