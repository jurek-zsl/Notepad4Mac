#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// The window next to the preview: the project's files, what they set, and what is wrong with them.
final class ToolsWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = ToolsWindowController()

    enum Tab: Int { case inspector, file }

    private let files = NSTableView()
    private let tabs = NSSegmentedControl(labels: ["Inspector", "Code"], trackingMode: .selectOne, target: nil, action: nil)
    private let stage = NSView()
    private let picture = PicturePane()
    let inspector = InspectorPane()
    let code = CodePane()
    private let hint = NSTextField(labelWithString: "Select a file.")
    private let problems = ProblemsPane()
    private let look = NSPopUpButton()
    private let inspectButton = NSButton(title: "Inspect", target: nil, action: nil)
    private let packButton = NSButton(title: "Pack…", target: nil, action: nil)
    private let installButton = NSButton(title: "Install", target: nil, action: nil)
    /// Each split with the name its position is saved under and where its divider starts.
    private var splits: [(view: NSSplitView, name: String, start: (NSSplitView) -> CGFloat)] = []
    private var names: [String] = []
    private var folder: URL?
    private(set) var selectedFile: String?

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 560, height: 380)
        window.tabbingMode = .disallowed
        super.init(window: window)
        build(in: window)
        window.delegate = self
        SystemLook.follow(window)
        if !window.setFrameUsingName("DevKitTools") { placeBesidePreview() }
        window.setFrameAutosaveName("DevKitTools")
        NotificationCenter.default.addObserver(forName: DevKitController.didChange, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        NotificationCenter.default.addObserver(forName: Inspect.didChange, object: nil, queue: .main) { [weak self] _ in self?.inspectButton.state = Inspect.shared.isOn ? .on : .off }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows a part in the inspector; nil shows the skin as a whole.
    func select(part: PartID?) {
        inspector.show(part)
        tabs.selectedSegment = Tab.inspector.rawValue
        showStage()
    }

    // MARK: layout

    private func build(in window: NSWindow) {
        let toolbar = NSToolbar(identifier: "DevKitTools")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        files.addTableColumn(NSTableColumn(identifier: .init("file")))
        files.headerView = nil
        files.style = .sourceList
        files.rowHeight = 22
        files.dataSource = self
        files.delegate = self
        files.target = self
        files.doubleAction = #selector(openInDefaultProgram)
        files.setAccessibilityLabel("Files")

        tabs.target = self
        tabs.action = #selector(tabClicked)
        tabs.selectedSegment = 0
        hint.textColor = .secondaryLabelColor
        let right = NSView()
        for view in [tabs, stage] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false; right.addSubview(view) }
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: right.topAnchor, constant: 8),
            tabs.centerXAnchor.constraint(equalTo: right.centerXAnchor),
            stage.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 8),
            stage.leadingAnchor.constraint(equalTo: right.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: right.trailingAnchor),
            stage.bottomAnchor.constraint(equalTo: right.bottomAnchor),
        ])

        let top = NSSplitView(), all = NSSplitView()
        splits = [(top, "DevKitFiles", { _ in 170 }), (all, "DevKitProblems", { $0.bounds.height - 140 })]
        top.isVertical = true
        all.isVertical = false
        for split in [top, all] { split.dividerStyle = .thin }
        top.addArrangedSubview(Self.scroll(files))
        top.addArrangedSubview(right)
        all.addArrangedSubview(top)
        all.addArrangedSubview(problems)
        // More than their neighbours, so these keep their size when the window grows, but less than what moves a divider (490).
        top.setHoldingPriority(.init(260), forSubviewAt: 0)
        all.setHoldingPriority(.init(260), forSubviewAt: 1)
        top.arrangedSubviews[0].widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        right.widthAnchor.constraint(greaterThanOrEqualToConstant: 340).isActive = true
        right.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
        problems.heightAnchor.constraint(greaterThanOrEqualToConstant: 70).isActive = true
        window.contentView = all
        problems.onSelect = { [weak self] problem in if let file = problem.file { self?.reveal(file: file, range: problem.range) } }
    }

    static func scroll(_ view: NSView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    /// To the right of the preview if there is room, otherwise below its top left corner.
    private func placeBesidePreview() {
        guard let window, let preview = DevKitController.shared.preview?.window, let screen = preview.screen?.visibleFrame else { window?.center(); return }
        let x = preview.frame.maxX + 12 + window.frame.width <= screen.maxX ? preview.frame.maxX + 12 : max(screen.minX, screen.maxX - window.frame.width)
        window.setFrameTopLeftPoint(NSPoint(x: x, y: max(screen.minY + window.frame.height, min(preview.frame.maxY, screen.maxY))))
    }

    // MARK: toolbar

    private enum Item {
        static let inspect = NSToolbarItem.Identifier("inspect")
        static let reload = NSToolbarItem.Identifier("reload"), style = NSToolbarItem.Identifier("style"), look = NSToolbarItem.Identifier("look")
        static let install = NSToolbarItem.Identifier("install"), pack = NSToolbarItem.Identifier("pack")
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Item.inspect, Item.reload, .flexibleSpace, Item.style, Item.look, .flexibleSpace, Item.install, Item.pack] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let devKit = DevKitController.shared
        func item(_ view: NSView, _ label: String, _ tip: String) -> NSToolbarItem {
            let item = NSToolbarItem(itemIdentifier: id)
            item.view = view
            item.label = label
            view.toolTip = tip
            view.setAccessibilityLabel(label)
            return item
        }
        switch id {
        case Item.inspect:
            inspectButton.setButtonType(.pushOnPushOff)
            inspectButton.target = devKit
            inspectButton.action = #selector(DevKitController.toggleInspect)
            return item(inspectButton, "Inspect", "Point at the preview to see what each part is, click to pick it (⌥⌘I). Hold ⌥ to click as usual.")
        case Item.reload: return item(NSButton(title: "Reload", target: devKit, action: #selector(DevKitController.reload)), "Reload", "Read the project's folder again (⌥⌘R)")
        case Item.style:
            let style = NSPopUpButton()
            style.addItem(withTitle: "Windows Style")
            style.isEnabled = false
            return item(style, "Style", "A skin always uses the Windows-style frame.")
        case Item.look:
            look.addItems(withTitles: ["System", "Light", "Dark"])
            look.target = self
            look.action = #selector(lookChosen)
            return item(look, "Light or dark", "What colours the skin leaves out are taken from")
        case Item.install:
            installButton.target = devKit
            installButton.action = #selector(DevKitController.install)
            return item(installButton, "Install in Notepad4Mac", "")
        case Item.pack:
            packButton.target = devKit
            packButton.action = #selector(DevKitController.pack)
            return item(packButton, "Pack", "")
        default: return nil
        }
    }

    private static let looks: [AppearancePreference] = [.system, .light, .dark]
    @objc private func lookChosen() { AppearanceManager.shared.preference = Self.looks[look.indexOfSelectedItem] }

    // MARK: showing

    func show() {
        refresh()
        showWindow(nil)
        // Dividers can only be placed once the window has its size.
        window?.layoutIfNeeded()
        for split in splits.reversed() where split.view.autosaveName == nil {
            let isNew = UserDefaults.standard.object(forKey: "NSSplitView Subview Frames \(split.name)") == nil
            split.view.autosaveName = split.name
            if isNew { split.view.setPosition(split.start(split.view), ofDividerAt: 0) }
        }
    }

    private func refresh() {
        guard let project = DevKitController.shared.project else {
            folder = nil
            selectedFile = nil
            close()
            return
        }
        if folder != project.folder { selectedFile = nil; tabs.selectedSegment = 0; inspector.show(nil) }
        folder = project.folder
        window?.title = project.name
        window?.subtitle = (project.folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        window?.representedURL = project.folder
        window?.isDocumentEdited = !project.unsaved.isEmpty
        look.selectItem(at: Self.looks.firstIndex(of: AppearanceManager.shared.preference) ?? 0)

        let found = DevKitController.shared.problems, blocked = found.contains { $0.severity == .error }
        packButton.isEnabled = !blocked
        installButton.isEnabled = !blocked
        packButton.toolTip = blocked ? "Fix the errors first." : "Make one .npsz file of the skin (⌥⌘P)"
        installButton.toolTip = blocked ? "Fix the errors first." : "Put the skin into your everyday Notepad4Mac"
        problems.show(found)

        names = Set(project.files.keys).union(project.oversized.keys).sorted { a, b in
            let textA = a.lowercased().hasSuffix(".txt"), textB = b.lowercased().hasSuffix(".txt")
            return textA == textB ? a.localizedStandardCompare(b) == .orderedAscending : textA
        }
        if let file = selectedFile, !names.contains(file) { selectedFile = nil }
        files.reloadData()
        files.selectRowIndexes(selectedFile.flatMap { names.firstIndex(of: $0) }.map { [$0] } ?? [], byExtendingSelection: false)
        inspector.refresh()
        showStage()
    }

    // ⌘Z in this window is about the project's texts. The fields have no undo of their own: their steps would come in between.
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { DevKitController.shared.texts?.undo }
    private lazy var fieldEditor: NSTextView = {
        let editor = NSTextView()
        editor.isFieldEditor = true
        editor.allowsUndo = false
        return editor
    }()
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? { client is NSTextField ? fieldEditor : nil }

    /// Shows a file, and marks a place in it.
    func reveal(file: String, range: Range<Int>?) {
        guard names.contains(file) else { return }
        selectedFile = file
        tabs.selectedSegment = Tab.file.rawValue
        refresh()
        showWindow(nil)
        if let range, let editor = frontEditor {
            window?.layoutIfNeeded()
            editor.reveal(range)
        }
    }

    /// The text file that is shown now.
    var frontEditor: CodeEditor? { code.superview === stage ? code.editor : nil }

    @objc private func tabClicked() { showStage() }

    private func showStage() {
        let isPicture = selectedFile.map { !$0.lowercased().hasSuffix(".txt") } ?? false
        tabs.setLabel(isPicture ? "Picture" : "Code", forSegment: Tab.file.rawValue)
        let view: NSView
        if tabs.selectedSegment == Tab.file.rawValue, let file = selectedFile, isPicture, let project = DevKitController.shared.project {
            picture.show(file, project.files[file], size: project.oversized[file])
            view = picture
        } else if tabs.selectedSegment == Tab.inspector.rawValue {
            view = inspector
        } else if let file = selectedFile {
            code.show(file)
            view = code
        } else {
            view = hint
        }
        guard view.superview !== stage else { return }
        stage.subviews.forEach { $0.removeFromSuperview() }
        view.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(view)
        NSLayoutConstraint.activate(view === hint
            ? [view.centerXAnchor.constraint(equalTo: stage.centerXAnchor), view.centerYAnchor.constraint(equalTo: stage.centerYAnchor)]
            : [view.topAnchor.constraint(equalTo: stage.topAnchor), view.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
               view.leadingAnchor.constraint(equalTo: stage.leadingAnchor), view.trailingAnchor.constraint(equalTo: stage.trailingAnchor)])
    }

    // MARK: files

    func numberOfRows(in tableView: NSTableView) -> Int { names.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let name = names[row], isUnsaved = DevKitController.shared.project?.unsaved.contains(name) ?? false
        let icon = NSImageView(image: NSImage(systemSymbolName: name.lowercased().hasSuffix(".txt") ? "doc.text" : "photo", accessibilityDescription: nil)!)
        let label = NSTextField(labelWithString: name)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let dot = NSTextField(labelWithString: isUnsaved ? "•" : "")
        dot.setAccessibilityLabel(isUnsaved ? "not saved" : "")
        let row = NSStackView(views: [icon, label, dot])
        row.spacing = 5
        row.toolTip = isUnsaved ? "\(name) is not saved yet" : name
        return row
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard files.selectedRow >= 0, names[files.selectedRow] != selectedFile else { return }
        selectedFile = names[files.selectedRow]
        tabs.selectedSegment = Tab.file.rawValue
        showStage()
    }

    @objc private func openInDefaultProgram() {
        guard files.clickedRow >= 0, let project = DevKitController.shared.project else { return }
        NSWorkspace.shared.open(project.folder.appendingPathComponent(names[files.clickedRow]))
    }
}

/// Keeps a window light or dark as the system is, whatever the preview is set to.
enum SystemLook {
    /// The debug hook sets this to look at the other one.
    static var forced: Bool? { didSet { apply() } }
    static let didChange = Notification.Name("Notepad4Mac.systemLookDidChange")
    static var isDark: Bool { forced ?? (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark") }
    private static var windows: [NSWindow] = []
    private static var isObserving = false

    static func follow(_ window: NSWindow) {
        windows.append(window)
        apply()
        guard !isObserving else { return }
        isObserving = true
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { _ in apply() }
    }

    private static func apply() {
        for window in windows { window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua) }
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

/// A picture of the project, enlarged a whole number of times on a checkerboard.
final class PicturePane: NSView {
    private final class Board: NSView {
        var image: CGImage?
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
            let clip = enclosingScrollView?.contentSize ?? bounds.size, width = CGFloat(image.width), height = CGFloat(image.height)
            let zoom = max(1, min((clip.width - 16) / width, (clip.height - 16) / height).rounded(.down))
            let frame = NSRect(x: max(8, ((bounds.width - width * zoom) / 2).rounded()), y: max(8, ((bounds.height - height * zoom) / 2).rounded()), width: width * zoom, height: height * zoom)
            NSColor(white: 0.8, alpha: 1).setFill()
            frame.fill()
            NSColor.white.setFill()
            context.saveGState()
            context.clip(to: frame.intersection(dirtyRect))
            for row in 0...Int(frame.height / 8) { for column in stride(from: row % 2, through: Int(frame.width / 8), by: 2) {
                NSRect(x: frame.minX + CGFloat(column) * 8, y: frame.minY + CGFloat(row) * 8, width: 8, height: 8).fill()
            } }
            context.restoreGState()
            context.interpolationQuality = .none
            context.translateBy(x: frame.minX, y: frame.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(origin: .zero, size: frame.size))
        }
    }

    private let board = Board()
    private let scroll: NSScrollView
    private let info = NSTextField(labelWithString: "")

    init() {
        scroll = ToolsWindowController.scroll(board)
        scroll.hasHorizontalScroller = true
        super.init(frame: .zero)
        info.textColor = .secondaryLabelColor
        info.alignment = .center
        info.lineBreakMode = .byTruncatingMiddle
        for view in [scroll, info] { view.translatesAutoresizingMaskIntoConstraints = false; addSubview(view) }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            info.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6), info.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            info.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), info.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// `size` is given for a file that is too big to be loaded.
    func show(_ name: String, _ data: Data?, size: Int?) {
        let isArt = name.lowercased().hasPrefix("art-"), limit = isArt ? SkinPackage.maxArtDimension : SkinPackage.maxBitmapDimension
        board.image = nil
        if let size {
            info.stringValue = "\(name) is \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .binary)), too big to be a skin picture."
        } else if let data, let pixels = isArt ? ImageInfo.size(of: data) : BMPInfo.size(of: data) {
            if pixels.width <= limit, pixels.height <= limit, let source = CGImageSourceCreateWithData(data as CFData, nil) { board.image = CGImageSourceCreateImageAtIndex(source, 0, nil) }
            info.stringValue = "\(name)  ·  \(pixels.width) × \(pixels.height)  ·  up to \(limit) × \(limit)"
        } else {
            info.stringValue = "\(name) is not a readable picture."
        }
        needsLayout = true
        board.needsDisplay = true
    }

    override func layout() {
        super.layout()
        let room = scroll.contentSize
        board.setFrameSize(NSSize(width: max(room.width, CGFloat((board.image?.width ?? 0) + 16)), height: max(room.height, CGFloat((board.image?.height ?? 0) + 16))))
        board.needsDisplay = true
    }
}
#endif
