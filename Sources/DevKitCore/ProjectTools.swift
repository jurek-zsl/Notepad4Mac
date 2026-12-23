import Foundation
import NotepadCore

public enum ProjectKind: String, Codable, Sendable, CaseIterable {
    case skin, theme, plugin

    /// What the folder holds, or nil if it is no project.
    public static func of(_ folder: URL) -> ProjectKind? {
        if let data = try? Data(contentsOf: folder.appendingPathComponent(PluginPackage.manifestName)) {
            guard let manifest = try? PluginManifest.parse(data) else { return .plugin }
            return manifest.main == nil && !(manifest.contributes.raw["themes"]?.array ?? []).isEmpty ? .theme : .plugin
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.contains { SkinCatalog.fileNames.contains($0.lowercased()) } ? .skin : nil
    }
}

/// What an assistant wants to see. It goes from the windowless program to the app.
public struct PreviewRequest: Codable, Equatable, Sendable {
    public var folder: String
    public var kind: ProjectKind
    public var width, height: Int?
    /// light or dark
    public var appearance: String?
    /// windows or macos
    public var windowStyle: String?
    public var text: String?
    /// A file extension, for syntax colours.
    public var textType: String?
    /// The id of one of the project's themes.
    public var theme: String?
    public var command: String?

    public init(folder: String, kind: ProjectKind, width: Int? = nil, height: Int? = nil, appearance: String? = nil, windowStyle: String? = nil, text: String? = nil, textType: String? = nil, theme: String? = nil, command: String? = nil) {
        self.folder = folder; self.kind = kind; self.width = width; self.height = height; self.appearance = appearance
        self.windowStyle = windowStyle; self.text = text; self.textType = textType; self.theme = theme; self.command = command
    }
}

/// What the app answers. A preview takes a moment, so the answer is asked for until it is there.
public struct PreviewReply: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case working, done, failed
        /// The person has to allow the plugin first.
        case waiting
    }
    public var state: State
    public var text: String
    public var png: Data?
    public init(_ state: State, _ text: String = "", png: Data? = nil) { self.state = state; self.text = text; self.png = png }
}

/// The tools an assistant gets.
public final class ProjectTools {
    public struct Resources {
        let guides, skins: URL
        /// Folders nothing may be written to: the everyday app's own.
        let offLimits: [URL]
        public init(guides: URL, skins: URL, offLimits: [URL]) { self.guides = guides; self.skins = skins; self.offLimits = offLimits }
    }

    public static let instructions = """
        This is Notepad4Mac DevKit. It makes skins, themes and plugins for Notepad4Mac, a Notepad for the Mac.

        Which one: a theme changes colours, fonts and sizes (JSON only). A skin also has pictures: art in the page, tiles and picture buttons. A plugin is JavaScript that adds commands, panels and behaviour.

        How to work:
        1. read_guide for the kind you make. Do not guess file names, keys or API calls: the app ignores what it does not know.
        2. create_project in a folder the person agreed to, or use their existing one.
        3. Edit the files with your own tools, or with write_file and draw_picture.
        4. check_project until there are no problems. Every warning is something the app ignores or corrects, so it will not look as written.
        5. preview_project and look at the picture closely: is the text easy to read, is anything cut off, does it look as asked, in every state that matters? Improve it and look again.
        6. pack_project, then tell the person where the package is and how to install it.

        A plugin only runs after the person accepted its permissions in the DevKit window. If preview_project says it is waiting for that, tell them and call it again afterwards. Ask for as few permissions as possible.
        You cannot install anything into their everyday Notepad4Mac; that is theirs to do.
        """

    private let resources: Resources
    private let isFontInstalled: (String) -> Bool
    private let throwAway: (URL) throws -> Void
    private let preview: (PreviewRequest) throws -> MCPResult

    public init(resources: Resources, isFontInstalled: @escaping (String) -> Bool,
                throwAway: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }, preview: @escaping (PreviewRequest) throws -> MCPResult) {
        self.resources = resources; self.isFontInstalled = isFontInstalled; self.throwAway = throwAway; self.preview = preview
    }

    // MARK: the list

    public var all: [MCPTool] {
        let folder: [String: Any] = ["type": "string", "description": "The project's folder, as a full path."]
        let file: [String: Any] = ["type": "string", "description": "A path inside the project, such as notepad.txt or themes/dusk.json."]
        func text(_ description: String) -> [String: Any] { ["type": "string", "description": description] }
        func choice(_ values: [String], _ description: String) -> [String: Any] { ["type": "string", "enum": values, "description": description] }
        func number(_ description: String) -> [String: Any] { ["type": "integer", "description": description] }
        let kinds = ProjectKind.allCases.map(\.rawValue)
        return [
            MCPTool(name: "read_guide", title: "Read the guide", description: "The documentation for making a skin, a theme or a plugin: every file, key, limit and API call. Read it before you write anything.",
                    properties: ["topic": choice(kinds, "What you are making."), "section": text("Only the section with this heading. The whole guide if left out; use this if some of it was cut off.")],
                    required: ["topic"], readOnly: true) { [self] in MCPResult([.text(try guide(topic: $0["topic"] as! String, section: $0["section"] as? String))]) },
            MCPTool(name: "create_project", title: "Create a project", description: "Makes a new folder with a small, working skin, theme or plugin to build on.", properties: [
                "kind": choice(kinds, "What to make."), "folder": text("The new folder, as a full path. It must not exist yet, or be empty."), "name": text("Its name, as people will see it."),
                "author": text("Who makes it."), "start_from": choice(skinNames, "For a skin: copy this bundled skin instead of starting empty."),
            ], required: ["kind", "folder", "name"], readOnly: false, call: create),
            MCPTool(name: "list_files", title: "List files", description: "The files of a project.", properties: ["folder": folder], required: ["folder"], readOnly: true, call: list),
            MCPTool(name: "read_file", title: "Read a file", description: "A project's file. A picture comes back as a picture.", properties: ["folder": folder, "file": file], required: ["folder", "file"], readOnly: true, call: read),
            MCPTool(name: "write_file", title: "Write a file", description: "Writes a whole text file into a project and checks the project. Replaces the file if it is there.",
                    properties: ["folder": folder, "file": file, "text": text("The whole new contents.")], required: ["folder", "file", "text"], readOnly: false, call: write),
            MCPTool(name: "remove_file", title: "Remove a file", description: "Moves a file of a project to the Trash and checks the project.", properties: ["folder": folder, "file": file], required: ["folder", "file"], readOnly: false, call: remove),
            MCPTool(name: "draw_picture", title: "Draw a picture", description: "Draws pixel art from rows of characters and saves it as a .png (may be transparent) or .bmp. Each character is one pixel and stands for a colour of the palette; a dot is transparent.", properties: [
                "folder": folder, "file": file, "rows": ["type": "array", "items": ["type": "string"], "description": "The rows from top to bottom, all of the same length."],
                "palette": ["type": "object", "additionalProperties": ["type": "string"], "description": "Colours by character, such as {\"a\": \"#FF8800\", \"b\": \"#00000080\"}."],
                "scale": number("How many pixels wide each character is, 1 to 32. 1 if left out."),
            ], required: ["folder", "file", "rows", "palette"], readOnly: false, call: draw),
            MCPTool(name: "check_project", title: "Check a project", description: "Finds everything the app would refuse (errors) or ignore or correct (warnings), with file and line. Does not run the plugin.", properties: ["folder": folder], required: ["folder"], readOnly: true) { [self] in
                let (url, kind) = try project($0)
                return MCPResult([.text(try report(url, kind))])
            },
            MCPTool(name: "preview_project", title: "Preview a project", description: "Shows the project in the DevKit's window on this Mac and returns a picture of it, with the problems and, for a plugin, its log. Settings stay until you change them.", properties: [
                "folder": folder, "width": number("Window width in points, 300 to 2000. A plugin's status items need about 800."), "height": number("Window height in points, 200 to 1400."),
                "appearance": choice(["light", "dark"], "The look behind the skin or theme."), "window_style": choice(["windows", "macos"], "The app's own title bar, or the Mac's."),
                "text": text("The text to show in the page."), "text_type": text("A file extension such as swift or md, to show the text with syntax colours."),
                "theme": text("For a project with several themes: the id of the one to show. The first if left out."),
                "command": text("For a plugin: the id of one of its commands to run first."),
            ], required: ["folder"], readOnly: false, call: show),
            MCPTool(name: "pack_project", title: "Pack a project", description: "Makes the file to share: .npsz for a skin, .n4mplugin for a theme or plugin. Refuses a project with errors.", properties: [
                "folder": folder, "output": text("Where to save it, as a full path: a folder or a file. Next to the project if left out."), "replace": ["type": "boolean", "description": "Replace a file that is there."],
            ], required: ["folder"], readOnly: false, call: pack),
        ]
    }

    // MARK: folders and files

    /// The path with every link followed, also when its end does not exist yet.
    private func real(_ url: URL) -> URL {
        var base = url.standardizedFileURL, rest: [String] = []
        while base.path != "/" {
            if let path = realpath(base.path, nil) { defer { free(path) }; base = URL(fileURLWithPath: String(cString: path)); break }
            rest.insert(base.lastPathComponent, at: 0)
            base.deleteLastPathComponent()
        }
        return rest.reduce(base) { $0.appendingPathComponent($1) }
    }

    private func fullPath(_ text: Any?) throws -> URL {
        let path = ((text as? String ?? "") as NSString).expandingTildeInPath
        guard path.hasPrefix("/") else { throw ToolError("“\(text as? String ?? "")” is not a full path.") }
        return URL(fileURLWithPath: path).standardizedFileURL
    }

    private func allowWriting(to url: URL) throws {
        // Names on a Mac's disk usually ignore case.
        let place = real(url).path.lowercased()
        for folder in resources.offLimits.map({ real($0).path.lowercased() }) where place == folder || place.hasPrefix(folder + "/") {
            throw ToolError("This folder belongs to the person's everyday Notepad4Mac, so nothing is written there. Use a folder of its own; they install the finished package themselves.")
        }
    }

    private func project(_ arguments: [String: Any]) throws -> (URL, ProjectKind) {
        let url = try fullPath(arguments["folder"])
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { throw ToolError("There is no folder \(url.path).") }
        guard let kind = ProjectKind.of(url) else { throw ToolError("This folder is no project: it has neither plugin.json nor a skin file such as notepad.txt. Use create_project.") }
        return (url, kind)
    }

    /// A file of the project, never one outside it or one reached through a link.
    private func place(_ arguments: [String: Any], in folder: URL, _ kind: ProjectKind, writing: Bool) throws -> URL {
        var name = arguments["file"] as? String ?? ""
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        guard PluginPackage.isSafe(name: name), !name.hasSuffix("/"), !parts.contains(where: { $0.hasPrefix(".") }) else { throw ToolError("“\(name)” is not a path inside the project.") }
        if kind == .skin {
            // On disk the name may be written in another case.
            name = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).first { $0.lowercased() == name.lowercased() } ?? name
            if writing, !SkinCatalog.fileNames.contains(name.lowercased()) { throw ToolError("A skin has no use for “\(name)”. Its files are: \(SkinCatalog.fileNames.sorted().joined(separator: ", ")).") }
        }
        let url = folder.appendingPathComponent(name)
        guard real(url).path == real(folder).appendingPathComponent(name).path else { throw ToolError("“\(name)” is a link or lies behind one, so it is left alone.") }
        if writing { try allowWriting(to: url) }
        return url
    }

    private func save(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private func list(_ arguments: [String: Any]) throws -> MCPResult {
        let (folder, kind) = try project(arguments)
        let files = try PluginFolder(folder).files.sorted { $0.key < $1.key }
        let lines = files.map { "\($0.key)  \($0.value.count) bytes" + (kind == .skin && !SkinCatalog.fileNames.contains($0.key.lowercased()) ? "  (not part of the skin)" : "") }
        return MCPResult([.text("A \(kind.rawValue) in \(folder.path)\n" + lines.joined(separator: "\n"))])
    }

    private func read(_ arguments: [String: Any]) throws -> MCPResult {
        let (folder, kind) = try project(arguments), url = try place(arguments, in: folder, kind, writing: false)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path), attributes[.type] as? FileAttributeType == .typeRegular else { throw ToolError("There is no file “\(arguments["file"] ?? "")”.") }
        guard attributes[.size] as? Int ?? 0 <= ZipLimits().maxEntryBytes else { throw ToolError("The file is too large to read.") }
        let data = try Data(contentsOf: url)
        if ["png", "bmp"].contains(url.pathExtension.lowercased()) {
            guard let size = ImageInfo.size(of: data) ?? BMPInfo.size(of: data), let png = PixelPicture.png(from: data) else { throw ToolError("It is not a readable picture.") }
            return MCPResult([.text("\(size.width) x \(size.height) pixels"), .image(png, "image/png")])
        }
        guard !data.contains(0) else { throw ToolError("It is not a text file.") }
        return MCPResult([.text(ProjectText(data: data).string)])
    }

    private func write(_ arguments: [String: Any]) throws -> MCPResult {
        let (folder, kind) = try project(arguments), url = try place(arguments, in: folder, kind, writing: true)
        try save(Data((arguments["text"] as! String).utf8), to: url)
        return MCPResult([.text("Saved \(url.lastPathComponent).\n" + (try report(folder, ProjectKind.of(folder) ?? kind)))])
    }

    private func remove(_ arguments: [String: Any]) throws -> MCPResult {
        let (folder, kind) = try project(arguments), url = try place(arguments, in: folder, kind, writing: true), name = url.lastPathComponent
        guard try FileManager.default.fileExists(atPath: url.path) && url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw ToolError("There is no file “\(arguments["file"] ?? "")”.") }
        let left = try PluginFolder(folder).files.keys.map { $0.lowercased() }.filter { $0 != (arguments["file"] as? String ?? "").lowercased() }
        guard kind == .skin ? left.contains(where: SkinCatalog.fileNames.contains) : left.contains("plugin.json") else { throw ToolError("Without \(name) this would be no project.") }
        try throwAway(url)
        return MCPResult([.text("Moved \(name) to the Trash.\n" + (try report(folder, ProjectKind.of(folder) ?? kind)))])
    }

    private func draw(_ arguments: [String: Any]) throws -> MCPResult {
        let (folder, kind) = try project(arguments), url = try place(arguments, in: folder, kind, writing: true)
        guard let rows = arguments["rows"] as? [String], let palette = arguments["palette"] as? [String: String] else { throw ToolError("“rows” is a list of texts and “palette” has a colour text for each character.") }
        let picture = try PixelPicture(rows: rows, palette: palette, scale: arguments["scale"] as? Int ?? 1)
        switch url.pathExtension.lowercased() {
        case "png": try save(picture.png(), to: url)
        case "bmp": try save(picture.bmp(), to: url)
        default: throw ToolError("The file's name must end in .png or .bmp.")
        }
        return MCPResult([.text("Saved \(url.lastPathComponent), \(picture.size.width) x \(picture.size.height) pixels.\n" + (try report(folder, kind))), .image(try picture.png(), "image/png")])
    }

    // MARK: projects

    private var skinNames: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: resources.skins.path)) ?? []).filter { $0.hasSuffix(".npsz") }.map { String($0.dropLast(5)) }.sorted()
    }

    private func create(_ arguments: [String: Any]) throws -> MCPResult {
        let folder = try fullPath(arguments["folder"]), kind = ProjectKind(rawValue: arguments["kind"] as! String)!
        try allowWriting(to: folder)
        func oneLine(_ key: String) -> String { (arguments[key] as? String ?? "").components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
        let name = oneLine("name"), author = oneLine("author")
        guard !name.isEmpty, name.count <= 100 else { throw ToolError("“name” must be 1 to 100 characters.") }
        var files: [String: Data]
        switch kind {
        case .plugin: files = PluginTemplates.plugin(name: name, author: author)
        case .theme: files = PluginTemplates.theme(name: name, author: author)
        case .skin: files = SkinTemplates.blank(name: name, author: author)
        }
        if let start = arguments["start_from"] as? String {
            guard kind == .skin else { throw ToolError("Only a skin can start from a bundled skin.") }
            guard skinNames.contains(start) else { throw ToolError("There is no bundled skin “\(start)”. There are: \(skinNames.joined(separator: ", ")).") }
            files = SkinTemplates.renamed(try SkinPacker.unpack(Data(contentsOf: resources.skins.appendingPathComponent(start + ".npsz"))), name: name, author: author)
        }
        if let there = try? FileManager.default.contentsOfDirectory(atPath: folder.path), !there.allSatisfy({ $0.hasPrefix(".") }) { throw ToolError("The folder is not empty. Choose a new one.") }
        for (file, data) in files { try save(data, to: folder.appendingPathComponent(file)) }
        return MCPResult([.text("Created a \(kind.rawValue) in \(folder.path) with \(files.keys.sorted().joined(separator: ", ")).\nNext: read_guide, then edit the files.")])
    }

    /// The problems of a project, errors first.
    public func problems(_ folder: URL, _ kind: ProjectKind) throws -> [ProjectProblem] {
        guard kind == .skin else {
            let plugin = try PluginFolder(folder)
            return PluginChecks.check(files: plugin.files, links: plugin.links, isTooLarge: plugin.isTooLarge, isFontInstalled: isFontInstalled)
        }
        let skin = try SkinProject(folder: folder)
        return SkinChecks.check(files: skin.files, oversized: skin.oversized, unused: skin.unused, skipped: skin.skipped, context: SkinCheckContext(base: .light, art: [:], isFontInstalled: isFontInstalled)).map(ProjectProblem.init)
    }

    public static func describe(_ problems: [ProjectProblem]) -> String {
        problems.isEmpty ? "No problems." : problems.prefix(100).map(\.description).joined(separator: "\n") + (problems.count > 100 ? "\nand \(problems.count - 100) more" : "")
    }

    private func report(_ folder: URL, _ kind: ProjectKind) throws -> String { Self.describe(try problems(folder, kind)) }

    private func show(_ arguments: [String: Any]) throws -> MCPResult {
        let (folder, kind) = try project(arguments)
        func number(_ key: String, _ range: ClosedRange<Int>) throws -> Int? {
            guard let value = arguments[key] as? Int else { return nil }
            guard range.contains(value) else { throw ToolError("“\(key)” must be \(range.lowerBound) to \(range.upperBound).") }
            return value
        }
        let command = arguments["command"] as? String, text = arguments["text"] as? String
        if command != nil, kind != .plugin { throw ToolError("Only a plugin has a “command” to run.") }
        guard text?.utf8.count ?? 0 <= 200_000 else { throw ToolError("“text” is too long for a preview.") }
        return try preview(PreviewRequest(folder: folder.path, kind: kind, width: try number("width", 300...2000), height: try number("height", 200...1400), appearance: arguments["appearance"] as? String,
                                          windowStyle: arguments["window_style"] as? String, text: text, textType: arguments["text_type"] as? String, theme: arguments["theme"] as? String, command: command))
    }

    private func pack(_ arguments: [String: Any]) throws -> MCPResult {
        let (folder, kind) = try project(arguments)
        let errors = try problems(folder, kind).filter { $0.severity == .error }
        guard errors.isEmpty else { throw ToolError("Not packed. Fix these first:\n" + Self.describe(errors)) }
        let data: Data, name: String, fileExtension: String, install: String
        var leftOut: [String] = []
        if kind == .skin {
            let skin = try SkinProject(folder: folder), packed = try SkinPacker.pack(files: skin.files, oversized: skin.oversized, unused: skin.unused, skipped: skin.skipped)
            let title = skin.texts[.notepad].flatMap { SkinIni(text: $0).value("Name") } ?? ""
            name = try (try? SkinPacker.fileName(for: title)) ?? SkinPacker.fileName(for: folder.lastPathComponent)
            (data, leftOut, fileExtension) = (packed.data, packed.leftOut, SkinFormat.npsz.fileExtension)
            install = "View > Skins > Install Skin…"
        } else {
            let plugin = try PluginFolder(folder)
            (data, leftOut, fileExtension) = (try PluginPacker.pack(plugin.files), plugin.links, "n4mplugin")
            name = try PluginManifest.parse(plugin.files[PluginPackage.manifestName] ?? Data()).id + ".n4mplugin"
            install = kind == .theme ? "Plugins > Install Plugin…, turn it on in Plugins > Manage Plugins, then choose it in View > Themes" : "Plugins > Install Plugin…, then turn it on in Plugins > Manage Plugins"
        }
        var target = try arguments["output"].map(fullPath) ?? folder.deletingLastPathComponent()
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &isFolder), isFolder.boolValue { target.appendPathComponent(name) }
        if target.pathExtension.lowercased() != fileExtension { target.appendPathExtension(fileExtension) }
        try allowWriting(to: target)
        guard FileManager.default.fileExists(atPath: target.deletingLastPathComponent().path) else { throw ToolError("There is no folder \(target.deletingLastPathComponent().path).") }
        if arguments["replace"] as? Bool != true, FileManager.default.fileExists(atPath: target.path) { throw ToolError("\(target.path) is there already. Set “replace” to true if it may be replaced.") }
        try data.write(to: target, options: .atomic)
        return MCPResult([.text("Packed \(target.path) (\(data.count) bytes)." + (leftOut.isEmpty ? "" : "\nLeft out: \(leftOut.joined(separator: ", "))") + "\nTo install it, the person chooses \(install) in Notepad4Mac.")])
    }

    // MARK: the guide

    private func guide(topic: String, section wanted: String?) throws -> String {
        let whole = try guide(topic: topic), lines = whole.components(separatedBy: "\n")
        // The headings of examples do not count.
        var inCode = false, headings: [(line: Int, level: Int, title: String)] = []
        for (index, line) in lines.enumerated() {
            if line.hasPrefix("```") { inCode.toggle() }
            guard !inCode, let level = ["## ", "### "].firstIndex(where: line.hasPrefix) else { continue }
            headings.append((index, level, String(line.drop { $0 == "#" }.dropFirst()).replacingOccurrences(of: "`", with: "")))
        }
        let names = "Sections: " + headings.map(\.title).joined(separator: "; ")
        guard let wanted else { return names + "\n(read_guide with “section” reads one of them.)\n\n" + whole }
        let title = wanted.drop { $0 == "#" || $0 == " " }.replacingOccurrences(of: "`", with: "").lowercased()
        guard let found = headings.firstIndex(where: { $0.title.lowercased() == title }) else { throw ToolError("There is no such section. " + names) }
        let end = headings[(found + 1)...].first { $0.level <= headings[found].level }?.line ?? lines.count
        return lines[headings[found].line..<end].joined(separator: "\n")
    }

    private func guide(topic: String) throws -> String {
        func text(_ name: String) throws -> String { try String(contentsOf: resources.guides.appendingPathComponent(name), encoding: .utf8) }
        switch topic {
        case "skin": return try text("making-skins.md") + "\n\n" + Self.partsOfASkin
        case "plugin": return try text("making-plugins.md")
        default:
            let all = try text("making-plugins.md")
            return "# Making themes\n\nA theme is a plugin without JavaScript: plugin.json and one JSON file for each theme.\n\n"
                + ["## plugin.json", "## Themes", "### Syntax colours"].map { Self.section($0, of: all) }.joined(separator: "\n")
        }
    }

    /// A heading and what follows it, up to the next heading of any level.
    static func section(_ heading: String, of text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(of: heading) else { return "" }
        let end = lines[(start + 1)...].firstIndex { $0.hasPrefix("## ") || $0.hasPrefix("### ") } ?? lines.count
        return lines[start..<end].joined(separator: "\n")
    }

    /// What can be changed, and where each picture is cut from, straight from the app's own tables.
    static var partsOfASkin: String {
        var lines = ["## Every part, its keys and its picture pieces", "", "Rectangles are x, y, width, height in pixels from the top left corner of the file.", ""]
        for part in SkinCatalog.parts {
            lines.append("- **\(part.name)**")
            for (label, color) in part.colors {
                let keys = SkinCatalog.ownKeys(for: color)
                if !keys.isEmpty { lines.append("  - \(label): " + keys.map { "`\($0.name)` in \($0.file.rawValue)" }.joined(separator: ", else ")) }
            }
            for sprite in part.sprites { lines.append("  - \(sprite.label): \(sprite.file) at \(sprite.rect.x), \(sprite.rect.y), \(sprite.rect.width), \(sprite.rect.height)") }
            if let note = part.note { lines.append("  - \(note)") }
        }
        return lines.joined(separator: "\n")
    }
}
