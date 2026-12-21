import AppKit
import NotepadCore

/// One editor per tab: a scroll view with a plain-text, TextKit 1 text view (chosen for predictable
/// large-file performance), so text, undo history, scroll position and selection are per tab.
final class EditorViewController: NSViewController, NSTextViewDelegate, NSTextStorageDelegate {
    let tabID: UUID
    let scrollView = FlatScrollView()
    let textView: NSTextView
    var onTextChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    /// (start, removed, inserted) in UTF-16 units for every edit the user or a plugin makes; not called while a file loads.
    var onEdit: ((Int, Int, Int) -> Void)?
    private(set) lazy var decorations = DecorationController(textView: textView)
    private(set) lazy var gutter = GutterRuler(scrollView: scrollView, textView: textView)
    private var matchesBrackets = false
    private(set) lazy var syntax = SyntaxHighlighter(textView: textView, decorations: decorations)
    /// The extension of the open file ("" for an untitled document); the language follows it while highlighting is on.
    var fileExtension = "" { didSet { if oldValue != fileExtension { updateSyntax() } } }
    /// nil: by file extension. `.some(nil)`: no colouring. `.some(id)`: that language, whatever the extension.
    private var languageOverride: String??
    private var isLoading = false
    private var wrapEnabled = false

    /// Set while this editor shows a large file: that has its own view, and the text view is empty and out of sight.
    private(set) var large: LargeEditor?
    /// What the window shows, and what gets the keys.
    var contentView: NSView { large?.view ?? view }
    var focusView: NSView { large?.textView ?? textView }

    /// The whole text. Never ask for it without looking at `large` first: a large file has none, and an empty string in its place could be saved over it.
    var text: String {
        precondition(large == nil, "a large file has no text string")
        return textView.string
    }
    /// What the developer benchmark drives (NOTEPAD_BENCH).
    @MainActor var benchSurface: BenchSurface { large?.benchSurface ?? classicBenchSurface }
    @MainActor private lazy var classicBenchSurface: BenchSurface = ClassicBenchSurface(self)

    /// Shows a large file. The editor has to be mounted again afterwards: its `contentView` is another one.
    func show(_ document: LargeDocument) -> LargeEditor {
        let large = LargeEditor(document)
        self.large = large
        large.apply(wordWrap: wrapEnabled, font: textView.font ?? .monospacedSystemFont(ofSize: 13, weight: .regular))
        return large
    }

    init(tabID: UUID) {
        self.tabID = tabID
        textView = ArtTextView(usingTextLayoutManager: false)
        super.init(nibName: nil, bundle: nil)
        configure()
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged), name: .themeDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pluginEditorStateChanged(_:)), name: .pluginEditorStateDidChange, object: nil)
        textView.textStorage?.delegate = self
        scrollView.verticalRulerView = gutter
        NotificationCenter.default.addObserver(self, selector: #selector(editingSettingsChanged), name: AppSettings.didChange, object: nil)
        applyPluginEditorState()
        applyEditingSettings()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func loadView() { view = scrollView }

    private func configure() {
        scrollView.scrollerStyle = .legacy
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = false
        scrollView.verticalScroller = FlatScroller(vertical: true)
        scrollView.horizontalScroller = FlatScroller(vertical: false)
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        textView.delegate = self
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.textContainerInset = NSSize(width: 3, height: 2)
        textView.drawsBackground = true
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.layoutManager?.allowsNonContiguousLayout = true
        scrollView.documentView = textView
        // The backdrop art stays put while the text scrolls, so scrolling must redraw instead of copying pixels.
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(visibleAreaChanged), name: NSView.boundsDidChangeNotification,
                                               object: scrollView.contentView)
        applyTheme()
    }

    @objc private func visibleAreaChanged() {
        if SkinStore.shared.showsArt, SkinStore.shared.hasBackdropArt { textView.needsDisplay = true }
        decorations.scheduleApply()
        syntax.schedule()
        (textView as? ArtTextView)?.linkController.schedule()
    }

    /// View > Clickable Links, Continue Lists and Syntax Highlighting.
    @objc private func editingSettingsChanged() { applyEditingSettings(); updateSyntax() }

    private func applyEditingSettings() {
        guard let art = textView as? ArtTextView else { return }
        art.continuesLists = AppSettings.continueLists
        art.linkController.isEnabled = AppSettings.clickableLinks
    }

    // MARK: plugin editor state (options, decorations, gutter)

    @objc private func pluginEditorStateChanged(_ note: Notification) {
        if let plugin = note.userInfo?["plugin"] as? String {
            decorations.removeLayers(withPrefix: plugin + "/")
            gutter.removeMarks(withPrefix: plugin + "/")
        }
        applyPluginEditorState()
    }

    private func applyPluginEditorState() {
        defer { updateSyntax() }
        let manager = PluginManager.shared
        gutter.showsNumbers = manager.isOn(.lineNumbers)
        gutter.highlightsCurrentLine = manager.isOn(.highlightCurrentLine)
        gutter.refresh()
        matchesBrackets = manager.isOn(.matchBrackets)
        if let art = textView as? ArtTextView {
            art.highlightsCurrentLine = manager.isOn(.highlightCurrentLine)
            art.autoIndent = manager.isOn(.autoIndent)
            art.autoCloseBrackets = manager.isOn(.autoCloseBrackets)
        }
        updateBracketMatch()
        updateSyntax()
    }

    /// `n4m.editor.setLanguage`: a language id, "auto" (by file extension) or nil (no colours).
    func setLanguage(_ language: String??) {
        languageOverride = language
        updateSyntax()
    }

    var currentLanguage: String? { syntax.grammar?.language }

    private func updateSyntax() {
        let registry = GrammarStore.shared.registry
        let grammar: SyntaxGrammar?
        switch languageOverride {
        case .none: grammar = AppSettings.syntaxHighlighting || PluginManager.shared.isOn(.syntaxHighlighting) ? registry.grammar(forExtension: fileExtension) : nil
        case .some(.none): grammar = nil
        case let .some(.some(id)): grammar = registry.grammar(forLanguage: id)
        }
        syntax.setGrammar(grammar)
    }

    private func updateBracketMatch() {
        let selection = textView.selectedRange()
        guard matchesBrackets, selection.length == 0 else { decorations.removeLayer("~brackets"); return }
        let ns = textView.string as NSString
        guard let (a, b) = BracketMatcher.match(length: ns.length, caret: selection.location, unit: { ns.character(at: $0) }) else {
            decorations.removeLayer("~brackets"); return
        }
        let t = AppearanceManager.shared.theme, x = AppearanceManager.shared.extras
        decorations.setLayer("~brackets", ranges: [a..<(a + 1), b..<(b + 1)], attributes: [.backgroundColor: (x.bracketMatch ?? t.selection).nsColor])
    }

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters), !isLoading else { return }
        let removed = editedRange.length - delta
        decorations.textEdited(editedRange.location..<(editedRange.location + removed), newLength: editedRange.length)
        syntax.textEdited(at: editedRange.location)
        (textView as? ArtTextView)?.linkController.schedule()
        onEdit?(editedRange.location, removed, editedRange.length)
    }

    @objc private func themeChanged() {
        applyTheme()
        // Scroller thickness depends on the skin: let the scroll view lay its scrollers out again.
        scrollView.tile()
        scrollView.verticalScroller?.needsDisplay = true
        scrollView.horizontalScroller?.needsDisplay = true
        gutter.needsDisplay = true
        updateBracketMatch()
        syntax.themeChanged()
    }

    private func applyTheme() {
        let t = AppearanceManager.shared.theme
        textView.backgroundColor = t.page.nsColor
        textView.textColor = t.pageText.nsColor
        textView.insertionPointColor = t.caret.nsColor
        textView.selectedTextAttributes = [.backgroundColor: t.selection.nsColor, .foregroundColor: NSColor.white]
        textView.typingAttributes[.foregroundColor] = t.pageText.nsColor
        scrollView.backgroundColor = t.scrollTrack.nsColor   // shows in the corner between the scrollbars
        scrollView.contentView.copiesOnScroll = !(SkinStore.shared.showsArt && SkinStore.shared.hasBackdropArt)
        textView.needsDisplay = true
    }

    /// Replaces the content, clears undo history, and does not report a change.
    func load(_ text: String) {
        large = nil
        isLoading = true
        textView.string = text
        decorations.textReplaced()
        gutter.textChanged()
        (textView as? ArtTextView)?.linkController.reset()
        syntax.reset()
        syntax.schedule()
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        applyTheme()
        isLoading = false
        onSelectionChange?()
    }

    func apply(wordWrap: Bool, zoomPercent: Int, font: NSFont) {
        wrapEnabled = wordWrap
        let size = max(1, font.pointSize * CGFloat(min(max(zoomPercent, 10), 500)) / 100)
        textView.font = NSFont(descriptor: font.fontDescriptor, size: size) ?? font
        textView.typingAttributes[.font] = textView.font
        large?.apply(wordWrap: wordWrap, font: textView.font ?? font)
        let container = textView.textContainer!
        if wordWrap {
            textView.isHorizontallyResizable = false
            container.widthTracksTextView = true
            container.containerSize = NSSize(width: scrollView.contentSize.width, height: .greatestFiniteMagnitude)
        } else {
            textView.isHorizontallyResizable = true
            container.widthTracksTextView = false
            container.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
        scrollView.hasHorizontalScroller = !wordWrap
        scrollView.tile()
        syncWrapWidth()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        syncWrapWidth()
    }

    /// With word wrap on, the text container must follow the visible width (the view is zero-sized until laid out).
    private func syncWrapWidth() {
        guard wrapEnabled, let container = textView.textContainer else { return }
        let width = scrollView.contentSize.width
        guard width > 0, container.containerSize.width != width else { return }
        textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
    }

    func textDidChange(_ notification: Notification) {
        if !isLoading { onTextChange?() }
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updateBracketMatch()
        if textView is ArtTextView, PluginManager.shared.isOn(.highlightCurrentLine) { textView.needsDisplay = true }
        onSelectionChange?()
    }
}
