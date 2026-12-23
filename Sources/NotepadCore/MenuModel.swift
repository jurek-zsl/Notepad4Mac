public enum AppAction: String, CaseIterable, Sendable {
    case newWindow, open, clearRecent, save, saveAs, pageSetup, print, closeWindow, exit
    case undo, redo, cut, copy, paste, delete, find, findNext, replace, goTo, selectAll, timeDate
    case wordWrap, font, continueLists
    case zoomIn, zoomOut, zoomReset, statusBar
    case zenWindow, tabs, newTab, nextTab, previousTab, clickableLinks, syntaxHighlighting
    case checkForUpdates, autoUpdates
    case alwaysOnTop, windowOpacity, reopenLastFiles, globalHotkey
    case appearanceSystem, appearanceLight, appearanceDark
    case skinDefault, skinShowArt, skinInstall, skinOpenFolder
    case themeDefault
    case pluginManager, pluginInstall, pluginOpenFolder, pluginReload, pluginLog
    case openDevKit, about
}

public struct Shortcut: Hashable, Sendable {
    /// Lowercase character, or "f5".
    public var key: String
    public var command: Bool
    public var option: Bool
    public var shift: Bool
    public var control: Bool

    public init(key: String, command: Bool = false, option: Bool = false, shift: Bool = false, control: Bool = false) {
        self.key = key
        self.command = command
        self.option = option
        self.shift = shift
        self.control = control
    }
}

public enum MenuEntry: Sendable {
    case item(title: String, action: AppAction, shortcut: Shortcut?, checkable: Bool)
    case separator
    case submenu(title: String, entries: [MenuEntry])
    /// An installed skin: `name` is its file name (its identity), `title` what the menu shows. The UI checks the active one and applies it on click.
    case skin(name: String, title: String)
    /// A recently opened file: `path` is what to open, `title` what the menu shows.
    case recent(path: String, title: String)
    /// A theme from a plugin: `id` is `<plugin id>/<theme id>`. The UI checks the active one and applies it on click.
    case theme(id: String, title: String)
    /// A command added by a plugin: `id` is what runs, `title` what the menu shows.
    case command(id: String, title: String, shortcut: Shortcut?)
}

public struct MenuSpec: Sendable {
    public let title: String
    public let entries: [MenuEntry]
}

public enum MenuModel {
    private static func item(_ title: String, _ action: AppAction, _ shortcut: Shortcut? = nil, checkable: Bool = false) -> MenuEntry {
        .item(title: title, action: action, shortcut: shortcut, checkable: checkable)
    }
    private static func cmd(_ key: String, shift: Bool = false, option: Bool = false) -> Shortcut {
        Shortcut(key: key, command: true, option: option, shift: shift)
    }

    /// The menus without any installed skins or recent files listed (used by tests and as the static default).
    public static let menus: [MenuSpec] = menus(skinNames: [])

    /// The menus with one entry per installed skin in View > Skins and per recent file in File > Open Recent (newest first).
    /// With `themes` (from plugins), View also gets a Themes submenu. The DevKit does not offer to open itself.
    public static func menus(skinNames: [String], recentPaths: [String] = [], themes: [(id: String, title: String)] = [], offersDevKit: Bool = true) -> [MenuSpec] { [
        MenuSpec(title: "File", entries: [
            item("New", .newWindow, cmd("n")),
            item("New Tab", .newTab, cmd("t")),
            .separator,
            item("Open…", .open, cmd("o")),
            .submenu(title: "Open Recent", entries:
                zip(recentPaths, RecentFiles.titles(for: recentPaths)).map { MenuEntry.recent(path: $0, title: $1) }
                + (recentPaths.isEmpty ? [] : [.separator])
                + [item("Clear Menu", .clearRecent)]),
            item("Save", .save, cmd("s")),
            item("Save As…", .saveAs, cmd("s", shift: true)),
            .separator,
            item("Page Setup…", .pageSetup, cmd("p", shift: true)),
            item("Print…", .print, cmd("p")),
            .separator,
            item("Close", .closeWindow, cmd("w")),
            .separator,
            item("Exit", .exit, cmd("q")),
        ]),
        MenuSpec(title: "Edit", entries: [
            item("Undo", .undo, cmd("z")),
            item("Redo", .redo, cmd("z", shift: true)),
            .separator,
            item("Cut", .cut, cmd("x")),
            item("Copy", .copy, cmd("c")),
            item("Paste", .paste, cmd("v")),
            item("Delete", .delete),
            .separator,
            item("Find…", .find, cmd("f")),
            item("Find Next", .findNext, cmd("g")),
            item("Replace…", .replace, cmd("f", option: true)),
            item("Go To…", .goTo, cmd("l")),
            .separator,
            item("Select All", .selectAll, cmd("a")),
            item("Time/Date", .timeDate, Shortcut(key: "f5")),
            .separator,
            item("Check for Updates…", .checkForUpdates),
            item("Automatically Check for Updates", .autoUpdates, checkable: true),
        ]),
        MenuSpec(title: "Format", entries: [
            item("Word Wrap", .wordWrap, checkable: true),
            item("Font…", .font),
        ]),
        MenuSpec(title: "View", entries: [
            item("Zoom In", .zoomIn, cmd("=")),
            item("Zoom Out", .zoomOut, cmd("-")),
            item("Restore Default Zoom", .zoomReset, cmd("0")),
            .separator,
            item("Status Bar", .statusBar, checkable: true),
            .separator,
            item("macOS View", .zenWindow, checkable: true),
            item("Tabs", .tabs, checkable: true),
            item("Next Tab", .nextTab, cmd("]", shift: true)),
            item("Previous Tab", .previousTab, cmd("[", shift: true)),
            .separator,
            item("Clickable Links", .clickableLinks, checkable: true),
            item("Continue Lists", .continueLists, checkable: true),
            item("Syntax Highlighting", .syntaxHighlighting, checkable: true),
            .separator,
            item("Always on Top", .alwaysOnTop, checkable: true),
            item("Window Opacity…", .windowOpacity),
            .separator,
            item("Reopen Last Files at Startup", .reopenLastFiles, checkable: true),
            item("New Window Hotkey (⌃⌥N)", .globalHotkey, checkable: true),
            .separator,
            .submenu(title: "Appearance", entries: [
                item("System", .appearanceSystem, checkable: true),
                item("Light", .appearanceLight, checkable: true),
                item("Dark", .appearanceDark, checkable: true),
            ]),
            .submenu(title: "Skins", entries:
                [item("Default", .skinDefault, checkable: true)]
                + skinNames.map { MenuEntry.skin(name: $0, title: SkinFormat.displayName(ofFileName: $0, among: skinNames)) }
                + [.separator, item("Show Skin Art", .skinShowArt, checkable: true),
                   .separator, item("Install Skin…", .skinInstall), item("Open Skins Folder", .skinOpenFolder)]),
        ] + (themes.isEmpty ? [] : [
            .submenu(title: "Themes", entries: [item("Default", .themeDefault, checkable: true)] + themes.map { MenuEntry.theme(id: $0.id, title: $0.title) }),
        ])),
        MenuSpec(title: "Plugins", entries: [
            item("Manage Plugins…", .pluginManager),
            item("Install Plugin…", .pluginInstall),
            item("Open Plugins Folder", .pluginOpenFolder),
            .separator,
            item("Reload All Plugins", .pluginReload),
            item("Show Plugin Log", .pluginLog),
        ]),
        MenuSpec(title: "Help", entries: (offersDevKit ? [item("Open Notepad4Mac DevKit", .openDevKit), .separator] : []) + [
            item("About Notepad4Mac", .about),
        ]),
    ] }
}
