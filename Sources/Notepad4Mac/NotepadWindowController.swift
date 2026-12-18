import AppKit
import NotepadCore

final class NotepadWindowController: NSWindowController, NSWindowDelegate {
    /// One document per window; `TabStore` holds its URL, dirty flag and text format.
    let tabs = TabStore()
    let titleBar = TitleBarView()
    let menuStrip = MenuStripView()
    private(set) lazy var documentIO = DocumentIO(controller: self)
    private let content = ThemedView(background: { $0.page })
    private let leftEdge = SkinEdgeView()
    private var contentLeading: NSLayoutConstraint!
    private var rootView: ThemedView!
    private var menuStripHeight: NSLayoutConstraint!
    /// Status bar and editor pinned for a bar at the bottom (the default) or at the top (a plugin's `statusBar: "top"`).
    private var statusBarBottomPin: NSLayoutConstraint!
    private var statusBarTopPin: NSLayoutConstraint!
    private var editorTopPlain, editorTopBelowStatus, editorBottomAboveStatus, editorBottomPlain: NSLayoutConstraint!
    private var statusBarAtTop = false
    /// The editor sits in the middle of this; plugin panels (side bars, bottom panel…) are drawn around it.
    private let regions = RegionLayoutView()
    /// Container below the menu strip for the editor and status bar.
    var contentArea: NSView { content }

    let statusBar = StatusBarView()
    private var statusBarHeight: NSLayoutConstraint!
    private(set) lazy var editor: EditorViewController = makeEditor()
    var doc: TabItem { tabs.tabs[0] }
    /// An untitled, unmodified, empty document that opening a file may replace.
    var isPristine: Bool { doc.url == nil && !doc.isDirty && editor.text.isEmpty }

    // Per-window view settings.
    private(set) var wordWrap = false
    private(set) var zoomPercent = 100
    /// Shown unless the user turned it off; the choice is remembered for new windows and the next launch.
    private static let statusBarKey = "showStatusBar"
    private(set) var showStatusBar = UserDefaults.standard.object(forKey: NotepadWindowController.statusBarKey) as? Bool ?? true
    private static let defaultFont = NSFont(name: "Menlo", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
    /// Set once the user picks a font in Format > Font; until then the skin may supply the editor font.
    private var chosenFont: NSFont?
    var editorFont: NSFont { chosenFont ?? SkinFont.editor ?? Self.themeFont ?? Self.defaultFont }

    /// The editor font a plugin theme asks for (a name, a size, or both); a name that is not installed is ignored.
    private static var themeFont: NSFont? {
        let x = AppearanceManager.shared.extras
        let size = CGFloat(x.editorFontSize ?? 13)
        if let name = x.editorFont, let font = SkinFont.installed(name, size: size) { return font }
        guard x.editorFontSize != nil else { return nil }
        return NSFont(descriptor: defaultFont.fontDescriptor, size: size)
    }

    var statusBarVisible: Bool { showStatusBar && !wordWrap && PluginManager.shared.chrome.statusBar != .hidden }
    var currentEditor: EditorViewController? { editor }

    init(restoreFrame: Bool = true) {
        let window = NotepadWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        menuStrip.controller = self
        window.title = "Untitled"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].forEach {
            window.standardWindowButton($0)?.isHidden = true
        }
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.animationBehavior = .none   // Windows doesn't fade or zoom windows in
        window.minSize = NSSize(width: 360, height: 200)

        let root = ThemedView(background: { $0.page })
        root.translatesAutoresizingMaskIntoConstraints = true   // the window sizes its content view
        root.wantsLayer = true
        rootView = root
        window.contentView = root
        [titleBar, menuStrip, content, leftEdge].forEach(root.addSubview)
        contentLeading = content.leadingAnchor.constraint(equalTo: root.leadingAnchor)
        menuStripHeight = menuStrip.heightAnchor.constraint(equalToConstant: 20)
        menuStripHeight.isActive = true
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: root.topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            menuStrip.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            menuStrip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            menuStrip.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.topAnchor.constraint(equalTo: menuStrip.bottomAnchor),
            contentLeading,
            leftEdge.topAnchor.constraint(equalTo: menuStrip.bottomAnchor),
            leftEdge.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            leftEdge.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        content.addSubview(statusBar)
        statusBarHeight = statusBar.heightAnchor.constraint(equalToConstant: 0)
        statusBarBottomPin = statusBar.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        statusBarTopPin = statusBar.topAnchor.constraint(equalTo: content.topAnchor)
        NSLayoutConstraint.activate([
            statusBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            statusBarBottomPin,
            statusBarHeight,
        ])
        statusBar.isHidden = true
        showEditor()
        applyViewSettings()   // shows the status bar when it is on
        refreshTitle()

        if restoreFrame {
            if !window.setFrameUsingName("Main") { window.center() }
            window.setFrameAutosaveName("Main")
        }
        applyThemeToWindow()
        applyWindowSettings()
        applyChrome()
        NotificationCenter.default.addObserver(forName: .pluginsDidChange, object: nil, queue: .main) { [weak self] _ in self?.applyChrome() }
        NotificationCenter.default.addObserver(forName: AppSettings.didChange, object: nil, queue: .main) { [weak self] _ in self?.applyWindowSettings() }
        NotificationCenter.default.addObserver(forName: .themeDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.applyThemeToWindow()
            self?.applyChrome()
            if self?.chosenFont == nil { self?.applyViewSettings() }   // a skin can supply the editor font
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: editor and document

    private func makeEditor() -> EditorViewController {
        let editor = EditorViewController(tabID: tabs.selectedID)
        editor.onSelectionChange = { [weak self] in self?.refreshStatusBar() }
        editor.onEdit = { [weak self] start, removed, inserted in self?.noteEdit(start: start, removed: removed, inserted: inserted) }
        editor.onTextChange = { [weak self] in
            guard let self else { return }
            self.tabs.update(self.doc.id) { $0.isDirty = true }
            self.refreshTitle()
            self.scheduleRecoverySnapshot()
        }
        (editor.textView as? ArtTextView)?.onFileDrop = { [weak self] urls in self?.documentIO.open(urls: urls) }
        return editor
    }

    // MARK: document events for plugins

    private var changeBatch = ChangeBatch()
    private var changeTimer: Timer?
    private var documentVersion = 0

    /// Folds edits into one `documents.change` at most every 50 ms, so typing does not wake plugins once per key.
    private func noteEdit(start: Int, removed: Int, inserted: Int) {
        guard PluginManager.shared.hasRunningPlugins else { return }
        changeBatch.add(start: start, removed: removed, inserted: inserted)
        documentVersion += 1
        guard changeTimer == nil else { return }
        changeTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: false) { [weak self] _ in self?.flushChanges() }
    }

    private func flushChanges() {
        changeTimer = nil
        guard let s = changeBatch.take(version: documentVersion) else { return }
        PluginManager.shared.emitToAll("documents.change", ["id": doc.id.uuidString, "start": s.start, "removed": s.removed, "inserted": s.inserted, "version": s.version])
    }

    /// `documents.open`, `.close`, `.save` and `.activate`: the document's id, path, title and language.
    func emitDocumentEvent(_ name: String) {
        guard PluginManager.shared.hasRunningPlugins else { return }
        PluginManager.shared.emitToAll("documents.\(name)", ["id": doc.id.uuidString, "path": doc.url?.path ?? NSNull(), "title": doc.title,
                                                              "language": doc.url?.pathExtension.lowercased() ?? ""])
    }

    // MARK: crash recovery

    /// Where unsaved text is kept while it is typed (NOTEPAD_RECOVERYDIR moves it for tests).
    static let recovery: RecoveryStore = {
        if let dir = ProcessInfo.processInfo.environment["NOTEPAD_RECOVERYDIR"] { return RecoveryStore(directory: URL(fileURLWithPath: dir)) }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return RecoveryStore(directory: support.appendingPathComponent("Notepad4Mac/Recovery", isDirectory: true))
    }()
    private static let recoveryQueue = DispatchQueue(label: "Notepad4Mac.recovery", qos: .utility)
    private static let recoveryDelay: TimeInterval = ProcessInfo.processInfo.environment["NOTEPAD_RECOVERYDELAY"].flatMap(Double.init) ?? 2

    /// The name of this window's snapshot file; a restored window keeps the one it was restored from.
    private(set) var recoveryID = UUID()
    private var recoveryTimer: Timer?

    /// At most one snapshot every couple of seconds while the document has unsaved changes, so typing never waits on the disk.
    func scheduleRecoverySnapshot() {
        guard recoveryTimer == nil else { return }
        recoveryTimer = Timer.scheduledTimer(withTimeInterval: Self.recoveryDelay, repeats: false) { [weak self] _ in self?.writeRecoverySnapshot() }
    }

    func writeRecoverySnapshot() {
        recoveryTimer?.invalidate()
        recoveryTimer = nil
        guard doc.isDirty, editor.textView.textStorage?.length ?? 0 <= RecoveryStore.maxTextBytes else { return }
        let text = editor.text
        guard RecoveryStore.canSnapshot(text) else { return }
        let snapshot = RecoverySnapshot(id: recoveryID, path: doc.url?.path, text: text, format: doc.format, savedAt: Date())
        Self.recoveryQueue.async { try? Self.recovery.write(snapshot) }
    }

    /// The document was saved, closed or discarded: its snapshot is no longer needed.
    func discardRecovery() {
        recoveryTimer?.invalidate()
        recoveryTimer = nil
        let id = recoveryID
        Self.recoveryQueue.async { Self.recovery.remove(id: id) }
    }

    /// Blocks until queued snapshot writes and removals have finished (the app is about to exit).
    static func flushRecovery() { recoveryQueue.sync {} }

    /// Puts a snapshot left by a crash back into this window, still unsaved.
    func restore(_ snapshot: RecoverySnapshot) {
        recoveryID = snapshot.id
        editor.load(snapshot.text)
        tabs.update(doc.id) { $0.url = snapshot.path.map { URL(fileURLWithPath: $0) }; $0.format = snapshot.format; $0.isDirty = true }
        refreshTitle()
        refreshStatusBar()
    }

    private func showEditor() {
        let v = regions
        regions.center.addSubview(editor.view)
        editor.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            editor.view.topAnchor.constraint(equalTo: regions.center.topAnchor), editor.view.bottomAnchor.constraint(equalTo: regions.center.bottomAnchor),
            editor.view.leadingAnchor.constraint(equalTo: regions.center.leadingAnchor), editor.view.trailingAnchor.constraint(equalTo: regions.center.trailingAnchor),
        ])
        content.addSubview(v, positioned: .below, relativeTo: statusBar)
        editorTopPlain = v.topAnchor.constraint(equalTo: content.topAnchor)
        editorTopBelowStatus = v.topAnchor.constraint(equalTo: statusBar.bottomAnchor)
        editorBottomAboveStatus = v.bottomAnchor.constraint(equalTo: statusBar.topAnchor)
        editorBottomPlain = v.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            editorTopPlain, editorBottomAboveStatus,
        ])
        editor.apply(wordWrap: wordWrap, zoomPercent: zoomPercent, font: editorFont)
        refreshStatusBar()
        window?.makeFirstResponder(editor.textView)
    }

    /// Puts a decoded file into this window's document.
    func load(_ decoded: DecodedText, from url: URL) {
        editor.load(decoded.text)
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        tabs.update(doc.id) { $0.url = url; $0.format = decoded.format; $0.isDirty = false }
        refreshTitle()
        refreshStatusBar()
        emitDocumentEvent("open")
    }

    /// File > Print…: the whole text, wrapped to the page, in the editor's font at 100% zoom.
    func printDocument() {
        Printing.print(text: editor.text, font: editorFont, jobTitle: doc.title, window: window)
    }

    func refreshTitle() {
        let doc = self.doc
        let ext = doc.url?.pathExtension.lowercased() ?? ""
        editor.fileExtension = ext
        PluginManager.shared.documentLanguageSeen(extension: ext)
        window?.title = doc.title
        window?.isDocumentEdited = doc.isDirty
        titleBar.documentName = doc.title
        titleBar.isEdited = doc.isDirty
        refreshNameLabels()
    }

    /// Under a skin the title bar shows no text, so the file name goes in the status bar, or in the menu strip while the
    /// status bar is hidden. Default look: neither is used.
    private func refreshNameLabels() {
        let label = (doc.isDirty ? "*" : "") + doc.title
        let skinned = SkinStore.shared.isActive
        statusBar.documentName = skinned ? label : ""
        menuStrip.documentLabel = skinned && !statusBarVisible ? label : nil
    }

    /// False if the document has unsaved changes and the user cancelled.
    func confirmClose() -> Bool { documentIO.confirmClose() }

    func windowShouldClose(_ sender: NSWindow) -> Bool { confirmClose() }
    func windowWillClose(_ notification: Notification) {
        changeTimer?.invalidate(); changeTimer = nil
        emitDocumentEvent("close")
        discardRecovery()
    }
    func windowDidBecomeMain(_ notification: Notification) {
        ActionRouter.shared.activeController = self
        emitDocumentEvent("activate")
    }

    @objc func changeFont(_ sender: NSFontManager?) {
        guard let manager = sender else { return }
        setFont(manager.convert(editorFont))
    }

    /// Always on top and the opacity slider apply to every window.
    private func applyWindowSettings() {
        window?.level = AppSettings.alwaysOnTop ? .floating : .normal
        window?.alphaValue = CGFloat(AppSettings.windowOpacity)
    }

    func setWordWrap(_ on: Bool) { wordWrap = on; applyViewSettings() }
    /// `remember: false` is for the debug hooks, so test runs do not change the saved choice.
    func setShowStatusBar(_ on: Bool, remember: Bool = true) {
        showStatusBar = on
        if remember { UserDefaults.standard.set(on, forKey: Self.statusBarKey) }
        applyViewSettings()
    }
    func setZoom(_ percent: Int) { zoomPercent = min(max(percent, 10), 500); applyViewSettings() }
    func setFont(_ font: NSFont) { chosenFont = font; applyViewSettings() }

    private func applyViewSettings() {
        editor.apply(wordWrap: wordWrap, zoomPercent: zoomPercent, font: editorFont)
        statusBar.isHidden = !statusBarVisible
        statusBarHeight.constant = statusBarVisible ? StatusBarView.height : 0
        refreshStatusBar()
        refreshNameLabels()
    }

    func refreshStatusBar() {
        guard statusBarVisible else { return }
        let tab = doc
        let (line, column) = FindEngine.lineColumn(in: editor.text, utf16Offset: editor.textView.selectedRange().location)
        statusBar.update(line: line, column: column, zoomPercent: zoomPercent,
                         lineEnding: tab.format.lineEnding, encoding: tab.format.encoding)
    }

    /// What plugins ask of the window frame (title bar, menu strip, status bar, borderless) and what the theme says about sizes.
    /// Runs when plugins or the theme change; the default look is what every setting left at `.default` gives.
    private func applyChrome() {
        guard let window else { return }
        let chrome = PluginManager.shared.chrome
        let extras = AppearanceManager.shared.extras
        let skinned = SkinStore.shared.isActive

        let borderless = chrome.windowFrame == .borderless
        let wanted: NSWindow.StyleMask = borderless ? [.borderless, .resizable, .miniaturizable, .closable]
                                                    : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        if window.styleMask != wanted {
            window.styleMask = wanted
            window.hasShadow = true
            if !borderless {
                window.titlebarAppearsTransparent = true
                window.titlebarSeparatorStyle = .none
            }
        }
        let titleMode: TitleBarMode = borderless ? .hidden : chrome.titleBar   // a borderless window has no frame to carry a title
        let native = titleMode == .native
        window.titleVisibility = native ? .visible : .hidden
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].forEach { window.standardWindowButton($0)?.isHidden = !native }
        titleBar.mode = titleMode
        if native {
            let real = window.frame.height - window.contentLayoutRect.height
            titleBar.nativeHeight = (1...80).contains(real) ? real : 28
            // The real title text takes its colour from the window's appearance: pick the one that reads on the theme's bar.
            let bar = AppearanceManager.shared.theme.titleBar
            let dark = bar.contrastRatio(with: RGB(hex: 0xFFFFFF)) > bar.contrastRatio(with: RGB(hex: 0x000000))
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        } else {
            window.appearance = nil
        }
        window.isMovableByWindowBackground = titleMode == .hidden

        let menuHidden = chrome.menuStrip == .hidden
        menuStrip.isHidden = menuHidden
        menuStripHeight.constant = menuHidden ? 0 : (skinned ? 20 : CGFloat(extras.menuHeight ?? 20))

        setStatusBarEdge(top: chrome.statusBar == .top)

        let width = CGFloat(extras.borderWidth ?? (borderless ? 1 : 0))
        rootView.layer?.borderWidth = width
        rootView.layer?.borderColor = AppearanceManager.shared.theme.border.nsColor.cgColor

        applyViewSettings()
        window.invalidateShadow()
    }

    private func setStatusBarEdge(top: Bool) {
        guard top != statusBarAtTop else { return }
        statusBarAtTop = top
        statusBar.atTop = top
        if top {
            NSLayoutConstraint.deactivate([statusBarBottomPin, editorTopPlain, editorBottomAboveStatus])
            NSLayoutConstraint.activate([statusBarTopPin, editorTopBelowStatus, editorBottomPlain])
        } else {
            NSLayoutConstraint.deactivate([statusBarTopPin, editorTopBelowStatus, editorBottomPlain])
            NSLayoutConstraint.activate([statusBarBottomPin, editorTopPlain, editorBottomAboveStatus])
        }
    }

    private func applyThemeToWindow() {
        window?.backgroundColor = AppearanceManager.shared.theme.titleBar.nsColor
        // A skin with a left-edge tile gets a 12 pt edge to the left of the editor and status bar.
        let hasEdge = SkinStore.shared.art?.leftTile != nil
        leftEdge.isHidden = !hasEdge
        contentLeading.constant = hasEdge ? SkinEdgeView.width : 0
        refreshNameLabels()
    }
}

/// A window that can take keyboard focus whatever its frame: a plugin can make it borderless, which AppKit does not allow by default.
final class NotepadWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
