import XCTest
@testable import NotepadCore

/// The path of a bundled grammar, found from this file so the tests do not depend on how they are run.
func bundledGrammarsDirectory() -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Grammars", isDirectory: true)
}

final class SyntaxTokenizerTests: XCTestCase {
    private func grammar(_ name: String) throws -> SyntaxGrammar {
        try SyntaxGrammar.parse(Data(contentsOf: bundledGrammarsDirectory().appendingPathComponent("\(name).json")))
    }

    /// (text, scope) pairs for one line, so expectations read like the source.
    private func pairs(_ line: String, _ g: SyntaxGrammar, state: LineState = LineState()) -> [String] {
        let result = SyntaxTokenizer.tokenize(line: line, grammar: g, state: state)
        let ns = line as NSString
        return result.tokens.map { "\(ns.substring(with: NSRange(location: $0.range.lowerBound, length: $0.range.count))):\($0.scope)" }
    }

    // MARK: golden per language

    func testSwiftLineCommentKeywordAndNumber() throws {
        let g = try grammar("swift")
        XCTAssertEqual(pairs("let x = 1 // hi", g), ["let:keyword", "1:number", "// hi:comment"])
    }

    func testSwiftNumbersInTheirForms() throws {
        let g = try grammar("swift")
        XCTAssertEqual(pairs("0x1F 3.14 1_000 2e3", g), ["0x1F:number", "3.14:number", "1_000:number", "2e3:number"])
    }

    func testSwiftStringWithEscapedQuoteIsOneToken() throws {
        let g = try grammar("swift")
        XCTAssertEqual(pairs(#"let s = "a\"b" + c"#, g), ["let:keyword", #""a\"b":string"#])
    }

    func testSwiftBlockCommentSpansLines() throws {
        let g = try grammar("swift")
        let first = SyntaxTokenizer.tokenize(line: "a /* start", grammar: g, state: LineState())
        XCTAssertNotNil(first.next.rule)
        XCTAssertEqual(pairs("a /* start", g), ["/* start:comment"])
        XCTAssertEqual(pairs("middle", g, state: first.next), ["middle:comment"])
        let last = SyntaxTokenizer.tokenize(line: "end */ let", grammar: g, state: first.next)
        XCTAssertNil(last.next.rule)
        XCTAssertEqual(pairs("end */ let", g, state: first.next), ["end */:comment", "let:keyword"])
    }

    func testJavaScriptTemplateStringSpansLines() throws {
        let g = try grammar("javascript")
        let a = SyntaxTokenizer.tokenize(line: "const t = `one", grammar: g, state: LineState())
        XCTAssertEqual(pairs("const t = `one", g), ["const:keyword", "`one:string"])
        XCTAssertEqual(pairs("two` + 1", g, state: a.next), ["two`:string", "1:number"])
    }

    func testPythonTripleQuotedString() throws {
        let g = try grammar("python")
        let a = SyntaxTokenizer.tokenize(line: "\"\"\"doc", grammar: g, state: LineState())
        XCTAssertNotNil(a.next.rule)
        XCTAssertEqual(pairs("more\"\"\" + x", g, state: a.next), ["more\"\"\":string"])
        XCTAssertEqual(pairs("def f(x): # note", g), ["def:keyword", "f:function", "# note:comment"])
    }

    func testJSONKeysStringsNumbersAndConstants() throws {
        let g = try grammar("json")
        XCTAssertEqual(pairs(#"{"k": "v", "n": 1.5, "t": true, "z": null}"#, g),
                       [#""k":variable"#, #""v":string"#, #""n":variable"#, "1.5:number", #""t":variable"#, "true:constant", #""z":variable"#, "null:constant"])
    }

    func testMarkdownHeadingAndCode() throws {
        let g = try grammar("markdown")
        XCTAssertEqual(pairs("## Title here", g), ["## Title here:heading"])
        XCTAssertEqual(pairs("use `code` now", g), ["`code`:string"])
    }

    func testDiffLines() throws {
        let g = try grammar("diff")
        XCTAssertEqual(pairs("+added", g), ["+added:inserted"])
        XCTAssertEqual(pairs("-gone", g), ["-gone:deleted"])
        XCTAssertEqual(pairs("@@ -1,2 +3,4 @@", g), ["@@ -1,2 +3,4 @@:heading"])
    }

    func testCStyleGrammarsShareTheBasics() throws {
        for name in ["c", "cpp", "java", "go", "rust", "typescript", "objc"] {
            let g = try grammar(name)
            XCTAssertTrue(pairs("x = 1 // c", g).contains("// c:comment"), name)
            XCTAssertTrue(pairs("/* a */", g).contains("/* a */:comment"), name)
        }
    }

    // MARK: state and offsets

    func testUnclosedBlockCommentCarriesStateThroughTheText() throws {
        let g = try grammar("swift")
        let tokens = SyntaxTokenizer.tokenize(text: "x\n/* open\nlet y = 1\nstill", grammar: g)
        let ns = "x\n/* open\nlet y = 1\nstill" as NSString
        let comments = tokens.filter { $0.scope == "comment" }.map { ns.substring(with: NSRange(location: $0.range.lowerBound, length: $0.range.count)) }
        XCTAssertEqual(comments, ["/* open", "let y = 1", "still"])
        XCTAssertFalse(tokens.contains { $0.scope == "keyword" }, "nothing inside the open comment is a keyword")
    }

    func testEmojiOffsetsAreUTF16() throws {
        let g = try grammar("swift")
        let line = "\"😀\" // x"
        let tokens = SyntaxTokenizer.tokenize(line: line, grammar: g, state: LineState()).tokens
        XCTAssertEqual(tokens.map(\.range), [0..<4, 5..<9], "the emoji counts as two units")
        XCTAssertEqual(tokens.map(\.scope), ["string", "comment"])
    }

    func testTextOffsetsAreAbsoluteAndCRLFIsOneBreak() throws {
        let g = try grammar("swift")
        let text = "a // x\r\nlet b"
        let tokens = SyntaxTokenizer.tokenize(text: text, grammar: g)
        XCTAssertEqual(tokens.map(\.range), [2..<6, 8..<11])
        XCTAssertEqual(tokens.map(\.scope), ["comment", "keyword"])
    }

    // MARK: guards

    func testABadRegexIsSkippedAndReported() throws {
        let g = try SyntaxGrammar.parse(Data(#"{"language":"t","extensions":["t"],"rules":[{"match":"(","scope":"keyword"},{"match":"ok","scope":"string"}]}"#.utf8))
        XCTAssertEqual(g.warnings.count, 1)
        XCTAssertEqual(pairs("ok (", g), ["ok:string"])
    }

    func testBacktrackingTrapsAreRefusedUpFront() throws {
        let g = try SyntaxGrammar.parse(Data(#"{"language":"t","extensions":["t"],"rules":[{"match":"(a+)+$","scope":"keyword"},{"match":"(x*)*y","scope":"keyword"}]}"#.utf8))
        XCTAssertEqual(g.warnings.count, 2)
    }

    func testAVeryLongLineIsCutAndFinishesQuickly() throws {
        let g = try grammar("swift")
        let line = String(repeating: "let a = 1 // c ", count: 70_000)   // about 1 MB
        let start = Date()
        let result = SyntaxTokenizer.tokenize(line: line, grammar: g, state: LineState())
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        XCTAssertTrue(result.tokens.allSatisfy { $0.range.upperBound <= SyntaxTokenizer.maxLineLength })
    }

    func testEmptyMatchesCannotLoopForever() throws {
        let g = try SyntaxGrammar.parse(Data(#"{"language":"t","extensions":["t"],"rules":[{"match":"x*","scope":"keyword"}]}"#.utf8))
        XCTAssertEqual(pairs("axxb", g), ["xx:keyword"])
    }

    // MARK: grammar parsing

    func testGrammarParsingErrors() {
        XCTAssertThrowsError(try SyntaxGrammar.parse(Data("[]".utf8)))
        XCTAssertThrowsError(try SyntaxGrammar.parse(Data(#"{"extensions":["x"],"rules":[]}"#.utf8)))
        XCTAssertThrowsError(try SyntaxGrammar.parse(Data(#"{"language":"x","rules":[{"scope":"a"}]}"#.utf8)))
        XCTAssertThrowsError(try SyntaxGrammar.parse(Data(String(repeating: " ", count: SyntaxGrammar.maxBytes + 1).utf8)))
    }

    func testKeywordsMatchWholeWordsOnly() throws {
        let g = try SyntaxGrammar.parse(Data(#"{"language":"t","extensions":["t"],"rules":[{"keywords":["if","else"],"scope":"keyword"}]}"#.utf8))
        XCTAssertEqual(pairs("if iffy else", g), ["if:keyword", "else:keyword"])
    }

    func testIgnoreCaseKeywords() throws {
        let g = try SyntaxGrammar.parse(Data(#"{"language":"sql","extensions":["sql"],"ignoreCase":true,"rules":[{"keywords":["select"],"scope":"keyword"}]}"#.utf8))
        XCTAssertEqual(pairs("SELECT select", g), ["SELECT:keyword", "select:keyword"])
    }

    // MARK: registry

    func testRegistryFindsByExtensionAndLaterGrammarsWin() throws {
        let a = try SyntaxGrammar.parse(Data(#"{"language":"a","extensions":["foo","bar"],"rules":[]}"#.utf8))
        let b = try SyntaxGrammar.parse(Data(#"{"language":"b","extensions":["FOO"],"rules":[]}"#.utf8))
        var registry = GrammarRegistry()
        registry.add(a)
        XCTAssertEqual(registry.grammar(forExtension: "bar")?.language, "a")
        registry.add(b)
        XCTAssertEqual(registry.grammar(forExtension: "foo")?.language, "b")
        XCTAssertEqual(registry.grammar(forExtension: ".Bar")?.language, "a")
        XCTAssertEqual(registry.grammar(forLanguage: "a")?.language, "a")
        XCTAssertNil(registry.grammar(forExtension: "zzz"))
        XCTAssertEqual(registry.language(forExtension: "foo"), "b")
    }

    // MARK: palette

    func testScopesResolveByTheirFirstWord() {
        XCTAssertEqual(SyntaxPalette.baseScope("keyword.control.swift"), "keyword")
        XCTAssertEqual(SyntaxPalette.baseScope("heading"), "type")
        XCTAssertEqual(SyntaxPalette.baseScope("link"), "string")
        XCTAssertEqual(SyntaxPalette.baseScope("comment"), "comment")
    }

    func testThemeColoursBeatTheDefaults() {
        var extras = ThemeExtras()
        extras.syntax["keyword"] = RGB(hex: 0xFF00FF)
        XCTAssertEqual(SyntaxPalette.color(scope: "keyword.x", extras: extras, page: RGB(hex: 0x1E1E1E), pageText: RGB(hex: 0xFFFFFF)), RGB(hex: 0xFF00FF))
    }

    func testDefaultsDifferForDarkAndLightPages() {
        let dark = SyntaxPalette.color(scope: "string", extras: ThemeExtras(), page: RGB(hex: 0x1E1E1E), pageText: RGB(hex: 0xD4D4D4))
        let light = SyntaxPalette.color(scope: "string", extras: ThemeExtras(), page: RGB(hex: 0xFFFFFF), pageText: RGB(hex: 0x000000))
        XCTAssertNotNil(dark); XCTAssertNotNil(light); XCTAssertNotEqual(dark, light)
    }

    func testUnreadableColoursFallBackToThePageText() {
        var extras = ThemeExtras()
        extras.syntax["comment"] = RGB(hex: 0x222222)   // nearly invisible on the dark page
        let c = SyntaxPalette.color(scope: "comment", extras: extras, page: RGB(hex: 0x1E1E1E), pageText: RGB(hex: 0xD4D4D4))
        XCTAssertEqual(c, RGB(hex: 0xD4D4D4))
    }

    func testUnknownScopesAreNotColoured() {
        XCTAssertNil(SyntaxPalette.color(scope: "nonsense", extras: ThemeExtras(), page: RGB(hex: 0x1E1E1E), pageText: RGB(hex: 0xFFFFFF)))
    }

    // MARK: manifest

    func testManifestGrammarsAreReadAndUnsafeOnesSkipped() throws {
        let m = try PluginManifest.parse(Data(##"""
        {"id":"dev.t.g","name":"G","version":"1","apiVersion":1,
         "contributes":{"grammars":[{"language":"nim","extensions":["nim",".NIMS"],"file":"grammars/nim.json"},
                                    {"language":"bad","extensions":["x"],"file":"../x.json"},
                                    {"extensions":["y"],"file":"y.json"},
                                    {"language":"noext","file":"z.json"}]}}
        """##.utf8))
        XCTAssertEqual(m.contributes.grammars, [GrammarSpec(language: "nim", extensions: ["nim", "nims"], file: "grammars/nim.json"),
                                                GrammarSpec(language: "noext", extensions: [], file: "z.json")])
    }

    func testRenamedGrammarKeepsItsRules() throws {
        let g = try SyntaxGrammar.parse(Data(#"{"language":"a","extensions":["a"],"rules":[{"match":"x","scope":"string"}]}"#.utf8))
        let r = g.renamed(language: "b", extensions: ["b", "c"])
        XCTAssertEqual(r.language, "b"); XCTAssertEqual(r.extensions, ["b", "c"]); XCTAssertEqual(r.rules.count, 1)
        XCTAssertEqual(g.renamed(language: "b", extensions: []).extensions, ["a"], "no extensions given keeps the file's own")
    }
}
