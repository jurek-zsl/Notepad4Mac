import AppKit
import NotepadCore

/// Developer-only environment hooks used by the build checks; inert unless the variables are set.
///   NOTEPAD_APPEARANCE=light|dark|system  force an appearance for this run (not saved)
///   NOTEPAD_FULLSCREEN=1                  enter full screen shortly after launch
///   NOTEPAD_LOAD=/file.txt  NOTEPAD_WRAP=1  NOTEPAD_STATUSBAR=1   preset the first tab and view options
///   NOTEPAD_SNAPSHOT=/path.png            render the window contents to a PNG, then quit
enum DebugHooks {
    static func applyEnvironmentAppearance() {
        guard let raw = ProcessInfo.processInfo.environment["NOTEPAD_APPEARANCE"],
              let preference = AppearancePreference(rawValue: raw) else { return }
        AppearanceManager.shared.persistsPreference = false
        AppearanceManager.shared.preference = preference
    }

    static func install(for controller: NotepadWindowController) {
        if ProcessInfo.processInfo.environment["NOTEPAD_FULLSCREEN"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { controller.window?.toggleFullScreen(nil) }
        }
        let env = ProcessInfo.processInfo.environment
        if let file = env["NOTEPAD_LOAD"], let text = try? String(contentsOfFile: file, encoding: .utf8) {
            controller.currentEditor?.load(text)
        }
        if let n = env["NOTEPAD_TABS"].flatMap(Int.init), n > 1 {
            // Name the first tab and add n-1 more named tabs; the third one is dirty and selected.
            let first = controller.tabs.tabs[0].id
            controller.tabs.update(first) { $0.url = URL(fileURLWithPath: "/tmp/readme.txt") }
            for i in 2...n {
                let id = controller.newTab()
                controller.tabs.update(id) { $0.url = URL(fileURLWithPath: "/tmp/notes-\(i).txt") }
                if i == 3 { controller.tabs.update(id) { $0.isDirty = true } }
            }
            if n >= 3 { controller.selectTab(controller.tabs.tabs[2].id) } else { controller.reloadTabs() }
        }
        if env["NOTEPAD_WRAP"] != nil { controller.setWordWrap(true) }
        if env["NOTEPAD_STATUSBAR"] != nil { controller.setShowStatusBar(true) }
        guard let path = env["NOTEPAD_SNAPSHOT"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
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
