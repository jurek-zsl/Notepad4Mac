import AppKit
import NotepadCore

/// The grammars the app knows: the ones in the app's Resources/Grammars folder (read the first time highlighting is wanted) and the
/// ones plugins contribute. A plugin's grammar wins over a built-in one for the same language.
final class GrammarStore: @unchecked Sendable {
    static let shared = GrammarStore()
    private let lock = NSLock()
    private var bundled: GrammarRegistry?
    private var contributed: [(plugin: String, grammar: SyntaxGrammar)] = []
    private var cached: GrammarRegistry?

    /// NOTEPAD_GRAMMARSDIR points at another folder (tests). Otherwise: the app bundle, or for a debug build the repository's folder.
    private static func directory() -> URL? {
        if let path = ProcessInfo.processInfo.environment["NOTEPAD_GRAMMARSDIR"] { return URL(fileURLWithPath: path, isDirectory: true) }
        if let url = Bundle.main.resourceURL?.appendingPathComponent("Grammars", isDirectory: true), FileManager.default.fileExists(atPath: url.path) { return url }
        var dir = Bundle.main.executableURL?.deletingLastPathComponent()
        for _ in 0..<8 {
            guard let d = dir else { break }
            let candidate = d.appendingPathComponent("Resources/Grammars", isDirectory: true)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            dir = d.deletingLastPathComponent()
        }
        return nil
    }

    var registry: GrammarRegistry {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        if bundled == nil {
            var r = GrammarRegistry()
            if let dir = Self.directory(), let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for url in files.sorted(by: { $0.path < $1.path }) where url.pathExtension == "json" {
                    if let data = try? Data(contentsOf: url), let g = try? SyntaxGrammar.parse(data) { r.add(g) }
                }
            }
            bundled = r
        }
        var r = bundled ?? GrammarRegistry()
        for item in contributed { r.add(item.grammar) }
        cached = r
        return r
    }

    func setContributed(_ list: [(plugin: String, grammar: SyntaxGrammar)]) {
        lock.lock(); contributed = list; cached = nil; lock.unlock()
    }
}

/// The colours an editor is drawn with: the app's own, or fixed ones in a window that must not follow the look being made.
struct EditorPalette {
    var page, pageText, border: RGB
    var extras: ThemeExtras

    static var app: EditorPalette {
        let theme = AppearanceManager.shared.theme
        return EditorPalette(page: theme.page, pageText: theme.pageText, border: theme.border, extras: AppearanceManager.shared.extras)
    }
}

/// Colours the visible lines of one editor. Line states (which block comment or string is open at the start of each line) are kept
/// from the top down to where the user is looking and thrown away below an edit; work on lines nobody sees is only done on the way
/// to a line that is visible, a few milliseconds per turn of the run loop. The colours go to the editor's DecorationController as the
/// lowest layer, so a plugin's decorations and the bracket match are drawn over them.
final class SyntaxHighlighter {
    static let layerKey = "~syntax"
    /// How long one pass may take before it hands the run loop back, so scrolling a huge file stays smooth.
    private static let budget: CFTimeInterval = 0.008

    private weak var textView: NSTextView?
    private let decorations: DecorationController
    private let palette: () -> EditorPalette
    private(set) var grammar: SyntaxGrammar?
    private var states: [LineState] = [LineState()]   // states[i] is the state at the start of line i + 1
    private var index: LineIndex?
    private var colors: [String: NSColor?] = [:]
    private var scheduled = false
    /// NOTEPAD_SYNTAXSTATS=1 logs how long each pass took (for measuring big files).
    private static let logsStats = ProcessInfo.processInfo.environment["NOTEPAD_SYNTAXSTATS"] != nil

    init(textView: NSTextView, decorations: DecorationController, palette: @escaping () -> EditorPalette = { .app }) {
        self.textView = textView
        self.decorations = decorations
        self.palette = palette
    }

    func setGrammar(_ g: SyntaxGrammar?) {
        guard g?.language != grammar?.language || (g == nil) != (grammar == nil) else { return }
        grammar = g
        reset()
        if g == nil { decorations.removeLayer(Self.layerKey) } else { schedule() }
    }

    func reset() { states = [LineState()]; index = nil; colors = [:]; editedFrom = nil }

    func themeChanged() { colors = [:]; schedule() }

    /// The text changed at `offset`: lines from there down must be tokenized again.
    func textEdited(at offset: Int) {
        guard grammar != nil else { return }
        index = nil
        editedFrom = min(editedFrom ?? offset, offset)
        schedule()
    }

    /// The first offset changed since the line states were last valid. The text before it is as it was, so its line number is the same in the new text.
    private var editedFrom: Int?

    func schedule() {
        guard grammar != nil, !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in self?.run() }
    }

    private func color(_ scope: String) -> NSColor? {
        if let known = colors[scope] { return known }
        let p = palette()
        let c = SyntaxPalette.color(scope: scope, extras: p.extras, page: p.page, pageText: p.pageText)?.nsColor
        colors[scope] = .some(c)
        return c
    }

    private func run() {
        scheduled = false
        guard let grammar, let tv = textView, let lm = tv.layoutManager, let container = tv.textContainer else { return }
        let ns = tv.string as NSString
        guard ns.length > 0 else { decorations.removeLayer(Self.layerKey); return }
        let lines = index ?? LineIndex(tv.string)
        index = lines
        if let edited = editedFrom {
            let line = lines.line(at: edited)
            if states.count > line { states.removeSubrange(line...) }   // keep the start states of lines 1...line: they come before the edit
            editedFrom = nil
        }
        let glyphs = lm.glyphRange(forBoundingRect: tv.visibleRect, in: container)
        let visible = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let from = lines.line(at: max(0, visible.location - DecorationController.margin))
        let to = lines.line(at: min(ns.length, visible.location + visible.length + DecorationController.margin))
        let started = CFAbsoluteTimeGetCurrent()
        defer { if Self.logsStats { NSLog("N4M syntax pass %.1f ms, lines %d-%d, states known to line %d of %d", (CFAbsoluteTimeGetCurrent() - started) * 1000, from, to, states.count, lines.lineCount) } }

        func tokenize(_ line: Int) -> [Token] {
            guard let r = lines.range(ofLine: line) else { return [] }
            let result = SyntaxTokenizer.tokenize(line: ns.substring(with: NSRange(location: r.lowerBound, length: r.count)), grammar: grammar, state: states[line - 1])
            if states.count == line { states.append(result.next) }
            return result.tokens.map { Token(range: (r.lowerBound + $0.range.lowerBound)..<(r.lowerBound + $0.range.upperBound), scope: $0.scope) }
        }

        // Catch the states up to the first line to colour.
        while states.count < from {
            _ = tokenize(states.count)
            if CFAbsoluteTimeGetCurrent() - started > Self.budget { schedule(); return }
        }
        var spans: [DecorationController.Span] = []
        for line in from...to where line <= lines.lineCount {
            for t in tokenize(line) {
                if let c = color(t.scope) { spans.append(DecorationController.Span(range: t.range, attributes: [.foregroundColor: c])) }
            }
            if CFAbsoluteTimeGetCurrent() - started > Self.budget * 3 { break }
        }
        decorations.setSpans(Self.layerKey, spans, below: true)
    }
}
