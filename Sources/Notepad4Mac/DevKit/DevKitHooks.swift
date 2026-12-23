#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// Hooks for checking the DevKit without a person. They do nothing unless their variable is set.
///   DEVKIT_OPEN=/folder            open this project instead of the welcome window
///   DEVKIT_SUPPORT=/folder         keep the DevKit's own files there; DEVKIT_EVERYDAYSUPPORT=/folder does the same for the everyday app's
///   DEVKIT_TOOLSNAP=/a.png         write a picture of the tools window two seconds after the start, then quit
///   DEVKIT_DO=/script.txt          run its lines one after another (see `run`) and write what happened to /script.txt.out
enum DevKitHooks {
    /// Stands in for the key window during a check.
    static var keyWindow: NSWindow?
    private static var snapScript: DevKitScript?

    static func install() {
        if let path = ProcessInfo.processInfo.environment["DEVKIT_TOOLSNAP"] {
            let script = DevKitScript(lines: ["wait=1.2", "toolsnap=\(path)", "quit"], output: path + ".out")
            snapScript = script
            Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { _ in script.next() }
        }
        guard let path = ProcessInfo.processInfo.environment["DEVKIT_DO"], let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let script = DevKitScript(lines: text.split(separator: "\n").map(String.init), output: path + ".out")
        DevKitDialogs.script = script
        // Answers at the top are for what the start itself may ask.
        script.takeAnswers()
        Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { _ in script.next() }
    }
}

/// `answer=` lines are used up by the questions that come after them; a question without one gets its last button.
final class DevKitScript {
    private var lines: [String]
    private var answers: [String] = []
    private let output: String
    private var log: [String] = []

    init(lines: [String], output: String) { self.lines = lines; self.output = output }

    func answer(_ question: String) -> String? {
        let answer = answers.isEmpty ? nil : answers.removeFirst()
        write("asked: \(question) -> \(answer ?? "(last)")")
        return answer
    }

    func takeAnswers() { while let line = lines.first, line.hasPrefix("answer=") { answers.append(String(line.dropFirst(7))); lines.removeFirst() } }

    func write(_ line: String) {
        log.append(line)
        try? log.joined(separator: "\n").appending("\n").write(toFile: output, atomically: true, encoding: .utf8)
    }

    func next() {
        takeAnswers()
        guard !lines.isEmpty else { return }
        let parts = lines.removeFirst().split(separator: "=", maxSplits: 1).map(String.init), value = parts.count > 1 ? parts[1] : ""
        var delay = 0.05
        if parts[0] == "wait" { delay = Double(value) ?? 0 } else { run(parts[0], value) }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.next() }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func run(_ command: String, _ value: String) {
        let devKit = DevKitController.shared
        switch command {
        case "menu":     // an item of the DevKit menu, by title
            let menu = NSApp.mainMenu?.items.first { $0.title == "DevKit" }?.submenu
            menu?.update()
            guard let menu, let index = menu.items.firstIndex(where: { $0.title == value }) else { return write("menu: no \(value)") }
            write("menu: \(value)\(menu.items[index].isEnabled ? "" : " (disabled)")")
            menu.performActionForItem(at: index)
        case "action": if let action = AppAction(rawValue: value) { ActionRouter.shared.perform(action, in: nil) }
        case "enabled": write("enabled: \(value) \(AppAction(rawValue: value).map { ActionRouter.shared.isEnabled($0, in: nil) } ?? false)")
        case "text":     // <file>|<whole text, with \n for line breaks>
            let p = value.split(separator: "|", maxSplits: 1).map(String.init)
            guard let view = devKit.texts?.view(for: p[0]) else { return }
            view.selectAll(nil)
            view.insertText(p[1].replacingOccurrences(of: "\\n", with: "\n"), replacementRange: view.selectedRange())   // as if typed
        case "size":     // the preview window's size
            let p = value.split(separator: "x").compactMap { Double($0) }
            devKit.preview?.window?.setContentSize(NSSize(width: p[0], height: p[1]))
        case "report":
            let t = AppearanceManager.shared.theme
            write("project: \(devKit.project?.name ?? "none") files: \(devKit.project?.files.keys.sorted() ?? []) unsaved: \(devKit.project?.unsaved.sorted() ?? [])")
            write("menu strip: \(t.menuStrip.hexText) skin: \(SkinStore.shared.isActive) welcome: \(WelcomeWindow.shared.isVisible) recent: \(devKit.recentProjects.map { ($0 as NSString).lastPathComponent })")
            for p in devKit.problems { write("problem: \(p.severity) \(p.file ?? "-"):\(p.line ?? 0) \(p.message)") }
        case "snap": snapshot(devKit.preview?.window, to: value)
        case "toolsnap": snapshot(ToolsWindowController.shared.window, to: value)
        case "inspect": Inspect.shared.isOn = value == "on"; write(Inspect.shared.report)
        case "part": Inspect.shared.outline(SkinCatalog.parts.first { $0.name == value }?.id); write(Inspect.shared.report)
        case "point", "click", "optionclick":   // x,y from the top left of the preview, or of its open menu after "menu:"
            click(value, presses: command != "point", modifiers: command == "optionclick" ? .option : [])
        case "drag":     // x,y,x,y from the top left of the preview
            let p = value.split(separator: ",").compactMap { Double($0) }
            send([(.leftMouseDown, p[0], p[1]), (.leftMouseDragged, (p[0] + p[2]) / 2, (p[1] + p[3]) / 2), (.leftMouseDragged, p[2], p[3]), (.leftMouseUp, p[2], p[3])])
        case "press":    // a click handed straight to the preview window
            let p = value.split(separator: ",").compactMap { Double($0) }
            send([(.leftMouseDown, p[0], p[1]), (.leftMouseUp, p[0], p[1])])
        case "select": ToolsWindowController.shared.select(part: SkinCatalog.parts.first { $0.name == value }?.id)
        case "use":      // <label>|<value> of a control in the inspector
            let p = value.components(separatedBy: "|")
            write("use: \(value) \(ToolsWindowController.shared.inspector.use(p[0], p[1]))")
        case "typein":   // <label>|<value>, without Return
            let p = value.components(separatedBy: "|")
            ToolsWindowController.shared.inspector.startTyping(p[0], p[1])
        case "open": devKit.open(URL(fileURLWithPath: value))
        case "steps": write("steps: level \(devKit.texts?.undo.groupingLevel ?? -1) unsaved \(devKit.project?.unsaved.sorted() ?? []) \(devKit.texts?.view(for: value).string.components(separatedBy: .newlines).prefix(5).joined(separator: " / ") ?? "")")
        case "type": ToolsWindowController.shared.frontEditor.map { $0.textView.insertText(value, replacementRange: $0.textView.selectedRange()) }
        case "code": write("code: \(ToolsWindowController.shared.selectedFile ?? "") \(ToolsWindowController.shared.frontEditor?.report ?? "no editor")")
        case "front": DevKitHooks.keyWindow = value == "tools" ? ToolsWindowController.shared.window : nil   // the app need not be in front for this
        case "respond": write("respond: \(value) \(ToolsWindowController.shared.window?.firstResponder?.tryToPerform(Selector(value), with: nil) ?? false)")
        case "keys":     // a menu shortcut: s, w, f
            if let window = ToolsWindowController.shared.window, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: value, charactersIgnoringModifiers: value, isARepeat: false, keyCode: ["s": 1, "f": 3, "w": 13][value] ?? 0) { write("keys: \(value) \(NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false)") }
        case "windows": write("windows: tools \(ToolsWindowController.shared.window?.isVisible ?? false) find bar \(ToolsWindowController.shared.frontEditor?.scrollView.isFindBarVisible ?? false)")
        case "undo": devKit.texts?.undo.undo()
        case "redo": devKit.texts?.undo.redo()
        case "inspected": write(Inspect.shared.report + " preview visible: \(devKit.preview?.window?.isVisible ?? false) menu open: \(devKit.preview?.menuStrip.openPanelForDebug != nil)")
        case "outlinesnap": snapshot(Inspect.shared.outlineWindows.last, to: value)
        case "plugin": write("plugin: \(value) \(PluginManager.shared.setEnabled(value, true))")
        case "fullscreen": devKit.preview?.window?.toggleFullScreen(nil)
        case "toolsclick": ToolsWindowController.shared.window?.makeKeyAndOrderFront(nil)
        case "toolslook": SystemLook.forced = value == "dark"
        case "reveal":   // <file> or <file>|<from>|<to>
            let p = value.components(separatedBy: "|")
            ToolsWindowController.shared.reveal(file: p[0], range: p.count == 3 ? Int(p[1])!..<Int(p[2])! : nil)
        case "welcomesnap": snapshot(WelcomeWindow.shared.window, to: value)
        case "newskinsnap":   // the real New Skin form, which is then cancelled
            let script = DevKitDialogs.script
            DevKitDialogs.script = nil
            let timer = Timer(timeInterval: 1.2, repeats: false) { _ in self.snapshot(NSApp.modalWindow, to: value); NSApp.abortModal() }
            RunLoop.main.add(timer, forMode: .common)
            _ = NewSkinDialog.run()
            DevKitDialogs.script = script
        case "menus": write("menus: \(NSApp.mainMenu?.items.map { $0.submenu?.title ?? "" } ?? [])")
        case "quit": NSApp.terminate(nil)
        default: write("unknown command \(command)")
        }
    }

    private func send(_ events: [(type: NSEvent.EventType, x: Double, y: Double)]) {
        guard let window = DevKitController.shared.preview?.window else { return }
        for (type, x, y) in events {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1).map(window.sendEvent)
        }
    }

    /// Sends real mouse events, which take the same way as those of a person.
    private func click(_ value: String, presses: Bool, modifiers: NSEvent.ModifierFlags) {
        let strip = DevKitController.shared.preview?.menuStrip.openPanelForDebug, inMenu = value.hasPrefix("menu:")
        guard let window = inMenu ? strip : DevKitController.shared.preview?.window else { return write("no window for \(value)") }
        let p = (inMenu ? String(value.dropFirst(5)) : value).split(separator: ",").compactMap { Double($0) }
        let point = NSPoint(x: p[0], y: window.frame.height - p[1])
        for type in presses ? [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp] : [.mouseMoved] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    /// The window as it is on the screen: drawing standard controls into a bitmap leaves out parts of them. An app may always look at its own
    /// windows this way, but the function is no longer declared, so it is looked up by name.
    private func picture(of window: NSWindow) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let onlyThisWindow: UInt32 = 1 << 3, withoutShadow: UInt32 = 1
        return unsafeBitCast(symbol, to: Capture.self)(.null, onlyThisWindow, UInt32(window.windowNumber), withoutShadow)?.takeRetainedValue()
    }

    private func snapshot(_ window: NSWindow?, to path: String) {
        if let window, window !== DevKitController.shared.preview?.window, window.isVisible, let image = picture(of: window) {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            return
        }
        guard let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return write("nothing to draw for \(path)") }
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
