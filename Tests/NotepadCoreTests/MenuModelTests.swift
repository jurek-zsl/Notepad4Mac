import Testing
@testable import NotepadCore

private struct Flat { let title: String; let action: AppAction; let shortcut: Shortcut?; let checkable: Bool }

private func flatten(_ entries: [MenuEntry]) -> [Flat] {
    entries.flatMap { entry -> [Flat] in
        switch entry {
        case let .item(title, action, shortcut, checkable): return [Flat(title: title, action: action, shortcut: shortcut, checkable: checkable)]
        case .separator: return []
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
}
