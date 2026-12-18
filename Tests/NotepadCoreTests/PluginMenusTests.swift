import XCTest
@testable import NotepadCore

final class PluginMenusTests: XCTestCase {
    private func titles(_ menus: [MenuSpec]) -> [String] { menus.map(\.title) }

    private func commandTitles(_ entries: [MenuEntry]) -> [String] {
        entries.compactMap { if case let .command(_, title, _) = $0 { return title } else { return nil } }
    }

    private func contribution(menu: String, commands: [(String, String)], hide: [String] = []) -> PluginMenuContribution {
        PluginMenuContribution(menu: menu, entries: commands.map { .command(id: $0.0, title: $0.1, shortcut: nil) }, hide: hide)
    }

    func testDefaultMenusUnchangedWithNoPlugins() {
        XCTAssertEqual(titles(MenuModel.menus(skinNames: [], recentPaths: [], plugins: [])), titles(MenuModel.menus))
    }

    func testPluginsMenuHoldsTheManagementItems() {
        let plugins = MenuModel.menus.first { $0.title == "Plugins" }
        let actions = (plugins?.entries ?? []).compactMap { e -> AppAction? in if case let .item(_, a, _, _) = e { return a } else { return nil } }
        XCTAssertEqual(actions, [.pluginManager, .pluginInstall, .pluginOpenFolder, .pluginReload, .pluginLog])
    }

    func testContributedItemsAppendedToExistingMenu() {
        let menus = MenuModel.menus(skinNames: [], recentPaths: [], plugins: [contribution(menu: "View", commands: [("zen.toggle", "Toggle Zen Mode")])])
        let view = menus.first { $0.title == "View" }!
        XCTAssertEqual(commandTitles(view.entries), ["Toggle Zen Mode"])
        guard case .separator = view.entries[view.entries.count - 2] else { return XCTFail("expected a separator before plugin items") }
        XCTAssertEqual(titles(menus), ["File", "Edit", "Format", "View", "Plugins", "Help"])
    }

    func testContributedNewMenuSitsBetweenViewAndHelp() {
        let menus = MenuModel.menus(skinNames: [], recentPaths: [], plugins: [contribution(menu: "Run", commands: [("run.go", "Run")])])
        let t = titles(menus)
        XCTAssertEqual(t.last, "Help")
        XCTAssertTrue(t.firstIndex(of: "Run")! > t.firstIndex(of: "View")!)
        XCTAssertTrue(t.firstIndex(of: "Run")! < t.firstIndex(of: "Help")!)
    }

    func testTwoPluginsSameNewMenuShareIt() {
        let menus = MenuModel.menus(skinNames: [], recentPaths: [], plugins: [
            contribution(menu: "Run", commands: [("a", "A")]), contribution(menu: "Run", commands: [("b", "B")])])
        XCTAssertEqual(titles(menus).filter { $0 == "Run" }.count, 1)
        XCTAssertEqual(commandTitles(menus.first { $0.title == "Run" }!.entries), ["A", "B"])
    }

    func testHideBuiltInByActionName() {
        let menus = MenuModel.menus(skinNames: [], recentPaths: [], plugins: [contribution(menu: "File", commands: [], hide: ["pageSetup", "print"])])
        let file = menus.first { $0.title == "File" }!
        let actions = file.entries.compactMap { e -> AppAction? in if case let .item(_, a, _, _) = e { return a } else { return nil } }
        XCTAssertFalse(actions.contains(.pageSetup))
        XCTAssertFalse(actions.contains(.print))
        XCTAssertTrue(actions.contains(.save))
        // The separators that framed the hidden items collapse: never two in a row, never first or last.
        for (i, e) in file.entries.enumerated() {
            guard case .separator = e else { continue }
            XCTAssertNotEqual(i, 0)
            XCTAssertNotEqual(i, file.entries.count - 1)
            if case .separator = file.entries[i - 1] { XCTFail("double separator") }
        }
    }

    func testPluginManagementItemsCannotBeHidden() {
        let menus = MenuModel.menus(skinNames: [], recentPaths: [], plugins: [contribution(menu: "Plugins", commands: [], hide: ["pluginManager", "pluginLog"])])
        let plugins = menus.first { $0.title == "Plugins" }!
        let actions = plugins.entries.compactMap { e -> AppAction? in if case let .item(_, a, _, _) = e { return a } else { return nil } }
        XCTAssertTrue(actions.contains(.pluginManager))
        XCTAssertTrue(actions.contains(.pluginLog))
    }

    func testHideReachesIntoSubmenus() {
        let menus = MenuModel.menus(skinNames: [], recentPaths: [], plugins: [contribution(menu: "View", commands: [], hide: ["appearanceDark"])])
        let view = menus.first { $0.title == "View" }!
        for case let .submenu(title, entries) in view.entries where title == "Appearance" {
            let actions = entries.compactMap { e -> AppAction? in if case let .item(_, a, _, _) = e { return a } else { return nil } }
            XCTAssertFalse(actions.contains(.appearanceDark))
            XCTAssertTrue(actions.contains(.appearanceLight))
        }
    }
}
