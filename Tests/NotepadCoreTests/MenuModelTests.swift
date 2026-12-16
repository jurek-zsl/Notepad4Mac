import Testing
@testable import NotepadCore

private struct Flat { let title: String; let action: AppAction; let shortcut: Shortcut?; let checkable: Bool }

private func flatten(_ entries: [MenuEntry]) -> [Flat] {
    entries.flatMap { entry -> [Flat] in
        switch entry {
        case let .item(title, action, shortcut, checkable): return [Flat(title: title, action: action, shortcut: shortcut, checkable: checkable)]
        case .separator, .skin: return []
        case let .submenu(_, sub): return flatten(sub)
        }
    }
}

private let allItems = MenuModel.menus.flatMap { flatten($0.entries) }

@Suite struct MenuModelTests {
    @Test func topLevelMenusAreFileEditFormatViewHelp() {
        #expect(MenuModel.menus.map(\.title) == ["File", "Edit", "Format", "View", "Help"])
    }

    @Test func everyActionAppearsExactlyOnce() {
        for action in AppAction.allCases {
            #expect(allItems.filter { $0.action == action }.count == 1, "\(action)")
        }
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

    @Test func staticMenusMatchTheEmptySkinList() {
        #expect(MenuModel.menus.map(\.title) == MenuModel.menus(skinNames: []).map(\.title))
    }
}
