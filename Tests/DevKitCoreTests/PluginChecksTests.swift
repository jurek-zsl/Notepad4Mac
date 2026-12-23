import Foundation
@testable import NotepadCore
import Testing
@testable import DevKitCore

@Suite struct PluginChecksTests {
    private func check(_ files: [String: String], links: [String] = []) -> [ProjectProblem] {
        PluginChecks.check(files: files.mapValues { Data($0.utf8) }, links: links) { $0 != "Nope" }
    }
    private func manifest(_ more: String = "", permissions: String = "[]", main: Bool = false) -> String {
        "{\n\"id\": \"com.a.b\", \"name\": \"B\", \"version\": \"1.0.0\", \"apiVersion\": 1,\n\"permissions\": \(permissions)" + (main ? ",\n\"main\": \"main.js\"" : "") + (more.isEmpty ? "" : ",\n" + more) + "\n}"
    }
    private func expect(_ problems: [ProjectProblem], _ severity: ProjectProblem.Severity, _ file: String?, _ line: Int?, _ words: String, _ location: SourceLocation = #_sourceLocation) {
        #expect(problems.contains { $0.severity == severity && $0.file == file && (line == nil || $0.line == line) && $0.message.contains(words) }, "\(problems)", sourceLocation: location)
    }

    @Test func templatesAndExamplesAreClean() throws {
        for files in [PluginTemplates.plugin(name: "Word \"Goal\" é", author: "Me & Co"), PluginTemplates.theme(name: "Dusk", author: "")] {
            #expect(PluginChecks.check(files: files, links: []) { _ in true } == [])
        }
        let examples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Examples/Plugins").standardizedFileURL
        for name in ["chrome-zen", "hello-command", "notecode", "sidebar-demo", "theme-midnight", "word-goal"] {
            let project = try PluginFolder(examples.appendingPathComponent(name))
            let problems = PluginChecks.check(files: project.files, links: project.links) { _ in true }
            #expect(problems == [], "\(name): \(problems)")
        }
    }

    @Test func packing() throws {
        let files = PluginTemplates.theme(name: "Dusk", author: "")
        #expect(try PluginPackage(zip: PluginPacker.pack(files)).files == files)
        #expect(throws: (any Error).self) { try PluginPacker.pack(["a.txt": Data()]) }
    }

    @Test func aFolderIsReadWithoutHiddenFilesAndLinks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pf-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("a/b"), withIntermediateDirectories: true)
        for name in ["plugin.json", ".DS_Store", "a/b/c.js"] { try Data(name.utf8).write(to: folder.appendingPathComponent(name)) }
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("out"), withDestinationURL: URL(fileURLWithPath: "/etc"))
        let project = try PluginFolder(folder)
        #expect(project.files.keys.sorted() == ["a/b/c.js", "plugin.json"] && project.links == ["out"] && !project.isTooLarge)
        #expect(throws: (any Error).self) { try PluginFolder(folder.appendingPathComponent("nope")) }
    }

    @Test func brokenManifests() {
        expect(check([:]), .error, "plugin.json", nil, "plugin.json")
        expect(check(["plugin.json": "{\n\"id\": \"a\",\n,}"]), .error, "plugin.json", 3, "JSON")
        expect(check(["plugin.json": "[]"]), .error, "plugin.json", nil, "object")
        expect(check(["plugin.json": "{\"id\":\"a\"}"]), .error, "plugin.json", nil, "name")
        expect(check(["plugin.json": manifest().replacingOccurrences(of: "com.a.b", with: "Com A")]), .error, "plugin.json", 2, "lowercase")
        expect(check(["plugin.json": manifest(permissions: "[\"files:raed\"]")]), .error, "plugin.json", 3, "files:read")
        expect(check(["plugin.json": manifest(main: true)]), .error, "plugin.json", 4, "main.js")
        expect(check(["plugin.json": manifest().replacingOccurrences(of: "\"apiVersion\": 1", with: "\"apiVersion\": 2")]), .error, "plugin.json", nil, "1")
    }

    @Test func javaScriptErrorsHaveALine() {
        let problems = check(["plugin.json": manifest(main: true), "main.js": "var a = 1;\nfunction ( {\n"])
        expect(problems, .error, "main.js", 2, "JavaScript")
        expect(check(["plugin.json": manifest(main: true), "main.js": "import x from 'y';\n"]), .error, "main.js", 1, "JavaScript")
    }

    @Test func thingsTheAppWouldIgnore() {
        let list = check(["plugin.json": manifest("""
            "colour": 1, "contributes": { "comands": [],
              "commands": [{ "id": "b.go", "title": "Go" }],
              "keybindings": [{ "command": "b.go", "key": "banana+x" }, { "command": "b.gone", "key": "cmd+shift+g" }, { "command": "b.go", "key": "cmd+s" }],
              "menus": { "Plugins": [{ "command": "b.away" }], "hide": ["print", "prnt"] },
              "chrome": { "titleBar": "purple" },
              "settings": { "s": { "type": "text", "default": "" } },
              "themes": [{ "id": "x", "file": "t.json" }] }
            """, main: true), "main.js": "n4m.commands.register('b.other', function () {});"])
        for words in ["colour", "comands", "banana+x", "b.gone", "cmd+s", "b.away", "prnt", "purple", "“text”", "label", "“b.go” is never registered"] { expect(list, .warning, words.hasSuffix("registered") ? "main.js" : "plugin.json", nil, words) }
        #expect(!list.contains { $0.severity == .error }, "\(list)")
    }

    @Test func permissions() {
        let code = "n4m.files.read('/a');\nn4m.net.fetch('https://a.b');\nn4m.ui.setTheme(null);\nn4m.flies.read('x');"
        let problems = check(["plugin.json": manifest(permissions: "[\"network\", \"clipboard\"]", main: true), "main.js": code])
        expect(problems, .warning, "main.js", 1, "files:read"); expect(problems, .warning, "main.js", 3, "window"); expect(problems, .warning, "main.js", 4, "n4m.flies")
        expect(problems, .warning, "plugin.json", nil, "clipboard"); expect(problems, .warning, "plugin.json", nil, "hosts")
        #expect(!problems.contains { $0.line == 2 && $0.file == "main.js" })
        #expect(!check(["plugin.json": manifest(main: true), "main.js": "// n4m.files.read is not used here\nvar a = 1;"]).contains { $0.message.contains("files:read") })
    }

    @Test func themes() {
        func theme(_ json: String) -> [ProjectProblem] { check(["plugin.json": manifest("\"contributes\": {\"themes\": [{\"id\": \"x\", \"label\": \"X\", \"file\": \"t.json\"}]}"), "t.json": json]) }
        #expect(theme("{\"id\":\"x\",\"label\":\"X\",\"base\":\"dark\",\"page\":\"#101010\",\"pageText\":\"#eee\"}") == [])
        expect(theme("{\"id\":\"x\",\n\"label\":\"X\",,}"), .error, "t.json", 2, "JSON")
        expect(theme("{\"id\":\"x\"}"), .error, "t.json", nil, "label")
        expect(theme("{\"id\":\"x\",\"label\":\"X\",\n\"page\":\"#12345\"}"), .error, "t.json", 2, "#12345")
        let faint = theme("""
            {"id":"x","label":"X","base":"drak","page":"#ffffff",
            "pageText":"#eeeeee",
            "syntax":{"keyword":"#fafafa","keywrod":"#000"}, "pgae":"#000", "editorFont":"Nope", "menuHeight": 200}
            """)
        for (line, words) in [(1, "drak"), (2, "pageText"), (3, "keyword"), (3, "keywrod"), (3, "pgae"), (3, "Nope"), (3, "64")] { expect(faint, .warning, "t.json", line, words) }
        expect(check(["plugin.json": manifest("\"contributes\": {\"themes\": [{\"id\": \"x\", \"label\": \"X\", \"file\": \"t.json\"}]}")]), .error, "plugin.json", nil, "t.json")
    }

    /// A key the app learns must not be reported as unknown.
    @Test func everyThemeColourIsKnown() { #expect(Set(PluginTheme.themeColorKeys).isSubset(of: Set(PluginChecks.themeColors))) }

    @Test func grammarsLinksAndLimits() {
        let grammar = manifest("\"contributes\": {\"grammars\": [{\"language\": \"nim\", \"extensions\": [\"nim\"], \"file\": \"g.json\"}]}")
        expect(check(["plugin.json": grammar, "g.json": "{\"language\":\"nim\",\"rules\":[{\"match\":\"(a+)+\",\"scope\":\"x\"}]}"]), .warning, "g.json", nil, "very long")
        expect(check(["plugin.json": grammar, "g.json": "{\"language\":\"nim\"}"]), .error, "g.json", nil, "rules")
        expect(check(["plugin.json": manifest()], links: ["art"]), .warning, "art", nil, "link")
        var many = ["plugin.json": manifest()]
        for i in 0..<256 { many["f\(i)"] = "" }
        expect(check(many), .error, nil, nil, "256")
    }
}
