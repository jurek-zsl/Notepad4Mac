import Foundation

public enum GrammarError: Error, Equatable, Sendable {
    case invalid(String)
    case tooLarge
}

/// What a line tokenizer carries from one line to the next: the multi-line rule (block comment, long string) still open, if any.
public struct LineState: Equatable, Sendable {
    public var rule: Int?
    public init(rule: Int? = nil) { self.rule = rule }
}

public struct Token: Equatable, Sendable {
    /// UTF-16 offsets: from the start of the line, or of the text for `tokenize(text:)`.
    public var range: Range<Int>
    public var scope: String
    public init(range: Range<Int>, scope: String) { self.range = range; self.scope = scope }
}

public final class SyntaxRule: @unchecked Sendable {
    enum Kind { case match(NSRegularExpression), block(begin: NSRegularExpression, end: NSRegularExpression) }
    let kind: Kind
    public let scope: String
    init(kind: Kind, scope: String) { self.kind = kind; self.scope = scope }
}

/// A language described as rules for a line tokenizer: `{match, scope}`, `{keywords, scope}` and `{begin, end, scope}` for spans
/// that continue on the next line. Scopes are names like `keyword`, `string.quoted` or `comment`; colours come from the theme.
///
/// ```json
/// { "language": "toml", "extensions": ["toml"], "ignoreCase": false,
///   "rules": [ {"match": "#.*$", "scope": "comment"}, {"begin": "\"\"\"", "end": "\"\"\"", "scope": "string"} ] }
/// ```
public struct SyntaxGrammar: @unchecked Sendable {
    public static let maxBytes = 256 * 1024

    public let language: String
    public let name: String
    public let extensions: [String]
    public let rules: [SyntaxRule]
    /// Rules that were left out (a regex that does not compile, or one that could take forever), for the plugin log.
    public let warnings: [String]

    public static func parse(_ data: Data) throws -> SyntaxGrammar {
        if data.count > maxBytes { throw GrammarError.tooLarge }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw GrammarError.invalid("a grammar is a JSON object") }
        guard let language = root["language"] as? String, !language.isEmpty, language.count <= 40 else { throw GrammarError.invalid("language") }
        let extensions = (root["extensions"] as? [String] ?? []).map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty }
        let ignoreCase = root["ignoreCase"] as? Bool ?? false
        guard let list = root["rules"] as? [[String: Any]] else { throw GrammarError.invalid("rules") }
        var rules: [SyntaxRule] = [], warnings: [String] = []

        func compile(_ pattern: String, _ ignore: Bool, _ what: String) -> NSRegularExpression? {
            if isRisky(pattern) { warnings.append("\(what): “\(pattern)” could take very long on some text and was skipped"); return nil }
            do { return try NSRegularExpression(pattern: pattern, options: ignore ? [.caseInsensitive] : []) }
            catch { warnings.append("\(what): “\(pattern)” is not a valid regular expression and was skipped"); return nil }
        }

        for (i, raw) in list.enumerated() {
            guard let scope = raw["scope"] as? String, !scope.isEmpty else { throw GrammarError.invalid("rules[\(i)].scope") }
            let ignore = raw["ignoreCase"] as? Bool ?? ignoreCase
            let what = "rule \(i + 1)"
            if let begin = raw["begin"] as? String, let end = raw["end"] as? String {
                if let b = compile(begin, ignore, what), let e = compile(end, ignore, what) { rules.append(SyntaxRule(kind: .block(begin: b, end: e), scope: scope)) }
            } else if let match = raw["match"] as? String {
                if let r = compile(match, ignore, what) { rules.append(SyntaxRule(kind: .match(r), scope: scope)) }
            } else if let words = raw["keywords"] as? [String], !words.isEmpty {
                let alternatives = words.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
                if let r = compile("(?<!\\w)(?:\(alternatives))(?!\\w)", ignore, what) { rules.append(SyntaxRule(kind: .match(r), scope: scope)) }
            } else {
                throw GrammarError.invalid("rules[\(i)]: needs match, keywords, or begin and end")
            }
        }
        return SyntaxGrammar(language: language, name: root["name"] as? String ?? language, extensions: extensions, rules: rules, warnings: warnings)
    }

    /// A repeated group that itself repeats, like `(a+)+`: the classic way to make a regex run for minutes. The matcher has no
    /// time limit, so such rules are refused rather than run. (A heuristic, not a proof: lines are also cut at `maxLineLength`.)
    static func isRisky(_ pattern: String) -> Bool {
        var s = pattern
        for strip in [#"\\."#, #"\[(?:\\.|[^\]\\])*\]"#] { s = s.replacingOccurrences(of: strip, with: "", options: .regularExpression) }
        return s.range(of: #"\([^()]*[+*][^()]*\)[+*{]"#, options: .regularExpression) != nil
    }
}

extension SyntaxGrammar {
    /// The same rules under the language id and extensions a plugin's manifest names.
    public func renamed(language: String, extensions: [String]) -> SyntaxGrammar {
        SyntaxGrammar(language: language, name: name, extensions: extensions.isEmpty ? self.extensions : extensions, rules: rules, warnings: warnings)
    }
}

/// A grammar file a plugin ships (`contributes.grammars`): `file` is a path inside the plugin folder.
public struct GrammarSpec: Equatable, Sendable {
    public var language: String
    public var extensions: [String]
    public var file: String
    public init(language: String, extensions: [String], file: String) { self.language = language; self.extensions = extensions; self.file = file }
}

public extension PluginContributions {
    /// `contributes.grammars`; an entry without a language or a safe `.json` path inside the folder is skipped.
    var grammars: [GrammarSpec] {
        (raw["grammars"]?.array ?? []).compactMap { item in
            guard let language = item["language"]?.string, !language.isEmpty, language.count <= 40,
                  let file = item["file"]?.string, file.lowercased().hasSuffix(".json"), PluginManifest.isSafeRelativePath(file) else { return nil }
            let extensions = (item["extensions"]?.array ?? []).compactMap { $0.string?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty }
            return GrammarSpec(language: language, extensions: extensions, file: file)
        }
    }
}

/// Grammars by language id and file extension. A grammar added later wins for the extensions it names, so a plugin can replace a built-in one.
public struct GrammarRegistry: Sendable {
    public private(set) var grammars: [SyntaxGrammar] = []

    public init() {}

    public mutating func add(_ grammar: SyntaxGrammar) {
        grammars.removeAll { $0.language == grammar.language }
        grammars.append(grammar)
    }

    private static func clean(_ ext: String) -> String { ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }

    public func grammar(forExtension ext: String) -> SyntaxGrammar? {
        let e = Self.clean(ext)
        return grammars.last { $0.extensions.contains(e) }
    }

    public func grammar(forLanguage language: String) -> SyntaxGrammar? { grammars.first { $0.language == language } }
    public func language(forExtension ext: String) -> String? { grammar(forExtension: ext)?.language }
}
