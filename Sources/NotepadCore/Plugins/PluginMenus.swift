/// What one plugin adds to the menus: entries for the menu named `menu` (created if it does not exist), and built-in items to hide.
public struct PluginMenuContribution: Sendable {
    public var menu: String
    public var entries: [MenuEntry]
    /// `AppAction` raw values.
    public var hide: [String]

    public init(menu: String, entries: [MenuEntry], hide: [String] = []) {
        self.menu = menu
        self.entries = entries
        self.hide = hide
    }
}

extension MenuModel {
    /// The menus with every plugin's contributions applied. With none, the result is the plain menus.
    public static func menus(skinNames: [String], recentPaths: [String], themes: [(id: String, title: String)] = [], offersDevKit: Bool = true,
                             plugins: [PluginMenuContribution]) -> [MenuSpec] {
        var menus = menus(skinNames: skinNames, recentPaths: recentPaths, themes: themes, offersDevKit: offersDevKit)
        guard !plugins.isEmpty else { return menus }

        // Plugin management stays reachable whatever a plugin asks to hide.
        let hidden = Set(plugins.flatMap(\.hide)).filter { !$0.hasPrefix("plugin") }
        if !hidden.isEmpty {
            menus = menus.map { MenuSpec(title: $0.title, entries: tidy(removing(hidden, from: $0.entries))) }
        }
        for plugin in plugins where !plugin.entries.isEmpty {
            if let i = menus.firstIndex(where: { $0.title == plugin.menu }) {
                var entries = menus[i].entries
                if case .separator? = entries.last {} else if !entries.isEmpty { entries.append(.separator) }
                menus[i] = MenuSpec(title: menus[i].title, entries: entries + plugin.entries)
            } else {
                let spec = MenuSpec(title: plugin.menu, entries: plugin.entries)
                let anchor = menus.firstIndex { $0.title == "Plugins" } ?? menus.firstIndex { $0.title == "Help" } ?? menus.count
                menus.insert(spec, at: anchor)
            }
        }
        return menus
    }

    private static func removing(_ actions: Set<String>, from entries: [MenuEntry]) -> [MenuEntry] {
        entries.compactMap { entry in
            switch entry {
            case let .item(_, action, _, _): return actions.contains(action.rawValue) ? nil : entry
            case let .submenu(title, sub): return .submenu(title: title, entries: tidy(removing(actions, from: sub)))
            default: return entry
            }
        }
    }

    /// No separator first, last, or next to another.
    private static func tidy(_ entries: [MenuEntry]) -> [MenuEntry] {
        var out: [MenuEntry] = []
        for entry in entries {
            if case .separator = entry {
                if out.isEmpty { continue }
                if case .separator? = out.last { continue }
            }
            out.append(entry)
        }
        if case .separator? = out.last { out.removeLast() }
        return out
    }
}
