import AppKit
import NotepadCore

struct BridgeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

/// Answers a plugin's calls into the app. Called on the plugin's own queue (never the main thread), after the runtime has
/// checked the permission; UI work hops to the main thread. The main thread never waits on a plugin queue, so this cannot deadlock.
final class JSBridge: PluginHostAPI, @unchecked Sendable {
    let manifest: PluginManifest
    let folder: URL

    init(manifest: PluginManifest, folder: URL) {
        self.manifest = manifest
        self.folder = folder
    }

    private func onMain<T>(_ body: () throws -> T) rethrows -> T {
        Thread.isMainThread ? try body() : try DispatchQueue.main.sync(execute: body)
    }

    // MARK: events

    func pluginEvent(plugin: String, kind: PluginEventKind, message: String) {
        DispatchQueue.main.async { PluginManager.shared.runtimeEvent(plugin: plugin, kind: kind) }
    }

    // MARK: synchronous calls

    func hostCall(plugin: String, namespace: String, method: String, args: [Any]) throws -> Any? {
        let id = manifest.id
        switch "\(namespace).\(method)" {
        case "commands.register":
            let name = try args.string(0, "command id")
            DispatchQueue.main.async { PluginManager.shared.registerDynamicCommand(plugin: id, id: name) }
            return nil
        case "commands.execute":
            let name = try args.string(0, "command id")
            let rest = Array(args.dropFirst())
            DispatchQueue.main.async { PluginManager.shared.runCommand(name, args: rest) }
            return nil

        case "settings.get": return setting(try args.string(0, "setting name"))
        case "settings.set": setSetting(try args.string(0, "setting name"), args.count > 1 ? args[1] : NSNull()); return nil
        case "settings.all": return Dictionary(uniqueKeysWithValues: manifest.contributes.settings.keys.map { ($0, setting($0) ?? NSNull()) })

        case "storage.get": return storage()[try args.string(0, "key")].flatMap(Self.fromJSON)
        case "storage.set":
            var all = storage()
            let key = try args.string(0, "key")
            if args.count < 2 || args[1] is NSNull { all[key] = nil } else { all[key] = try Self.toJSON(args[1]) }
            guard all.values.reduce(0, { $0 + $1.utf8.count }) <= 1_000_000 else { throw BridgeError("n4m.storage is full (1 MB)") }
            UserDefaults.standard.set(all, forKey: "pluginStorage.\(id)")
            return nil
        case "storage.remove":
            var all = storage()
            all[try args.string(0, "key")] = nil
            UserDefaults.standard.set(all, forKey: "pluginStorage.\(id)")
            return nil

        case "ui.statusItem":
            let item = try args.string(0, "status item id")
            let options = args.count > 1 ? (args[1] as? [String: Any] ?? [:]) : [:]
            let text = options["text"] as? String ?? "", tip = options["tooltip"] as? String ?? ""
            DispatchQueue.main.async { PluginManager.shared.setStatusItem(plugin: id, id: item, text: text, tooltip: tip) }
            return nil
        case "ui.panel":
            let value = JSONValue(any: args.first ?? NSNull())
            let spec: PanelSpec
            do { spec = try PanelSpec.parse(pluginID: id, value) } catch { throw BridgeError("n4m.ui.panel: \(Self.describe(error))") }
            if spec.view.containsHTML, !manifest.permissions.contains(.uiHTML) { throw BridgeError("A web view in a panel needs the \"ui:html\" permission") }
            DispatchQueue.main.async { PluginManager.shared.setPanel(spec) }
            return nil
        case "ui.panelUpdate":
            let panel = try args.string(0, "panel id")
            let view: ViewNode
            do { view = try ViewNode.parse(JSONValue(any: args.count > 1 ? args[1] : NSNull())) } catch { throw BridgeError("panel.update: \(Self.describe(error))") }
            if view.containsHTML, !manifest.permissions.contains(.uiHTML) { throw BridgeError("A web view in a panel needs the \"ui:html\" permission") }
            DispatchQueue.main.async { PluginManager.shared.updatePanel(plugin: id, id: panel, view: view) }
            return nil
        case "ui.panelShow", "ui.panelHide":
            let panel = try args.string(0, "panel id"), hide = method == "panelHide"
            DispatchQueue.main.async { PluginManager.shared.setPanelHidden(plugin: id, id: panel, hidden: hide) }
            return nil
        case "ui.panelDispose":
            let panel = try args.string(0, "panel id")
            DispatchQueue.main.async { PluginManager.shared.disposePanel(plugin: id, id: panel) }
            return nil
        case "window.showRegion":
            let names = Region.allCases.map(\.rawValue).joined(separator: ", ")
            guard let region = Region(rawValue: try args.string(0, "region")) else { throw BridgeError("Unknown region (use \(names))") }
            let visible = args.count > 1 ? (args[1] as? Bool ?? true) : true
            DispatchQueue.main.async { PluginManager.shared.setRegionVisible(region, visible) }
            return nil
        case "window.setRegionSize":
            let names = Region.allCases.filter { $0 != .activityBar }.map(\.rawValue).joined(separator: ", ")
            guard let region = Region(rawValue: try args.string(0, "region")), region != .activityBar else { throw BridgeError("Unknown region (use \(names))") }
            let size = (args.count > 1 ? args[1] as? NSNumber : nil)?.doubleValue
            if let size, !(size > 0) { throw BridgeError("A size is a share of the window (0.5) or a number of points (120)") }
            DispatchQueue.main.async { PluginManager.shared.setRegionSize(region, size, plugin: id) }
            return nil
        case "ui.toast":
            let text = try args.string(0, "message")
            DispatchQueue.main.async { ActionRouter.shared.activeController?.statusBar.flash(text) }
            return nil

        case "commands.list":
            return onMain { PluginManager.shared.allCommands.map { ["id": $0.id, "title": $0.title, "plugin": $0.plugin] as [String: Any] } }
        case "ui.setTheme":
            let wanted = args.first as? String
            let full = wanted.map { $0.contains("/") ? $0 : "\(id)/\($0)" }
            DispatchQueue.main.async { PluginManager.shared.selectTheme(full) }
            return nil
        case "editor.setFont":
            let name = try args.string(0, "font name")
            let size = (args.count > 1 ? args[1] as? NSNumber : nil)?.doubleValue ?? 13
            guard NSFont(name: name, size: size) != nil else { throw BridgeError("There is no font called “\(name)”") }
            DispatchQueue.main.async { PluginManager.shared.setPluginFont(plugin: id, name: name, size: min(max(size, 6), 72)) }
            return nil
        case "workspace.folders": return onMain { PluginManager.shared.workspace(of: id).folders.map(\.path) }
        case "workspace.removeFolder":
            let path = try Self.path(args).path
            onMain { PluginManager.shared.removeWorkspaceFolder(URL(fileURLWithPath: path), plugin: id) }
            return nil
        case "workspace.reveal":
            let url = try Self.path(args)
            if manifest.fileScope == .workspace { try Self.inScope(url, onMain { PluginManager.shared.workspace(of: id) }) }
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            return nil
        case "window.enableTabs":
            let on = args.first.map { $0 is NSNull ? true : ($0 as? Bool ?? true) } ?? true
            DispatchQueue.main.async { PluginManager.shared.requestTabs(plugin: id, on: on) }
            return nil
        case "window.newTab":
            return onMain { ActionRouter.shared.activeController.flatMap { $0.tabsEnabled ? $0.newTab().uuidString : nil } }
        case "window.current": return onMain { Self.windowInfo() }
        case "documents.current": return onMain { Self.documentInfo() }
        case "documents.list": return onMain { ActionRouter.shared.activeController.map { c in c.tabs.tabs.map { Self.documentInfo(of: c, tab: $0) } } ?? [] }
        case "documents.activate":
            let target = try args.string(0, "document id")
            return onMain {
                guard let c = ActionRouter.shared.activeController, let tab = c.tabs.tabs.first(where: { $0.id.uuidString == target }) else { return false }
                c.selectTab(tab.id)
                return true
            }
        case "documents.close":
            let target = try args.string(0, "document id")
            return onMain {
                guard let c = ActionRouter.shared.activeController, let tab = c.tabs.tabs.first(where: { $0.id.uuidString == target }) else { return false }
                return c.closeTab(tab.id)
            }
        case "documents.next", "documents.previous":
            onMain { ActionRouter.shared.activeController?.selectNextTab(by: method == "next" ? 1 : -1) }
            return nil
        case "documents.open":
            let path = NSString(string: try args.string(0, "path")).expandingTildeInPath
            onMain { (ActionRouter.shared.activeController ?? (NSApp.delegate as? AppDelegate)?.newWindow())?.documentIO.open(urls: [URL(fileURLWithPath: path)]) }
            return nil
        case "documents.save": return onMain { ActionRouter.shared.activeController?.documentIO.save() ?? false }

        case "editor.getText": return try onMain { try Self.ordinaryEditor()?.text ?? "" }
        case "editor.selection": return try onMain { try Self.selection() }
        case "editor.setSelection":
            let (start, end) = try Self.range(args)
            try onMain { try Self.setSelection(start, end) }
            return nil
        case "editor.goToLine":
            guard let line = (args.first as? NSNumber)?.intValue else { throw BridgeError("Expected a line number") }
            return onMain {
                guard let editor = ActionRouter.shared.activeController?.editor else { return false }
                if let large = editor.large { return large.goTo(line: line) }
                guard let at = FindEngine.utf16Offset(ofLine: line, in: editor.text) else { return false }
                editor.textView.setSelectedRange(NSRange(location: at, length: 0))
                editor.textView.scrollRangeToVisible(NSRange(location: at, length: 0))
                return true
            }
        case "editor.insert":
            let text = try args.string(0, "text")
            try onMain { try Self.replace(nil, with: text) }
            return nil
        case "editor.replace":
            let (start, end) = try Self.range(args)
            let text = try args.string(args.count > 2 ? 2 : 1, "text")
            try onMain { try Self.replace(NSRange(location: start, length: end - start), with: text) }
            return nil

        case "editor.decorate":
            let spec: DecorationSpec
            do { spec = try DecorationSpec.parse(id: args.json(0), ranges: args.json(1), style: args.json(2)) } catch { throw BridgeError("n4m.editor.decorate: \(Self.describe(error))") }
            onMain { ActionRouter.shared.activeController?.editor.decorations.setLayer("\(id)/\(spec.id)", ranges: spec.ranges, attributes: DecorationController.attributes(for: spec.style)) }
            return nil
        case "editor.clearDecorations":
            let layer = args.first as? String
            onMain {
                guard let decorations = ActionRouter.shared.activeController?.editor.decorations else { return }
                if let layer { decorations.removeLayer("\(id)/\(layer)") } else { decorations.removeLayers(withPrefix: id + "/") }
            }
            return nil
        case "editor.setOption", "editor.lineNumbers":
            let name = method == "lineNumbers" ? EditorOption.lineNumbers.rawValue : try args.string(0, "option")
            guard let option = EditorOption(rawValue: name) else { throw BridgeError("Unknown editor option “\(name)” (use \(EditorOption.allCases.map(\.rawValue).joined(separator: ", ")))") }
            let value = (method == "lineNumbers" ? args.first : (args.count > 1 ? args[1] : nil)) as? Bool ?? true
            DispatchQueue.main.async { PluginManager.shared.setEditorOption(plugin: id, option: option, value: value) }
            return nil
        case "editor.setLanguage":
            let wanted = args.first
            let language: String??
            if wanted == nil || wanted is NSNull { language = .some(nil) }
            else if let name = wanted as? String {
                if name == "auto" { language = .none }
                else if GrammarStore.shared.registry.grammar(forLanguage: name) != nil { language = .some(name) }
                else { throw BridgeError("There is no grammar for “\(name)” (see n4m.editor.languages())") }
            } else { throw BridgeError("Expected a language id, \"auto\" or null") }
            onMain { ActionRouter.shared.activeController?.editor.setLanguage(language) }
            return nil
        case "editor.languages":
            return GrammarStore.shared.registry.grammars.map { ["language": $0.language, "name": $0.name, "extensions": $0.extensions] as [String: Any] }
        case "editor.tokenize":
            let text = try args.string(0, "text"), name = try args.string(1, "language")
            guard text.utf8.count <= 1_000_000 else { throw BridgeError("n4m.editor.tokenize takes at most 1 MB of text at a time") }
            guard let grammar = GrammarStore.shared.registry.grammar(forLanguage: name) else { throw BridgeError("There is no grammar for “\(name)” (see n4m.editor.languages())") }
            return SyntaxTokenizer.tokenize(text: text, grammar: grammar).map { ["start": $0.range.lowerBound, "end": $0.range.upperBound, "scope": $0.scope] as [String: Any] }
        case "editor.gutter.set":
            let layer = try args.string(0, "id")
            let marks: [Int: GutterMark]
            do { marks = try GutterMark.parseAll(args.json(1) ?? .null) } catch { throw BridgeError("n4m.editor.gutter.set: \(Self.describe(error))") }
            onMain { ActionRouter.shared.activeController?.editor.gutter.setMarks("\(id)/\(layer)", marks) }
            return nil
        case "editor.gutter.clear":
            let layer = args.first as? String
            onMain {
                guard let gutter = ActionRouter.shared.activeController?.editor.gutter else { return }
                if let layer { gutter.setMarks("\(id)/\(layer)", [:]) } else { gutter.removeMarks(withPrefix: id + "/") }
            }
            return nil

        case "clipboard.read": return onMain { NSPasteboard.general.string(forType: .string) ?? "" }
        case "clipboard.write":
            let text = try args.string(0, "text")
            onMain { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
            return nil

        default: throw BridgeError("n4m.\(namespace).\(method) is not available in plugin API \(PluginManifest.currentAPI)")
        }
    }

    // MARK: calls that wait

    func hostCallAsync(plugin: String, namespace: String, method: String, args: [Any],
                       completion: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        switch "\(namespace).\(method)" {
        case "ui.prompt", "ui.confirm", "ui.quickPick":
            DispatchQueue.main.async { Self.ask(method, args, completion) }
        case "workspace.openFolder":
            let id = manifest.id, name = manifest.name
            DispatchQueue.main.async {
                let env = ProcessInfo.processInfo.environment["NOTEPAD_WORKSPACE"]?.split(separator: ":").map(String.init)
                if let first = env?.first { completion(.success(first)); return }   // debug runs have nobody to click the panel
                let panel = NSOpenPanel()
                panel.canChooseFiles = false
                panel.canChooseDirectories = true
                panel.canCreateDirectories = true
                panel.allowsMultipleSelection = false
                panel.prompt = "Open"
                panel.message = "Choose a folder for \(name). It will be able to read and change files in it."
                guard panel.runModal() == .OK, let url = panel.url else { completion(.success(nil)); return }
                PluginManager.shared.addWorkspaceFolder(url, plugin: id)
                completion(.success(url.path))
            }
        case "files.read", "files.write", "files.list", "files.stat", "files.exists", "files.mkdir", "files.remove", "files.rename", "files.trash":
            let scope: WorkspaceScope? = manifest.fileScope == .workspace ? onMain { PluginManager.shared.workspace(of: manifest.id) } : nil
            DispatchQueue.global(qos: .userInitiated).async { completion(Result { try Self.file(method, args, scope: scope) }) }
        case "process.run":
            DispatchQueue.global(qos: .userInitiated).async { completion(Result { try Self.runProcess(args) }) }
        case "net.fetch":
            Self.fetch(args, manifest: manifest, completion)
        default:
            completion(.failure(BridgeError("n4m.\(namespace).\(method) is not available in plugin API \(PluginManifest.currentAPI)")))
        }
    }

    private static func describe(_ error: Error) -> String {
        switch error as? ViewError {
        case let .missing(field)?: return "“\(field)” is missing"
        case let .invalid(field)?: return "“\(field)” is not valid"
        case let .unknownType(type)?: return "there is no view of type “\(type)”"
        case .tooDeep?: return "the view is nested more than \(ViewNode.maxDepth) levels deep"
        case .tooMany?: return "the view has more than \(ViewNode.maxNodes) parts"
        case nil:
            switch error as? EditorError {
            case let .invalid(field)?: return "“\(field)” is not valid"
            case .tooMany?: return "too many items"
            case nil: return error.localizedDescription
            }
        }
    }

    // MARK: settings and storage

    private func setting(_ key: String) -> Any? { PluginSettings.get(manifest, key) }
    private func setSetting(_ key: String, _ value: Any) { PluginSettings.set(manifest, key, value) }

    private func storage() -> [String: String] { UserDefaults.standard.dictionary(forKey: "pluginStorage.\(manifest.id)") as? [String: String] ?? [:] }

    private static func toJSON(_ value: Any) throws -> String {
        guard JSONSerialization.isValidJSONObject([value]),
              let data = try? JSONSerialization.data(withJSONObject: [value]), let text = String(data: data, encoding: .utf8) else { throw BridgeError("That value cannot be stored") }
        return text
    }

    private static func fromJSON(_ text: String) -> Any? {
        guard let array = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Any] else { return nil }
        return array.first
    }

    // MARK: window and editor (main thread)

    private static func windowInfo() -> [String: Any]? {
        guard let c = ActionRouter.shared.activeController else { return nil }
        return ["id": c.doc.id.uuidString, "title": c.window?.title ?? ""]
    }

    private static func documentInfo() -> [String: Any]? {
        guard let c = ActionRouter.shared.activeController else { return nil }
        return documentInfo(of: c, tab: c.doc)
    }

    /// One document of a window. Only the one in front has its text and selection; the others are listed by name (a plugin asks for
    /// one's text by making it the current document).
    private static func documentInfo(of c: NotepadWindowController, tab: TabItem) -> [String: Any] {
        var info: [String: Any] = ["id": tab.id.uuidString, "path": tab.url?.path ?? NSNull(), "title": tab.title,
                                   "language": tab.url?.pathExtension.lowercased() ?? "", "dirty": tab.isDirty, "current": tab.id == c.tabs.selectedID]
        guard tab.id == c.tabs.selectedID else { return info }
        guard c.editor.large == nil else { info["large"] = true; return info }     // its text is not handed out
        let text = c.editor.text
        let selection = c.editor.textView.selectedRange()
        info["text"] = text
        info["selection"] = ["start": selection.location, "end": selection.location + selection.length]
        info["lineCount"] = text.reduce(into: 1) { if $1 == "\n" { $0 += 1 } }
        return info
    }

    /// The editor in front. Plugins work on whole strings, so a large file is not for them.
    private static func ordinaryEditor() throws -> EditorViewController? {
        let editor = ActionRouter.shared.activeController?.editor
        if editor?.large != nil { throw BridgeError("This file is too large for plugins to read or change") }
        return editor
    }

    private static func selection() throws -> [String: Any] {
        let r = try ordinaryEditor()?.textView.selectedRange() ?? NSRange(location: 0, length: 0)
        return ["start": r.location, "end": r.location + r.length]
    }

    private static func range(_ args: [Any]) throws -> (Int, Int) {
        if let dict = args.first as? [String: Any], let s = (dict["start"] as? NSNumber)?.intValue, let e = (dict["end"] as? NSNumber)?.intValue { return (s, e) }
        if args.count >= 2, let s = (args[0] as? NSNumber)?.intValue, let e = (args[1] as? NSNumber)?.intValue { return (s, e) }
        throw BridgeError("Expected a range {start, end}")
    }

    private static func setSelection(_ start: Int, _ end: Int) throws {
        guard let textView = try ordinaryEditor()?.textView else { throw BridgeError("No window") }
        let length = (textView.string as NSString).length
        guard start >= 0, end >= start, end <= length else { throw BridgeError("Range \(start)–\(end) is outside the text (\(length))") }
        textView.setSelectedRange(NSRange(location: start, length: end - start))
        textView.scrollRangeToVisible(NSRange(location: start, length: end - start))
    }

    /// Edits go through the text view, so each is one undo step and marks the document changed.
    private static func replace(_ range: NSRange?, with text: String) throws {
        guard let textView = try ordinaryEditor()?.textView else { throw BridgeError("No window") }
        let length = (textView.string as NSString).length
        let target = range ?? textView.selectedRange()
        guard target.location >= 0, target.length >= 0, NSMaxRange(target) <= length else { throw BridgeError("Range is outside the text (\(length))") }
        textView.insertText(text, replacementRange: target)
    }

    // MARK: dialogs (main thread)

    private static func ask(_ kind: String, _ args: [Any], _ completion: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        switch kind {
        case "confirm":
            let alert = NSAlert()
            alert.messageText = (args.first as? String) ?? "Are you sure?"
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            completion(.success(alert.runModal() == .alertFirstButtonReturn))
        case "prompt":
            let alert = NSAlert()
            alert.messageText = (args.first as? String) ?? ""
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
            field.placeholderString = args.count > 1 ? args[1] as? String : nil
            field.stringValue = args.count > 2 ? (args[2] as? String ?? "") : ""
            alert.accessoryView = field
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            alert.window.initialFirstResponder = field
            completion(.success(alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil))
        default:   // quickPick(items, {placeholder})
            let items = (args.first as? [Any] ?? []).map { item -> (String, String) in
                if let s = item as? String { return (s, "") }
                let d = item as? [String: Any] ?? [:]
                return (d["label"] as? String ?? "", d["detail"] as? String ?? "")
            }
            let placeholder = ((args.count > 1 ? args[1] as? [String: Any] : nil)?["placeholder"] as? String) ?? ""
            QuickPickPanel.shared.show(items: items, placeholder: placeholder) { completion(.success($0)) }
        }
    }

    // MARK: files

    private static func path(_ args: [Any], _ i: Int = 0) throws -> URL {
        let raw = NSString(string: try args.string(i, "path")).expandingTildeInPath
        guard raw.hasPrefix("/") else { throw BridgeError("Paths must be absolute (or start with ~): \(raw)") }
        return URL(fileURLWithPath: raw).standardizedFileURL
    }

    private static func inScope(_ url: URL, _ scope: WorkspaceScope?) throws {
        guard let scope, !scope.allows(url.path) else { return }
        throw BridgeError("\(url.path) is outside the folders opened for this plugin (n4m.workspace.openFolder)")
    }

    private static func file(_ method: String, _ args: [Any], scope: WorkspaceScope?) throws -> Any? {
        let fm = FileManager.default
        let url = try path(args)
        try inScope(url, scope)
        switch method {
        case "read":
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= 32 * 1024 * 1024 else { throw BridgeError("\(url.lastPathComponent) is larger than 32 MB") }
            return TextCodec.decode(try Data(contentsOf: url)).text
        case "write":
            let text = try args.string(1, "text")
            try FileWriter.write(Data(text.utf8), to: url)
            return nil
        case "list":
            let names = try fm.contentsOfDirectory(atPath: url.path)
            return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name -> [String: Any] in
                let v = try? url.appendingPathComponent(name).resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                return ["name": name, "isDir": v?.isDirectory ?? false, "size": v?.fileSize ?? 0]
            }
        case "stat":
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return ["exists": false] }
            let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return ["exists": true, "isDir": isDir.boolValue, "size": v?.fileSize ?? 0, "modified": (v?.contentModificationDate ?? .distantPast).timeIntervalSince1970 * 1000]
        case "exists": return fm.fileExists(atPath: url.path)
        case "mkdir": try fm.createDirectory(at: url, withIntermediateDirectories: true); return nil
        case "remove", "trash": try fm.trashItem(at: url, resultingItemURL: nil); return nil
        case "rename":
            let target = try path(args, 1)
            try inScope(target, scope)
            guard !fm.fileExists(atPath: target.path) else { throw BridgeError("\(target.lastPathComponent) already exists") }
            try fm.moveItem(at: url, to: target)
            return nil
        default: throw BridgeError("n4m.files.\(method) is not available")
        }
    }

    // MARK: processes

    private static func runProcess(_ args: [Any]) throws -> Any? {
        let command = try args.string(0, "command")
        let arguments = (args.count > 1 ? args[1] as? [Any] : nil)?.compactMap { $0 as? String } ?? []
        let options = (args.count > 2 ? args[2] as? [String: Any] : nil) ?? [:]
        let process = Process()
        if command.hasPrefix("/") {
            process.executableURL = URL(fileURLWithPath: command)
            process.arguments = arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [command] + arguments
        }
        if let cwd = options["cwd"] as? String { process.currentDirectoryURL = URL(fileURLWithPath: NSString(string: cwd).expandingTildeInPath) }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = (environment["PATH"].map { $0 + ":" } ?? "") + "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        let out = Pipe(), err = Pipe(), input = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = input
        let collected = OutputCollector()
        out.fileHandleForReading.readabilityHandler = { collected.append($0.availableData, error: false) }
        err.fileHandleForReading.readabilityHandler = { collected.append($0.availableData, error: true) }
        try process.run()
        if let stdin = options["stdin"] as? String { input.fileHandleForWriting.write(Data(stdin.utf8)) }
        try? input.fileHandleForWriting.close()
        let timeout = (options["timeout"] as? NSNumber)?.doubleValue ?? 60
        var timedOut = false
        let killer = DispatchWorkItem { timedOut = true; process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        process.waitUntilExit()
        killer.cancel()
        out.fileHandleForReading.readabilityHandler = nil
        err.fileHandleForReading.readabilityHandler = nil
        collected.append(out.fileHandleForReading.readDataToEndOfFile(), error: false)
        collected.append(err.fileHandleForReading.readDataToEndOfFile(), error: true)
        return ["code": Int(process.terminationStatus), "stdout": collected.text(error: false), "stderr": collected.text(error: true), "timedOut": timedOut]
    }

    // MARK: network

    private static func fetch(_ args: [Any], manifest: PluginManifest, _ completion: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        guard let raw = args.first as? String, let url = URL(string: raw), url.scheme == "https", let host = url.host else {
            return completion(.failure(BridgeError("n4m.net.fetch needs an https:// address")))
        }
        guard manifest.allows(host: host) else {
            return completion(.failure(BridgeError("\(host) is not in this plugin's \"hosts\" list")))
        }
        let options = (args.count > 1 ? args[1] as? [String: Any] : nil) ?? [:]
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = (options["method"] as? String)?.uppercased() ?? "GET"
        for (k, v) in (options["headers"] as? [String: Any]) ?? [:] { if let v = v as? String { request.setValue(v, forHTTPHeaderField: k) } }
        if let body = options["body"] as? String { request.httpBody = Data(body.utf8) }
        let session = URLSession(configuration: .ephemeral, delegate: RedirectGuard(manifest: manifest), delegateQueue: nil)
        session.dataTask(with: request) { data, response, error in
            session.finishTasksAndInvalidate()
            if let error { return completion(.failure(error)) }
            let http = response as? HTTPURLResponse
            let body = String(decoding: (data ?? Data()).prefix(8 * 1024 * 1024), as: UTF8.self)
            completion(.success(["status": http?.statusCode ?? 0, "body": body]))
        }.resume()
    }
}

/// Collects a program's output, capped so a runaway program cannot fill memory.
private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data(), err = Data()
    private let cap = 8 * 1024 * 1024
    func append(_ data: Data, error: Bool) {
        guard !data.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        if error { if err.count < cap { err.append(data) } } else if out.count < cap { out.append(data) }
    }
    func text(error: Bool) -> String { lock.lock(); defer { lock.unlock() }; return String(decoding: error ? err : out, as: UTF8.self) }
}

/// A redirect may only go to a host the plugin is allowed to reach.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    let manifest: PluginManifest
    init(manifest: PluginManifest) { self.manifest = manifest }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url, url.scheme == "https", let host = url.host, manifest.allows(host: host) { completionHandler(request) } else { completionHandler(nil) }
    }
}

extension Array where Element == Any {
    /// Argument `i` as JSON, or nil when it was not passed.
    func json(_ i: Int) -> JSONValue? { i < count ? JSONValue(any: self[i]) : nil }

    func string(_ i: Int, _ what: String) throws -> String {
        guard i < count, let s = self[i] as? String else { throw BridgeError("Expected \(what) (a string)") }
        return s
    }
}

extension JSONValue {
    var foundationValue: Any {
        switch self {
        case .null: return NSNull()
        case let .bool(b): return b
        case let .number(n): return n
        case let .string(s): return s
        case let .array(a): return a.map(\.foundationValue)
        case let .object(o): return o.mapValues(\.foundationValue)
        }
    }
}

/// A plugin's settings (declared in plugin.json), kept in UserDefaults. Setting one tells the plugin (`n4m.settings.on('change', …)`).
enum PluginSettings {
    static func get(_ manifest: PluginManifest, _ key: String) -> Any? {
        guard let spec = manifest.contributes.settings[key] else { return nil }
        let stored = UserDefaults.standard.dictionary(forKey: "pluginSettings.\(manifest.id)")?[key]
        return stored ?? spec.defaultValue.foundationValue
    }

    static func set(_ manifest: PluginManifest, _ key: String, _ value: Any) {
        guard manifest.contributes.settings[key] != nil else { return }
        var all = UserDefaults.standard.dictionary(forKey: "pluginSettings.\(manifest.id)") ?? [:]
        if value is NSNull { all[key] = nil } else { all[key] = value }
        UserDefaults.standard.set(all, forKey: "pluginSettings.\(manifest.id)")
        let current = get(manifest, key) ?? NSNull()
        DispatchQueue.main.async { PluginManager.shared.emit(to: manifest.id, "settings.change", ["key": key, "value": current]) }
    }
}
