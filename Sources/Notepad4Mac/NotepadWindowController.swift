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
    private(set) var showStatusBar = false
    private(set) var editorFont: NSFont = NSFont(name: "Menlo", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)

    var statusBarVisible: Bool { showStatusBar && !wordWrap }
    var currentEditor: EditorViewController? { editor }

    init(restoreFrame: Bool = true) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500),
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
        window.contentView = root
        [titleBar, menuStrip, content, leftEdge].forEach(root.addSubview)
        contentLeading = content.leadingAnchor.constraint(equalTo: root.leadingAnchor)
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: root.topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            menuStrip.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            menuStrip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            menuStrip.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            menuStrip.heightAnchor.constraint(equalToConstant: 20),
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
        NSLayoutConstraint.activate([
            statusBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            statusBarHeight,
        ])
        statusBar.isHidden = true
        showEditor()
        refreshTitle()

        if restoreFrame {
            if !window.setFrameUsingName("Main") { window.center() }
            window.setFrameAutosaveName("Main")
        }
        applyThemeToWindow()
        NotificationCenter.default.addObserver(forName: .themeDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.applyThemeToWindow()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: editor and document

    private func makeEditor() -> EditorViewController {
        let editor = EditorViewController(tabID: tabs.selectedID)
        editor.onSelectionChange = { [weak self] in self?.refreshStatusBar() }
        editor.onTextChange = { [weak self] in
            guard let self else { return }
            self.tabs.update(self.doc.id) { $0.isDirty = true }
            self.refreshTitle()
        }
        return editor
    }

    private func showEditor() {
        let v = editor.view
        content.addSubview(v, positioned: .below, relativeTo: statusBar)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: content.topAnchor),
            v.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            v.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
        ])
        editor.apply(wordWrap: wordWrap, zoomPercent: zoomPercent, font: editorFont)
        refreshStatusBar()
        window?.makeFirstResponder(editor.textView)
    }

    /// Puts a decoded file into this window's document.
    func load(_ decoded: DecodedText, from url: URL) {
        editor.load(decoded.text)
        tabs.update(doc.id) { $0.url = url; $0.format = decoded.format; $0.isDirty = false }
        refreshTitle()
        refreshStatusBar()
    }

    func refreshTitle() {
        let doc = self.doc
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
    func windowDidBecomeMain(_ notification: Notification) { ActionRouter.shared.activeController = self }

    @objc func changeFont(_ sender: NSFontManager?) {
        guard let manager = sender else { return }
        setFont(manager.convert(editorFont))
    }

    func setWordWrap(_ on: Bool) { wordWrap = on; applyViewSettings() }
    func setShowStatusBar(_ on: Bool) { showStatusBar = on; applyViewSettings() }
    func setZoom(_ percent: Int) { zoomPercent = min(max(percent, 10), 500); applyViewSettings() }
    func setFont(_ font: NSFont) { editorFont = font; applyViewSettings() }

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

    private func applyThemeToWindow() {
        window?.backgroundColor = AppearanceManager.shared.theme.titleBar.nsColor
        // A skin with a left-edge tile gets a 12 pt edge to the left of the editor and status bar.
        let hasEdge = SkinStore.shared.art?.leftTile != nil
        leftEdge.isHidden = !hasEdge
        contentLeading.constant = hasEdge ? SkinEdgeView.width : 0
        refreshNameLabels()
    }
}
