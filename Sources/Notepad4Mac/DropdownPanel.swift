import AppKit
import NotepadCore

struct MenuContext {
    let isChecked: (AppAction) -> Bool
    let isEnabled: (AppAction) -> Bool
    let activate: (AppAction) -> Void
    let isSkinSelected: (String) -> Bool
    let selectSkin: (String) -> Void
    /// Hovering a skin row previews it; nil ends the preview.
    let previewSkin: (String?) -> Void
    let isThemeSelected: (String?) -> Bool
    let selectTheme: (String) -> Void
    let openRecent: (String) -> Void
    /// Runs a plugin's command by id.
    let runCommand: (String) -> Void
}

/// A Windows-style dropdown: borderless, non-activating (the editor keeps keyboard focus), themed.
final class DropdownPanel: NSPanel {
    private let menuView: DropdownContentView
    private(set) var child: DropdownPanel?
    private let context: MenuContext

    init(entries: [MenuEntry], context: MenuContext) {
        self.context = context
        menuView = DropdownContentView(entries: entries, context: context)
        super.init(contentRect: NSRect(origin: .zero, size: menuView.menuSize), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false   // flat and hard-edged: the 1 pt border alone defines the menu
        animationBehavior = .none
        level = .popUpMenu
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        contentView = menuView
        menuView.panel = self
    }

    #if DEVKIT
    override func sendEvent(_ event: NSEvent) { if !Inspect.shared.handles(event, in: self) { super.sendEvent(event) } }
    #endif

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Shows the panel with its top-left corner at `topLeft` (screen coordinates), kept on screen.
    func show(topLeft: NSPoint) {
        var origin = NSPoint(x: topLeft.x, y: topLeft.y - frame.height)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(topLeft) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(origin.x, visible.maxX - frame.width)
            origin.y = max(origin.y, visible.minY)
        }
        setFrameOrigin(origin)
        orderFront(nil)
    }

    var deepest: DropdownPanel { child?.deepest ?? self }

    func openSubmenu(_ entries: [MenuEntry], besideRowAt rowRect: NSRect) {
        closeChild()
        let panel = DropdownPanel(entries: entries, context: context)
        let rowOnScreen = convertToScreen(menuView.convert(rowRect, to: nil))
        panel.show(topLeft: NSPoint(x: frame.maxX - 2, y: rowOnScreen.maxY + 1))
        child = panel
    }

    func closeChild() { child?.closeAll(); child = nil }

    func closeAll() { closeChild(); orderOut(nil) }

    func moveSelection(by delta: Int) { menuView.moveSelection(by: delta) }
    func activateSelection() { menuView.activateSelection() }
    var selectedRowIsSubmenu: Bool { menuView.selectedRowIsSubmenu }
    func openSelectedSubmenu() { menuView.openSelectedSubmenu() }
}

private final class DropdownContentView: ThemedView {
    private struct Row {
        let entry: MenuEntry
        let rect: NSRect
    }

    weak var panel: DropdownPanel?
    private let context: MenuContext
    private var rows: [Row] = []
    private var selected: Int?
    private(set) var menuSize: NSSize = .zero

    private static var font: NSFont { SkinFont.interface() }
    private static let itemHeight: CGFloat = 24
    private static let separatorHeight: CGFloat = 9
    private static let leftPad: CGFloat = 30
    private static let rightPad: CGFloat = 24

    init(entries: [MenuEntry], context: MenuContext) {
        self.context = context
        super.init(background: { $0.menuStrip })
        translatesAutoresizingMaskIntoConstraints = true
        layoutRows(entries)
        frame = NSRect(origin: .zero, size: menuSize)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func layoutRows(_ entries: [MenuEntry]) {
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font]
        var maxTitle: CGFloat = 0, maxShortcut: CGFloat = 0
        for e in entries {
            switch e {
            case let .item(title, _, shortcut, _):
                maxTitle = max(maxTitle, (title as NSString).size(withAttributes: attrs).width)
                if let s = shortcut { maxShortcut = max(maxShortcut, (s.displayText as NSString).size(withAttributes: attrs).width) }
            case let .submenu(title, _): maxTitle = max(maxTitle, (title as NSString).size(withAttributes: attrs).width + 10)
            case let .command(_, title, shortcut):
                maxTitle = max(maxTitle, (title as NSString).size(withAttributes: attrs).width)
                if let s = shortcut { maxShortcut = max(maxShortcut, (s.displayText as NSString).size(withAttributes: attrs).width) }
            case let .skin(_, title), let .recent(_, title), let .theme(_, title): maxTitle = max(maxTitle, (title as NSString).size(withAttributes: attrs).width)
            case .separator: break
            }
        }
        let width = max(190, Self.leftPad + maxTitle + (maxShortcut > 0 ? 36 + maxShortcut : 0) + Self.rightPad)
        var y: CGFloat = 3
        for e in entries {
            let h: CGFloat
            if case .separator = e { h = Self.separatorHeight } else { h = Self.itemHeight }
            rows.append(Row(entry: e, rect: NSRect(x: 0, y: y, width: width, height: h)))
            y += h
        }
        menuSize = NSSize(width: width, height: y + 3)
    }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let t = theme
        for (i, row) in rows.enumerated() {
            let r = row.rect
            switch row.entry {
            case .separator:
                Crisp.fill(NSRect(x: 30, y: r.midY.rounded(), width: r.width - 36, height: 1), t.border.nsColor)
            case let .item(title, action, shortcut, checkable):
                let enabled = context.isEnabled(action)
                if i == selected && enabled { Crisp.fill(NSRect(x: 2, y: r.minY, width: r.width - 4, height: r.height), t.hover.nsColor) }
                draw(text: title, at: NSPoint(x: Self.leftPad, y: r.minY), enabled: enabled, theme: t, alignRight: nil, height: r.height)
                if let s = shortcut {
                    draw(text: s.displayText, at: NSPoint(x: r.width - Self.rightPad, y: r.minY), enabled: enabled, theme: t, alignRight: true, height: r.height)
                }
                if checkable && context.isChecked(action) { drawCheck(in: r, color: t.menuText.nsColor.withAlphaComponent(enabled ? 1 : 0.4)) }
            case let .command(_, title, shortcut):
                if i == selected { Crisp.fill(NSRect(x: 2, y: r.minY, width: r.width - 4, height: r.height), t.hover.nsColor) }
                draw(text: title, at: NSPoint(x: Self.leftPad, y: r.minY), enabled: true, theme: t, alignRight: nil, height: r.height)
                if let s = shortcut { draw(text: s.displayText, at: NSPoint(x: r.width - Self.rightPad, y: r.minY), enabled: true, theme: t, alignRight: true, height: r.height) }
            case let .skin(name, title):
                if i == selected { Crisp.fill(NSRect(x: 2, y: r.minY, width: r.width - 4, height: r.height), t.hover.nsColor) }
                draw(text: title, at: NSPoint(x: Self.leftPad, y: r.minY), enabled: true, theme: t, alignRight: nil, height: r.height)
                if context.isSkinSelected(name) { drawCheck(in: r, color: t.menuText.nsColor) }
            case let .theme(id, title):
                if i == selected { Crisp.fill(NSRect(x: 2, y: r.minY, width: r.width - 4, height: r.height), t.hover.nsColor) }
                draw(text: title, at: NSPoint(x: Self.leftPad, y: r.minY), enabled: true, theme: t, alignRight: nil, height: r.height)
                if context.isThemeSelected(id) { drawCheck(in: r, color: t.menuText.nsColor) }
            case let .recent(_, title):
                if i == selected { Crisp.fill(NSRect(x: 2, y: r.minY, width: r.width - 4, height: r.height), t.hover.nsColor) }
                draw(text: title, at: NSPoint(x: Self.leftPad, y: r.minY), enabled: true, theme: t, alignRight: nil, height: r.height)
            case let .submenu(title, _):
                if i == selected { Crisp.fill(NSRect(x: 2, y: r.minY, width: r.width - 4, height: r.height), t.hover.nsColor) }
                draw(text: title, at: NSPoint(x: Self.leftPad, y: r.minY), enabled: true, theme: t, alignRight: nil, height: r.height)
                Crisp.triangle(cx: r.width - 12, cy: r.midY, direction: .right, depth: 4, t.menuText.nsColor)
            }
        }
        Crisp.outline(bounds, t.border.nsColor)
    }

    private func drawCheck(in r: NSRect, color c: NSColor) {
        let cy = (r.midY + 2).rounded()
        Crisp.diagonal(x: 9, y: cy - 2, dx: 1, dy: 1, steps: 2, c)        // short stroke down-right
        Crisp.diagonal(x: 11, y: cy, dx: 1, dy: -1, steps: 5, c)          // long stroke up-right
    }

    private func draw(text: String, at p: NSPoint, enabled: Bool, theme t: Theme, alignRight: Bool?, height: CGFloat) {
        let color = t.menuText.nsColor.withAlphaComponent(enabled ? 1 : 0.4)
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attrs)
        let x = alignRight == true ? p.x - size.width : p.x
        (text as NSString).draw(at: NSPoint(x: x, y: p.y + (height - size.height) / 2), withAttributes: attrs)
    }

    // MARK: selection and mouse

    private func isSelectable(_ i: Int) -> Bool {
        switch rows[i].entry {
        case .separator: return false
        case let .item(_, action, _, _): return context.isEnabled(action)
        case .submenu, .skin, .recent, .command, .theme: return true
        }
    }

    func moveSelection(by delta: Int) {
        guard !rows.isEmpty else { return }
        var i = selected ?? (delta > 0 ? -1 : rows.count)
        for _ in rows.indices {
            i = (i + delta + rows.count) % rows.count
            if isSelectable(i) { select(i); return }
        }
    }

    private func select(_ i: Int?) {
        guard i != selected else { return }
        selected = i
        if let i, case let .skin(name, _) = rows[i].entry { context.previewSkin(name) } else { context.previewSkin(nil) }
        panel?.closeChild()
        if let i, case let .submenu(_, entries) = rows[i].entry { panel?.openSubmenu(entries, besideRowAt: rows[i].rect) }
        needsDisplay = true
    }

    var selectedRowIsSubmenu: Bool {
        guard let s = selected, case .submenu = rows[s].entry else { return false }
        return true
    }

    func openSelectedSubmenu() {
        guard let s = selected, case let .submenu(_, entries) = rows[s].entry else { return }
        panel?.openSubmenu(entries, besideRowAt: rows[s].rect)
        panel?.child?.moveSelection(by: 1)
    }

    func activateSelection() {
        guard let s = selected else { return }
        switch rows[s].entry {
        case let .item(_, action, _, _): if context.isEnabled(action) { context.activate(action) }
        case .submenu: openSelectedSubmenu()
        case let .skin(name, _): context.selectSkin(name)
        case let .theme(id, _): context.selectTheme(id)
        case let .recent(path, _): context.openRecent(path)
        case let .command(id, _, _): context.runCommand(id)
        case .separator: break
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private func row(at p: NSPoint) -> Int? {
        let i = rows.firstIndex { $0.rect.contains(p) }
        return i.flatMap { isSelectable($0) ? $0 : nil }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { select(row(at: convert(event.locationInWindow, from: nil))) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let i = row(at: p) else { return }
        selected = i
        activateSelection()
    }
}

#if DEVKIT
extension DropdownContentView: PartReporting {
    var previewParts: [PreviewPart] { [PreviewPart(id: .dropdown, rect: bounds)] }
}
#endif
