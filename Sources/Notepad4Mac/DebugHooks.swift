import AppKit
import NotepadCore

/// Developer-only environment hooks used by the build checks; inert unless the variables are set.
///   NOTEPAD_APPEARANCE=light|dark|system  force an appearance for this run (not saved)
///   NOTEPAD_SKIN=/skin.wsz                apply a skin file for this run (not saved)
///   NOTEPAD_SKINART=0|1                   with NOTEPAD_SKIN, turn the skin's pictures off or on for this run
///   NOTEPAD_FULLSCREEN=1                  enter full screen shortly after launch
///   NOTEPAD_LOAD=/file.txt  NOTEPAD_WRAP=1  NOTEPAD_STATUSBAR=1   preset the first tab and view options
///   NOTEPAD_MENUSNAP=<menu>:<png>         snapshot a dropdown; NOTEPAD_MENUSUB=1 steps into View > Skins
///   NOTEPAD_SNAPSHOT=/path.png            render the window contents to a PNG, then quit
///   NOTEPAD_TYPE=text                     type text into the first window as if the user had
///   NOTEPAD_TYPEKEYS=text                 like NOTEPAD_TYPE but one key at a time (a line break is Return, \u{8} is Backspace)
///   NOTEPAD_DO=/cmds.txt                  after a second run one command per line on the text (`moveDown:`, `type=abc`, `wait=0.5`,
///                                         `drag=x,y,x,y,clicks` `wheel=-40` `find=a` `replaceAll=a>b` `goto=12` `save` `snap=/a.png` `tabs=on` `open=/b.txt` `plugin=command`
///                                         `windows` `action=about` `crash` `saveas=/c.txt` `mark=ni` `close` `enabled=print` `modal=0.5,/a.png,Cancel`), write "<command> | <selection> | <text>" for
///                                         each to /cmds.txt.out (the text in full only when it changed), then exit; compares the large-file editor with the ordinary one
///   NOTEPAD_OPEN=/a.txt:/b.txt            open files (colon-separated) the way File > Open does (so .LOG stamping and recents apply)
///   NOTEPAD_LARGE=<bytes>                 open files from this size on in the large-file editor (default 16,000,000)
///   NOTEPAD_BENCH=/out.txt                with NOTEPAD_OPEN: time opening, scrolling, finding, typing and saving that file (see Benchmark.swift)
///   NOTEPAD_COMMANDS=1.5=id,2=id2         run plugin commands this many seconds after launch (id may be followed by :arg text)
///   NOTEPAD_SELECT=<seconds>:<start>:<end> select a range in the first window after a delay
///   NOTEPAD_LINKREPORT=/path.txt          after a second, write each address found on screen and whether ⌘-click on its middle would open it, then exit
///   NOTEPAD_NOSESSION=1                   do not read or write the saved list of files to reopen at the next start
///   NOTEPAD_SNAPSHOTDELAY=<seconds>       wait this long before the snapshot (to change a skin file while the app runs)
///   NOTEPAD_PRINTPDF=/path.pdf            print the first window to a PDF without any panel, then quit
///   NOTEPAD_PANELSNAP=/path.png           with NOTEPAD_ACTION=find|replace|windowOpacity: render that panel to a PNG, then quit
///   NOTEPAD_DUMP=/path.txt (NOTEPAD_DUMPDELAY=<seconds>)                write "<title> | <dirty> | <text>" to a file and exit without any save prompt
///   NOTEPAD_RECOVERYDIR=/dir  NOTEPAD_RECOVERYDELAY=0.5   keep crash-recovery snapshots elsewhere / write them sooner
enum DebugHooks {
    static func applyEnvironmentAppearance() {
        if let path = ProcessInfo.processInfo.environment["NOTEPAD_SKIN"] {
            SkinStore.shared.persists = false
            try? SkinStore.shared.selectFile(at: URL(fileURLWithPath: path))
            if let art = ProcessInfo.processInfo.environment["NOTEPAD_SKINART"] { SkinStore.shared.showsArt = art == "1" }
        }
        guard let raw = ProcessInfo.processInfo.environment["NOTEPAD_APPEARANCE"],
              let preference = AppearancePreference(rawValue: raw) else { return }
        AppearanceManager.shared.persistsPreference = false
        AppearanceManager.shared.preference = preference
    }

    /// NOTEPAD_PLUGINREPORT=/path.txt writes each plugin's status and the number of JavaScript engines after
    /// NOTEPAD_PLUGINREPORTDELAY seconds (default 2); NOTEPAD_EXIT_AFTER_REPORT=1 then quits.
    static func schedulePluginReport() {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["NOTEPAD_PLUGINREPORT"] else { return }
        let delay = env["NOTEPAD_PLUGINREPORTDELAY"].flatMap(Double.init) ?? 2
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            try? PluginManager.shared.report().write(toFile: path, atomically: true, encoding: .utf8)
            if env["NOTEPAD_EXIT_AFTER_REPORT"] != nil { NSApp.terminate(nil) }
        }
    }

    private static func runCommands(_ commands: [String], in controller: NotepadWindowController, output: String) {
        var lines: [String] = [], last: String?
        for command in commands {
            guard let view = controller.currentEditor?.focusView as? NSView & NSTextInputClient else { break }
            let part = command.split(separator: "=", maxSplits: 1).map(String.init)
            switch part[0] {
            case "type": view.insertText(part[1].replacingOccurrences(of: "\\n", with: "\n"), replacementRange: NSRange(location: NSNotFound, length: 0))
            case "wait": RunLoop.main.run(until: Date(timeIntervalSinceNow: Double(part[1]) ?? 0))
            case "drag":
                let n = part[1].split(separator: ",").compactMap { Double($0) }
                func event(_ type: NSEvent.EventType, _ x: Double, _ y: Double) -> NSEvent {
                    NSEvent.mouseEvent(with: type, location: view.convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [], timestamp: 0,
                                       windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: Int(n[4]), pressure: 1)!
                }
                view.mouseDown(with: event(.leftMouseDown, n[0], n[1]))
                view.mouseDragged(with: event(.leftMouseDragged, n[2], n[3]))
                view.mouseUp(with: event(.leftMouseUp, n[2], n[3]))
            case "wheel":
                if let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(part[1]) ?? 0, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)) { view.scrollWheel(with: e) }
            case "tabs": controller.setTabsEnabled(part[1] == "on")
            case "open": controller.documentIO.open(urls: [URL(fileURLWithPath: part[1])])
            case "plugin": PluginManager.shared.runCommand(part[1])
            case "windows": lines.append("windows: " + NSApp.windows.compactMap { $0.windowController as? NotepadWindowController }.map { "\($0.window?.title ?? "") large=\($0.currentEditor?.large != nil)" }.joined(separator: " | "))
            case "find": SearchSession.shared.query = part[1]; controller.findNext(backwards: nil)
            case "replaceAll":
                let pair = part[1].split(separator: ">", omittingEmptySubsequences: false).map(String.init)
                lines.append("replaced \(controller.currentEditor?.large?.replaceAll(pair[0], with: pair[1], matchCase: false) ?? -1)")
            case "goto": lines.append("found line: \(controller.currentEditor?.large?.goTo(line: Int(part[1]) ?? 0) ?? false)")
            case "save": lines.append("saved: \(controller.documentIO.save())")
            case "status": if let s = controller.currentEditor?.large?.status { lines.append("status: \(s)") }
            case "saveas": lines.append("saved: \(controller.documentIO.write(controller.doc, to: URL(fileURLWithPath: part[1])))")
            case "mark": view.setMarkedText(part[1], selectedRange: NSRange(location: (part[1] as NSString).length, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            case "close": lines.append("may close: \(controller.documentIO.confirmClose())")
            case "action": if let action = AppAction(rawValue: part[1]) { ActionRouter.shared.perform(action, in: controller) }
            case "enabled": lines.append("enabled: \(AppAction(rawValue: part[1]).map { ActionRouter.shared.isEnabled($0, in: controller) } ?? false)")
            case "modal":        // seconds,/a.png,button: look at the panel or alert the next command brings up, and press a button in it
                let n = part[1].split(separator: ",").map(String.init)
                let timer = Timer(timeInterval: Double(n[0]) ?? 0.5, repeats: false) { _ in
                    guard let window = NSApp.modalWindow ?? controller.window?.attachedSheet, let content = window.contentView else { lines.append("no panel"); return }
                    if let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                        content.cacheDisplay(in: content.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: n[1]))
                    }
                    func buttons(_ v: NSView) -> [NSButton] { ((v as? NSButton).map { [$0] } ?? []) + v.subviews.flatMap(buttons) }
                    lines.append("panel buttons: \(buttons(content).map(\.title))")
                    if n.count > 2 { buttons(content).first { $0.title == n[2] }?.performClick(nil) }
                }
                RunLoop.main.add(timer, forMode: .common)
                RunLoop.main.add(timer, forMode: .modalPanel)
            case "crash": try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8); kill(getpid(), SIGKILL)
            case "snap":
                if let content = controller.window?.contentView, let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                    content.cacheDisplay(in: content.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: part[1]))
                }
            default: if !view.tryToPerform(Selector(command), with: nil) { lines.append("not handled: \(command)") }
            }
            let text: String, selection: NSRange
            if let d = controller.currentEditor?.large?.document {
                let r = d.selection.range
                // Only small files are written out.
                guard d.text.count < 1_000_000 else { lines.append("\(command) | bytes \(r) of \(d.text.count)"); continue }
                func units(_ offset: Int) -> Int { ((try? d.text.string(in: 0..<offset)) ?? "").utf16.count }
                text = (try? d.text.string(in: 0..<d.text.count)) ?? "?"
                selection = NSRange(location: units(r.lowerBound), length: units(r.upperBound) - units(r.lowerBound))
            } else {
                text = controller.currentEditor?.textView.string ?? ""
                selection = controller.currentEditor?.textView.selectedRange() ?? NSRange()
            }
            lines.append("\(command) | \(selection.location)+\(selection.length) | \(text == last ? "same" : text.debugDescription)")
            last = text
        }
        try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8)
        exit(0)
    }

    static func install(for controller: NotepadWindowController) {
        if ProcessInfo.processInfo.environment["NOTEPAD_FULLSCREEN"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { controller.window?.toggleFullScreen(nil) }
        }
        let env = ProcessInfo.processInfo.environment
        if let file = env["NOTEPAD_LOAD"], let text = try? String(contentsOfFile: file, encoding: .utf8) {
            controller.currentEditor?.load(text)
        }
        if let files = env["NOTEPAD_OPEN"] {
            Benchmark.shared.willOpen()
            controller.documentIO.open(urls: files.split(separator: ":").map { URL(fileURLWithPath: String($0)) })
            Benchmark.shared.didOpen(controller)
        }
        if let typed = env["NOTEPAD_TYPE"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                (controller.currentEditor?.focusView as? NSTextInputClient)?.insertText(typed, replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }
        if let keys = env["NOTEPAD_TYPEKEYS"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                guard let tv = controller.currentEditor?.focusView as? NSView & NSTextInputClient else { return }
                for ch in keys {
                    switch ch {
                    case "\n": tv.insertNewline(nil)
                    case "\u{8}": tv.deleteBackward(nil)
                    default: tv.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0))
                    }
                }
            }
        }
        if let path = env["NOTEPAD_DO"], let list = try? String(contentsOfFile: path, encoding: .utf8) {
            // From a timer: in a block on the main queue, `wait` would hold up everything else that is queued there.
            Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in runCommands(list.split(separator: "\n").map(String.init), in: controller, output: path + ".out") }
        }
        if let path = env["NOTEPAD_PRINTPDF"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                Printing.print(text: controller.editor.text, font: controller.editorFont, jobTitle: controller.doc.title, window: nil,
                               pdf: URL(fileURLWithPath: path))
                exit(0)
            }
        }
        if let path = env["NOTEPAD_PANELSNAP"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                let panel: NSPanel = env["NOTEPAD_ACTION"] == "windowOpacity" ? OpacityPanel.shared : FindReplacePanel.shared
                panel.contentView?.layoutSubtreeIfNeeded()
                if let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                exit(0)
            }
        }
        if let path = env["NOTEPAD_LINKREPORT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard let art = controller.currentEditor?.textView as? ArtTextView else { exit(1) }
                var lines: [String] = []
                for (rect, link) in art.linkController.rects() {
                    let middle = NSPoint(x: rect.midX, y: rect.midY)
                    let farRight = NSPoint(x: rect.maxX + 200, y: rect.midY)
                    lines.append("\(link.url.absoluteString) | middle hit: \(art.linkController.link(at: middle)?.url.absoluteString ?? "none") | far right hit: \(art.linkController.link(at: farRight)?.url.absoluteString ?? "none")")
                }
                try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
                exit(0)
            }
        }
        if let path = env["NOTEPAD_DUMP"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + (env["NOTEPAD_DUMPDELAY"].flatMap(Double.init) ?? 1.2)) {
                let text = controller.editor.large.map { (try? $0.document.text.string(in: 0..<min(1000, $0.document.text.count))) ?? "" } ?? controller.editor.text
                let line = "\(controller.doc.title) | dirty=\(controller.doc.isDirty) | \(text)"
                try? line.write(toFile: path, atomically: true, encoding: .utf8)
                exit(0)
            }
        }
        if let list = env["NOTEPAD_COMMANDS"] {
            for item in list.split(separator: ",") {
                let parts = item.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2, let delay = Double(parts[0]) else { continue }
                let pieces = parts[1].split(separator: ":", maxSplits: 1).map(String.init)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { PluginManager.shared.runCommand(pieces[0], args: pieces.dropFirst().map { $0 }) }
            }
        }
        if let spec = env["NOTEPAD_SELECT"] {
            let p = spec.split(separator: ":").compactMap { Double($0) }
            if p.count == 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + p[0]) {
                    if let large = controller.currentEditor?.large {          // in bytes
                        large.document.selection = LargeSelection(min(Int(p[1]), large.document.text.count)..<min(Int(p[2]), large.document.text.count))
                        large.textView.selectionChanged()
                        large.textView.scrollToCaret()
                        return
                    }
                    let range = NSRange(location: Int(p[1]), length: Int(p[2]) - Int(p[1]))
                    controller.currentEditor?.textView.setSelectedRange(range)
                    controller.currentEditor?.textView.scrollRangeToVisible(range)
                }
            }
        }
        if let raw = env["NOTEPAD_ACTION"], let action = AppAction(rawValue: raw) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                NSLog("N4M running action \(raw)")
                ActionRouter.shared.perform(action, in: controller)
                NSLog("N4M action \(raw) returned")
            }
        }
        if let spec = env["NOTEPAD_MENUSNAP"] {   // "<menuIndex>:<path.png>"
            let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2, let index = Int(parts[0]) {
                if env["NOTEPAD_WRAP"] != nil { controller.setWordWrap(true) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    controller.menuStrip.openForDebug(index)
                    var opened = controller.menuStrip.openPanelForDebug
                    if env["NOTEPAD_MENUSUB"] != nil {   // View menu: step down to the Skins row so its submenu opens
                        for _ in 0..<6 { opened?.moveSelection(by: 1) }
                        let parent = opened
                        opened = parent?.child
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        if let view = opened?.contentView,
                           let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                            view.cacheDisplay(in: view.bounds, to: rep)
                            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: parts[1]))
                        }
                        NSApp.terminate(nil)
                    }
                }
            }
        }
        if env["NOTEPAD_WRAP"] != nil { controller.setWordWrap(true) }
        if env["NOTEPAD_STATUSBAR"] != nil { controller.setShowStatusBar(true, remember: false) }
        guard let path = env["NOTEPAD_SNAPSHOT"] else { return }
        let snapshotDelay = env["NOTEPAD_SNAPSHOTDELAY"].flatMap(Double.init) ?? (env["NOTEPAD_ACTION"] == nil ? 0.8 : 1.6)   // after NOTEPAD_ACTION has run (at 1.0 s)
        DispatchQueue.main.asyncAfter(deadline: .now() + snapshotDelay) {
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            if let view = controller.window?.contentView,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }
}
