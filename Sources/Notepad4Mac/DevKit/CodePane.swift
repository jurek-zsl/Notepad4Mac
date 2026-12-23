#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// One text file of the project: a text view with line numbers, colours, matching brackets, a find bar and the problems marked in it. Its own
/// colours are fixed, light or dark as the system is, so a skin with white text on white can still be repaired here.
final class CodeEditor: NSObject, NSTextStorageDelegate {
    let scrollView = NSScrollView()
    let textView = NSTextView(usingTextLayoutManager: false)   // the highlighter needs TextKit 1, and TextKit 2 does not report what undo changes
    private lazy var decorations = DecorationController(textView: textView)
    private lazy var gutter = GutterRuler(scrollView: scrollView, textView: textView, palette: Self.palette)
    private lazy var syntax = SyntaxHighlighter(textView: textView, decorations: decorations, palette: Self.palette)
    private var observers: [NSObjectProtocol] = []
    private var problems: [Problem] = []

    private static let palette: () -> EditorPalette = {
        SystemLook.isDark ? EditorPalette(page: RGB(hex: 0x1E1E1E), pageText: RGB(hex: 0xD4D4D4), border: RGB(hex: 0x3C3C3C), extras: ThemeExtras())
            : EditorPalette(page: RGB(hex: 0xFFFFFF), pageText: RGB(hex: 0x1E1E1E), border: RGB(hex: 0xD0D0D0), extras: ThemeExtras())
    }
    private static let grammar: SyntaxGrammar? = Bundle.main.url(forResource: "skin", withExtension: "json", subdirectory: "DevKit")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? SyntaxGrammar.parse($0) }

    init(_ text: String) {
        super.init()
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.usesFontPanel = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.setAccessibilityLabel("Code")

        // Long lines are not wrapped: a line here is a line of the file.
        let large = CGFloat.greatestFiniteMagnitude
        textView.minSize = .zero
        textView.maxSize = NSSize(width: large, height: large)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width, .height]
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: large, height: large)
        textView.layoutManager?.allowsNonContiguousLayout = true

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.verticalRulerView = gutter
        gutter.showsNumbers = true
        gutter.highlightsCurrentLine = true
        applyColors()
        textView.string = text
        textView.textStorage?.delegate = self
        gutter.textChanged()
        syntax.setGrammar(Self.grammar)

        scrollView.contentView.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak self] _ in self?.visibleAreaChanged() },
            center.addObserver(forName: NSView.frameDidChangeNotification, object: textView, queue: .main) { [weak self] _ in self?.visibleAreaChanged() },
            center.addObserver(forName: NSTextView.didChangeSelectionNotification, object: textView, queue: .main) { [weak self] _ in self?.matchBrackets() },
            center.addObserver(forName: SystemLook.didChange, object: nil, queue: .main) { [weak self] _ in self?.applyColors() },
        ]
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private func visibleAreaChanged() {
        decorations.scheduleApply()
        syntax.schedule()
    }

    private func applyColors() {
        let palette = Self.palette()
        textView.backgroundColor = palette.page.nsColor
        textView.textColor = palette.pageText.nsColor
        textView.insertionPointColor = palette.pageText.nsColor
        textView.typingAttributes = [.font: textView.font as Any, .foregroundColor: palette.pageText.nsColor]
        scrollView.backgroundColor = palette.page.nsColor
        gutter.needsDisplay = true
        syntax.themeChanged()
        show(problems)
    }

    private func matchBrackets() {
        let selection = textView.selectedRange(), text = textView.string as NSString
        guard selection.length == 0, let (a, b) = BracketMatcher.match(length: text.length, caret: selection.location, unit: { text.character(at: $0) }) else {
            decorations.removeLayer("brackets")
            return
        }
        let palette = Self.palette()
        decorations.setLayer("brackets", ranges: [a..<(a + 1), b..<(b + 1)], attributes: [.backgroundColor: palette.page.mixed(with: palette.pageText, 0.25).nsColor])
    }

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        decorations.textEdited(editedRange.location..<(editedRange.location + editedRange.length - delta), newLength: editedRange.length)
        syntax.textEdited(at: editedRange.location)
        // Not in the middle of the edit: the line numbers may need more room, which lays the text out again.
        DispatchQueue.main.async { [weak self] in self?.gutter.textChanged() }
    }

    // MARK: problems

    /// Underlines the problems and marks their lines. The message shows when the pointer rests on the underlined text.
    func show(_ new: [Problem]) {
        problems = new
        let length = (textView.string as NSString).length
        // The checks run a moment after the text, so a range can be out of date.
        let placed = new.compactMap { problem in problem.range.map { (problem, $0.clamped(to: 0..<length)) } }
        func color(_ severity: ProblemCode.Severity) -> RGB {
            severity == .error ? RGB(hex: SystemLook.isDark ? 0xFF6B60 : 0xC62828) : RGB(hex: SystemLook.isDark ? 0xFFB340 : 0xB25E00)
        }
        // Errors last, so that they are on top.
        let ordered = placed.sorted { $0.0.severity.rawValue > $1.0.severity.rawValue }
        decorations.setSpans("problems", ordered.map { problem, range in
            DecorationController.Span(range: range, attributes: [.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: color(problem.severity).nsColor])
        })
        var marks: [Int: GutterMark] = [:]
        for (problem, _) in ordered { if let line = problem.line { marks[line] = GutterMark(text: problem.severity == .error ? "✕" : "!", color: color(problem.severity)) } }
        gutter.setMarks("problems", marks)

        guard let layout = textView.layoutManager else { return }
        layout.removeTemporaryAttribute(.toolTip, forCharacterRange: NSRange(location: 0, length: length))
        for (problem, range) in ordered where !range.isEmpty {
            let same = placed.filter { $0.1 == range }.map(\.0.message).joined(separator: "\n")
            layout.addTemporaryAttribute(.toolTip, value: same.isEmpty ? problem.message : same, forCharacterRange: NSRange(range))
        }
    }

    /// Selects a place and brings it into view.
    func reveal(_ range: Range<Int>) {
        let clamped = NSRange(range.clamped(to: 0..<(textView.string as NSString).length))
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(clamped)
        textView.scrollRangeToVisible(clamped)
        textView.showFindIndicator(for: clamped)
    }

    /// For the debug hook: the selection, and every underlined piece with its tool tip.
    var report: String {
        let text = textView.string as NSString, layout = textView.layoutManager!
        var found: [String] = [], at = 0
        while at < text.length {
            var range = NSRange()
            let values = layout.temporaryAttributes(atCharacterIndex: at, longestEffectiveRange: &range, in: NSRange(location: 0, length: text.length))
            if values[.underlineStyle] != nil { found.append("“\(text.substring(with: range))”: \(values[.toolTip] ?? "no tool tip")") }
            at = max(NSMaxRange(range), at + 1)
        }
        return "selected “\(text.substring(with: textView.selectedRange()))” underlined \(found) marks \((gutter.marks["problems"] ?? [:]).map { "\($0.key)\($0.value.text)" }.sorted())"
    }

    func find(_ action: NSTextFinder.Action) {
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        textView.performTextFinderAction(sender)
    }
}

/// Shows the editor of the selected file.
final class CodePane: NSView {
    /// Larger files are data that ended up in a text file, not something to edit by hand.
    static let maxBytes = 1_000_000

    private(set) var editor: CodeEditor?
    private let refusal = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(frame: .zero)
        refusal.alignment = .center
        refusal.textColor = .secondaryLabelColor
        refusal.translatesAutoresizingMaskIntoConstraints = false
        addSubview(refusal)
        NSLayoutConstraint.activate([refusal.centerXAnchor.constraint(equalTo: centerXAnchor), refusal.centerYAnchor.constraint(equalTo: centerYAnchor),
                                     refusal.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40)])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ file: String) {
        let devKit = DevKitController.shared, size = devKit.project?.files[file]?.count ?? devKit.project?.oversized[file] ?? 0
        let new = size > Self.maxBytes ? nil : devKit.texts?.editor(for: file)
        refusal.stringValue = new == nil ? "\(file) is \(String(format: "%.1f", Double(size) / 1_000_000)) MB. Files over 1 MB are not opened here." : ""
        new?.show(devKit.problems.filter { $0.file == file })
        guard new !== editor || new?.scrollView.superview !== self else { return }
        editor?.scrollView.removeFromSuperview()
        editor = new
        guard let view = new?.scrollView else { return }
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
    }
}
#endif
