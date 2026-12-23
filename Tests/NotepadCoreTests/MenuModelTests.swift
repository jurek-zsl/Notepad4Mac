import Testing
@testable import NotepadCore

private struct Flat { let title: String; let action: AppAction; let shortcut: Shortcut?; let checkable: Bool }

private func flatten(_ entries: [MenuEntry]) -> [Flat] {
    entries.flatMap { entry -> [Flat] in
        switch entry {
        case let .item(title, action, shortcut, checkable): return [Flat(title: title, action: action, shortcut: shortcut, checkable: checkable)]
        case .separator, .skin, .recent, .command, .theme: return []
        case let .submenu(_, sub): return flatten(sub)
        }
    }
}

private let allItems = MenuModel.menus.flatMap { flatten($0.entries) }
/// With a theme listed, View also has the Themes submenu, which holds the one action the plain menus lack.
private let itemsWithThemes = MenuModel.menus(skinNames: [], themes: [(id: "p/t", title: "T")]).flatMap { flatten($0.entries) }

@Suite struct MenuModelTests {
    @Test func topLevelMenusAreFileEditFormatViewPluginsHelp() {
        #expect(MenuModel.menus.map(\.title) == ["File", "Edit", "Format", "View", "Plugins", "Help"])
    }

    @Test func viewMenuHasMacOSViewAndSyntaxHighlightingAsCheckableItems() {
        let view = flatten(MenuModel.menus.first { $0.title == "View" }?.entries ?? [])
        let mac = view.first { $0.action == .zenWindow }
        let syntax = view.first { $0.action == .syntaxHighlighting }
        #expect(mac?.title == "macOS View")
        #expect(mac?.checkable == true)
        #expect(syntax?.title == "Syntax Highlighting")
        #expect(syntax?.checkable == true)
        #expect(!view.contains { $0.title.contains("Zen") })
    }

    @Test func everyActionAppearsExactlyOnce() {
        for action in AppAction.allCases {
            #expect(itemsWithThemes.filter { $0.action == action }.count == 1, "\(action)")
        }
        #expect(allItems.filter { $0.action == .themeDefault }.isEmpty)
    }

    @Test func themesSubmenuAppearsOnlyWhenAPluginHasThemes() throws {
        func themes(_ list: [(id: String, title: String)]) -> [MenuEntry]? {
            let view = MenuModel.menus(skinNames: [], themes: list).first { $0.title == "View" }
            for case let .submenu(title, entries) in view?.entries ?? [] where title == "Themes" { return entries }
            return nil
        }
        #expect(themes([]) == nil)
        let entries = try #require(themes([(id: "a/night", title: "Night"), (id: "a/day", title: "Day")]))
        guard case .item(_, .themeDefault, _, true) = entries[0] else { Issue.record("first entry is the checkable Default"); return }
        guard case let .theme(id, title) = entries[1], id == "a/night", title == "Night" else { Issue.record("second entry is the first theme"); return }
        #expect(entries.count == 3)
    }

    @Test func editMenuEndsWithCheckForUpdatesAndTheAutomaticChecksSwitch() throws {
        let edit = try #require(MenuModel.menus.first { $0.title == "Edit" })
        let items = flatten(edit.entries)
        #expect(Array(items.suffix(2).map(\.action)) == [.checkForUpdates, .autoUpdates])
        #expect(items.suffix(2).map(\.title) == ["Check for Updates…", "Automatically Check for Updates"])
        #expect(items.last?.checkable == true)
        #expect(items.dropLast().last?.checkable == false)
    }

    @Test func noDuplicateShortcuts() {
        let shortcuts = allItems.compactMap(\.shortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
    }

    @Test func replaceIsCommandOptionF() {
        let replace = allItems.first { $0.action == .replace }
        #expect(replace?.shortcut == Shortcut(key: "f", command: true, option: true))
    }

    @Test func timeDateIsF5WithNoModifiers() {
        let item = allItems.first { $0.action == .timeDate }
        #expect(item?.shortcut == Shortcut(key: "f5"))
    }

    @Test func wordWrapStatusBarAndAppearanceItemsAreCheckable() {
        for action in [AppAction.wordWrap, .statusBar, .appearanceSystem, .appearanceLight, .appearanceDark] {
            #expect(allItems.first { $0.action == action }?.checkable == true, "\(action)")
        }
    }

    private func skinsSubmenu(_ names: [String]) -> [MenuEntry]? {
        let view = MenuModel.menus(skinNames: names).first { $0.title == "View" }
        for entry in view?.entries ?? [] {
            if case let .submenu(title, entries) = entry, title == "Skins" { return entries }
        }
        return nil
    }

    @Test func viewMenuHasSkinsSubmenuWithDefaultInstallAndOpenFolder() throws {
        let entries = try #require(skinsSubmenu([]))
        let actions = entries.compactMap { e -> AppAction? in if case let .item(_, a, _, _) = e { return a } else { return nil } }
        #expect(actions == [.skinDefault, .skinShowArt, .skinInstall, .skinOpenFolder])
    }

    @Test func skinNamesBecomeSkinEntriesInOrder() throws {
        let entries = try #require(skinsSubmenu(["A", "B"]))
        let names = entries.compactMap { e -> String? in if case let .skin(name, _) = e { return name } else { return nil } }
        #expect(names == ["A", "B"])
        guard case let .item(_, firstAction, _, _) = entries[0], case .skin = entries[1], case .skin = entries[2], case .separator = entries[3]
        else { Issue.record("unexpected order: \(entries)"); return }
        #expect(firstAction == .skinDefault)
    }

    @Test func skinEntriesShowFriendlyTitlesButKeepFileNames() throws {
        let entries = try #require(skinsSubmenu(["Amber.npsz", "Blueprint.npsz", "Blueprint.wsz"]))
        let pairs = entries.compactMap { e -> [String]? in if case let .skin(name, title) = e { return [name, title] } else { return nil } }
        #expect(pairs == [["Amber.npsz", "Amber"], ["Blueprint.npsz", "Blueprint.npsz"], ["Blueprint.wsz", "Blueprint.wsz"]])
    }

    @Test func defaultSkinItemIsCheckableAndSkinsFollowAppearance() throws {
        let entries = try #require(skinsSubmenu([]))
        guard case let .item(_, _, _, checkable) = entries[0] else { Issue.record("no default item"); return }
        #expect(checkable)
        let view = try #require(MenuModel.menus.first { $0.title == "View" })
        let titles = view.entries.compactMap { e -> String? in if case let .submenu(t, _) = e { return t } else { return nil } }
        #expect(titles == ["Appearance", "Skins"])
    }

    @Test func showSkinArtIsCheckableAndSitsBetweenTheSkinListAndInstall() throws {
        let entries = try #require(skinsSubmenu(["A"]))
        let index = try #require(entries.firstIndex { if case let .item(_, a, _, _) = $0 { return a == .skinShowArt } else { return false } })
        guard case let .item(title, _, _, checkable) = entries[index] else { return }
        #expect(title == "Show Skin Art" && checkable)
        guard case .separator = entries[index - 1] else { Issue.record("expected a separator before Show Skin Art"); return }
        guard case let .item(_, next, _, _) = entries[index + 2] else { Issue.record("expected Install Skin after a separator"); return }
        #expect(next == .skinInstall)
    }

    private func fileMenu(recent: [String] = []) -> [MenuEntry] {
        MenuModel.menus(skinNames: [], recentPaths: recent).first { $0.title == "File" }?.entries ?? []
    }

    @Test func fileMenuHasPageSetupAndPrintBetweenSaveAsAndClose() throws {
        let setup = try #require(allItems.first { $0.action == .pageSetup })
        let print = try #require(allItems.first { $0.action == .print })
        #expect(setup.title == "Page Setup…" && setup.shortcut == Shortcut(key: "p", command: true, shift: true))
        #expect(print.title == "Print…" && print.shortcut == Shortcut(key: "p", command: true))
        let actions = fileMenu().compactMap { e -> AppAction? in if case let .item(_, a, _, _) = e { return a } else { return nil } }
        let saveAs = try #require(actions.firstIndex(of: .saveAs)), close = try #require(actions.firstIndex(of: .closeWindow))
        #expect(saveAs < actions.firstIndex(of: .pageSetup)! && actions.firstIndex(of: .print)! < close)
    }

    private func openRecentEntries(_ recent: [String]) -> [MenuEntry]? {
        for entry in fileMenu(recent: recent) {
            if case let .submenu(title, entries) = entry, title == "Open Recent" { return entries }
        }
        return nil
    }

    @Test func openRecentListsRecentFilesNewestFirstThenClearMenu() throws {
        let entries = try #require(openRecentEntries(["/a/new.txt", "/b/old.txt"]))
        guard case let .recent(p0, t0) = entries[0], case let .recent(p1, t1) = entries[1], case .separator = entries[2],
              case let .item(_, action, _, _) = entries[3] else { Issue.record("unexpected entries: \(entries)"); return }
        #expect([p0, t0, p1, t1] == ["/a/new.txt", "new.txt", "/b/old.txt", "old.txt"])
        #expect(action == .clearRecent)
    }

    @Test func openRecentWithNothingRecentHasOnlyClearMenu() throws {
        let entries = try #require(openRecentEntries([]))
        #expect(entries.count == 1)
        guard case let .item(_, action, _, _) = entries[0] else { Issue.record("expected Clear Menu"); return }
        #expect(action == .clearRecent)
    }

    @Test func sameNamedRecentFilesAreToldApartByTheirFolder() {
        #expect(RecentFiles.titles(for: ["/x/notes.txt", "/y/notes.txt", "/x/todo.txt"]) == ["notes.txt — x", "notes.txt — y", "todo.txt"])
        #expect(RecentFiles.titles(for: []) == [])
    }

    @Test func staticMenusMatchTheEmptySkinList() {
        #expect(MenuModel.menus.map(\.title) == MenuModel.menus(skinNames: []).map(\.title))
    }

    @Test func windowAndStartupOptionsAreCheckableOrOpenADialogInTheViewMenu() {
        let view = MenuModel.menus.first { $0.title == "View" }!
        let items = flatten(view.entries)
        for action in [AppAction.alwaysOnTop, .reopenLastFiles, .globalHotkey] {
            #expect(items.first { $0.action == action }?.checkable == true, "\(action)")
        }
        let opacity = items.first { $0.action == .windowOpacity }
        #expect(opacity?.title == "Window Opacity…")
        #expect(opacity?.checkable == false)
    }

    @Test func theHotkeyItemSaysWhichKeysItUses() {
        #expect(allItems.first { $0.action == .globalHotkey }?.title == "New Window Hotkey (⌃⌥N)")
    }

    @Test func helpOpensTheDevKitAndSaysWhatTheAppIs() {
        let help = MenuModel.menus.first { $0.title == "Help" }!
        guard help.entries.count == 3, case let .item(title, action, shortcut, checkable) = help.entries[0], case .separator = help.entries[1],
              case let .item(about, aboutAction, _, _) = help.entries[2] else { Issue.record("expected an item, a separator and About"); return }
        #expect(title == "Open Notepad4Mac DevKit")
        #expect(action == .openDevKit && shortcut == nil && !checkable)
        #expect(about == "About Notepad4Mac" && aboutAction == .about)
    }

    @Test func theDevKitLeavesItsOwnItemOut() {
        let help = MenuModel.menus(skinNames: [], offersDevKit: false).first { $0.title == "Help" }!
        #expect(help.entries.count == 1)
        guard case .item(_, .about, _, _) = help.entries[0] else { Issue.record("expected About"); return }
    }
}
