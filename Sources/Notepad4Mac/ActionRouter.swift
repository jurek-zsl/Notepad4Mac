import AppKit
import NotepadCore

/// Single place where menu actions become behaviour. Both the in-window menu strip and the real macOS
/// main menu (which gives us Cmd shortcuts) are built from `MenuModel` and call `perform`.
final class ActionRouter: NSObject, NSMenuItemValidation {
    static let shared = ActionRouter()

    /// The window that last became main; menu actions apply to it (the font panel can be key instead).
    weak var activeController: NotepadWindowController?

    func perform(_ action: AppAction, in controller: NotepadWindowController?) {
        let c = controller ?? activeController
        switch action {
        case .newWindow: (NSApp.delegate as? AppDelegate)?.newWindow()
        case .exit: NSApp.terminate(nil)
        case .about:
            NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "Notepad4Mac", .applicationVersion: "1.0"])
        case .appearanceSystem: AppearanceManager.shared.preference = .system
        case .appearanceLight: AppearanceManager.shared.preference = .light
        case .appearanceDark: AppearanceManager.shared.preference = .dark
        default:
            guard let c else { return }
            performInWindow(action, c)
        }
    }

    private func performInWindow(_ action: AppAction, _ c: NotepadWindowController) {
        switch action {
        case .open: c.documentIO.openPanel()
        case .save: c.documentIO.save()
        case .saveAs: c.documentIO.saveAs()
        case .closeWindow: c.window?.performClose(nil)
        case .wordWrap: c.setWordWrap(!c.wordWrap)
        case .font:
            NSFontManager.shared.target = c
            NSFontManager.shared.setSelectedFont(c.editorFont, isMultiple: false)
            NSFontManager.shared.orderFrontFontPanel(nil)
        case .zoomIn: c.setZoom(c.zoomPercent + 10)
        case .zoomOut: c.setZoom(c.zoomPercent - 10)
        case .zoomReset: c.setZoom(100)
        case .statusBar: c.setShowStatusBar(!c.showStatusBar)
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
        default: return false
        }
    }

    func isEnabled(_ action: AppAction, in controller: NotepadWindowController?) -> Bool {
        let c = controller ?? activeController
        switch action {
        case .newWindow, .exit, .about, .appearanceSystem, .appearanceLight, .appearanceDark: return true
        case .statusBar: return c != nil && !(c?.wordWrap ?? false)
        default: return c != nil
        }
    }

    // MARK: main menu

    @objc func menuItemSelected(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let action = AppAction(rawValue: raw) else { return }
        perform(action, in: nil)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let raw = item.representedObject as? String, let action = AppAction(rawValue: raw) else { return true }
        if item.state != .mixed, isCheckable(action) { item.state = isChecked(action, in: nil) ? .on : .off }
        return isEnabled(action, in: nil)
    }

    private func isCheckable(_ action: AppAction) -> Bool {
        [.wordWrap, .statusBar, .appearanceSystem, .appearanceLight, .appearanceDark].contains(action)
    }

    func buildMainMenu() -> NSMenu {
        let main = NSMenu()
        // Application menu: Hide/Show only; Exit (Cmd+Q) lives in the File menu like Notepad.
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Notepad4Mac")
        appMenu.addItem(withTitle: "Hide Notepad4Mac", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appItem.submenu = appMenu
        main.addItem(appItem)

        for spec in MenuModel.menus {
            let item = NSMenuItem(title: spec.title, action: nil, keyEquivalent: "")
            item.submenu = makeMenu(title: spec.title, entries: spec.entries)
            main.addItem(item)
        }
        return main
    }

    private func makeMenu(title: String, entries: [MenuEntry]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = true
        for entry in entries {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case let .submenu(subTitle, sub):
                let item = NSMenuItem(title: subTitle, action: nil, keyEquivalent: "")
                item.submenu = makeMenu(title: subTitle, entries: sub)
                menu.addItem(item)
            case let .item(itemTitle, action, shortcut, _):
                let item = NSMenuItem(title: itemTitle, action: #selector(menuItemSelected(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = action.rawValue
                if let s = shortcut {
                    item.keyEquivalent = s.key == "f5" ? String(UnicodeScalar(NSF5FunctionKey)!) : s.key
                    var mask: NSEvent.ModifierFlags = []
                    if s.command { mask.insert(.command) }
                    if s.option { mask.insert(.option) }
                    if s.shift { mask.insert(.shift) }
                    if s.control { mask.insert(.control) }
                    item.keyEquivalentModifierMask = mask
                }
                menu.addItem(item)
            }
        }
        return menu
    }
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
