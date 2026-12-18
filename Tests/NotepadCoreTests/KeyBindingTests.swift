import XCTest
@testable import NotepadCore

final class KeyBindingTests: XCTestCase {
    func testParseCmdShiftP() {
        XCTAssertEqual(KeyBinding.parse("cmd+shift+p"), Shortcut(key: "p", command: true, shift: true))
    }

    func testParseIsCaseInsensitiveAndAcceptsAliases() {
        XCTAssertEqual(KeyBinding.parse("Command+Option+F"), Shortcut(key: "f", command: true, option: true))
        XCTAssertEqual(KeyBinding.parse("ctrl+alt+n"), Shortcut(key: "n", option: true, control: true))
        XCTAssertEqual(KeyBinding.parse(" cmd + / "), Shortcut(key: "/", command: true))
    }

    func testParseF5AndNamedKeys() {
        XCTAssertEqual(KeyBinding.parse("f5"), Shortcut(key: "f5"))
        XCTAssertEqual(KeyBinding.parse("cmd+enter"), Shortcut(key: "enter", command: true))
        XCTAssertEqual(KeyBinding.parse("alt+down"), Shortcut(key: "down", option: true))
    }

    func testModifiersOnlyIsNil() {
        XCTAssertNil(KeyBinding.parse("cmd+shift"))
        XCTAssertNil(KeyBinding.parse(""))
    }

    func testBareLetterIsNilSoTypingStaysTyping() {
        XCTAssertNil(KeyBinding.parse("p"))
        XCTAssertNil(KeyBinding.parse("shift+p"))
        XCTAssertNil(KeyBinding.parse("alt+p"))
    }

    func testUnknownKeyNameIsNil() {
        XCTAssertNil(KeyBinding.parse("cmd+banana"))
        XCTAssertNil(KeyBinding.parse("cmd+f13"))
    }

    func testResolverBuiltInWinsWithoutOverride() {
        let save = Shortcut(key: "s", command: true)
        let free = Shortcut(key: "j", command: true)
        let result = PluginKeyResolver.accepted([("p.one", save), ("p.one", free)], builtIn: [save], overridable: [])
        XCTAssertEqual(result.accepted.map(\.1), [free])
        XCTAssertEqual(result.rejected.map(\.1), [save])
    }

    func testResolverOverrideAllowedWithPermission() {
        let save = Shortcut(key: "s", command: true)
        let result = PluginKeyResolver.accepted([("p.one", save), ("p.two", save)], builtIn: [save], overridable: ["p.one"])
        XCTAssertEqual(result.accepted.map(\.0), ["p.one"])
        XCTAssertEqual(result.rejected.map(\.0), ["p.two"])
    }
}

final class WhenClauseTests: XCTestCase {
    private func eval(_ text: String, _ context: [String: String]) -> Bool? { WhenClause(text)?.evaluate(context) }

    func testBareKey() {
        XCTAssertEqual(eval("editorFocus", ["editorFocus": "true"]), true)
        XCTAssertEqual(eval("editorFocus", ["editorFocus": "false"]), false)
        XCTAssertEqual(eval("editorFocus", [:]), false)
    }

    func testEquals() {
        XCTAssertEqual(eval("language == \"swift\"", ["language": "swift"]), true)
        XCTAssertEqual(eval("language == swift", ["language": "python"]), false)
    }

    func testNotEquals() {
        XCTAssertEqual(eval("language != 'swift'", ["language": "python"]), true)
        XCTAssertEqual(eval("language != swift", [:]), true)
    }

    func testNegation() {
        XCTAssertEqual(eval("!hasSelection", [:]), true)
        XCTAssertEqual(eval("!hasSelection", ["hasSelection": "true"]), false)
    }

    func testAnd() {
        XCTAssertEqual(eval("editorFocus && language == swift", ["editorFocus": "true", "language": "swift"]), true)
        XCTAssertEqual(eval("editorFocus && language == swift", ["editorFocus": "true", "language": "go"]), false)
    }

    func testMalformedIsNil() {
        XCTAssertNil(WhenClause(""))
        XCTAssertNil(WhenClause("a &&"))
        XCTAssertNil(WhenClause("a == "))
        XCTAssertNil(WhenClause("bad key"))
    }
}
