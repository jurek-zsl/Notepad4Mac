import Foundation

public enum ViewError: Error, Equatable, Sendable {
    case missing(String)
    case invalid(String)
    case unknownType(String)
    case tooDeep, tooMany
}

/// Where a panel goes around the editor. Panels in `activityBar` are icons in a thin strip; choosing one shows its view in the left sidebar.
public enum Region: String, CaseIterable, Sendable {
    case activityBar, left, right, bottom, top
}

public enum PanelIconName {
    /// An icon is a picture inside the plugin's folder when it has a folder in its name or an image extension; anything else (`folder`,
    /// `doc.text.magnifyingglass`) is the name of a symbol that comes with macOS.
    public static func isFilePath(_ name: String) -> Bool {
        if name.contains("/") { return true }
        let ext = name.split(separator: ".").last.map { $0.lowercased() } ?? ""
        return name.contains(".") && ["png", "pdf", "jpg", "jpeg", "tiff", "icns", "svg", "gif"].contains(ext)
    }
}

public enum LayoutAxis: String, Sendable { case vertical, horizontal }
public enum TextStyle: String, Sendable { case body, title, dim, mono, bold }

public struct RowSpec: Equatable, Sendable {
    public var id, title: String
    public var subtitle, icon, badge: String?
    public init(id: String, title: String, subtitle: String? = nil, icon: String? = nil, badge: String? = nil) {
        self.id = id; self.title = title; self.subtitle = subtitle; self.icon = icon; self.badge = badge
    }
}

public struct TreeNode: Equatable, Sendable {
    public var id, title: String
    public var icon: String?
    public var expanded: Bool
    /// Shows a disclosure triangle even with no children yet; opening it sends an `onExpand` event so the plugin can fill it in.
    public var expandable: Bool
    public var children: [TreeNode]
    public init(id: String, title: String, icon: String? = nil, expanded: Bool = false, expandable: Bool = false, children: [TreeNode] = []) {
        self.id = id; self.title = title; self.icon = icon; self.expanded = expanded; self.expandable = expandable; self.children = children
    }
}

public struct TabSpec: Equatable, Sendable {
    public var id, title: String
    public var view: ViewNode
    public init(id: String, title: String, view: ViewNode) { self.id = id; self.title = title; self.view = view }
}

public enum ViewPatch: Equatable, Sendable {
    /// The whole panel content is replaced (v1 does not patch inside a tree).
    case replace(ViewNode)
}

/// What a panel shows: a small tree of native controls that the app draws with the theme.
public indirect enum ViewNode: Equatable, Sendable {
    case stack(axis: LayoutAxis, [ViewNode], spacing: Double)
    case split(axis: LayoutAxis, [ViewNode])
    case scroll(ViewNode)
    case text(String, style: TextStyle)
    case button(id: String, title: String)
    case input(id: String, placeholder: String, text: String)
    case list(id: String, rows: [RowSpec])
    case tree(id: String, nodes: [TreeNode])
    case tabs(id: String, tabs: [TabSpec], selected: String?)
    case progress(Double?)
    case image(String)
    case separator
    /// `place` is the id of an element to keep in sight; `base` is the folder that pictures and links in the page are relative to.
    case html(String, id: String = "html", place: String? = nil, base: String? = nil)

    /// What keeps a web view off the network. WebKit refuses a pattern with `|` in it, so each kind of address has its own rule.
    public static let noNetworkRules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}}]"#

    public static let maxDepth = 24
    public static let maxNodes = 5000

    public static func parse(_ value: JSONValue) throws -> ViewNode {
        var budget = maxNodes
        return try parse(value, depth: 1, budget: &budget)
    }

    private static func take(_ budget: inout Int, _ n: Int = 1) throws {
        budget -= n
        if budget < 0 { throw ViewError.tooMany }
    }

    private static func string(_ o: [String: JSONValue], _ key: String, required: Bool = true) throws -> String? {
        guard let v = o[key] else { if required { throw ViewError.missing(key) }; return nil }
        guard let s = v.string else { throw ViewError.invalid(key) }
        return s
    }

    private static func parse(_ value: JSONValue, depth: Int, budget: inout Int) throws -> ViewNode {
        if depth > maxDepth { throw ViewError.tooDeep }
        guard let o = value.object else { throw ViewError.invalid("view") }
        guard let type = o["type"]?.string else { throw ViewError.missing("type") }
        try take(&budget)
        func children(_ key: String) throws -> [ViewNode] {
            guard let list = o[key]?.array else { return [] }
            return try list.map { try parse($0, depth: depth + 1, budget: &budget) }
        }
        let axis = o["axis"]?.string.flatMap(LayoutAxis.init(rawValue:)) ?? .vertical
        switch type {
        case "stack": return .stack(axis: axis, try children("children"), spacing: min(max(o["spacing"]?.number ?? 6, 0), 64))
        case "split": return .split(axis: axis, try children("children"))
        case "scroll":
            guard let child = o["child"] else { throw ViewError.missing("child") }
            return .scroll(try parse(child, depth: depth + 1, budget: &budget))
        case "text":
            return .text(try string(o, "text")!, style: o["style"]?.string.flatMap(TextStyle.init(rawValue:)) ?? .body)
        case "button": return .button(id: try string(o, "id")!, title: try string(o, "title")!)
        case "input": return .input(id: try string(o, "id")!, placeholder: try string(o, "placeholder", required: false) ?? "", text: try string(o, "text", required: false) ?? "")
        case "list":
            let rows = try (o["rows"]?.array ?? []).map { item -> RowSpec in
                try take(&budget)
                guard let r = item.object else { throw ViewError.invalid("rows") }
                return RowSpec(id: try string(r, "id")!, title: try string(r, "title")!, subtitle: try string(r, "subtitle", required: false),
                               icon: try string(r, "icon", required: false), badge: try string(r, "badge", required: false))
            }
            return .list(id: try string(o, "id")!, rows: rows)
        case "tree":
            func node(_ v: JSONValue, _ level: Int) throws -> TreeNode {
                if depth + level > maxDepth { throw ViewError.tooDeep }
                try take(&budget)
                guard let n = v.object else { throw ViewError.invalid("nodes") }
                return TreeNode(id: try string(n, "id")!, title: try string(n, "title")!, icon: try string(n, "icon", required: false),
                                expanded: n["expanded"]?.bool ?? false, expandable: n["expandable"]?.bool ?? false,
                                children: try (n["children"]?.array ?? []).map { try node($0, level + 1) })
            }
            return .tree(id: try string(o, "id")!, nodes: try (o["nodes"]?.array ?? []).map { try node($0, 1) })
        case "tabs":
            let tabs = try (o["tabs"]?.array ?? []).map { item -> TabSpec in
                guard let t = item.object, let view = t["view"] else { throw ViewError.invalid("tabs") }
                try take(&budget)
                return TabSpec(id: try string(t, "id")!, title: try string(t, "title")!, view: try parse(view, depth: depth + 1, budget: &budget))
            }
            return .tabs(id: try string(o, "id")!, tabs: tabs, selected: try string(o, "selected", required: false))
        case "progress": return .progress(o["value"]?.number.map { min(max($0, 0), 1) })
        case "image": return .image(try string(o, "src")!)
        case "separator": return .separator
        case "html":
            return .html(try string(o, "html")!, id: try string(o, "id", required: false) ?? "html", place: try string(o, "place", required: false), base: try string(o, "base", required: false))
        default: throw ViewError.unknownType(type)
        }
    }

    /// Whether any node is a web view, which needs the `ui:html` permission.
    public var containsHTML: Bool {
        switch self {
        case .html: return true
        case let .stack(_, kids, _), let .split(_, kids): return kids.contains { $0.containsHTML }
        case let .scroll(child): return child.containsHTML
        case let .tabs(_, tabs, _): return tabs.contains { $0.view.containsHTML }
        default: return false
        }
    }

    /// The web views in the tree, in the order they are drawn, and the tree with their pages taken out. Two views with the same
    /// `shape` differ only in what their pages show, so the web views can stay and take the new pages.
    public var pages: [(html: String, place: String?)] {
        switch self {
        case let .html(html, _, place, _): return [(html, place)]
        case let .stack(_, kids, _), let .split(_, kids): return kids.flatMap(\.pages)
        case let .scroll(child): return child.pages
        case let .tabs(_, tabs, _): return tabs.flatMap(\.view.pages)
        default: return []
        }
    }

    public var shape: ViewNode {
        switch self {
        case let .html(_, id, _, base): return .html("", id: id, base: base)
        case let .stack(axis, kids, spacing): return .stack(axis: axis, kids.map(\.shape), spacing: spacing)
        case let .split(axis, kids): return .split(axis: axis, kids.map(\.shape))
        case let .scroll(child): return .scroll(child.shape)
        case let .tabs(id, tabs, selected): return .tabs(id: id, tabs: tabs.map { TabSpec(id: $0.id, title: $0.title, view: $0.view.shape) }, selected: selected)
        default: return self
        }
    }

    public func diff(_ new: ViewNode) -> [ViewPatch] { self == new ? [] : [.replace(new)] }
}

public struct PanelSpec: Equatable, Sendable {
    public var id, pluginID, title: String
    public var region: Region
    public var icon: String?
    public var view: ViewNode

    public init(id: String, pluginID: String, title: String, region: Region, icon: String?, view: ViewNode) {
        self.id = id; self.pluginID = pluginID; self.title = title; self.region = region; self.icon = icon; self.view = view
    }

    /// `{id, title, region, icon?, view}` as a plugin passes to `n4m.ui.panel`.
    public static func parse(pluginID: String, _ value: JSONValue) throws -> PanelSpec {
        guard let o = value.object else { throw ViewError.invalid("panel") }
        guard let id = o["id"]?.string, !id.isEmpty, id.count <= 64 else { throw ViewError.missing("id") }
        guard let title = o["title"]?.string, title.count <= 100 else { throw ViewError.missing("title") }
        guard let regionName = o["region"]?.string else { throw ViewError.missing("region") }
        guard let region = Region(rawValue: regionName) else { throw ViewError.invalid("region") }
        guard let view = o["view"] else { throw ViewError.missing("view") }
        return PanelSpec(id: id, pluginID: pluginID, title: title, region: region, icon: o["icon"]?.string, view: try ViewNode.parse(view))
    }
}

/// Which panels exist and which regions are shown. A panel is identified by its plugin and its own id.
public struct LayoutModel: Equatable, Sendable {
    public private(set) var panels: [PanelSpec] = []
    private var hidden: Set<Region> = []
    /// Sizes plugins asked for: up to 1 is a share of the window (1 leaves no room for the editor), more is points.
    public private(set) var sizes: [Region: Double] = [:]
    private var sizeOwners: [Region: String] = [:]

    public init() {}

    public mutating func upsert(_ spec: PanelSpec) {
        if let i = panels.firstIndex(where: { $0.pluginID == spec.pluginID && $0.id == spec.id }) { panels[i] = spec } else { panels.append(spec) }
    }

    public mutating func remove(pluginID: String, id: String) { panels.removeAll { $0.pluginID == pluginID && $0.id == id } }
    public mutating func removeAll(pluginID: String) {
        panels.removeAll { $0.pluginID == pluginID }
        for (region, owner) in sizeOwners where owner == pluginID { setSize(region, nil, pluginID: pluginID) }
    }

    /// Nil goes back to the size the user dragged, or the usual one.
    public mutating func setSize(_ region: Region, _ size: Double?, pluginID: String) {
        sizes[region] = size.map { $0 <= 1 ? max($0, 0.1) : max($0, 40) }
        sizeOwners[region] = size == nil ? nil : pluginID
    }

    public func panels(in region: Region) -> [PanelSpec] { panels.filter { $0.region == region } }
    public func panel(pluginID: String, id: String) -> PanelSpec? { panels.first { $0.pluginID == pluginID && $0.id == id } }

    public func isVisible(_ region: Region) -> Bool { !hidden.contains(region) }
    public mutating func setVisible(_ region: Region, _ visible: Bool) { if visible { hidden.remove(region) } else { hidden.insert(region) } }
}
