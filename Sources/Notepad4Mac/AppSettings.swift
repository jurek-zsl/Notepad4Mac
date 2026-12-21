import AppKit
import NotepadCore

/// Small app-wide preferences kept in UserDefaults. Setting one tells the open windows to look again.
enum AppSettings {
    static let didChange = Notification.Name("Notepad4Mac.appSettingsDidChange")
    static let opacityRange = 0.3...1.0
    private static let defaults = UserDefaults.standard

    /// The debug hooks set `NOTEPAD_NOSESSION` so test runs neither read nor write the saved list of open files.
    static let sessionDisabled = ProcessInfo.processInfo.environment["NOTEPAD_NOSESSION"] != nil

    static var alwaysOnTop: Bool {
        get { defaults.bool(forKey: "alwaysOnTop") }
        set { set(newValue, forKey: "alwaysOnTop") }
    }

    /// 0.3...1, how see-through the windows are.
    static var windowOpacity: Double {
        get { (defaults.object(forKey: "windowOpacity") as? Double).map { min(max($0, opacityRange.lowerBound), opacityRange.upperBound) } ?? 1 }
        set { set(min(max(newValue, opacityRange.lowerBound), opacityRange.upperBound), forKey: "windowOpacity") }
    }

    /// On unless switched off: the files that were open when the app last closed come back at the next start.
    static var reopenLastFiles: Bool {
        get { defaults.object(forKey: "reopenLastFiles") as? Bool ?? true }
        set { set(newValue, forKey: "reopenLastFiles") }
    }

    /// Off unless switched on: ⌃⌥N opens a new window from any app. The app then stays open after its last window closes.
    static var globalHotkey: Bool {
        get { defaults.bool(forKey: "globalHotkey") }
        set { set(newValue, forKey: "globalHotkey") }
    }

    /// View > macOS View. On unless switched off: real macOS title bar, no menu strip, status bar on top. Off is the Windows-style frame.
    /// (It was called Zen Window before 1.6.0; the saved setting keeps its old key.)
    static var zenWindow: Bool {
        get { flag("zenWindow", default: true) }
        set { set(newValue, forKey: "zenWindow") }
    }

    /// Off unless switched on: a window can hold several documents, shown as tabs (a plugin can also turn tabs on).
    static var tabs: Bool {
        get { flag("tabs", default: false) }
        set { set(newValue, forKey: "tabs") }
    }

    /// Off unless switched on: files with a known extension (Swift, Python, JSON, Markdown…) get syntax colours. Only colours: the text is untouched.
    static var syntaxHighlighting: Bool {
        get { flag("syntaxHighlighting", default: false) }
        set { set(newValue, forKey: "syntaxHighlighting") }
    }

    /// On unless switched off: web and mail addresses in the text are underlined and ⌘-click opens them.
    static var clickableLinks: Bool {
        get { flag("clickableLinks", default: true) }
        set { set(newValue, forKey: "clickableLinks") }
    }

    /// On unless switched off: Return on a `- `, `* ` or `1. ` line starts the next item (and on an empty item clears the marker).
    static var continueLists: Bool {
        get { flag("continueLists", default: true) }
        set { set(newValue, forKey: "continueLists") }
    }

    /// Paths of the files that were open at the end of the last session.
    /// The files open when the app last closed, grouped by window. An older version saved one flat list (a window per file) under
    /// "lastSession"; that is still read when nothing is saved in the new form.
    static var lastSessionWindows: [[String]] {
        get {
            if sessionDisabled { return [] }
            if let saved = defaults.object(forKey: "lastSessionWindows") { return SessionRestore.windows(fromStored: saved) }
            return SessionRestore.windows(fromStored: defaults.object(forKey: "lastSession"))
        }
        set { if !sessionDisabled { defaults.set(newValue, forKey: "lastSessionWindows") } }
    }


    /// A yes/no setting. Besides a saved boolean it reads `-key NO` / `-key YES` on the command line (a string), so a run can be
    /// started with a setting changed without touching the saved one.
    private static func flag(_ key: String, default fallback: Bool) -> Bool {
        guard let value = defaults.object(forKey: key) else { return fallback }
        if let bool = value as? Bool { return bool }
        if let text = value as? String { return ["yes", "true", "1"].contains(text.lowercased()) }
        return fallback
    }

    private static func set(_ value: Any, forKey key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
