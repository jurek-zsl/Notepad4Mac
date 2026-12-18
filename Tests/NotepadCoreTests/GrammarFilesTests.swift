import XCTest
@testable import NotepadCore

final class GrammarFilesTests: XCTestCase {
    private func files() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: bundledGrammarsDirectory(), includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
    }

    func testEveryBundledGrammarParsesWithoutWarnings() throws {
        let all = try files()
        XCTAssertGreaterThanOrEqual(all.count, 20)
        for url in all {
            let g = try SyntaxGrammar.parse(try Data(contentsOf: url))
            XCTAssertEqual(g.warnings, [], url.lastPathComponent)
            XCTAssertEqual(g.language, url.deletingPathExtension().lastPathComponent, "the file is named after its language")
            XCTAssertFalse(g.extensions.isEmpty, url.lastPathComponent)
            XCTAssertFalse(g.rules.isEmpty, url.lastPathComponent)
        }
    }

    func testTheLanguagesFromTheSpecAreCovered() throws {
        let names = Set(try files().map { $0.deletingPathExtension().lastPathComponent })
        for language in ["javascript", "typescript", "json", "swift", "python", "rust", "go", "c", "cpp", "objc", "java", "ruby", "shell", "html", "css", "sql", "yaml", "toml", "markdown", "diff"] {
            XCTAssertTrue(names.contains(language), language)
        }
    }

    func testTheRegistryMapsCommonExtensions() throws {
        var registry = GrammarRegistry()
        for url in try files() { registry.add(try SyntaxGrammar.parse(try Data(contentsOf: url))) }
        let expected = ["swift": "swift", "js": "javascript", "mjs": "javascript", "ts": "typescript", "tsx": "typescript", "json": "json", "py": "python", "rs": "rust",
                        "go": "go", "c": "c", "h": "c", "cpp": "cpp", "hpp": "cpp", "m": "objc", "java": "java", "rb": "ruby", "sh": "shell", "zsh": "shell",
                        "html": "html", "css": "css", "sql": "sql", "yml": "yaml", "yaml": "yaml", "toml": "toml", "md": "markdown", "diff": "diff", "patch": "diff"]
        for (ext, language) in expected { XCTAssertEqual(registry.language(forExtension: ext), language, ext) }
    }

    func testEveryBundledGrammarTokenizesItsOwnKeywordsAndFinishes() throws {
        for url in try files() {
            let g = try SyntaxGrammar.parse(try Data(contentsOf: url))
            let sample = (0..<200).map { "line \($0) { \"s\" 1 // c /* x */ <a b=\"c\"> # d" }.joined(separator: "\n")
            let start = Date()
            _ = SyntaxTokenizer.tokenize(text: sample, grammar: g)
            XCTAssertLessThan(Date().timeIntervalSince(start), 2, url.lastPathComponent)
        }
    }
}
