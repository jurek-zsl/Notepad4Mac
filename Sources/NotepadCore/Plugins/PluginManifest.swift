import Foundation

/// A parsed JSON value, used for contributions whose shape later features validate themselves.
public indirect enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    /// Converts the result of `JSONSerialization`.
    public init(any value: Any) {
        switch value {
        case let n as NSNumber:
            // `NSNumber` also carries booleans; CFBoolean is the only way to tell them apart.
            if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) } else { self = .number(n.doubleValue) }
        case let s as String: self = .string(s)
        case let a as [Any]: self = .array(a.map(JSONValue.init(any:)))
        case let o as [String: Any]: self = .object(o.mapValues(JSONValue.init(any:)))
        default: self = .null
        }
    }

    public var string: String? { if case let .string(s) = self { return s }; return nil }
    public var bool: Bool? { if case let .bool(b) = self { return b }; return nil }
    public var number: Double? { if case let .number(n) = self { return n }; return nil }
    public var array: [JSONValue]? { if case let .array(a) = self { return a }; return nil }
    public var object: [String: JSONValue]? { if case let .object(o) = self { return o }; return nil }
    public subscript(key: String) -> JSONValue? { object?[key] }
}

public enum ManifestError: Error, Equatable, Sendable {
    case notJSON, notObject, tooLarge
    case missing(String)
    case invalid(String)
    case unsupportedAPI(Int)
}

public enum PluginActivation: Equatable, Sendable {
    case startup, onCommand
    case onLanguage(String)
}

public struct CommandSpec: Equatable, Sendable {
    public var id, title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}

public struct KeybindingSpec: Equatable, Sendable {
    public var command, key: String
    public var when: String?
    public init(command: String, key: String, when: String? = nil) { self.command = command; self.key = key; self.when = when }
}

public struct MenuItemSpec: Equatable, Sendable {
    public var command: String
    public var separatorBefore: Bool
    public init(command: String, separatorBefore: Bool = false) { self.command = command; self.separatorBefore = separatorBefore }
}

public enum StatusAlign: String, Sendable { case left, right }

public struct StatusItemSpec: Equatable, Sendable {
    public var id: String
    public var align: StatusAlign
    public init(id: String, align: StatusAlign = .right) { self.id = id; self.align = align }
}

public struct SettingSpec: Equatable, Sendable {
    public var type: String          // "string", "number", "boolean" or "choice"
    public var defaultValue: JSONValue
    public var label: String
    public init(type: String, defaultValue: JSONValue, label: String) { self.type = type; self.defaultValue = defaultValue; self.label = label }
}

public struct PluginContributions: Equatable, Sendable {
    public var commands: [CommandSpec] = []
    public var keybindings: [KeybindingSpec] = []
    /// Menu title (File, Edit, …, or a new menu's name) to the commands added to it.
    public var menus: [String: [MenuItemSpec]] = [:]
    /// `AppAction` raw values of built-in menu items to hide (needs the `window` permission).
    public var hideMenuItems: [String] = []
    public var statusItems: [StatusItemSpec] = []
    public var settings: [String: SettingSpec] = [:]
    /// Every `contributes` key as written, for features (themes, chrome, layout, grammars) that read their own part.
    public var raw: [String: JSONValue] = [:]
}

public struct PluginManifest: Equatable, Sendable {
    public static let maxBytes = 256 * 1024
    public static let currentAPI = 1

    public var id, name, version: String
    public var apiVersion: Int
    public var author, description: String?
    public var main: String?
    public var permissions: [PluginPermission] = []
    public var activate: PluginActivation = .startup
    public var tabs = false
    /// Host names `n4m.net.fetch` may reach (`example.com`, or `*.example.com` for its subdomains). Needs the `network` permission.
    public var hosts: [String] = []
    /// `"fileScope": "workspace"` limits `n4m.files.*` to the folders the user opened for the plugin; the default is every file.
    public var fileScope: FileScope = .any
    public var contributes = PluginContributions()

    public static func parse(_ data: Data, supportedAPI: Int = PluginManifest.currentAPI) throws -> PluginManifest {
        guard data.count <= maxBytes else { throw ManifestError.tooLarge }
        guard let any = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { throw ManifestError.notJSON }
        guard any is [String: Any] else { throw ManifestError.notObject }
        let root = JSONValue(any: any)

        func required(_ key: String) throws -> String {
            guard let value = root[key] else { throw ManifestError.missing(key) }
            guard let s = value.string, !s.isEmpty else { throw ManifestError.invalid(key) }
            return s
        }
        func optionalString(_ key: String) throws -> String? {
            guard let value = root[key] else { return nil }
            guard let s = value.string else { throw ManifestError.invalid(key) }
            return s
        }

        let id = try required("id")
        guard isValid(id: id) else { throw ManifestError.invalid("id") }
        let name = try required("name")
        let version = try required("version")
        guard let apiValue = root["apiVersion"] else { throw ManifestError.missing("apiVersion") }
        guard let api = apiValue.number, api == api.rounded(), api >= 1, api < 1_000_000 else { throw ManifestError.invalid("apiVersion") }
        guard Int(api) <= supportedAPI else { throw ManifestError.unsupportedAPI(Int(api)) }

        var m = PluginManifest(id: id, name: name, version: version, apiVersion: Int(api))
        m.author = try optionalString("author")
        m.description = try optionalString("description")
        if let main = try optionalString("main") {
            guard isSafeRelativePath(main) else { throw ManifestError.invalid("main") }
            m.main = main
        }
        if let value = root["permissions"] {
            guard let list = value.array else { throw ManifestError.invalid("permissions") }
            for item in list {
                guard let raw = item.string, let permission = PluginPermission(rawValue: raw) else { throw ManifestError.invalid("permissions") }
                if !m.permissions.contains(permission) { m.permissions.append(permission) }
            }
        }
        if let value = root["activate"] {
            guard let s = value.string else { throw ManifestError.invalid("activate") }
            switch s {
            case "startup": m.activate = .startup
            case "onCommand": m.activate = .onCommand
            default:
                guard s.hasPrefix("onLanguage:"), s.count > "onLanguage:".count else { throw ManifestError.invalid("activate") }
                m.activate = .onLanguage(String(s.dropFirst("onLanguage:".count)))
            }
        }
        if let value = root["hosts"] {
            guard let list = value.array else { throw ManifestError.invalid("hosts") }
            for item in list {
                guard let host = item.string?.lowercased(), isValid(host: host) else { throw ManifestError.invalid("hosts") }
                if !m.hosts.contains(host) { m.hosts.append(host) }
            }
        }
        if let value = root["fileScope"] {
            guard let s = value.string, let scope = FileScope(rawValue: s) else { throw ManifestError.invalid("fileScope") }
            m.fileScope = scope
        }
        if let value = root["tabs"] {
            guard let b = value.bool else { throw ManifestError.invalid("tabs") }
            m.tabs = b
        }
        if let value = root["contributes"] {
            guard let object = value.object else { throw ManifestError.invalid("contributes") }
            m.contributes = try parseContributions(object)
        }
        return m
    }

    /// Lowercase letters, digits, `.` and `-`; at most 100 characters; no leading, trailing or doubled dots; no leading or trailing dash.
    /// The id is also the plugin's folder name, so nothing that could escape a folder is allowed.
    public static func isValid(id: String) -> Bool {
        guard (1...100).contains(id.count), !id.contains(".."), let first = id.first, let last = id.last else { return false }
        guard first != ".", last != ".", first != "-", last != "-" else { return false }
        return id.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" }
    }

    /// `example.com` or `*.example.com`: letters, digits, dots and dashes, at least one dot.
    public static func isValid(host: String) -> Bool {
        let name = host.hasPrefix("*.") ? String(host.dropFirst(2)) : host
        guard name.count <= 253, name.contains("."), !name.hasPrefix("."), !name.hasSuffix("."), !name.contains("..") else { return false }
        return name.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" }
    }

    /// Whether `host` (from a URL) is allowed by the `hosts` list.
    public func allows(host: String) -> Bool {
        let h = host.lowercased()
        return hosts.contains { $0 == h || ($0.hasPrefix("*.") && h.hasSuffix($0.dropFirst(1))) }
    }

    /// A path inside the plugin folder: no leading slash, no `..`, no backslash, no NUL.
    public static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, path.count <= 200, !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0") else { return false }
        return !path.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == ".." || $0.isEmpty }
    }

    private static func parseContributions(_ object: [String: JSONValue]) throws -> PluginContributions {
        var c = PluginContributions()
        c.raw = object
        if let value = object["commands"] {
            guard let list = value.array else { throw ManifestError.invalid("contributes.commands") }
            for item in list {
                guard let id = item["id"]?.string, !id.isEmpty, let title = item["title"]?.string else { throw ManifestError.invalid("contributes.commands") }
                guard !c.commands.contains(where: { $0.id == id }) else { throw ManifestError.invalid("contributes.commands") }
                c.commands.append(CommandSpec(id: id, title: title))
            }
        }
        if let value = object["keybindings"] {
            guard let list = value.array else { throw ManifestError.invalid("contributes.keybindings") }
            for item in list {
                guard let command = item["command"]?.string, let key = item["key"]?.string else { throw ManifestError.invalid("contributes.keybindings") }
                c.keybindings.append(KeybindingSpec(command: command, key: key, when: item["when"]?.string))
            }
        }
        if let value = object["menus"] {
            guard let menus = value.object else { throw ManifestError.invalid("contributes.menus") }
            for (title, list) in menus {
                guard let list = list.array else { throw ManifestError.invalid("contributes.menus") }
                if title == "hide" {
                    c.hideMenuItems = try list.map { item in
                        guard let s = item.string else { throw ManifestError.invalid("contributes.menus") }
                        return s
                    }
                    continue
                }
                c.menus[title] = try list.map { item in
                    guard let command = item["command"]?.string else { throw ManifestError.invalid("contributes.menus") }
                    return MenuItemSpec(command: command, separatorBefore: item["separatorBefore"]?.bool ?? false)
                }
            }
        }
        if let value = object["statusItems"] {
            guard let list = value.array else { throw ManifestError.invalid("contributes.statusItems") }
            for item in list {
                guard let id = item["id"]?.string, !id.isEmpty else { throw ManifestError.invalid("contributes.statusItems") }
                let align = item["align"].flatMap { $0.string.flatMap(StatusAlign.init(rawValue:)) }
                if item["align"] != nil, align == nil { throw ManifestError.invalid("contributes.statusItems") }
                c.statusItems.append(StatusItemSpec(id: id, align: align ?? .right))
            }
        }
        if let value = object["settings"] {
            guard let settings = value.object else { throw ManifestError.invalid("contributes.settings") }
            for (key, spec) in settings {
                guard let type = spec["type"]?.string, let def = spec["default"] else { throw ManifestError.invalid("contributes.settings") }
                c.settings[key] = SettingSpec(type: type, defaultValue: def, label: spec["label"]?.string ?? key)
            }
        }
        return c
    }

    private init(id: String, name: String, version: String, apiVersion: Int) {
        self.id = id; self.name = name; self.version = version; self.apiVersion = apiVersion
    }
}
