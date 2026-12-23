import AppKit
import NotepadCore
import UniformTypeIdentifiers

/// Single place where menu actions become behaviour. Both the in-window menu strip and the real macOS
/// main menu (which gives us Cmd shortcuts) are built from `MenuModel` and call `perform`.
final class ActionRouter: NSObject, NSMenuItemValidation, NSMenuDelegate {
    static let shared = ActionRouter()

    /// The window that last became main; menu actions apply to it (the font panel can be key instead).
    weak var activeController: NotepadWindowController?

    /// Set by the plugin manager: runs the plugin command with this id.
    var pluginCommandHandler: ((String) -> Void)?
    /// Set by the plugin manager: handles the Plugins menu items.
    var pluginActionHandler: ((AppAction) -> Void)?

    func runPluginCommand(_ id: String) { pluginCommandHandler?(id) }

    func perform(_ action: AppAction, in controller: NotepadWindowController?) {
        #if DEVKIT
        if DevKitController.shared.handles(action) { return }
        #endif
        let c = controller ?? activeController
        switch action {
        case .newWindow: (NSApp.delegate as? AppDelegate)?.newWindow()
        case .exit: NSApp.terminate(nil)
        case .about:
            NSApp.orderFrontStandardAboutPanel(options: [.applicationName: Self.appName, .applicationVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""])
        #if !DEVKIT
        case .openDevKit: openDevKit()
        #endif
        case .appearanceSystem: AppearanceManager.shared.preference = .system
        case .appearanceLight: AppearanceManager.shared.preference = .light
        case .appearanceDark: AppearanceManager.shared.preference = .dark
        case .pageSetup: Printing.pageSetup()
        case .alwaysOnTop: AppSettings.alwaysOnTop.toggle()
        case .windowOpacity: OpacityPanel.shared.present()
        case .reopenLastFiles: AppSettings.reopenLastFiles.toggle()
        case .checkForUpdates: Updater.shared.checkForUpdates()
        case .autoUpdates: Updater.shared.automaticallyChecks.toggle()
        case .zenWindow: AppSettings.zenWindow.toggle()
        case .tabs: AppSettings.tabs.toggle()
        case .clickableLinks: AppSettings.clickableLinks.toggle()
        case .continueLists: AppSettings.continueLists.toggle()
        case .syntaxHighlighting: AppSettings.syntaxHighlighting.toggle()
        case .globalHotkey: (NSApp.delegate as? AppDelegate)?.setGlobalHotkey(!AppSettings.globalHotkey)
        case .clearRecent: NSDocumentController.shared.clearRecentDocuments(nil)
        case .skinDefault: SkinStore.shared.deselect()
        case .themeDefault: PluginManager.shared.selectTheme(nil)
        case .skinShowArt: SkinStore.shared.showsArt.toggle()
        case .skinInstall: installSkin()
        case .pluginManager, .pluginInstall, .pluginOpenFolder, .pluginReload, .pluginLog: pluginActionHandler?(action)
        case .skinOpenFolder:
            try? FileManager.default.createDirectory(at: SkinStore.folderURL, withIntermediateDirectories: true)
            NSWorkspace.shared.open(SkinStore.folderURL)
        default:
            guard let c else { return }
            performInWindow(action, c)
        }
    }

    #if !DEVKIT
    private func openDevKit() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.local.Notepad4Mac.DevKit") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init()) { _, error in
                guard let error else { return }
                DispatchQueue.main.async { NSAlert(error: error).runModal() }
            }
            return
        }
        let alert = NSAlert()
        alert.messageText = "Notepad4Mac DevKit is not installed."
        alert.informativeText = "It is a separate app for making skins."
        alert.addButton(withTitle: "Open Download Page")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(URL(string: "https://github.com/jurek-zsl/Notepad4Mac/releases/latest")!) }
    }
    #endif

    // MARK: skins

    /// Applies an installed skin; if it cannot be loaded the current look stays and an alert says why.
    func selectSkin(_ name: String) {
        do { try SkinStore.shared.select(name: name) } catch { showSkinError(error) }
    }

    private func installSkin() {
        let panel = NSOpenPanel()
        panel.title = "Install Skin"
        panel.message = "Choose a skin: a Winamp skin (.wsz) or a Notepad4Mac skin (.npsz)."
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "npsz"), UTType(filenameExtension: "wsz"), UTType.zip].compactMap { $0 }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let name = try SkinStore.shared.install(from: url)
            try SkinStore.shared.select(name: name)
        } catch { showSkinError(error) }
    }

    private func showSkinError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Not a usable skin"
        switch error {
        case SkinError.notASkin: alert.informativeText = "The file has none of the skin files Notepad4Mac uses (pledit.bmp, titlebar.bmp, pledit.txt, notepad.txt, art-*.png), or its name cannot be stored."
        case SkinError.badBitmap: alert.informativeText = "A picture in the skin is damaged or too large (bitmaps up to 2048 x 2048 pixels, art-*.png up to 512 x 512)."
        case let SkinError.zip(e): alert.informativeText = "The file is not a valid skin archive (\(e))."
        default: alert.informativeText = error.localizedDescription
        }
        alert.runModal()
    }

    private func performInWindow(_ action: AppAction, _ c: NotepadWindowController) {
        switch action {
        case .open: c.documentIO.openPanel()
        case .save: c.documentIO.save()
        case .saveAs: c.documentIO.saveAs()
        case .print: c.printDocument()
        case .closeWindow: c.closeFrontDocument()
        case .wordWrap: c.setWordWrap(!c.wordWrap)
        case .font:
            NSFontManager.shared.target = c
            NSFontManager.shared.setSelectedFont(c.editorFont, isMultiple: false)
            NSFontManager.shared.orderFrontFontPanel(nil)
        case .zoomIn: c.setZoom(c.zoomPercent + 10)
        case .zoomOut: c.setZoom(c.zoomPercent - 10)
        case .zoomReset: c.setZoom(100)
        case .statusBar: c.setShowStatusBar(!c.showStatusBar)
        case .newTab: if c.tabsEnabled { c.newTab() }
        case .nextTab: c.selectNextTab(by: 1)
        case .previousTab: c.selectNextTab(by: -1)
        case .undo: NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        case .redo: NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
        case .cut: NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
        case .copy: NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
        case .paste: NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
        case .delete: NSApp.sendAction(#selector(NSText.delete(_:)), to: nil, from: nil)
        case .selectAll: NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
        case .timeDate: c.insertTimeDate()
        case .find: FindReplacePanel.shared.present(replace: false)
        case .replace: FindReplacePanel.shared.present(replace: true)
        case .findNext: c.findNext(backwards: nil)
        case .goTo: c.goToLine()
        default: break
        }
    }

    func isChecked(_ action: AppAction, in controller: NotepadWindowController?) -> Bool {
        let c = controller ?? activeController
        switch action {
        case .wordWrap: return c?.wordWrap ?? false
        case .statusBar: return c?.showStatusBar ?? false
        case .appearanceSystem: return AppearanceManager.shared.preference == .system
        case .appearanceLight: return AppearanceManager.shared.preference == .light
        case .appearanceDark: return AppearanceManager.shared.preference == .dark
        case .skinDefault: return !SkinStore.shared.isActive
        case .themeDefault: return PluginManager.shared.isThemeSelected(nil)
        case .skinShowArt: return SkinStore.shared.showsArt
        case .alwaysOnTop: return AppSettings.alwaysOnTop
        case .reopenLastFiles: return AppSettings.reopenLastFiles
        case .autoUpdates: return Updater.shared.automaticallyChecks
        case .zenWindow: return AppSettings.zenWindow
        case .tabs: return AppSettings.tabs || PluginManager.shared.tabsEnabled
        case .clickableLinks: return AppSettings.clickableLinks
        case .continueLists: return AppSettings.continueLists
        case .syntaxHighlighting: return AppSettings.syntaxHighlighting
        case .globalHotkey: return AppSettings.globalHotkey
        default: return false
        }
    }

    func isEnabled(_ action: AppAction, in controller: NotepadWindowController?) -> Bool {
        #if DEVKIT
        if let enabled = DevKitController.shared.enables(action) { return enabled }
        if DevKitController.shared.project != nil, [.skinDefault, .skinInstall, .skinOpenFolder].contains(action) { return false }
        #endif
        let c = controller ?? activeController
        switch action {
        case .appearanceSystem, .appearanceLight, .appearanceDark: return !SkinStore.shared.isActive   // a skin sets all colours
        case .skinShowArt: return SkinStore.shared.hasBackdropArt   // greyed out with no skin, or a skin without art
        case .checkForUpdates: return Updater.shared.canCheck
        case .autoUpdates: return Updater.shared.isAvailable
        case .zenWindow: return !SkinStore.shared.isActive          // a skin brings its own window frame
        case .tabs: return !PluginManager.shared.tabsEnabled         // a plugin that holds tabs on decides
        case .newTab, .nextTab, .previousTab: return (c?.tabsEnabled ?? false) && (action == .newTab || (c?.tabs.tabs.count ?? 0) > 1)
        case .clickableLinks, .continueLists, .syntaxHighlighting: return true
        case .newWindow, .exit, .openDevKit, .about, .pageSetup, .alwaysOnTop, .windowOpacity, .reopenLastFiles, .globalHotkey, .skinDefault, .skinInstall, .skinOpenFolder, .themeDefault,
             .pluginManager, .pluginInstall, .pluginOpenFolder, .pluginReload, .pluginLog: return true
        case .clearRecent: return !NSDocumentController.shared.recentDocumentURLs.isEmpty
        case .statusBar: return c != nil && !(c?.wordWrap ?? false)
        case .print: return c != nil && c?.editor.large == nil         // thousands of pages
        default: return c != nil
        }
    }

    // MARK: main menu

    @objc func menuItemSelected(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let action = AppAction(rawValue: raw) else { return }
        perform(action, in: nil)
    }

    @objc func recentMenuItemSelected(_ item: NSMenuItem) {
        guard let token = item.representedObject as? RecentMenuToken else { return }
        openRecent(path: token.path)
    }

    /// Opens a File > Open Recent entry in the active window (a new one if that already holds a document).
    func openRecent(path: String) {
        guard let c = activeController ?? (NSApp.delegate as? AppDelegate)?.newWindow() else { return }
        c.documentIO.open(urls: [URL(fileURLWithPath: path)])
    }

    static var recentPaths: [String] { NSDocumentController.shared.recentDocumentURLs.map(\.path) }

    @objc func pluginCommandSelected(_ item: NSMenuItem) {
        guard let token = item.representedObject as? PluginCommandToken else { return }
        runPluginCommand(token.id)
    }

    @objc func skinMenuItemSelected(_ item: NSMenuItem) {
        guard let token = item.representedObject as? SkinMenuToken else { return }
        selectSkin(token.name)
    }

    @objc func themeMenuItemSelected(_ item: NSMenuItem) {
        guard let token = item.representedObject as? ThemeMenuToken else { return }
        PluginManager.shared.selectTheme(token.id)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let token = item.representedObject as? ThemeMenuToken {
            item.state = PluginManager.shared.isThemeSelected(token.id) ? .on : .off
            return true
        }
        if let token = item.representedObject as? SkinMenuToken {
            item.state = SkinStore.shared.selectedName == token.name ? .on : .off
            return true
        }
        guard let raw = item.representedObject as? String, let action = AppAction(rawValue: raw) else { return true }
        if item.state != .mixed, isCheckable(action) { item.state = isChecked(action, in: nil) ? .on : .off }
        return isEnabled(action, in: nil)
    }

    private func isCheckable(_ action: AppAction) -> Bool {
        [.wordWrap, .statusBar, .appearanceSystem, .appearanceLight, .appearanceDark, .skinDefault, .skinShowArt, .themeDefault,
         .zenWindow, .tabs, .clickableLinks, .continueLists, .syntaxHighlighting, .autoUpdates, .alwaysOnTop, .reopenLastFiles, .globalHotkey].contains(action)
    }

    /// Notepad4Mac, or Notepad4Mac DevKit for the app made with DEVKIT=1.
    private static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Notepad4Mac"

    func buildMainMenu() -> NSMenu {
        let main = NSMenu()
        // Application menu: Hide/Show only; Exit (Cmd+Q) lives in the File menu like Notepad.
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: Self.appName)
        appMenu.addItem(withTitle: "Hide \(Self.appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appItem.submenu = appMenu
        main.addItem(appItem)

        for spec in MenuModel.appMenus() {
            let item = NSMenuItem(title: spec.title, action: nil, keyEquivalent: "")
            item.submenu = makeMenu(title: spec.title, entries: spec.entries)
            main.addItem(item)
        }
        #if DEVKIT
        main.insertItem(DevKitController.shared.makeMenu(), at: main.numberOfItems - 1)   // before Help
        #endif
        return main
    }

    private func makeMenu(title: String, entries: [MenuEntry]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = true
        if title == Self.skinsMenuTitle || title == Self.recentMenuTitle { menu.delegate = self }   // refilled each time it opens
        populate(menu, entries)
        return menu
    }

    private static let skinsMenuTitle = "Skins"
    private static let recentMenuTitle = "Open Recent"

    /// The Skins submenu lists whatever is in the skins folder right now, Open Recent the files opened lately.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.title == Self.skinsMenuTitle || menu.title == Self.recentMenuTitle else { return }
        let specs = MenuModel.appMenus(listing: true)
        for spec in specs {
            for case let .submenu(title, entries) in spec.entries where title == menu.title {
                menu.removeAllItems()
                populate(menu, entries)
            }
        }
    }

    /// Hovering a skin in the menu shows it; the saved choice only changes on a click.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard menu.title == Self.skinsMenuTitle else { return }
        if let token = item?.representedObject as? SkinMenuToken { SkinStore.shared.preview(name: token.name) } else { SkinStore.shared.endPreview() }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu.title == Self.skinsMenuTitle else { return }
        DispatchQueue.main.async { SkinStore.shared.endPreview() }   // a click on a skin selects it first, which makes this a no-op
    }

    /// Gives a menu item its key equivalent: letters, digits and symbols as typed, F-keys and named keys as AppKit's function characters.
    private func apply(_ s: Shortcut, to item: NSMenuItem) {
        let named: [String: Int] = ["f1": NSF1FunctionKey, "f2": NSF2FunctionKey, "f3": NSF3FunctionKey, "f4": NSF4FunctionKey, "f5": NSF5FunctionKey,
                                    "f6": NSF6FunctionKey, "f7": NSF7FunctionKey, "f8": NSF8FunctionKey, "f9": NSF9FunctionKey, "f10": NSF10FunctionKey,
                                    "f11": NSF11FunctionKey, "f12": NSF12FunctionKey, "up": NSUpArrowFunctionKey, "down": NSDownArrowFunctionKey,
                                    "left": NSLeftArrowFunctionKey, "right": NSRightArrowFunctionKey, "delete": NSDeleteFunctionKey]
        let plain: [String: String] = ["enter": "\r", "tab": "\t", "escape": "\u{1B}", "space": " ", "backspace": "\u{8}"]
        if let code = named[s.key], let scalar = UnicodeScalar(code) { item.keyEquivalent = String(scalar) } else { item.keyEquivalent = plain[s.key] ?? s.key }
        var mask: NSEvent.ModifierFlags = []
        if s.command { mask.insert(.command) }
        if s.option { mask.insert(.option) }
        if s.shift { mask.insert(.shift) }
        if s.control { mask.insert(.control) }
        item.keyEquivalentModifierMask = mask
    }

    private func populate(_ menu: NSMenu, _ entries: [MenuEntry]) {
        for entry in entries {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case let .skin(name, title):
                let item = NSMenuItem(title: title, action: #selector(skinMenuItemSelected(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = SkinMenuToken(name: name)
                menu.addItem(item)
            case let .theme(id, title):
                let item = NSMenuItem(title: title, action: #selector(themeMenuItemSelected(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = ThemeMenuToken(id: id)
                menu.addItem(item)
            case let .command(id, title, shortcut):
                let item = NSMenuItem(title: title, action: #selector(pluginCommandSelected(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = PluginCommandToken(id: id)
                if let s = shortcut { apply(s, to: item) }
                menu.addItem(item)
            case let .recent(path, title):
                let item = NSMenuItem(title: title, action: #selector(recentMenuItemSelected(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = RecentMenuToken(path: path)
                menu.addItem(item)
            case let .submenu(subTitle, sub):
                let item = NSMenuItem(title: subTitle, action: nil, keyEquivalent: "")
                item.submenu = makeMenu(title: subTitle, entries: sub)
                menu.addItem(item)
            case let .item(itemTitle, action, shortcut, _):
                let item = NSMenuItem(title: itemTitle, action: #selector(menuItemSelected(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = action.rawValue
                if let s = shortcut { apply(s, to: item) }
                menu.addItem(item)
            }
        }
    }
}

/// Carries a plugin theme's id (`<plugin>/<theme>`) on a menu item.
final class ThemeMenuToken: NSObject {
    let id: String
    init(id: String) { self.id = id }
}

/// Carries a plugin command's id on a menu item.
final class PluginCommandToken: NSObject {
    let id: String
    init(id: String) { self.id = id }
}

/// Carries a recent file's path on a menu item.
final class RecentMenuToken: NSObject {
    let path: String
    init(path: String) { self.path = path }
}

/// Carries a skin's name on a menu item (a plain string could collide with an action's raw value).
final class SkinMenuToken: NSObject {
    let name: String
    init(name: String) { self.name = name }
}

extension Shortcut {
    /// Mac-style display text, e.g. "⇧⌘N", "⌥⌘F", "F5".
    var displayText: String {
        var text = ""
        if control { text += "⌃" }
        if option { text += "⌥" }
        if shift { text += "⇧" }
        if command { text += "⌘" }
        return text + key.uppercased()
    }
}
