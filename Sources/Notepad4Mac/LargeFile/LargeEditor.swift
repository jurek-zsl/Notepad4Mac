import AppKit
import NotepadCore
import os

/// What an editor shows instead of its text view when the file is large: the view, its scrollbars, and everything the window can ask of the document.
final class LargeEditor: NSObject, FlatScrollerDriver {
    let document: LargeDocument
    private(set) lazy var textView = LargeTextView(editor: self)
    private(set) lazy var view = LargeEditorView(text: textView, vertical: vertical, horizontal: horizontal)
    private let vertical = FlatScroller(vertical: true), horizontal = FlatScroller(vertical: false)
    var onTextChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    /// Somewhere to show one line of text for a moment.
    var onMessage: ((String) -> Void)?

    static let recovery = LargeRecoveryStore(directory: NotepadWindowController.recovery.directory)
    /// NOTEPAD_LARGE=<bytes>: files from this size on open here (for tests).
    private static let threshold = ProcessInfo.processInfo.environment["NOTEPAD_LARGE"].flatMap(Int.init) ?? LargeFilePolicy.threshold
    /// More than this is not put on the clipboard.
    private static let copyLimit = 256_000_000

    /// nil when the file is one for the ordinary editor.
    static func open(_ url: URL) throws -> LargeDocument? { try LargeDocument.open(url, threshold: threshold) }

    private var pollTimer: Timer?
    private var saidReadFailed = false
    @MainActor private(set) lazy var benchSurface: BenchSurface = LargeBenchSurface(self)

    init(_ document: LargeDocument) {
        self.document = document
        super.init()
        vertical.driver = self
        horizontal.driver = self
        document.onIndex = { [weak self] in
            self?.textView.refresh()          // line numbers, and maybe another encoding
            self?.onSelectionChange?()
        }
        // Looks whether another program has written to the file.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.reloadIfChanged() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    deinit { pollTimer?.invalidate() }

    private func reloadIfChanged() {
        guard (try? document.reloadIfChanged()) == true else { return }
        saidReadFailed = false
        textView.releaseText()
        textView.refresh()
        textView.selectionChanged()
    }

    func readFailed(_ error: Error) {
        guard !saidReadFailed else { return }
        saidReadFailed = true
        DispatchQueue.main.async { [weak self] in self?.onMessage?(error as? LargeFileError == .truncated ? "The file has become shorter; reading it again" : "The file cannot be read any more") }
    }

    // MARK: scrollbars

    func scroller(_ scroller: FlatScroller, scrollBy delta: CGFloat) { scroller.vertical ? textView.scroll(by: delta) : textView.scroll(horizontallyBy: delta) }
    func scroller(_ scroller: FlatScroller, scrollToFraction fraction: CGFloat) { scroller.vertical ? textView.scroll(toFraction: fraction) : textView.scroll(toXFraction: fraction) }
    func pageAmount(for scroller: FlatScroller) -> CGFloat { scroller.vertical ? textView.pageHeight : textView.pageWidth }

    func updateScrollers() {
        for (scroller, state) in [(vertical, textView.verticalScroll), (horizontal, textView.horizontalScroll)] where scroller.doubleValue != state.value || scroller.knobProportion != state.proportion {
            scroller.doubleValue = state.value
            scroller.knobProportion = state.proportion
            scroller.needsDisplay = true
        }
    }

    func apply(wordWrap: Bool, font: NSFont) {
        view.showsHorizontal = !wordWrap
        textView.apply(wordWrap: wordWrap, font: font)
    }

    // MARK: status

    /// Line and column, size, line breaks and encoding, for the status bar.
    var status: (position: String, size: String, lineEnding: String, encoding: String) {
        let head = document.selection.head, text = document.text
        var reader = RowReader(text)
        let line = ((try? text.line(at: head)) ?? nil).map(String.init) ?? "…", column = ((try? reader.column(at: head)) ?? nil).map(String.init) ?? "…"
        func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
        let selected = document.selection.range.count
        let label = !document.isIndexed ? "Counting lines \(Int(document.indexProgress * 100))%" : selected > 0 ? "\(size(selected)) of \(size(text.count))" : size(text.count)
        return ("Ln \(line), Col \(column)", label, text.format.lineEndingName, text.format.encoding.displayName)
    }

    // MARK: editing

    private func alert(_ message: String, _ detail: String = "") {
        let a = NSAlert()
        a.messageText = message
        a.informativeText = detail
        a.runModal()
    }

    private func explain(_ error: Error, _ message: String) {
        switch error {
        case is CancellationError: break
        case let LargeFileError.noSpace(needed): alert(message, "There is not enough room on the disk: it takes \(ByteCountFormatter.string(fromByteCount: Int64(needed), countStyle: .file)).")
        case let LargeFileError.unencodable(encoding): alert(message, "The file is in \(encoding.displayName), which does not have all of these characters. A file this size is not converted to another encoding.")
        case let LargeFileError.tooManyMatches(limit): alert(message, "There are more than \(limit.formatted()) matches, which is the most that can be replaced at once in a large file.")
        case LargeFileError.truncated: alert(message, "The file became shorter while it was being read.")
        case let LargeFileError.io(code): alert(message, String(cString: strerror(code)))
        default: alert(message, (error as NSError).localizedDescription)
        }
    }

    /// Before the first edit the text moves over to a private copy of the file, so that nothing another program does can change it.
    private func prepare() -> Bool {
        guard document.needsPreparation else { return true }
        let preparation = document.preparation(in: Self.recovery)
        do {
            document.use(try ModalProgress.run("Copying the file before the first change…") { try preparation($0, $1) })
            return true
        } catch LargeFileError.sourceChanged {
            // The edit was meant for a text that is not there any more.
            NSSound.beep()
            onMessage?("The file was changed by another program and has been read again")
            _ = try? document.reloadIfChanged()
            reloadIfChanged()
            return false
        } catch {
            explain(error, "The file cannot be edited")
            return false
        }
    }

    private func finishIndex(_ title: String) -> Bool {
        guard !document.isIndexed else { return true }
        func wait() -> Bool {
            let wait = document.indexWaiter
            let finished = (try? ModalProgress.run(title) { cancelled, _ -> Bool in wait(cancelled); return !cancelled() }) ?? false
            if finished { try? document.finishIndexing() }
            return finished
        }
        guard wait() else { return false }
        // It can turn out that the line breaks are others than the start of the file had; then it goes round once more.
        return document.isIndexed || (wait() && document.isIndexed)
    }

    private func textChanged() {
        textView.refresh()
        textView.selectionChanged()
        textView.scrollToCaret()
        onTextChange?()
    }

    /// Replaces a part of the text; the caret goes after it. False (and the reason said) if that cannot be done.
    @discardableResult
    func edit(_ range: Range<Int>, with string: String, kind: LargeDocument.EditKind) -> Bool {
        guard !range.isEmpty || !string.isEmpty else { return true }
        guard prepare() else { return false }
        if document.mustIndex(before: string), !finishIndex("Finding out the file's encoding…") { return false }
        textView.releaseText()
        do { try document.edit(range, with: string, kind: kind) } catch {
            explain(error, "This cannot be written into the file")
            return false
        }
        textChanged()
        return true
    }

    func undo() { takeBack { try document.undo() } }
    func redo() { takeBack { try document.redo() } }
    private func takeBack(_ step: () throws -> Bool) {
        textView.releaseText()
        if (try? step()) == true { textChanged() } else { NSSound.beep() }
    }

    func copySelection() -> Bool {
        let range = document.selection.range
        guard !range.isEmpty else { return false }
        guard range.count <= Self.copyLimit else {
            alert("Too much to copy", "At most \(ByteCountFormatter.string(fromByteCount: Int64(Self.copyLimit), countStyle: .file)) can be copied at once.")
            return false
        }
        let text = document.text
        do {
            let string = try ModalProgress.run("Copying…") { _, _ in try text.string(in: range) }
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.setString(string, forType: .string)
        } catch { explain(error, "The text cannot be copied"); return false }
    }

    /// The selected text if it is short and on one line, for the Find panel.
    var shortSelection: String? {
        let range = document.selection.range
        guard !range.isEmpty, range.count < 600, let s = try? document.text.string(in: range), s.utf16.count < 200, !s.contains("\n") else { return nil }
        return s
    }

    private func show(_ range: Range<Int>) {
        document.selection = LargeSelection(range)
        textView.selectionChanged()
        textView.scrollToCaret(centered: true)
    }

    // MARK: find and replace

    private func search(_ query: String, matchCase: Bool) -> LargeSearch? { LargeSearch(query: query, matchCase: matchCase, format: document.text.format) }

    /// Selects the next match after the selection, or before it. False if there is none; nil if the user cancelled or it could not be done.
    func find(_ query: String, options: FindOptions) -> Bool? {
        guard let search = search(query, matchCase: options.matchCase) else { return false }
        let text = document.text, s = document.selection.range, from = options.backwards ? s.lowerBound : s.upperBound
        do {
            let found = try ModalProgress.run("Searching…") { try search.first(in: text, from: from, backwards: options.backwards, wrap: options.wrapAround, isCancelled: $0, progress: $1) }
            if let found { show(found) }
            return found != nil
        } catch { explain(error, "The search was not finished"); return nil }
    }

    /// Replaces the selection if it is a match.
    func replaceSelection(_ query: String, with replacement: String, matchCase: Bool) {
        let range = document.selection.range
        guard let search = search(query, matchCase: matchCase), (try? search.matches(document.text, range)) == true else { return }
        edit(range, with: replacement, kind: .other)
    }

    /// As one undoable step. Returns how many; nil if it was cancelled or could not be done.
    func replaceAll(_ query: String, with replacement: String, matchCase: Bool) -> Int? {
        guard prepare(), finishIndex("Counting lines…") else { return nil }       // a replacement needs to know how many lines it removes
        guard let search = search(query, matchCase: matchCase) else { return 0 }
        guard let bytes = document.text.encode(replacement) else { explain(LargeFileError.unencodable(document.text.format.encoding), "This cannot be written into the file"); return nil }
        let text = document.text
        do {
            let (count, result) = try ModalProgress.run("Replacing…") { cancelled, progress -> (Int, (text: LargeText, edit: LargeEdit)?) in
                let matches = try search.all(in: text, isCancelled: cancelled, progress: { progress($0 * 0.5) })
                guard !matches.isEmpty else { return (0, nil) }
                return (matches.count, try text.replacing(matches, with: bytes, isCancelled: cancelled, progress: { progress(0.5 + $0 * 0.5) }))
            }
            guard let result else { return 0 }
            textView.releaseText()
            try document.adopt(result.text, edit: result.edit, from: text)
            textChanged()
            return count
        } catch { explain(error, "Nothing was replaced"); return nil }
    }

    /// False if there is no such line.
    func goTo(line: Int) -> Bool {
        func offset() -> Int? { (try? document.text.offset(ofLine: line)) ?? nil }
        guard let found = offset() ?? (finishIndex("Counting lines…") ? offset() : nil) else { return false }
        show(found..<found)
        return true
    }

    // MARK: save

    /// Writes the file. False if it was cancelled or failed (which has been said).
    func save(to url: URL) -> Bool {
        if url.standardizedFileURL == document.url.standardizedFileURL, document.changedOnDisk {
            let a = NSAlert()
            a.messageText = "\(url.lastPathComponent) was changed by another program"
            a.informativeText = "Saving replaces what it wrote with your version."
            a.addButton(withTitle: "Cancel")
            a.addButton(withTitle: "Save Anyway")
            guard a.runModal() == .alertSecondButtonReturn else { return false }
        }
        let text = document.text
        do {
            document.didSave(to: url, identity: try ModalProgress.run("Saving \(url.lastPathComponent)…") { try LargeSaver.save(text, to: url, isCancelled: $0, progress: $1) })
            return true
        } catch { explain(error, "Cannot save \(url.lastPathComponent)"); return false }
    }
}

/// The text, its scrollbars and the square between them.
final class LargeEditorView: ThemedView {
    private let text: LargeTextView, vertical: FlatScroller, horizontal: FlatScroller
    var showsHorizontal = true { didSet { if showsHorizontal != oldValue { needsLayout = true } } }

    init(text: LargeTextView, vertical: FlatScroller, horizontal: FlatScroller) {
        self.text = text
        self.vertical = vertical
        self.horizontal = horizontal
        super.init(background: { $0.scrollTrack })
        [text, vertical, horizontal].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func themeChanged() { super.themeChanged(); needsLayout = true }        // a skin can have wider scrollbars

    override func layout() {
        super.layout()
        let t = FlatScroller.thickness, h = showsHorizontal ? t : 0
        horizontal.isHidden = !showsHorizontal
        text.frame = NSRect(x: 0, y: 0, width: max(0, bounds.width - t), height: max(0, bounds.height - h))
        vertical.frame = NSRect(x: bounds.width - t, y: 0, width: t, height: max(0, bounds.height - h))
        horizontal.frame = NSRect(x: 0, y: bounds.height - t, width: max(0, bounds.width - t), height: t)
    }
}

/// The benchmark's steps on a large file, through the same calls the menus and keys make.
@MainActor final class LargeBenchSurface: BenchSurface {
    private unowned let editor: LargeEditor
    private let indexed = OSAllocatedUnfairLock<UInt64?>(initialState: nil)

    init(_ editor: LargeEditor) {
        self.editor = editor
        let index = editor.document.text.index, indexed = indexed
        // Watched from outside, because the steps before keep the main thread busy.
        DispatchQueue.global().async {
            while !index.isComplete { usleep(1000) }
            let now = Benchmark.now()
            indexed.withLock { $0 = now }
        }
    }

    func benchScroll(lines: Int) { editor.textView.scroll(by: CGFloat(lines) * 16) }
    func benchJump(to fraction: Double) { editor.textView.scroll(toFraction: fraction) }
    func benchPlaceCaretInMiddle() {
        var reader = RowReader(editor.document.text)
        let middle = (try? reader.snapped(editor.document.text.count / 2)) ?? 0
        editor.document.selection = LargeSelection(middle..<middle)
        editor.textView.selectionChanged()
        editor.textView.scrollToCaret(centered: true)
    }
    func benchType(_ text: String) { editor.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    func benchFind(_ query: String) async -> Bool {
        editor.document.selection = LargeSelection(0..<0)
        return editor.find(query, options: FindOptions()) ?? false
    }
    func benchReplaceAll(_ query: String, with replacement: String) async -> Int { editor.replaceAll(query, with: replacement, matchCase: false) ?? 0 }
    func benchGoToLine(_ line: Int) -> Bool { editor.goTo(line: line) }
    func benchIndexed() async -> UInt64? {
        while !editor.document.isIndexed { try? await Task.sleep(nanoseconds: 2_000_000) }
        return indexed.withLock { $0 }
    }
    func benchSave() async -> Bool { (editor.view.window?.windowController as? NotepadWindowController)?.documentIO.save() ?? false }
}
