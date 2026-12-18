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


    private static func set(_ value: Any, forKey key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
