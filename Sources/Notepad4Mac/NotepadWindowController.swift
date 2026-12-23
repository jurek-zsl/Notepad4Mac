import AppKit
import NotepadCore

final class NotepadWindowController: NSWindowController, NSWindowDelegate {
    /// `TabStore` holds each document's URL, dirty flag and text format. A window has one document, unless tabs are on (View > Tabs or a plugin).
    let tabs = TabStore()
    /// One editor per open document, made the first time its tab is shown.
    private(set) var editors: [UUID: EditorViewController] = [:]
    private(set) var tabsEnabled = false
    /// View > Tabs, or a plugin that holds several documents in a window.
    private var wantsTabs: Bool { AppSettings.tabs || PluginManager.shared.tabsEnabled }
    private let tabStrip = TabStripView()
    private let editorHost = NSView()
    private var tabStripHeight: NSLayoutConstraint!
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
    /// The editor of the selected document.
    var editor: EditorViewController { editor(for: tabs.selectedID) }
    func editor(for id: UUID) -> EditorViewController {
        if let existing = editors[id] { return existing }
        let made = makeEditor(tabID: id)
        editors[id] = made
        made.apply(wordWrap: wordWrap, zoomPercent: zoomPercent, font: editorFont)
        return made
    }
    /// The selected document (a blank stand-in once the last one has been closed and the window is going away).
    var doc: TabItem { tabs.tabs.first { $0.id == tabs.selectedID } ?? tabs.tabs.first ?? TabItem() }
    /// An untitled, unmodified, empty document that opening a file may replace.
    var isPristine: Bool { tabs.tabs.count == 1 && doc.url == nil && !doc.isDirty && editor.large == nil && editor.text.isEmpty }

    // Per-window view settings.
    private(set) var wordWrap = false
    private(set) var zoomPercent = 100
    /// Shown unless the user turned it off; the choice is remembered for new windows and the next launch.
    private static let statusBarKey = "showStatusBar"
    private(set) var showStatusBar = UserDefaults.standard.object(forKey: NotepadWindowController.statusBarKey) as? Bool ?? true
    private static let defaultFont = NSFont(name: "Menlo", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
    /// Set once the user picks a font in Format > Font; until then the skin may supply the editor font.
    private var chosenFont: NSFont?
    var editorFont: NSFont { chosenFont ?? PluginManager.shared.editorFont ?? SkinFont.editor ?? Self.themeFont ?? Self.defaultFont }

    /// The editor font a plugin theme asks for (a name, a size, or both); a name that is not installed is ignored.
    private static var themeFont: NSFont? {
        let x = AppearanceManager.shared.extras
        let size = CGFloat(x.editorFontSize ?? 13)
        if let name = x.editorFont, let font = SkinFont.installed(name, size: size) { return font }
        guard x.editorFontSize != nil else { return nil }
        return NSFont(descriptor: defaultFont.fontDescriptor, size: size)
    }

    var statusBarVisible: Bool { showStatusBar && !wordWrap && PluginManager.shared.chrome.statusBar != .hidden }   // Zen never hides it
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
        setTabsEnabled(wantsTabs)
        NotificationCenter.default.addObserver(forName: .pluginsDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.applyChrome()
            self?.setTabsEnabled(self?.wantsTabs ?? false)
            if self?.chosenFont == nil { self?.applyViewSettings() }   // a plugin can supply the editor font
        }
        NotificationCenter.default.addObserver(forName: AppSettings.didChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.applyWindowSettings()
            if self.zenActive != self.appliedZen { self.applyChrome() }
            self.setTabsEnabled(self.wantsTabs)
        }
        NotificationCenter.default.addObserver(forName: .themeDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.applyThemeToWindow()
            self?.applyChrome()
            if self?.chosenFont == nil { self?.applyViewSettings() }   // a skin can supply the editor font
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: editor and document

    private func makeEditor(tabID: UUID) -> EditorViewController {
        let editor = EditorViewController(tabID: tabID)
        editor.onSelectionChange = { [weak self] in self?.refreshStatusBar() }
        editor.onEdit = { [weak self] start, removed, inserted in self?.noteEdit(start: start, removed: removed, inserted: inserted) }
        editor.onTextChange = { [weak self] in
            guard let self else { return }
            self.tabs.update(tabID) { $0.isDirty = true }
            self.refreshTitle()
            self.scheduleRecoverySnapshot()
        }
        (editor.textView as? ArtTextView)?.onFileDrop = { [weak self] urls in self?.documentIO.open(urls: urls) }
        return editor
    }

    /// Puts a large file into `editor` and on screen.
    private func show(_ document: LargeDocument, in editor: EditorViewController) {
        let tabID = editor.tabID, large = editor.show(document)
        large.onSelectionChange = { [weak self] in if self?.doc.id == tabID { self?.refreshStatusBar() } }
        large.onMessage = { [weak self] in self?.statusBar.flash($0) }
        large.onTextChange = { [weak self] in
            guard let self else { return }
            if self.tabs.tabs.first(where: { $0.id == tabID })?.isDirty == false {
                self.tabs.update(tabID) { $0.isDirty = true }
                self.refreshTitle()
            }
            self.scheduleRecoverySnapshot()
        }
        large.textView.onFileDrop = { [weak self] urls in self?.documentIO.open(urls: urls) }
        mount(editor)
        window?.makeFirstResponder(editor.focusView)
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
    func emitDocumentEvent(_ name: String, tab: TabItem? = nil) {
        guard PluginManager.shared.hasRunningPlugins else { return }
        let doc = tab ?? self.doc
        PluginManager.shared.emitToAll("documents.\(name)", ["id": doc.id.uuidString, "path": doc.url?.path ?? NSNull(), "title": doc.title,
                                                              "language": doc.url?.pathExtension.lowercased() ?? ""])
    }

    // MARK: crash recovery

    /// Where unsaved text is kept while it is typed (NOTEPAD_RECOVERYDIR moves it for tests).
    static let recovery: RecoveryStore = {
        if let dir = ProcessInfo.processInfo.environment["NOTEPAD_RECOVERYDIR"] { return RecoveryStore(directory: URL(fileURLWithPath: dir)) }
        return RecoveryStore(directory: AppPaths.support.appendingPathComponent("Recovery", isDirectory: true))
    }()
    private static let recoveryQueue = DispatchQueue(label: "Notepad4Mac.recovery", qos: .utility)
    private static let recoveryDelay: TimeInterval = ProcessInfo.processInfo.environment["NOTEPAD_RECOVERYDELAY"].flatMap(Double.init) ?? 2

    /// The name of each document's snapshot file; a restored document keeps the one it was restored from.
    private var recoveryIDs: [UUID: UUID] = [:]
    private func recoveryID(for tab: UUID) -> UUID {
        if let id = recoveryIDs[tab] { return id }
        let id = UUID()
        recoveryIDs[tab] = id
        return id
    }
    private var recoveryTimer: Timer?

    /// At most one snapshot every couple of seconds while the document has unsaved changes, so typing never waits on the disk.
    func scheduleRecoverySnapshot() {
        guard recoveryTimer == nil else { return }
        // After replacing hundreds of thousands of places the list to write is long: do that less often.
        let many = editor.large.map { $0.document.text.pieces.count > 100_000 } ?? false
        recoveryTimer = Timer.scheduledTimer(withTimeInterval: Self.recoveryDelay * (many ? 5 : 1), repeats: false) { [weak self] _ in self?.writeRecoverySnapshot() }
    }

    func writeRecoverySnapshot() {
        recoveryTimer?.invalidate()
        recoveryTimer = nil
        for tab in tabs.tabs where tab.isDirty {
            #if DEVKIT
            if DevKitController.shared.isSample(tab, in: self) { continue }
            #endif
            if let large = editors[tab.id]?.large {
                if let journal = large.document.journal() { Self.recoveryQueue.async { try? journal.write() } }
                continue
            }
            guard let editor = editors[tab.id], editor.textView.textStorage?.length ?? 0 <= RecoveryStore.maxTextBytes else { continue }
            let text = editor.text
            guard RecoveryStore.canSnapshot(text) else { continue }
            let snapshot = RecoverySnapshot(id: recoveryID(for: tab.id), path: tab.url?.path, text: text, format: tab.format, savedAt: Date())
            Self.recoveryQueue.async { try? Self.recovery.write(snapshot) }
        }
    }

    /// The documents were saved, closed or discarded: their snapshots are no longer needed.
    func discardRecovery() {
        recoveryTimer?.invalidate()
        recoveryTimer = nil
        for tab in tabs.tabs { discardRecovery(for: tab.id) }
    }

    func discardRecovery(for tab: UUID) {
        editors[tab]?.large?.document.discardRecovery()
        guard let id = recoveryIDs.removeValue(forKey: tab) else { return }
        Self.recoveryQueue.async { Self.recovery.remove(id: id) }
    }

    /// Blocks until queued snapshot writes and removals have finished (the app is about to exit).
    static func flushRecovery() { recoveryQueue.sync {} }

    /// Puts a snapshot left by a crash back into this window, still unsaved.
    func restore(_ snapshot: RecoverySnapshot) {
        recoveryIDs[doc.id] = snapshot.id
        editor.load(snapshot.text)
        tabs.update(doc.id) { $0.url = snapshot.path.map { URL(fileURLWithPath: $0) }; $0.format = snapshot.format; $0.isDirty = true }
        refreshTitle()
        refreshStatusBar()
    }

    /// The same for a large file.
    func restore(_ document: LargeDocument) {
        show(document, in: editor)
        tabs.update(doc.id) { $0.url = document.url; $0.format = document.text.format.textFormat; $0.isDirty = true }
        refreshTitle()
        refreshStatusBar()
    }

    private func showEditor() {
        let v = regions
        let center = regions.center
        [tabStrip, editorHost].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; center.addSubview($0) }
        tabStripHeight = tabStrip.heightAnchor.constraint(equalToConstant: 0)
        tabStrip.isHidden = true
        tabStrip.onSelect = { [weak self] id in self?.selectTab(id) }
        tabStrip.onClose = { [weak self] id in self?.closeTab(id) }
        tabStrip.onNew = { [weak self] in self?.newTab() }
        NSLayoutConstraint.activate([
            tabStrip.topAnchor.constraint(equalTo: center.topAnchor), tabStrip.leadingAnchor.constraint(equalTo: center.leadingAnchor),
            tabStrip.trailingAnchor.constraint(equalTo: center.trailingAnchor), tabStripHeight,
            editorHost.topAnchor.constraint(equalTo: tabStrip.bottomAnchor), editorHost.bottomAnchor.constraint(equalTo: center.bottomAnchor),
            editorHost.leadingAnchor.constraint(equalTo: center.leadingAnchor), editorHost.trailingAnchor.constraint(equalTo: center.trailingAnchor),
        ])
        mount(editor)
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
        window?.makeFirstResponder(editor.focusView)
    }

    /// Shows `editor` in the middle and nothing else there.
    private func mount(_ editor: EditorViewController) {
        let view = editor.contentView
        guard view.superview !== editorHost else { return }
        editorHost.subviews.forEach { $0.removeFromSuperview() }
        editorHost.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: editorHost.topAnchor), view.bottomAnchor.constraint(equalTo: editorHost.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: editorHost.leadingAnchor), view.trailingAnchor.constraint(equalTo: editorHost.trailingAnchor),
        ])
    }

    // MARK: tabs (only while View > Tabs or a plugin has turned them on)

    func refreshTabStrip() {
        guard tabsEnabled else { return }
        tabStrip.set(tabs: tabs.tabs, selected: tabs.selectedID)
    }

    /// Shows what the tab store has selected: its editor, title and status.
    private func showSelectedTab(activate: Bool = true) {
        let editor = self.editor
        mount(editor)
        refreshTitle()
        refreshStatusBar()
        window?.makeFirstResponder(editor.focusView)
        if activate { emitDocumentEvent("activate") }
    }

    func selectTab(_ id: UUID) {
        guard id != tabs.selectedID, tabs.tabs.contains(where: { $0.id == id }) else { return }
        tabs.select(id)
        showSelectedTab()
    }

    func selectNextTab(by delta: Int = 1) {
        guard tabsEnabled, tabs.tabs.count > 1 else { return }
        if delta > 0 { tabs.selectNext() } else { tabs.selectPrevious() }
        showSelectedTab()
    }

    @discardableResult
    func newTab() -> UUID {
        let id = tabs.newTab()
        showSelectedTab(activate: false)
        emitDocumentEvent("open")
        return id
    }

    /// Closes one document, asking first when it has unsaved changes. False if the user cancelled. Closing the last one closes the window.
    @discardableResult
    func closeTab(_ id: UUID) -> Bool {
        guard let tab = tabs.tabs.first(where: { $0.id == id }) else { return true }
        guard documentIO.confirmClose(tab) else { return false }
        emitDocumentEvent("close", tab: tab)
        discardRecovery(for: id)
        editors[id] = nil
        switch tabs.close(id) {
        case .lastTabClosed: window?.close()
        case .closed: showSelectedTab()
        }
        return true
    }

    /// ⌘W: the document in front, or the window when tabs are off.
    func closeFrontDocument() {
        if tabsEnabled { closeTab(tabs.selectedID) } else { window?.performClose(nil) }
    }

    /// The tab showing this file, brought to the front.
    func showDocument(at url: URL) {
        if let tab = tabs.tabs.first(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) { selectTab(tab.id) }
        window?.makeKeyAndOrderFront(nil)
    }

    func isShowing(_ url: URL) -> Bool { tabs.tabs.contains { $0.url?.standardizedFileURL == url.standardizedFileURL } }

    /// Opens a decoded file as a tab of this window (or just selects it when it is already open here).
    func openAsTab(_ decoded: DecodedText, from url: URL) {
        openAsTab(url, format: decoded.format) { load(decoded, from: url) }
    }

    func openAsTab(_ document: LargeDocument) {
        openAsTab(document.url, format: document.text.format.textFormat) { load(document) }
    }

    private func openAsTab(_ url: URL, format: TextFormat, _ load: () -> Void) {
        switch tabs.open(url: url, format: format) {
        case .selectedExisting:
            showSelectedTab()
        case .reusedEmpty, .created:
            load()
            mount(editor)
            window?.makeFirstResponder(editor.focusView)
        }
    }

    /// Turns tabs on or off for this window. Turning them off sends every document but the selected one to a window of its own.
    func setTabsEnabled(_ on: Bool) {
        guard on != tabsEnabled else { return }
        if on {
            tabsEnabled = true
            tabStrip.isHidden = false
            tabStripHeight.constant = TabStripView.height
            refreshTabStrip()
            return
        }
        for tab in tabs.tabs where tab.id != tabs.selectedID {
            let large = editors[tab.id]?.large?.document, text = large == nil ? editors[tab.id]?.text ?? "" : ""
            let recovery = recoveryIDs.removeValue(forKey: tab.id)
            editors[tab.id] = nil
            _ = tabs.close(tab.id)
            (NSApp.delegate as? AppDelegate)?.newWindow().adopt(tab, text: text, large: large, recoveryID: recovery)
        }
        tabsEnabled = false
        tabStrip.isHidden = true
        tabStripHeight.constant = 0
    }

    /// Takes over a document that was one of another window's tabs: its text, file, format and unsaved state.
    private func adopt(_ tab: TabItem, text: String, large: LargeDocument?, recoveryID recovery: UUID?) {
        if let large { show(large, in: editor) } else { editor.load(text) }
        tabs.update(doc.id) { $0.url = tab.url; $0.format = tab.format; $0.isDirty = tab.isDirty }
        if let recovery { recoveryIDs[doc.id] = recovery }
        refreshTitle()
        refreshStatusBar()
        if tab.isDirty { scheduleRecoverySnapshot() }
        emitDocumentEvent("open")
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

    func load(_ document: LargeDocument) {
        show(document, in: editor)
        NSDocumentController.shared.noteNewRecentDocumentURL(document.url)
        tabs.update(doc.id) { $0.url = document.url; $0.format = document.text.format.textFormat; $0.isDirty = false }
        refreshTitle()
        refreshStatusBar()
        emitDocumentEvent("open")
    }

    /// File > Print…: the whole text, wrapped to the page, in the editor's font at 100% zoom.
    func printDocument() {
        guard editor.large == nil else { return }       // the menu item is greyed out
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
        refreshTabStrip()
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
        for tab in tabs.tabs { emitDocumentEvent("close", tab: tab) }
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
        for open in editors.values { open.apply(wordWrap: wordWrap, zoomPercent: zoomPercent, font: editorFont) }
        statusBar.isHidden = !statusBarVisible
        statusBarHeight.constant = statusBarVisible ? StatusBarView.height : 0
        refreshStatusBar()
        refreshNameLabels()
    }

    func refreshStatusBar() {
        guard statusBarVisible else { return }
        pushStatus()
        if editor.large == nil { scheduleWordCount() }
    }

    private func pushStatus() {
        let tab = doc
        if let large = editor.large {
            let s = large.status
            statusBar.update(position: s.position, words: s.size, zoomPercent: zoomPercent, lineEnding: s.lineEnding, encoding: s.encoding)
            return
        }
        let (line, column) = FindEngine.lineColumn(in: editor.text, utf16Offset: editor.textView.selectedRange().location)
        statusBar.update(line: line, column: column, words: wordLabel, zoomPercent: zoomPercent,
                         lineEnding: tab.format.lineEnding, encoding: tab.format.encoding)
    }

    // MARK: word count

    /// Counting runs a moment after the last keystroke, and off the main thread for big texts, so typing never waits on it.
    private var wordLabel = WordCount.label(words: 0, selected: nil)
    private var wordCountTimer: Timer?
    private var wordCountGeneration = 0
    private static let countQueue = DispatchQueue(label: "Notepad4Mac.wordcount", qos: .utility)
    private static let backgroundCountThreshold = 200_000

    private func scheduleWordCount() {
        guard wordCountTimer == nil else { return }
        wordCountTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in self?.recountWords() }
    }

    private func recountWords() {
        wordCountTimer = nil
        guard statusBarVisible, editor.large == nil else { return }
        let textView = editor.textView
        let selection = textView.selectedRange()
        wordCountGeneration += 1
        let generation = wordCountGeneration
        func label(_ text: String) -> String {
            let units = text.utf16
            let total = WordCount.count(units)
            var selected: Int?
            if selection.length > 0, selection.location + selection.length <= units.count {
                let from = units.index(units.startIndex, offsetBy: selection.location)
                selected = WordCount.count(units[from..<units.index(from, offsetBy: selection.length)])
            }
            return WordCount.label(words: total, selected: selected)
        }
        let text = editor.text
        if (textView.textStorage?.length ?? 0) < Self.backgroundCountThreshold {
            show(wordLabel: label(text))
        } else {
            Self.countQueue.async { [weak self] in
                let result = label(text)
                DispatchQueue.main.async { if self?.wordCountGeneration == generation { self?.show(wordLabel: result) } }
            }
        }
    }

    private func show(wordLabel new: String) {
        guard new != wordLabel else { return }
        wordLabel = new
        if statusBarVisible { pushStatus() }
    }

    /// What plugins ask of the window frame (title bar, menu strip, status bar, borderless) and what the theme says about sizes.
    /// Runs when plugins or the theme change; the default look is what every setting left at `.default` gives.
    /// Zen Window is on, and no skin is bringing its own frame.
    private var zenActive: Bool { AppSettings.zenWindow && !SkinStore.shared.isActive }
    private var appliedZen = false

    private func applyChrome() {
        guard let window else { return }
        appliedZen = zenActive
        let chrome = appliedZen ? ChromeSettings.zen.merging(PluginManager.shared.chrome) : PluginManager.shared.chrome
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
    #if DEVKIT
    override func sendEvent(_ event: NSEvent) { if !Inspect.shared.handles(event, in: self) { super.sendEvent(event) } }
    #endif
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
