import Foundation
import NotepadCore
import Testing

@Suite struct SkinGrammarTests {
    private let grammar: SyntaxGrammar

    init() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        grammar = try SyntaxGrammar.parse(Data(contentsOf: root.appendingPathComponent("Resources/DevKit/skin.json")))
    }

    /// What each piece of the line is, as `scope:text`.
    private func pieces(_ line: String) -> [String] {
        SyntaxTokenizer.tokenize(line: line, grammar: grammar, state: LineState()).tokens.map { token in
            "\(token.scope):" + (line as NSString).substring(with: NSRange(token.range))
        }
    }

    @Test func everyRuleCompiles() { #expect(grammar.warnings == []) }

    @Test func aColourIsAValueAndNotAComment() {
        #expect(pieces("MenuBG=#0B140B") == ["attribute:MenuBG", "constant:#0B140B"])
        #expect(pieces("  Normal = #fff1F5 ") == ["attribute:  Normal ", "constant:#fff1F5"])
    }

    @Test func commentsAndHeadings() {
        #expect(pieces("# note") == ["comment:# note"])
        #expect(pieces("; Font=Menlo") == ["comment:; Font=Menlo"])
        #expect(pieces("[Text]") == ["heading:[Text]"])
    }

    @Test func numbersCountOnlyAsValues() {
        #expect(pieces("ArtTopRight.OffsetX=-24") == ["attribute:ArtTopRight.OffsetX", "number:-24"])
        #expect(pieces("Name=Winter2024") == ["attribute:Name"])
    }

    @Test func aWrongColourIsNotMarkedAsOne() { #expect(pieces("MenuBG=#0B14") == ["attribute:MenuBG"]) }
}
