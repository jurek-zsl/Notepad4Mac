import AppKit
import NotepadCore

/// Handles the tab-switching shortcuts that are not menu items.
final class NotepadWindow: NSWindow {
    weak var tabController: NotepadWindowController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let c = tabController else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        let digits = ["1", "2", "3", "4", "5", "6", "7", "8", "9"]
        if flags == .control, event.keyCode == 48 { c.tabs.selectNext(); c.selectTab(c.tabs.selectedID); return true }
        if flags == [.control, .shift], event.keyCode == 48 { c.tabs.selectPrevious(); c.selectTab(c.tabs.selectedID); return true }
        if flags == [.command, .shift], event.keyCode == 30 { c.tabs.selectNext(); c.selectTab(c.tabs.selectedID); return true }   // ]
        if flags == [.command, .shift], event.keyCode == 33 { c.tabs.selectPrevious(); c.selectTab(c.tabs.selectedID); return true } // [
        if flags == .command, let ch = event.charactersIgnoringModifiers, let n = digits.firstIndex(of: ch) {
            c.tabs.select(number: n + 1); c.selectTab(c.tabs.selectedID); return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class NotepadWindowController: NSWindowController {
    let tabs = TabStore()
    let titleBar = TitleBarView()
    /// Placeholder for the in-window menu strip (Task 10 fills it).
    let menuStrip = ThemedView(background: { $0.menuStrip })
    private let content = ThemedView(background: { $0.page })
    /// Container below the menu strip for the editor and status bar.
    var contentArea: NSView { content }

    let statusBar = StatusBarView()
    let tabStrip = TabStripView()
    private var statusBarHeight: NSLayoutConstraint!
    private(set) var editors: [UUID: EditorViewController] = [:]
    private var visibleEditor: EditorViewController?

    // Per-window view settings (apply to all tabs, as in Windows).
    private(set) var wordWrap = false
    private(set) var zoomPercent = 100
    private(set) var showStatusBar = false
    private(set) var editorFont: NSFont = NSFont(name: "Menlo", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)

    var statusBarVisible: Bool { showStatusBar && !wordWrap }
    var currentEditor: EditorViewController? { visibleEditor }

    init() {
        let window = NotepadWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.tabController = self
        window.title = "Untitled"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].forEach {
            window.standardWindowButton($0)?.isHidden = true
        }
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.minSize = NSSize(width: 360, height: 200)

        let root = ThemedView(background: { $0.page })
        root.translatesAutoresizingMaskIntoConstraints = true   // the window sizes its content view
        window.contentView = root
        [titleBar, menuStrip, content].forEach(root.addSubview)
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: root.topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            menuStrip.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            menuStrip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            menuStrip.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            menuStrip.heightAnchor.constraint(equalToConstant: 20),
            content.topAnchor.constraint(equalTo: menuStrip.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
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
        titleBar.tabStripHost.addSubview(tabStrip)
        NSLayoutConstraint.activate([
            tabStrip.topAnchor.constraint(equalTo: titleBar.tabStripHost.topAnchor),
            tabStrip.bottomAnchor.constraint(equalTo: titleBar.tabStripHost.bottomAnchor),
            tabStrip.leadingAnchor.constraint(equalTo: titleBar.tabStripHost.leadingAnchor),
            tabStrip.trailingAnchor.constraint(equalTo: titleBar.tabStripHost.trailingAnchor),
        ])
        tabStrip.delegate = self
        showEditor(for: tabs.selectedID)
        reloadTabs()

        if !window.setFrameUsingName("Main") { window.center() }
        window.setFrameAutosaveName("Main")
        applyThemeToWindow()
        NotificationCenter.default.addObserver(forName: .themeDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.applyThemeToWindow()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: editors

    func editor(for id: UUID) -> EditorViewController {
        if let existing = editors[id] { return existing }
        let editor = EditorViewController(tabID: id)
        editor.onSelectionChange = { [weak self, weak editor] in
            guard let self, let editor, editor === self.visibleEditor else { return }
            self.refreshStatusBar()
        }
        editor.onTextChange = { [weak self] in
            guard let self else { return }
            self.tabs.update(id) { $0.isDirty = true }
            self.reloadTabs()
        }
        editors[id] = editor
        return editor
    }

    func showEditor(for id: UUID) {
        let editor = editor(for: id)
        visibleEditor?.view.removeFromSuperview()
        visibleEditor = editor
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

    // MARK: tabs

    func reloadTabs() {
        tabStrip.reload(tabs: tabs.tabs, selectedID: tabs.selectedID)
        if let tab = tabs.tabs.first(where: { $0.id == tabs.selectedID }) {
            window?.title = tab.title
            window?.isDocumentEdited = tab.isDirty
        }
    }

    @discardableResult
    func newTab() -> UUID {
        let id = tabs.newTab()
        showEditor(for: id)
        reloadTabs()
        return id
    }

    func selectTab(_ id: UUID) {
        tabs.select(id)
        showEditor(for: tabs.selectedID)
        reloadTabs()
    }

    /// Closes a tab without any unsaved-changes prompt (callers confirm first). The last tab closes the window.
    func closeTab(_ id: UUID) {
        let wasSelected = id == tabs.selectedID
        let outcome = tabs.close(id)
        editors[id]?.view.removeFromSuperview()
        editors[id] = nil
        switch outcome {
        case .lastTabClosed:
            visibleEditor = nil
            window?.close()
        case .closed:
            if wasSelected { showEditor(for: tabs.selectedID) }
            reloadTabs()
        }
    }

    func setWordWrap(_ on: Bool) { wordWrap = on; applyViewSettings() }
    func setShowStatusBar(_ on: Bool) { showStatusBar = on; applyViewSettings() }
    func setZoom(_ percent: Int) { zoomPercent = min(max(percent, 10), 500); applyViewSettings() }
    func setFont(_ font: NSFont) { editorFont = font; applyViewSettings() }

    private func applyViewSettings() {
        for editor in editors.values { editor.apply(wordWrap: wordWrap, zoomPercent: zoomPercent, font: editorFont) }
        statusBar.isHidden = !statusBarVisible
        statusBarHeight.constant = statusBarVisible ? StatusBarView.height : 0
        refreshStatusBar()
    }

    func refreshStatusBar() {
        guard statusBarVisible, let editor = visibleEditor,
              let tab = tabs.tabs.first(where: { $0.id == editor.tabID }) else { return }
        let (line, column) = FindEngine.lineColumn(in: editor.text, utf16Offset: editor.textView.selectedRange().location)
        statusBar.update(line: line, column: column, zoomPercent: zoomPercent,
                         lineEnding: tab.format.lineEnding, encoding: tab.format.encoding)
    }

    private func applyThemeToWindow() {
        window?.backgroundColor = AppearanceManager.shared.theme.titleBar.nsColor
    }
}

extension NotepadWindowController: TabStripDelegate {
    func tabStrip(_ strip: TabStripView, didSelect id: UUID) { selectTab(id) }
    func tabStrip(_ strip: TabStripView, didRequestClose id: UUID) { closeTab(id) }
    func tabStripDidRequestNewTab(_ strip: TabStripView) { newTab() }
    func tabStrip(_ strip: TabStripView, didMove id: UUID, toIndex: Int) {
        tabs.move(id, toIndex: toIndex)
        reloadTabs()
    }
}
