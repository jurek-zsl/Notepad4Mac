import Foundation
@testable import NotepadCore
import Testing
@testable import DevKitCore

@Suite final class ProjectToolsTests {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("tools-\(UUID().uuidString)")
    private let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../..").standardizedFileURL
    private var previews: [PreviewRequest] = []
    private var thrownAway: [String] = []
    private lazy var tools = ProjectTools(resources: .init(guides: repo.appendingPathComponent("docs"), skins: repo.appendingPathComponent("Resources/Skins"), offLimits: [root.appendingPathComponent("everyday")]),
                                          isFontInstalled: { $0 != "Nope" }, throwAway: { [unowned self] in thrownAway.append($0.lastPathComponent); try FileManager.default.removeItem(at: $0) }) { [unowned self] in previews.append($0); return MCPResult([.text("shown")]) }

    init() throws { try FileManager.default.createDirectory(at: root.appendingPathComponent("everyday/Plugins/a"), withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    private func path(_ name: String) -> String { root.appendingPathComponent(name).path }
    private func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: path(name)) }

    @discardableResult private func run(_ tool: String, _ arguments: [String: Any]) throws -> String {
        let tool = try #require(tools.all.first { $0.name == tool })
        if let problem = tool.problem(with: arguments) { throw ToolError(problem) }
        return try tool.call(arguments).content.map { if case .text(let text) = $0 { text } else { "[picture]" } }.joined(separator: "\n")
    }
    private func refuses(_ tool: String, _ arguments: [String: Any], _ words: String, _ location: SourceLocation = #_sourceLocation) {
        do { let text = try run(tool, arguments); Issue.record("not refused: \(text)", sourceLocation: location) } catch {
            let message = (error as? ToolError)?.message ?? "\(error)"
            #expect(message.contains(words), "\(message)", sourceLocation: location)
        }
    }

    @Test func aProjectOfEachKindFromStartToPackage() throws {
        for (kind, file) in [("skin", "My Thing.npsz"), ("theme", "com.me.my-thing.n4mplugin"), ("plugin", "com.me.my-thing.n4mplugin")] {
            let folder = path(kind)
            try run("create_project", ["kind": kind, "folder": folder, "name": "My Thing", "author": "Me"])
            #expect(try run("check_project", ["folder": folder]).contains("No problems"))
            #expect(try run("pack_project", ["folder": folder]).contains(file) && exists(file))
            refuses("pack_project", ["folder": folder], "replace")
            try run("pack_project", ["folder": folder, "replace": true])
            refuses("create_project", ["kind": kind, "folder": folder, "name": "B"], "not empty")
            try FileManager.default.removeItem(atPath: path(file))
        }
    }

    @Test func aSkinCanStartFromABundledOne() throws {
        try run("create_project", ["kind": "skin", "folder": path("p"), "name": "Mine", "start_from": "Phosphor"])
        #expect(try run("read_file", ["folder": path("p"), "file": "notepad.txt"]).contains("Name=Mine"))
        #expect(exists("p/art-bottom-right.png") || exists("p/art-top-right.png") || exists("p/pledit.bmp"))
        refuses("create_project", ["kind": "skin", "folder": path("q"), "name": "Mine", "start_from": "../x"], "Phosphor")
        refuses("create_project", ["kind": "theme", "folder": path("q"), "name": "Mine", "start_from": "Phosphor"], "skin")
    }

    @Test func filesAreReadAndWritten() throws {
        try run("create_project", ["kind": "plugin", "folder": path("p"), "name": "P"])
        try run("write_file", ["folder": path("p"), "file": "lib/a.js", "text": "var a;\n"])
        #expect(try run("read_file", ["folder": path("p"), "file": "lib/a.js"]) == "var a;\n")
        #expect(try run("list_files", ["folder": path("p")]).contains("lib/a.js"))
        #expect(try run("write_file", ["folder": path("p"), "file": "main.js", "text": "var = 1"]).contains("JavaScript"), "what is wrong is said at once")
    }

    @Test func aFileCanBeRemoved() throws {
        try run("create_project", ["kind": "skin", "folder": path("p"), "name": "Mine", "start_from": "Midnight"])
        #expect(try run("remove_file", ["folder": path("p"), "file": "ART-top-right.png"]).contains("No problems"))
        #expect(!exists("p/art-top-right.png") && thrownAway == ["art-top-right.png"])
        refuses("remove_file", ["folder": path("p"), "file": "art-top-right.png"], "no file")
        try run("create_project", ["kind": "plugin", "folder": path("q"), "name": "Q"])
        refuses("remove_file", ["folder": path("q"), "file": "plugin.json"], "would be no project")
        try FileManager.default.createDirectory(atPath: path("q/lib"), withIntermediateDirectories: true)
        refuses("remove_file", ["folder": path("q"), "file": "lib"], "no file")
        #expect(exists("q/plugin.json") && exists("q/lib"))
    }

    @Test func nothingOutsideAProjectIsTouched() throws {
        try run("create_project", ["kind": "plugin", "folder": path("p"), "name": "P"]); try run("create_project", ["kind": "skin", "folder": path("s"), "name": "S"])
        try FileManager.default.createSymbolicLink(atPath: path("p/out"), withDestinationPath: root.path)
        try FileManager.default.createSymbolicLink(atPath: path("p/link.js"), withDestinationPath: path("s/notepad.txt"))
        for file in ["../x.js", "/etc/x", ".hidden", "a/.git/b", "out/x.js", "link.js", ""] {
            refuses("write_file", ["folder": path("p"), "file": file, "text": "x"], "“")
            refuses("read_file", ["folder": path("p"), "file": file], "“")
            refuses("remove_file", ["folder": path("p"), "file": file], "“")
        }
        #expect(!exists("x.js") && exists("s/notepad.txt"))
        refuses("write_file", ["folder": path("s"), "file": "readme.md", "text": "x"], "notepad.txt")
        refuses("write_file", ["folder": path(""), "file": "a.js", "text": "x"], "create_project")
        refuses("list_files", ["folder": path("")], "create_project")
        refuses("check_project", ["folder": "relative"], "full path")
        refuses("check_project", ["folder": path("nope")], "no folder")
    }

    @Test func theEverydayAppIsOffLimits() throws {
        refuses("create_project", ["kind": "plugin", "folder": path("everyday/Plugins/b"), "name": "B"], "everyday")
        try FileManager.default.createSymbolicLink(atPath: path("door"), withDestinationPath: path("everyday"))
        refuses("create_project", ["kind": "plugin", "folder": path("door/Plugins/b"), "name": "B"], "everyday")
        try run("create_project", ["kind": "theme", "folder": path("t"), "name": "T"])
        refuses("pack_project", ["folder": path("t"), "output": path("everyday/t.n4mplugin")], "everyday")
        #expect(!exists("everyday/Plugins/b"))
    }

    @Test func pictures() throws {
        try run("create_project", ["kind": "skin", "folder": path("s"), "name": "S"])
        let rows = ["#.", ".o"], palette = ["#": "#FF0000", "o": "#00FF0080"]
        #expect(try run("draw_picture", ["folder": path("s"), "file": "art-center.png", "rows": rows, "palette": palette, "scale": 3]).contains("6 x 6"))
        #expect(ImageInfo.size(of: try Data(contentsOf: root.appendingPathComponent("s/art-center.png"))) == PixelSize(width: 6, height: 6))
        #expect(try run("read_file", ["folder": path("s"), "file": "art-center.png"]).contains("[picture]"))
        refuses("draw_picture", ["folder": path("s"), "file": "npmenu.bmp", "rows": rows, "palette": palette], "transparent")
        try run("draw_picture", ["folder": path("s"), "file": "npmenu.bmp", "rows": ["ab", "ba"], "palette": ["a": "#102030", "b": "#405060"]])
        #expect(BMPInfo.size(of: try Data(contentsOf: root.appendingPathComponent("s/npmenu.bmp"))) == PixelSize(width: 2, height: 2))
        #expect(try run("check_project", ["folder": path("s")]).contains("No problems"))
        refuses("draw_picture", ["folder": path("s"), "file": "art-center.png", "rows": ["ab", "a"], "palette": ["a": "#fff", "b": "#000"]], "same length")
        refuses("draw_picture", ["folder": path("s"), "file": "art-center.png", "rows": ["x"], "palette": ["a": "#fff"]], "“x”")
        refuses("draw_picture", ["folder": path("s"), "file": "art-center.png", "rows": ["a"], "palette": ["a": "red"]], "red")
        refuses("draw_picture", ["folder": path("s"), "file": "art-center.jpg", "rows": ["a"], "palette": ["a": "#fff"]], ".png")
        refuses("draw_picture", ["folder": path("s"), "file": "art-center.png", "rows": ["a"], "palette": ["a": "#fff"], "scale": 4000], "scale")
    }

    @Test func aProjectWithErrorsIsNotPacked() throws {
        try run("create_project", ["kind": "plugin", "folder": path("p"), "name": "P"])
        try run("write_file", ["folder": path("p"), "file": "main.js", "text": "function ("])
        refuses("pack_project", ["folder": path("p")], "JavaScript")
        #expect(try run("check_project", ["folder": path("p")]).contains("main.js:1"))
        try run("create_project", ["kind": "skin", "folder": path("s"), "name": "S"])
        try run("write_file", ["folder": path("s"), "file": "art-center.png", "text": "no picture"])
        refuses("pack_project", ["folder": path("s")], "art-center.png")
    }

    @Test func thePreviewGetsWhatWasAsked() throws {
        try run("create_project", ["kind": "theme", "folder": path("t"), "name": "T"])
        #expect(try run("preview_project", ["folder": path("t"), "width": 900, "appearance": "dark", "text": "hi", "text_type": "swift", "theme": "t"]) == "shown")
        #expect(previews == [PreviewRequest(folder: path("t"), kind: .theme, width: 900, appearance: "dark", text: "hi", textType: "swift", theme: "t")])
        refuses("preview_project", ["folder": path("t"), "width": 9], "width")
        refuses("preview_project", ["folder": path("t"), "command": "a.b"], "command")
    }

    @Test func guides() throws {
        let skin = try run("read_guide", ["topic": "skin"]), theme = try run("read_guide", ["topic": "theme"]), plugin = try run("read_guide", ["topic": "plugin"])
        #expect(skin.contains("ArtStrength") && skin.contains("Title bar") && skin.contains("Close button"))
        #expect(theme.contains("lineHighlight") && theme.contains("punctuation") && !theme.contains("n4m.process") && theme.contains("apiVersion"))
        #expect(plugin.contains("n4m.commands") && plugin.contains("Permissions"))
        for guide in [skin, theme, plugin] { #expect(guide.prefix(1500).contains("Sections:")) }
        #expect(plugin.prefix(1500).contains("The JavaScript API"))
        let part = try run("read_guide", ["topic": "plugin", "section": "the javascript API"])
        #expect(part.contains("n4m.commands") && !part.contains("## Panels") && part.contains("Safety you can rely on"), "a section has its smaller ones")
        #expect(try run("read_guide", ["topic": "skin", "section": "Every part, its keys and its picture pieces"]).contains("Close button"))
        refuses("read_guide", ["topic": "theme", "section": "Panels"], "Syntax colours")
    }
}
