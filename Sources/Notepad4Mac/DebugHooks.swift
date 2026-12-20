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
