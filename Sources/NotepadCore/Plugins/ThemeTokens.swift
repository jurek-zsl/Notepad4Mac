import Foundation

public enum ThemeError: Error, Equatable, Sendable {
    case notJSON, notObject, tooLarge
    case missing(String)
    case badColor(String)
    case invalid(String)
}

/// Colours and sizes beyond `Theme` that a plugin theme may set. Everything is optional: the app derives what is not set.
public struct ThemeExtras: Equatable, Sendable {
    public static let syntaxScopes = ["keyword", "string", "comment", "number", "type", "function", "operator", "tag", "attribute", "variable", "constant", "punctuation"]

    public var editorFont: String?
    public var editorFontSize: Double?
    public var uiFont: String?
    public var lineHighlight, gutter, gutterText, bracketMatch, accent: RGB?
    public var activityBar, sideBar, panel, tabActive, tabInactive: RGB?
    public var syntax: [String: RGB] = [:]
    public var menuHeight, titleBarHeight, borderWidth: Int?
    /// Hard edges (no anti-aliasing, no rounding) for the whole chrome, like the default look.
    public var crisp = false

    public init() {}
}

/// A theme from a plugin: the app's `Theme` (so every existing view keeps working) plus `ThemeExtras`.
public struct PluginTheme: Equatable, Sendable {
    public var id, label: String
    public var base: Theme
    public var extras: ThemeExtras

    public static let maxBytes = 256 * 1024

    /// One flat JSON object: `id`, `label`, optional `base` (`"light"` or `"dark"`, otherwise `fallback`), any `Theme` colour by its
    /// field name, the extra tokens, `syntax: {scope: colour}` and the metrics. Colours are `#rrggbb`, `#rgb` or the same without `#`.
    /// Unknown keys are ignored so a theme written for a newer app still loads. Text colours below 3:1 contrast against their
    /// background are replaced, so a theme cannot make text unreadable.
    public static func parse(_ data: Data, fallback: Theme) throws -> PluginTheme {
        guard data.count <= maxBytes else { throw ThemeError.tooLarge }
        guard let any = try? JSONSerialization.jsonObject(with: data) else { throw ThemeError.notJSON }
        guard let object = JSONValue(any: any).object else { throw ThemeError.notObject }

        guard let id = object["id"]?.string, !id.isEmpty, id.count <= 64 else { throw ThemeError.missing("id") }
        guard let label = object["label"]?.string, !label.isEmpty, label.count <= 100 else { throw ThemeError.missing("label") }
        var base = fallback
        switch object["base"]?.string {
        case "light": base = .light
        case "dark": base = .dark
        default: break
        }

        var colors: [String: RGB] = [:]
        for key in themeColorKeys {
            if let value = object[key] { colors[key] = try color(value, key) }
        }
        var x = ThemeExtras()
        func token(_ key: String) throws -> RGB? { try object[key].map { try color($0, key) } }
        x.lineHighlight = try token("lineHighlight"); x.gutter = try token("gutter"); x.gutterText = try token("gutterText")
        x.bracketMatch = try token("bracketMatch"); x.accent = try token("accent")
        x.activityBar = try token("activityBar"); x.sideBar = try token("sideBar"); x.panel = try token("panel")
        x.tabActive = try token("tabActive"); x.tabInactive = try token("tabInactive")
        if let syntax = object["syntax"]?.object {
            for scope in ThemeExtras.syntaxScopes { if let v = syntax[scope] { x.syntax[scope] = try color(v, "syntax.\(scope)") } }
        }
        x.editorFont = object["editorFont"]?.string.flatMap { $0.count <= 100 ? $0 : nil }
        x.uiFont = object["uiFont"]?.string.flatMap { $0.count <= 100 ? $0 : nil }
        x.editorFontSize = object["editorFontSize"]?.number.map { min(max($0, 6), 96) }
        func metric(_ key: String, _ range: ClosedRange<Int>) -> Int? {
            object[key]?.number.map { min(max(Int($0.rounded()), range.lowerBound), range.upperBound) }
        }
        x.menuHeight = metric("menuHeight", 16...64)
        x.titleBarHeight = metric("titleBarHeight", 16...64)
        x.borderWidth = metric("borderWidth", 0...4)
        x.crisp = object["crisp"]?.bool ?? false

        return PluginTheme(id: id, label: label, base: Theme.layered(colors, over: base), extras: x)
    }

    static let themeColorKeys = ["page", "pageText", "titleBar", "inactiveTab", "activeTab", "menuStrip", "menuText", "hover", "border",
                                 "scrollTrack", "scrollThumb", "scrollThumbHover", "arrow", "captionGlyph", "closeHover", "closeHoverGlyph",
                                 "selection", "caret", "statusBar", "statusText"]

    static func color(_ value: JSONValue, _ key: String) throws -> RGB {
        guard var text = value.string else { throw ThemeError.badColor(key) }
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6, text.allSatisfy(\.isHexDigit), let n = UInt32(text, radix: 16) else { throw ThemeError.badColor(key) }
        return RGB(hex: n)
    }
}

extension Theme {
    static let minimumTextContrast = 3.0

    /// `base` with the given colours (by field name) laid over it, then the contrast guard applied.
    static func layered(_ colors: [String: RGB], over base: Theme) -> Theme {
        func c(_ key: String, _ fallback: RGB) -> RGB { colors[key] ?? fallback }
        let page = c("page", base.page), menuStrip = c("menuStrip", base.menuStrip), titleBar = c("titleBar", base.titleBar)
        let statusBar = c("statusBar", base.statusBar), scrollTrack = c("scrollTrack", base.scrollTrack)

        /// Keeps `text` if it is readable on `background`; otherwise the base theme's text, otherwise black or white.
        func readable(_ text: RGB, on background: RGB, base baseText: RGB) -> RGB {
            if text.contrastRatio(with: background) >= minimumTextContrast { return text }
            if baseText.contrastRatio(with: background) >= minimumTextContrast { return baseText }
            let black = RGB(hex: 0x000000), white = RGB(hex: 0xFFFFFF)
            return black.contrastRatio(with: background) >= white.contrastRatio(with: background) ? black : white
        }

        return Theme(
            page: page, pageText: readable(c("pageText", base.pageText), on: page, base: base.pageText),
            titleBar: titleBar, inactiveTab: c("inactiveTab", base.inactiveTab),
            activeTab: c("activeTab", base.activeTab), menuStrip: menuStrip,
            menuText: readable(c("menuText", base.menuText), on: menuStrip, base: base.menuText),
            hover: c("hover", base.hover), border: c("border", base.border),
            scrollTrack: scrollTrack, scrollThumb: c("scrollThumb", base.scrollThumb),
            scrollThumbHover: c("scrollThumbHover", base.scrollThumbHover),
            arrow: readable(c("arrow", base.arrow), on: scrollTrack, base: base.arrow),
            captionGlyph: readable(c("captionGlyph", base.captionGlyph), on: titleBar, base: base.captionGlyph),
            closeHover: c("closeHover", base.closeHover), closeHoverGlyph: c("closeHoverGlyph", base.closeHoverGlyph),
            selection: c("selection", base.selection),
            caret: readable(c("caret", base.caret), on: page, base: base.caret),
            statusBar: statusBar,
            statusText: readable(c("statusText", base.statusText), on: statusBar, base: base.statusText))
    }
}

// MARK: chrome

public enum TitleBarMode: String, Sendable { case `default`, hidden, native }
public enum Visibility: String, Sendable { case `default`, hidden }
public enum StatusBarMode: String, Sendable { case `default`, hidden, bottom, top }
public enum FrameMode: String, Sendable { case `default`, borderless }

/// How a plugin wants the window's frame to look (`contributes.chrome`). `.default` means "not set".
public struct ChromeSettings: Equatable, Sendable {
    public var titleBar: TitleBarMode = .default
    public var menuStrip: Visibility = .default
    public var statusBar: StatusBarMode = .default
    public var windowFrame: FrameMode = .default

    public init() {}

    /// The built-in Zen Window (View > Zen Window): the real macOS title bar, no menu strip (the menu bar at the top of the screen
    /// has every menu), and the status bar on top. A plugin's own chrome settings are merged over it.
    public static let zen: ChromeSettings = {
        var c = ChromeSettings()
        c.titleBar = .native
        c.menuStrip = .hidden
        c.statusBar = .top
        return c
    }()

    /// A value that is missing, not a string or not one of the known words keeps the default.
    public static func parse(_ value: JSONValue) -> ChromeSettings {
        var c = ChromeSettings()
        guard let object = value.object else { return c }
        if let s = object["titleBar"]?.string, let v = TitleBarMode(rawValue: s) { c.titleBar = v }
        if let s = object["menuStrip"]?.string, let v = Visibility(rawValue: s) { c.menuStrip = v }
        if let s = object["statusBar"]?.string, let v = StatusBarMode(rawValue: s) { c.statusBar = v }
        if let s = object["windowFrame"]?.string, let v = FrameMode(rawValue: s) { c.windowFrame = v }
        return c
    }

    /// `later`'s settings win wherever it set something.
    public func merging(_ later: ChromeSettings) -> ChromeSettings {
        var c = self
        if later.titleBar != .default { c.titleBar = later.titleBar }
        if later.menuStrip != .default { c.menuStrip = later.menuStrip }
        if later.statusBar != .default { c.statusBar = later.statusBar }
        if later.windowFrame != .default { c.windowFrame = later.windowFrame }
        return c
    }

    /// The keys both settings set to different values, for the manager to show.
    public func conflicts(with other: ChromeSettings) -> [String] {
        var keys: [String] = []
        if titleBar != .default, other.titleBar != .default, titleBar != other.titleBar { keys.append("titleBar") }
        if menuStrip != .default, other.menuStrip != .default, menuStrip != other.menuStrip { keys.append("menuStrip") }
        if statusBar != .default, other.statusBar != .default, statusBar != other.statusBar { keys.append("statusBar") }
        if windowFrame != .default, other.windowFrame != .default, windowFrame != other.windowFrame { keys.append("windowFrame") }
        return keys
    }
}

// MARK: what a manifest says about themes and chrome

/// A theme file a plugin ships: `file` is a path inside the plugin folder.
public struct ThemeSpec: Equatable, Sendable {
    public var id, label, file: String
    public init(id: String, label: String, file: String) { self.id = id; self.label = label; self.file = file }
}

public extension PluginContributions {
    /// `contributes.themes`; an entry without an id, label or a safe `.json` path inside the folder is skipped.
    var themes: [ThemeSpec] {
        (raw["themes"]?.array ?? []).compactMap { item in
            guard let id = item["id"]?.string, !id.isEmpty, id.count <= 64, let label = item["label"]?.string, !label.isEmpty,
                  let file = item["file"]?.string, file.lowercased().hasSuffix(".json"), PluginManifest.isSafeRelativePath(file) else { return nil }
            return ThemeSpec(id: id, label: label, file: file)
        }
    }

    /// `contributes.chrome` (needs the `window` permission to take effect).
    var chrome: ChromeSettings { raw["chrome"].map(ChromeSettings.parse) ?? ChromeSettings() }
}
