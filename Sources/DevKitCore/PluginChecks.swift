import Foundation
import JavaScriptCore
import NotepadCore

/// Something wrong in a skin, theme or plugin.
public struct ProjectProblem: Equatable, Sendable, CustomStringConvertible {
    public enum Severity: String, Sendable { case error, warning }
    public let severity: Severity
    public let file: String?
    public let line: Int?
    public let message: String

    public init(_ severity: Severity, _ file: String?, _ line: Int?, _ message: String) {
        self.severity = severity; self.file = file; self.line = line; self.message = message
    }

    public init(_ problem: Problem) { self.init(problem.severity == .error ? .error : .warning, problem.file, problem.line, problem.message) }

    public var description: String {
        "\(severity.rawValue): " + (file.map { $0 + (line.map { ":\($0)" } ?? "") + ": " } ?? "") + message
    }
}

/// Finds what the app would refuse, ignore or correct in a plugin or theme, without running it.
public enum PluginChecks {
    static let themeColors = ["page", "pageText", "titleBar", "inactiveTab", "activeTab", "menuStrip", "menuText", "hover", "border", "scrollTrack", "scrollThumb", "scrollThumbHover",
                              "arrow", "captionGlyph", "closeHover", "closeHoverGlyph", "selection", "caret", "statusBar", "statusText",
                              "lineHighlight", "gutter", "gutterText", "bracketMatch", "accent", "activityBar", "sideBar", "panel", "tabActive", "tabInactive"]
    private static let sizes = ["editorFontSize": 6.0...96, "menuHeight": 16...64, "titleBarHeight": 16...64, "borderWidth": 0...4]
    private static let themeKeys = Set(themeColors + Array(sizes.keys) + ["id", "label", "base", "editorFont", "uiFont", "syntax", "crisp"])
    private static let manifestKeys: Set = ["id", "name", "version", "apiVersion", "author", "description", "main", "activate", "tabs", "permissions", "fileScope", "hosts", "contributes"]
    private static let contributionKeys: Set = ["commands", "keybindings", "menus", "statusItems", "settings", "themes", "chrome", "grammars"]
    private static let chromeValues = ["titleBar": ["default", "hidden", "native"], "menuStrip": ["default", "hidden"], "statusBar": ["default", "hidden", "bottom", "top"], "windowFrame": ["default", "borderless"]]
    private static let namespaces: Set = ["commands", "documents", "editor", "workspace", "ui", "window", "settings", "storage", "files", "process", "net", "clipboard", "log"]
    private static let maxMainBytes = 4 * 1024 * 1024

    public static func check(files: [String: Data], links: [String], isTooLarge: Bool = false, isFontInstalled: (String) -> Bool) -> [ProjectProblem] {
        var list = Findings()
        if files.count > PluginPackage.maxFiles { list.add(.error, nil, nil, "There are more than \(PluginPackage.maxFiles) files, which is the limit.") }
        if isTooLarge || files.values.reduce(0, { $0 + $1.count }) > PluginPackage.maxTotalBytes { list.add(.error, nil, nil, "The files are larger than \(PluginPackage.maxTotalBytes / 1024 / 1024) MB together, which is the limit.") }
        for name in files.keys.sorted() where !PluginPackage.isSafe(name: name) { list.add(.error, name, nil, "The app does not accept this file name.") }
        for name in links { list.add(.warning, name, nil, "It is a link and is left out of the package.") }
        for (name, data) in files.sorted(by: { $0.key < $1.key }) where name.lowercased().hasSuffix(".js") {
            if let (line, message) = syntaxError(in: String(decoding: data, as: UTF8.self)) { list.add(.error, name, line, "JavaScript: \(message)") }
        }

        guard let data = files[PluginPackage.manifestName] else {
            list.add(.error, "plugin.json", nil, "There is no plugin.json.")
            return list.sorted
        }
        let text = Text(data)
        guard let root = object(data, text, "plugin.json", maxBytes: PluginManifest.maxBytes, &list) else { return list.sorted }
        let manifest: PluginManifest
        do { manifest = try PluginManifest.parse(data) } catch {
            list.add(.error, "plugin.json", line(of: error, text), describe(error, root))
            return list.sorted
        }
        for key in root.keys.sorted() where !manifestKeys.contains(key) { list.add(.warning, "plugin.json", text.line(ofKey: key), "The app does not know “\(key)” and ignores it.") }
        checkContributions(manifest, text, &list)
        checkProgram(manifest, files, text, &list)

        for spec in manifest.contributes.themes {
            guard let theme = files[spec.file] else { list.add(.error, "plugin.json", text.line(of: spec.file), "The theme “\(spec.label)” names \(spec.file), which is not in the folder."); continue }
            checkTheme(theme, spec.file, isFontInstalled, &list)
        }
        for spec in manifest.contributes.grammars {
            guard let grammar = files[spec.file] else { list.add(.error, "plugin.json", text.line(of: spec.file), "The language “\(spec.language)” names \(spec.file), which is not in the folder."); continue }
            guard object(grammar, Text(grammar), spec.file, maxBytes: SyntaxGrammar.maxBytes, &list) != nil else { continue }
            do { for warning in try SyntaxGrammar.parse(grammar).warnings { list.add(.warning, spec.file, nil, warning) } } catch let GrammarError.invalid(what) {
                list.add(.error, spec.file, nil, "The grammar cannot be used: \(what) is missing or not valid.")
            } catch { list.add(.error, spec.file, nil, "The grammar cannot be used.") }
        }
        return list.sorted
    }

    // MARK: plugin.json

    private static func checkContributions(_ manifest: PluginManifest, _ text: Text, _ list: inout Findings) {
        func warn(_ line: Int?, _ message: String) { list.add(.warning, "plugin.json", line, message) }
        let c = manifest.contributes, commands = Set(c.commands.map(\.id)), mayWindow = manifest.permissions.contains(.window)
        for key in c.raw.keys.sorted() where !contributionKeys.contains(key) { warn(text.line(ofKey: key), "The app does not know “\(key)” in “contributes” and ignores it.") }

        let builtIn = Set(MenuModel.menus.flatMap { shortcuts(in: $0.entries) })
        for binding in c.keybindings {
            let line = text.line(of: binding.key)
            if !commands.contains(binding.command) { warn(text.line(of: binding.command), "The shortcut \(binding.key) runs “\(binding.command)”, which is not in “commands”.") }
            if let shortcut = KeyBinding.parse(binding.key) {
                if builtIn.contains(shortcut), !manifest.permissions.contains(.keysOverride) { warn(line, "The shortcut \(binding.key) belongs to a built-in command, so it is ignored. Choose another, or ask for the “keys:override” permission.") }
            } else { warn(line, "“\(binding.key)” is not a shortcut. Write it like cmd+shift+h; a plain letter needs cmd or ctrl.") }
            if let when = binding.when, WhenClause(when) == nil { warn(text.line(of: when), "The condition “\(when)” cannot be read, so the shortcut is ignored.") }
        }
        for (menu, items) in c.menus.sorted(by: { $0.key < $1.key }) {
            for item in items where !commands.contains(item.command) { warn(text.line(of: item.command), "The \(menu) menu shows “\(item.command)”, which is not in “commands”.") }
        }
        for name in c.hideMenuItems where AppAction(rawValue: name) == nil { warn(text.line(of: name), "There is no built-in menu item “\(name)” to hide.") }
        if !c.hideMenuItems.isEmpty, !mayWindow { warn(text.line(ofKey: "hide"), "Hiding menu items needs the “window” permission.") }

        if let chrome = c.raw["chrome"] {
            for (key, value) in (chrome.object ?? [:]).sorted(by: { $0.key < $1.key }) {
                guard let choices = chromeValues[key] else { warn(text.line(ofKey: key), "The app does not know “\(key)” in “chrome” and ignores it."); continue }
                if !choices.contains(value.string ?? "") { warn(text.line(ofKey: key), "“\(value.string ?? "")” is not a choice for “\(key)”. Use \(choices.joined(separator: ", ")).") }
            }
            if !mayWindow { warn(text.line(ofKey: "chrome"), "Changing the window with “chrome” needs the “window” permission.") }
        }
        if manifest.tabs, !mayWindow { warn(text.line(ofKey: "tabs"), "Turning on tabs needs the “window” permission.") }
        let types = ["string", "number", "boolean", "choice"]
        for (key, setting) in c.settings.sorted(by: { $0.key < $1.key }) where !types.contains(setting.type) {
            warn(text.line(ofKey: key), "The setting “\(key)” has the type “\(setting.type)”. Use \(types.joined(separator: ", ")).")
        }
        let themes = c.raw["themes"]?.array ?? []
        if themes.count != c.themes.count { warn(text.line(ofKey: "themes"), "\(themes.count - c.themes.count) of the themes are ignored. Each needs an id, a label and a .json file inside the folder.") }
        let grammars = c.raw["grammars"]?.array ?? []
        if grammars.count != c.grammars.count { warn(text.line(ofKey: "grammars"), "\(grammars.count - c.grammars.count) of the languages are ignored. Each needs a language and a .json file inside the folder.") }
        if manifest.permissions.contains(.network), manifest.hosts.isEmpty { warn(text.line(of: "network"), "The “network” permission reaches nothing until “hosts” lists the servers.") }
    }

    private static func shortcuts(in entries: [MenuEntry]) -> [Shortcut] {
        entries.flatMap { entry -> [Shortcut] in
            switch entry {
            case let .item(_, _, shortcut, _): return shortcut.map { [$0] } ?? []
            case let .submenu(_, entries): return shortcuts(in: entries)
            default: return []
            }
        }
    }

    // MARK: the program

    private static func checkProgram(_ manifest: PluginManifest, _ files: [String: Data], _ text: Text, _ list: inout Findings) {
        guard let main = manifest.main else {
            if let first = manifest.contributes.commands.first { list.add(.warning, "plugin.json", text.line(of: first.id), "The commands do nothing, because there is no “main” program.") }
            for permission in manifest.permissions where permission != .window { list.add(.warning, "plugin.json", text.line(of: permission.rawValue), "It asks for “\(permission.rawValue)”, but has no program that could use it.") }
            return
        }
        guard let data = files[main] else { list.add(.error, "plugin.json", text.line(ofKey: "main"), "“main” names \(main), which is not in the folder."); return }
        if data.count > maxMainBytes { list.add(.error, main, nil, "The program is larger than \(maxMainBytes / 1024 / 1024) MB, which is the limit.") }
        let code = withoutComments(String(decoding: data, as: UTF8.self)), index = LineIndex(code)
        // A program may put the names together ('notes.' + name), so the last part alone counts too.
        func mentions(_ id: String) -> Bool {
            code.contains(id) || code.range(of: "\\b" + NSRegularExpression.escapedPattern(for: String(id.split(separator: ".").last ?? "")) + "\\b", options: .regularExpression) != nil
        }
        for command in manifest.contributes.commands where !mentions(command.id) { list.add(.warning, main, nil, "The command “\(command.id)” is never registered with n4m.commands.register, so it does nothing.") }

        var used: Set<PluginPermission> = [], told: Set<String> = []
        let pattern = try! NSRegularExpression(pattern: #"\bn4m\.(\w+)(?:\.(\w+))?"#), all = code as NSString
        for match in pattern.matches(in: code, range: NSRange(location: 0, length: all.length)) {
            let space = all.substring(with: match.range(at: 1)), method = match.range(at: 2).length > 0 ? all.substring(with: match.range(at: 2)) : "", line = index.line(at: match.range.location)
            guard namespaces.contains(space) else {
                if told.insert(space).inserted { list.add(.warning, main, line, "There is no n4m.\(space).") }
                continue
            }
            guard !method.isEmpty, let needed = PluginRuntime.requiredPermission(namespace: space, method: method) else { continue }
            used.insert(needed)
            if !manifest.permissions.contains(needed), told.insert(needed.rawValue).inserted { list.add(.warning, main, line, "n4m.\(space).\(method) fails without the “\(needed.rawValue)” permission in plugin.json.") }
        }
        let c = manifest.contributes
        if c.raw["chrome"] != nil || !c.hideMenuItems.isEmpty || manifest.tabs || code.contains("newTab") { used.insert(.window) }
        if !c.keybindings.isEmpty { used.insert(.keysOverride) }
        let showsHTML = code.range(of: #"type['"]?\s*:\s*['"]html['"]"#, options: .regularExpression)
        if let showsHTML {
            used.insert(.uiHTML)
            if !manifest.permissions.contains(.uiHTML) { list.add(.warning, main, index.line(at: showsHTML.lowerBound.utf16Offset(in: code)), "A web page in a panel needs the “ui:html” permission in plugin.json.") }
        }
        for permission in manifest.permissions where !used.contains(permission) { list.add(.warning, "plugin.json", text.line(of: permission.rawValue), "It asks for “\(permission.rawValue)” but does not seem to use it. People see every permission before they turn a plugin on.") }
    }

    /// The code with comments blanked, so that places stay where they are.
    static func withoutComments(_ code: String) -> String {
        var out = Array(code.utf16), i = 0
        let slash = UInt16(47), star = UInt16(42), backslash = UInt16(92), newline = UInt16(10), space = UInt16(32)
        while i < out.count {
            let c = out[i], next = i + 1 < out.count ? out[i + 1] : 0
            if c == 34 || c == 39 || c == 96 {   // " ' `
                i += 1
                while i < out.count, out[i] != c, c == 96 || out[i] != newline { i += out[i] == backslash ? 2 : 1 }
            } else if c == slash, next == slash {
                while i < out.count, out[i] != newline { out[i] = space; i += 1 }
                continue
            } else if c == slash, next == star {
                while i < out.count, !(out[i] == star && i + 1 < out.count && out[i + 1] == slash) { if out[i] != newline { out[i] = space }; i += 1 }
                for j in i..<min(i + 2, out.count) { out[j] = space }
            }
            i += 1
        }
        return String(decoding: out, as: UTF16.self)
    }

    /// Reads the program without running it.
    static func syntaxError(in code: String) -> (line: Int, message: String)? {
        guard let context = JSContext() else { return nil }
        let source = JSStringCreateWithCFString(code as CFString)
        defer { JSStringRelease(source) }
        var thrown: JSValueRef?
        guard !JSCheckScriptSyntax(context.jsGlobalContextRef, source, nil, 1, &thrown), let thrown, let error = JSValue(jsValueRef: thrown, in: context) else { return nil }
        return (Int(error.objectForKeyedSubscript("line")?.toInt32() ?? 1), error.toString() ?? "syntax error")
    }

    // MARK: themes

    private static func checkTheme(_ data: Data, _ file: String, _ isFontInstalled: (String) -> Bool, _ list: inout Findings) {
        let text = Text(data)
        guard let root = object(data, text, file, maxBytes: PluginTheme.maxBytes, &list) else { return }
        func add(_ severity: ProjectProblem.Severity, _ key: String?, _ message: String) { list.add(severity, file, key.flatMap(text.line(ofKey:)), message) }
        for (key, limit) in [("id", 64), ("label", 100)] {
            let value = root[key]?.string ?? ""
            if value.isEmpty || value.count > limit { add(.error, key, "The theme needs “\(key)”, a text of 1 to \(limit) characters.") }
        }
        if let base = root["base"], base != .string("light"), base != .string("dark") { add(.warning, "base", "“\(base.string ?? "")” is not a base. Use light or dark.") }
        for key in root.keys.sorted() where !themeKeys.contains(key) { add(.warning, key, "The app does not know “\(key)” and ignores it.") }

        var colors: [String: RGB] = [:]
        let syntax = root["syntax"]?.object ?? [:]
        for (key, value) in root.filter({ themeColors.contains($0.key) }).merging(syntax.filter { ThemeExtras.syntaxScopes.contains($0.key) }.map { ("syntax." + $0.key, $0.value) }, uniquingKeysWith: { a, _ in a }) {
            let name = key.hasPrefix("syntax.") ? String(key.dropFirst(7)) : key
            if let color = value.string.flatMap(rgb) { colors[key] = color } else { add(.error, name, "“\(value.string ?? "")” for “\(name)” is not a colour. Write #RRGGBB or #RGB.") }
        }
        for key in syntax.keys.sorted() where !ThemeExtras.syntaxScopes.contains(key) { add(.warning, key, "There is no syntax colour “\(key)”. Known: \(ThemeExtras.syntaxScopes.joined(separator: ", ")).") }
        for key in ["editorFont", "uiFont"] {
            if let font = root[key]?.string, !isFontInstalled(font) { add(.warning, key, "The font “\(font)” is not installed on this Mac, so it is ignored.") }
        }
        for (key, range) in sizes.sorted(by: { $0.key < $1.key }) {
            guard let value = root[key] else { continue }
            if value.number.map(range.contains) != true { add(.warning, key, "“\(key)” must be a number from \(Int(range.lowerBound)) to \(Int(range.upperBound)).") }
        }

        guard let theme = try? PluginTheme.parse(data, fallback: .light) else { return }
        let base = theme.base
        for (key, now, back) in [("pageText", base.pageText, "page"), ("caret", base.caret, "page"), ("menuText", base.menuText, "menuStrip"), ("statusText", base.statusText, "statusBar"),
                                 ("arrow", base.arrow, "scrollTrack"), ("captionGlyph", base.captionGlyph, "titleBar")] {
            if let wanted = colors[key], wanted != now { add(.warning, key, "“\(key)” is too faint on “\(back)” (under 3:1), so the app uses another colour.") }
        }
        for scope in ThemeExtras.syntaxScopes {
            if let color = colors["syntax." + scope], color.contrastRatio(with: base.page) < 3 { add(.warning, scope, "The syntax colour “\(scope)” is too faint on the page (under 3:1), so the app uses the text colour.") }
        }
    }

    private static func rgb(_ text: String) -> RGB? {
        var hex = text.hasPrefix("#") ? String(text.dropFirst()) : text
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(hex, radix: 16).map { RGB(hex: $0) }
    }

    // MARK: JSON

    private struct Text {
        let string: String
        private let index: LineIndex
        init(_ data: Data) { string = String(decoding: data, as: UTF8.self); index = LineIndex(string) }

        func line(atByte offset: Int) -> Int { index.line(at: String(decoding: Array(string.utf8).prefix(offset), as: UTF8.self).utf16.count) }
        func line(of value: String) -> Int? { line(matching: "\"" + NSRegularExpression.escapedPattern(for: value) + "\"") }
        func line(ofKey key: String) -> Int? { line(matching: "\"" + NSRegularExpression.escapedPattern(for: key) + "\"\\s*:") }
        private func line(matching pattern: String) -> Int? {
            string.range(of: pattern, options: .regularExpression).map { index.line(at: $0.lowerBound.utf16Offset(in: string)) }
        }
    }

    private static func object(_ data: Data, _ text: Text, _ file: String, maxBytes: Int, _ list: inout Findings) -> [String: JSONValue]? {
        guard data.count <= maxBytes else { list.add(.error, file, nil, "The file is larger than \(maxBytes / 1024) KB, which is the limit."); return nil }
        do {
            guard let object = JSONValue(any: try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)).object else { list.add(.error, file, nil, "The file must hold one JSON object: { … }."); return nil }
            return object
        } catch {
            let info = (error as NSError).userInfo, place = (info["NSJSONSerializationErrorIndex"] as? Int).map(text.line(atByte:))
            list.add(.error, file, place, "This is not valid JSON. \(info[NSDebugDescriptionErrorKey] as? String ?? "")")
            return nil
        }
    }

    private static func line(of error: Error, _ text: Text) -> Int? {
        guard case let ManifestError.invalid(key) = error else { return nil }
        return text.line(ofKey: key.split(separator: ".").last.map(String.init) ?? key)
    }

    private static func describe(_ error: Error, _ root: [String: JSONValue]) -> String {
        switch error {
        case let ManifestError.missing(key): return "“\(key)” is missing."
        case ManifestError.invalid("id"): return "“id” must be 1 to 100 lowercase letters, digits, dots or dashes, such as com.you.my-plugin."
        case ManifestError.invalid("permissions"):
            let wrong = (root["permissions"]?.array ?? []).compactMap(\.string).filter { PluginPermission(rawValue: $0) == nil }
            return "“permissions” has " + (wrong.isEmpty ? "something that is not a permission" : wrong.map { "“\($0)”" }.joined(separator: ", ")) + ". Known: \(PluginPermission.allCases.map(\.rawValue).joined(separator: ", "))."
        case ManifestError.invalid("hosts"): return "“hosts” is a list of names such as api.example.com or *.example.com."
        case ManifestError.invalid("main"): return "“main” must be a path inside the folder."
        case ManifestError.invalid("activate"): return "“activate” is startup, onCommand or onLanguage:swift."
        case let ManifestError.invalid(key): return "“\(key)” does not have the form the guide describes."
        case let ManifestError.unsupportedAPI(version): return "It asks for plugin API \(version). This app has \(PluginManifest.currentAPI)."
        default: return "The app cannot read it."
        }
    }

    private struct Findings {
        private var list: [ProjectProblem] = []
        mutating func add(_ severity: ProjectProblem.Severity, _ file: String?, _ line: Int?, _ message: String) { list.append(ProjectProblem(severity, file, line, message)) }
        var sorted: [ProjectProblem] {
            list.sorted { a, b in (a.severity == .error ? 0 : 1, a.file ?? "", a.line ?? 0, a.message) < (b.severity == .error ? 0 : 1, b.file ?? "", b.line ?? 0, b.message) }
        }
    }
}
