import AppKit
import NotepadCore

/// Colours for a panel, taken from the theme (and the plugin theme's `sideBar`, `panel`, `activityBar`) with text that stays readable.
struct PanelPalette {
    var background, text, dim, hover, selection, selectionText, border, accent: NSColor

    static func make(for region: Region) -> PanelPalette {
        let t = AppearanceManager.shared.theme, x = AppearanceManager.shared.extras
        let bg: RGB
        switch region {
        case .activityBar: bg = x.activityBar ?? t.titleBar
        case .left, .right: bg = x.sideBar ?? t.menuStrip
        case .bottom, .top: bg = x.panel ?? t.menuStrip
        }
        func readable(_ candidate: RGB) -> RGB {
            for c in [candidate, t.pageText, t.menuText] where c.contrastRatio(with: bg) >= 3 { return c }
            return bg.contrastRatio(with: RGB(hex: 0xFFFFFF)) > bg.contrastRatio(with: RGB(hex: 0x000000)) ? RGB(hex: 0xFFFFFF) : RGB(hex: 0x000000)
        }
        let text = readable(t.menuText)
        let sel = t.selection
        let selText = sel.contrastRatio(with: text) >= 3 ? text : (sel.contrastRatio(with: RGB(hex: 0xFFFFFF)) > sel.contrastRatio(with: RGB(hex: 0x000000)) ? RGB(hex: 0xFFFFFF) : RGB(hex: 0x000000))
        return PanelPalette(background: bg.nsColor, text: text.nsColor, dim: bg.mixed(with: text, 0.6).nsColor, hover: t.hover.nsColor,
                            selection: sel.nsColor, selectionText: selText.nsColor, border: t.border.nsColor, accent: (x.accent ?? t.selection).nsColor)
    }
}

/// What the user changed inside a panel (selection, open folders, typed text, tab, scroll position). It outlives a plugin's
/// `update`, which rebuilds the views, so the panel does not jump back while the plugin refreshes it.
final class PanelUIState {
    var selected: [String: String] = [:]
    var expanded: [String: Set<String>] = [:]
    var tab: [String: String] = [:]
    var typed: [String: String] = [:]
    var specText: [String: String] = [:]
    var scroll: [Int: CGFloat] = [:]
    var focusedInput: String?
}

struct PanelContext {
    var palette: PanelPalette
    var folder: URL?
    var allowsHTML: Bool
    /// Whether a web page of the plugin may show the picture at a path: only what the plugin could read itself.
    var mayRead: (String) -> Bool = { _ in false }
    var state: PanelUIState
    /// (node id, kind, value): kinds are select, click, change, submit, expand, contextMenu.
    var emit: (String, String, Any?) -> Void
}

enum ViewTreeRenderer {
    static func render(_ node: ViewNode, _ c: PanelContext) -> NSView {
        var scrollCount = 0
        return build(node, c, &scrollCount)
    }

    private static func font(_ style: TextStyle) -> NSFont {
        switch style {
        case .title: return .systemFont(ofSize: 13, weight: .semibold)
        case .bold: return .boldSystemFont(ofSize: 12)
        case .mono: return .monospacedSystemFont(ofSize: 11, weight: .regular)
        default: return SkinFont.interface(12)
        }
    }

    private static func build(_ node: ViewNode, _ c: PanelContext, _ scrolls: inout Int) -> NSView {
        switch node {
        case let .stack(axis, kids, spacing):
            let views = kids.map { build($0, c, &scrolls) }
            let vertical = axis == .vertical
            let stack = NSStackView(views: views)
            stack.orientation = vertical ? .vertical : .horizontal
            stack.alignment = vertical ? .leading : .top
            stack.distribution = .fill
            stack.spacing = CGFloat(spacing)
            let inset = NSEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
            stack.edgeInsets = inset
            // A list, tree, scroll view and the like take the space that is left; everything else keeps its natural size.
            var stretchy = false
            for (view, kid) in zip(views, kids) {
                if vertical { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -(inset.left + inset.right)).isActive = true }
                switch kid {
                case .scroll, .list, .tree, .split, .tabs, .html:
                    stretchy = true
                    view.setContentHuggingPriority(.init(1), for: vertical ? .vertical : .horizontal)
                default:
                    view.setContentHuggingPriority(.init(900), for: vertical ? .vertical : .horizontal)
                }
            }
            if !stretchy {
                // Nothing wants the leftover space, so give it to an empty view at the end instead of stretching a control.
                let spacer = NSView()
                spacer.setContentHuggingPriority(.init(1), for: vertical ? .vertical : .horizontal)
                stack.addArrangedSubview(spacer)
            }
            return stack
        case let .split(axis, kids):
            let split = NSSplitView()
            split.isVertical = axis == .horizontal
            split.dividerStyle = .thin
            kids.forEach { split.addArrangedSubview(build($0, c, &scrolls)) }
            return split
        case let .scroll(child):
            let index = scrolls
            scrolls += 1
            let scroll = FlatScrollView()
            scroll.hasVerticalScroller = true
            scroll.verticalScroller = FlatScroller(vertical: true)
            scroll.drawsBackground = false
            scroll.translatesAutoresizingMaskIntoConstraints = false
            let document = FlippedView()
            document.translatesAutoresizingMaskIntoConstraints = false
            let inner = build(child, c, &scrolls)
            inner.translatesAutoresizingMaskIntoConstraints = false
            document.addSubview(inner)
            NSLayoutConstraint.activate([
                inner.topAnchor.constraint(equalTo: document.topAnchor), inner.leadingAnchor.constraint(equalTo: document.leadingAnchor),
                inner.trailingAnchor.constraint(equalTo: document.trailingAnchor), inner.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            ])
            scroll.documentView = document
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
            if let offset = c.state.scroll[index] {
                DispatchQueue.main.async { [weak scroll] in
                    scroll?.documentView?.layoutSubtreeIfNeeded()
                    scroll?.contentView.scroll(to: NSPoint(x: 0, y: offset))
                    if let scroll { scroll.reflectScrolledClipView(scroll.contentView) }
                }
            }
            scroll.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak scroll] _ in
                if let scroll { c.state.scroll[index] = scroll.contentView.bounds.origin.y }
            }
            return scroll
        case let .text(text, style):
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = font(style)
            label.textColor = style == .dim ? c.palette.dim : c.palette.text
            label.isSelectable = true
            label.maximumNumberOfLines = 0
            label.drawsBackground = false
            return label
        case let .button(id, title): return PanelButton(title: title, palette: c.palette) { c.emit(id, "click", nil) }
        case let .input(id, placeholder, text):
            let input = PanelInput(id: id, palette: c.palette)
            input.placeholderString = placeholder
            // The user's typing survives a refresh unless the plugin sent different text.
            if c.state.specText[id] == text, let typed = c.state.typed[id] { input.stringValue = typed } else { input.stringValue = text; c.state.typed[id] = text }
            c.state.specText[id] = text
            input.onChange = { value in c.state.typed[id] = value; c.emit(id, "change", value) }
            input.onSubmit = { value in c.emit(id, "submit", value) }
            return input
        case let .list(id, rows):
            let list = PanelListView(rows: rows, palette: c.palette, folder: c.folder)
            list.selected = c.state.selected[id]
            list.onSelect = { row in c.state.selected[id] = row; c.emit(id, "select", row) }
            list.onActivate = { row in c.emit(id, "click", row) }
            list.onContext = { row in c.emit(id, "contextMenu", row) }
            return list
        case let .tree(id, nodes):
            let tree = PanelTreeView(nodes: nodes, palette: c.palette, folder: c.folder)
            tree.expanded = c.state.expanded[id] ?? Set(Self.initiallyExpanded(nodes))
            tree.selected = c.state.selected[id]
            tree.onToggle = { node, open in
                var set = c.state.expanded[id] ?? Set(Self.initiallyExpanded(nodes))
                if open { set.insert(node) } else { set.remove(node) }
                c.state.expanded[id] = set
                if open { c.emit(id, "expand", node) }
            }
            tree.onSelect = { node in c.state.selected[id] = node; c.emit(id, "select", node) }
            tree.onActivate = { node in c.emit(id, "click", node) }
            tree.onContext = { node in c.emit(id, "contextMenu", node) }
            return tree
        case let .tabs(id, tabs, selected):
            let current = c.state.tab[id] ?? selected ?? tabs.first?.id
            let views = tabs.map { ($0, build($0.view, c, &scrolls)) }
            return PanelTabs(tabs: views, selected: current, palette: c.palette) { picked in c.state.tab[id] = picked; c.emit(id, "select", picked) }
        case let .progress(value): return PanelProgress(value: value, palette: c.palette)
        case let .image(src):
            let view = NSImageView()
            view.imageScaling = .scaleProportionallyDown
            if let folder = c.folder, PluginManifest.isSafeRelativePath(src) { view.image = NSImage(contentsOf: folder.appendingPathComponent(src)) }
            return view
        case .separator:
            let line = ThemedView(background: nil)
            line.wantsLayer = true
            line.layer?.backgroundColor = c.palette.border.cgColor
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
            return line
        case let .html(html, id, place, base):
            guard c.allowsHTML else { return NSTextField(labelWithString: "(a web view needs the ui:html permission)") }
            let web = PanelWebView(html: html, place: place, base: base, dark: c.palette.background.isDark, mayRead: c.mayRead)
            // A web or mail address opens like one in the text; anything else, such as another file, is the plugin's to handle.
            web.onLink = { address in
                if let url = URL(string: address), LinkFinder.isOpenable(url) { NSWorkspace.shared.open(url) } else { c.emit(id, "click", address) }
            }
            return web
        }
    }

    static func initiallyExpanded(_ nodes: [TreeNode]) -> [String] {
        nodes.flatMap { ($0.expanded ? [$0.id] : []) + initiallyExpanded($0.children) }
    }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

// MARK: controls

final class PanelButton: NSView {
    private let title: String
    private let palette: PanelPalette
    private let action: () -> Void
    private var hovering = false
    private var pressed = false

    init(title: String, palette: PanelPalette, action: @escaping () -> Void) {
        self.title = title; self.palette = palette; self.action = action
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .inVisibleRect, .activeAlways], owner: self))
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    private var attributes: [NSAttributedString.Key: Any] { [.font: SkinFont.interface(12), .foregroundColor: palette.text] }
    override var intrinsicContentSize: NSSize {
        NSSize(width: ((title as NSString).size(withAttributes: attributes).width + 24).rounded(.up), height: 24)
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { pressed = true; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        pressed = false; needsDisplay = true
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
    }
    override func draw(_ dirtyRect: NSRect) {
        if hovering || pressed { Crisp.fill(bounds, pressed ? palette.selection : palette.hover) }
        Crisp.outline(bounds, palette.border)
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: NSPoint(x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded()), withAttributes: attributes)
    }
}

final class PanelInput: NSTextField, NSTextFieldDelegate {
    let nodeID: String
    var onChange: ((String) -> Void)?
    var onSubmit: ((String) -> Void)?

    init(id: String, palette: PanelPalette) {
        nodeID = id
        super.init(frame: .zero)
        delegate = self
        font = SkinFont.interface(12)
        textColor = palette.text
        backgroundColor = palette.background.blended(withFraction: 0.12, of: palette.text) ?? palette.background
        drawsBackground = true
        isBordered = false
        focusRingType = .none
        wantsLayer = true
        layer?.borderWidth = 1
        layer?.borderColor = palette.border.cgColor
        (cell as? NSTextFieldCell)?.usesSingleLineMode = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 22) }
    func controlTextDidChange(_ obj: Notification) { onChange?(stringValue) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) { onSubmit?(stringValue); return true }
        return false
    }
}

final class PanelProgress: NSView {
    private let value: Double?
    private let palette: PanelPalette
    private var phase = 0
    private var timer: Timer?

    init(value: Double?, palette: PanelPalette) {
        self.value = value; self.palette = palette
        super.init(frame: .zero)
        if value == nil { timer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in self?.phase += 6; self?.needsDisplay = true } }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    deinit { timer?.invalidate() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 8) }
    override func draw(_ dirtyRect: NSRect) {
        Crisp.fill(bounds, palette.hover)
        if let value { Crisp.fill(NSRect(x: 0, y: 0, width: bounds.width * CGFloat(value), height: bounds.height), palette.accent) } else {
            let w = max(24, bounds.width / 4)
            let x = CGFloat(phase).truncatingRemainder(dividingBy: bounds.width + w) - w
            Crisp.fill(NSRect(x: x, y: 0, width: w, height: bounds.height).intersection(bounds), palette.accent)
        }
    }
}

final class PanelTabs: NSView {
    private let tabs: [(TabSpec, NSView)]
    private let palette: PanelPalette
    private var selected: String?
    private let onSelect: (String) -> Void
    private let header = NSView()

    init(tabs: [(TabSpec, NSView)], selected: String?, palette: PanelPalette, onSelect: @escaping (String) -> Void) {
        self.tabs = tabs; self.palette = palette; self.selected = selected; self.onSelect = onSelect
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(header)
        for (_, view) in tabs { view.translatesAutoresizingMaskIntoConstraints = false; addSubview(view) }
        header.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor),
                                     header.trailingAnchor.constraint(equalTo: trailingAnchor), header.heightAnchor.constraint(equalToConstant: 24)])
        for (_, view) in tabs {
            NSLayoutConstraint.activate([view.topAnchor.constraint(equalTo: header.bottomAnchor), view.leadingAnchor.constraint(equalTo: leadingAnchor),
                                         view.trailingAnchor.constraint(equalTo: trailingAnchor), view.bottomAnchor.constraint(equalTo: bottomAnchor)])
        }
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    private func rebuild() {
        header.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 4
        for (spec, view) in tabs {
            view.isHidden = spec.id != selected
            let on = spec.id == selected
            let button = PanelTabButton(title: spec.title, selected: on, palette: palette) { [weak self] in
                self?.selected = spec.id; self?.rebuild(); self?.onSelect(spec.id)
            }
            let w = button.intrinsicContentSize.width
            button.frame = NSRect(x: x, y: 0, width: w, height: 24)
            header.addSubview(button)
            x += w + 2
        }
    }
}

private final class PanelTabButton: NSView {
    let title: String, isSelected: Bool, palette: PanelPalette, action: () -> Void
    init(title: String, selected: Bool, palette: PanelPalette, action: @escaping () -> Void) {
        self.title = title; isSelected = selected; self.palette = palette; self.action = action
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }
    private var attrs: [NSAttributedString.Key: Any] { [.font: SkinFont.interface(12), .foregroundColor: isSelected ? palette.text : palette.dim] }
    override var intrinsicContentSize: NSSize { NSSize(width: ((title as NSString).size(withAttributes: attrs).width + 20).rounded(.up), height: 24) }
    override func mouseDown(with event: NSEvent) { action() }
    override func draw(_ dirtyRect: NSRect) {
        if isSelected { Crisp.fill(NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 2), palette.accent) }
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: 10, y: ((bounds.height - size.height) / 2).rounded()), withAttributes: attrs)
    }
}

/// Icons a plugin may name: `folder`, `file`, or any SF Symbol name; a path inside the plugin folder is a picture.
func panelIcon(_ name: String?, folder: URL?) -> NSImage? {
    guard let name, !name.isEmpty else { return nil }
    if PanelIconName.isFilePath(name) {
        guard let folder, PluginManifest.isSafeRelativePath(name) else { return nil }
        return NSImage(contentsOf: folder.appendingPathComponent(name))
    }
    let symbol = ["folder": "folder", "file": "doc.text", "doc": "doc.text"][name] ?? name
    return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
}

/// A template icon painted in `color`, so symbols are readable on any theme.
func tinted(_ icon: NSImage, _ color: NSColor) -> NSImage {
    guard icon.isTemplate else { return icon }
    let out = icon.copy() as? NSImage ?? icon
    out.lockFocus()
    color.set()
    NSRect(origin: .zero, size: out.size).fill(using: .sourceAtop)
    out.unlockFocus()
    out.isTemplate = false
    return out
}

class PanelRowsView: NSView {
    var palette: PanelPalette
    var folder: URL?
    var selected: String? { didSet { needsDisplay = true } }
    var onSelect: ((String) -> Void)?
    var onActivate: ((String) -> Void)?
    var onContext: ((String) -> Void)?
    var rowHeight: CGFloat { 22 }
    private var hoverRow: Int?

    init(palette: PanelPalette, folder: URL?) {
        self.palette = palette; self.folder = folder
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .inVisibleRect, .activeAlways], owner: self))
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    var rowCount: Int { 0 }
    func id(at row: Int) -> String { "" }
    func drawRow(_ row: Int, in rect: NSRect, selected: Bool, hovered: Bool) {}
    func clicked(row: Int, at x: CGFloat, double: Bool) { select(row, double: double) }

    func select(_ row: Int, double: Bool) {
        let rowID = id(at: row)
        selected = rowID
        onSelect?(rowID)
        if double { onActivate?(rowID) }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: CGFloat(rowCount) * rowHeight) }

    override func draw(_ dirtyRect: NSRect) {
        let first = max(0, Int(dirtyRect.minY / rowHeight)), last = min(rowCount - 1, Int(dirtyRect.maxY / rowHeight))
        guard first <= last else { return }
        for row in first...last {
            let rect = NSRect(x: 0, y: CGFloat(row) * rowHeight, width: bounds.width, height: rowHeight)
            let isSel = id(at: row) == selected
            if isSel { Crisp.fill(rect, palette.selection) } else if row == hoverRow { Crisp.fill(rect, palette.hover) }
            drawRow(row, in: rect, selected: isSel, hovered: row == hoverRow)
        }
    }

    private func row(for event: NSEvent) -> Int? {
        let p = convert(event.locationInWindow, from: nil)
        let r = Int(p.y / rowHeight)
        return p.y >= 0 && r < rowCount ? r : nil
    }

    override func mouseMoved(with event: NSEvent) {
        let r = row(for: event)
        if r != hoverRow { hoverRow = r; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hoverRow = nil; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        guard let r = row(for: event) else { return }
        clicked(row: r, at: convert(event.locationInWindow, from: nil).x, double: event.clickCount >= 2)
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let r = row(for: event) else { return }
        selected = id(at: r)
        onContext?(id(at: r))
    }

    func drawText(_ text: String, x: CGFloat, in rect: NSRect, color: NSColor, font: NSFont, maxX: CGFloat? = nil) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attrs)
        let limit = (maxX ?? rect.maxX - 6) - x
        guard limit > 8 else { return x }
        let box = NSRect(x: x, y: rect.minY + ((rect.height - size.height) / 2).rounded(), width: min(size.width, limit), height: size.height)
        (text as NSString).draw(with: box, options: [.truncatesLastVisibleLine, .usesLineFragmentOrigin], attributes: attrs)
        return x + box.width
    }
}

final class PanelListView: PanelRowsView {
    private let rows: [RowSpec]
    init(rows: [RowSpec], palette: PanelPalette, folder: URL?) { self.rows = rows; super.init(palette: palette, folder: folder) }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var rowCount: Int { rows.count }
    override func id(at row: Int) -> String { rows[row].id }
    override func drawRow(_ row: Int, in rect: NSRect, selected: Bool, hovered: Bool) {
        let spec = rows[row]
        let text = selected ? palette.selectionText : palette.text, dim = selected ? palette.selectionText : palette.dim
        var x: CGFloat = 8
        if let icon = panelIcon(spec.icon, folder: folder) {
            tinted(icon, dim).draw(in: NSRect(x: x, y: rect.minY + (rect.height - 14) / 2, width: 14, height: 14))
            x += 20
        }
        var right = rect.maxX - 6
        if let badge = spec.badge {
            let w = (badge as NSString).size(withAttributes: [.font: SkinFont.interface(11)]).width
            _ = drawText(badge, x: right - w, in: rect, color: dim, font: SkinFont.interface(11))
            right -= w + 8
        }
        var end = drawText(spec.title, x: x, in: rect, color: text, font: SkinFont.interface(12), maxX: right)
        if let sub = spec.subtitle { end = drawText(sub, x: end + 8, in: rect, color: dim, font: SkinFont.interface(11), maxX: right); _ = end }
    }
}

final class PanelTreeView: PanelRowsView {
    private let nodes: [TreeNode]
    var expanded: Set<String> = [] { didSet { flatten() } }
    var onToggle: ((String, Bool) -> Void)?
    private var flat: [(node: TreeNode, level: Int)] = []

    init(nodes: [TreeNode], palette: PanelPalette, folder: URL?) { self.nodes = nodes; super.init(palette: palette, folder: folder); flatten() }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func flatten() {
        func walk(_ list: [TreeNode], _ level: Int) -> [(TreeNode, Int)] {
            list.flatMap { n -> [(TreeNode, Int)] in [(n, level)] + (expanded.contains(n.id) ? walk(n.children, level + 1) : []) }
        }
        flat = walk(nodes, 0).map { (node: $0.0, level: $0.1) }
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override var rowCount: Int { flat.count }
    override func id(at row: Int) -> String { flat[row].node.id }
    private func hasKids(_ n: TreeNode) -> Bool { !n.children.isEmpty || n.expandable }

    override func clicked(row: Int, at x: CGFloat, double: Bool) {
        let (node, level) = flat[row]
        let triangleX = 6 + CGFloat(level) * 14
        if hasKids(node), x >= triangleX - 2, x <= triangleX + 12 {
            let open = !expanded.contains(node.id)
            if open { expanded.insert(node.id) } else { expanded.remove(node.id) }
            onToggle?(node.id, open)
            return
        }
        if double, hasKids(node) {
            let open = !expanded.contains(node.id)
            if open { expanded.insert(node.id) } else { expanded.remove(node.id) }
            onToggle?(node.id, open)
        }
        select(row, double: double && !hasKids(node))
    }

    override func drawRow(_ row: Int, in rect: NSRect, selected: Bool, hovered: Bool) {
        let (node, level) = flat[row]
        let text = selected ? palette.selectionText : palette.text
        var x = 6 + CGFloat(level) * 14
        if hasKids(node) {
            Crisp.triangle(cx: x + 4, cy: rect.midY, direction: expanded.contains(node.id) ? .down : .right, depth: 3, selected ? palette.selectionText : palette.dim)
        }
        x += 14
        if let icon = panelIcon(node.icon ?? (hasKids(node) ? "folder" : nil), folder: folder) {
            tinted(icon, selected ? palette.selectionText : palette.dim).draw(in: NSRect(x: x, y: rect.minY + (rect.height - 14) / 2, width: 14, height: 14))
            x += 20
        }
        _ = drawText(node.title, x: x, in: rect, color: text, font: SkinFont.interface(12))
    }
}
