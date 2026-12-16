import AppKit
import NotepadCore

/// Developer-only environment hooks used by the build checks; inert unless the variables are set.
///   NOTEPAD_APPEARANCE=light|dark|system  force an appearance for this run (not saved)
///   NOTEPAD_FULLSCREEN=1                  enter full screen shortly after launch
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
        guard let path = ProcessInfo.processInfo.environment["NOTEPAD_SNAPSHOT"] else { return }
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
