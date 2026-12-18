/// Reads shortcut text from a plugin manifest ("cmd+shift+p") into a `Shortcut`.
public enum KeyBinding {
    private static let named: Set<String> = ["enter", "tab", "escape", "space", "up", "down", "left", "right", "backspace", "delete"]
    private static let functionKeys: Set<String> = Set((1...12).map { "f\($0)" })

    /// nil when the text has no key, an unknown modifier or key, or is a lone letter, digit or symbol with no Command or
    /// Control (a plugin must not take over plain typing).
    public static func parse(_ text: String) -> Shortcut? {
        var rest = text.trimmingCharacters(in: .whitespaces).lowercased()
        var key: String
        if rest == "+" || rest.hasSuffix("++") {
            key = "+"
            rest = String(rest.dropLast())
        } else {
            var parts = rest.split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let last = parts.popLast() else { return nil }
            key = last
            rest = parts.joined(separator: "+")
        }
        if key == "return" { key = "enter" }

        var shortcut = Shortcut(key: key)
        for token in rest.split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) where !token.isEmpty {
            switch token {
            case "cmd", "command", "meta": shortcut.command = true
            case "shift": shortcut.shift = true
            case "alt", "opt", "option": shortcut.option = true
            case "ctrl", "control": shortcut.control = true
            default: return nil
            }
        }
        if key.count == 1 {
            guard shortcut.command || shortcut.control else { return nil }
        } else if !named.contains(key), !functionKeys.contains(key) {
            return nil
        }
        return shortcut
    }
}

/// A condition on a key binding: `editorFocus`, `!hasSelection`, `language == "swift"`, `language != swift`, joined by `&&`.
public struct WhenClause: Equatable, Sendable {
    enum Term: Equatable, Sendable {
        case flag(String), notFlag(String), equals(String, String), notEquals(String, String)
    }
    let terms: [Term]

    public init?(_ text: String) {
        var terms: [Term] = []
        for raw in text.components(separatedBy: "&&") {
            guard let term = Self.parseTerm(raw.trimmingCharacters(in: .whitespaces)) else { return nil }
            terms.append(term)
        }
        guard !terms.isEmpty else { return nil }
        self.terms = terms
    }

    public func evaluate(_ context: [String: String]) -> Bool {
        func truthy(_ key: String) -> Bool { context[key].map { !["", "false", "0"].contains($0) } ?? false }
        return terms.allSatisfy { term in
            switch term {
            case let .flag(k): return truthy(k)
            case let .notFlag(k): return !truthy(k)
            case let .equals(k, v): return context[k] == v
            case let .notEquals(k, v): return context[k] != v
            }
        }
    }

    private static func isKey(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || "_.:-".unicodeScalars.contains($0) }
    }

    private static func unquote(_ s: String) -> String {
        guard s.count >= 2, let q = s.first, q == "\"" || q == "'", s.last == q else { return s }
        return String(s.dropFirst().dropLast())
    }

    private static func parseTerm(_ text: String) -> Term? {
        for (op, make) in [("!=", { Term.notEquals($0, $1) }), ("==", { Term.equals($0, $1) })] as [(String, (String, String) -> Term)] {
            if let range = text.range(of: op) {
                let key = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                let value = unquote(text[range.upperBound...].trimmingCharacters(in: .whitespaces))
                guard isKey(key), !value.isEmpty else { return nil }
                return make(key, value)
            }
        }
        if text.hasPrefix("!") {
            let key = text.dropFirst().trimmingCharacters(in: .whitespaces)
            return isKey(key) ? .notFlag(key) : nil
        }
        return isKey(text) ? .flag(text) : nil
    }
}

/// Decides which plugin shortcuts are used: one that a built-in menu item already has loses, unless its plugin may override.
public enum PluginKeyResolver {
    public static func accepted(_ bindings: [(plugin: String, shortcut: Shortcut)], builtIn: Set<Shortcut>, overridable: Set<String>)
        -> (accepted: [(String, Shortcut)], rejected: [(String, Shortcut)]) {
        var accepted: [(String, Shortcut)] = []
        var rejected: [(String, Shortcut)] = []
        var overridden: Set<Shortcut> = []
        for (plugin, shortcut) in bindings {
            if builtIn.contains(shortcut) {
                // The first plugin allowed to override takes the shortcut; others lose it.
                if overridable.contains(plugin), overridden.insert(shortcut).inserted { accepted.append((plugin, shortcut)) } else { rejected.append((plugin, shortcut)) }
            } else {
                accepted.append((plugin, shortcut))
            }
        }
        return (accepted, rejected)
    }
}
