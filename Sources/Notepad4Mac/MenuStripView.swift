import AppKit
import NotepadCore

/// The in-window "File Edit Format View Help" strip. Opens custom dropdowns; the editor keeps focus.
final class MenuStripView: ThemedView {
    weak var controller: NotepadWindowController?

    /// Under a skin with the status bar hidden, the file name is shown at the right end of the strip.
    var documentLabel: String? { didSet { needsDisplay = true } }
    private var menus = MenuModel.appMenus()
    private var hoverIndex: Int?
    private var openIndex: Int?
    private var openedByHover = false
    private var panel: DropdownPanel?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []   // while a menu is open
    private var pluginsObserver: NSObjectProtocol?

    private static var font: NSFont { SkinFont.interface() }
    private static let hPad: CGFloat = 8
    private static let leading: CGFloat = 4

    init() {
        super.init(background: { $0.menuStrip })
        // Plugins can add and remove menus.
        pluginsObserver = NotificationCenter.default.addObserver(forName: .pluginsDidChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.closeMenu()
            self.hoverIndex = nil
            self.menus = MenuModel.appMenus()
            self.needsDisplay = true
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: geometry and drawing

    private func cellRect(_ i: Int) -> NSRect {
        var x = Self.leading
        for j in 0..<i { x += textWidth(j) + 2 * Self.hPad }
        return NSRect(x: x, y: 1, width: textWidth(i) + 2 * Self.hPad, height: bounds.height - 2)
    }

    private func textWidth(_ i: Int) -> CGFloat {
        (menus[i].title as NSString).size(withAttributes: [.font: Self.font]).width
    }

    override func draw(_ dirtyRect: NSRect) {
        SkinFont.render { drawContents(dirtyRect) }
    }

    private func drawContents(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let tile = SkinStore.shared.art?.menuTile { Crisp.tile(tile, in: bounds, axis: .horizontal) }   // optional skin backdrop
        let t = theme
        for i in menus.indices {
            let r = cellRect(i)
            if i == openIndex || i == hoverIndex { Crisp.fill(r, t.hover.nsColor) }
            let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: t.menuText.nsColor]
            let size = (menus[i].title as NSString).size(withAttributes: attrs)
            (menus[i].title as NSString).draw(at: NSPoint(x: r.minX + Self.hPad, y: r.minY + (r.height - size.height) / 2), withAttributes: attrs)
        }
        if let label = documentLabel, !label.isEmpty {
            let start = cellRect(menus.count - 1).maxX + 12
            let p = NSMutableParagraphStyle()
            p.lineBreakMode = .byTruncatingHead   // keep the end of a long file name (and its extension)
            p.alignment = .right
            let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: t.menuText.nsColor, .paragraphStyle: p]
            let size = (label as NSString).size(withAttributes: attrs)
            if bounds.width - 8 - start > 40 {
                (label as NSString).draw(in: NSRect(x: start, y: (bounds.height - size.height) / 2, width: bounds.width - 8 - start, height: size.height), withAttributes: attrs)
            }
        }
    }

    // MARK: mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func index(at p: NSPoint) -> Int? { menus.indices.first { cellRect($0).contains(p) } }

    override func mouseMoved(with event: NSEvent) {
        let i = index(at: convert(event.locationInWindow, from: nil))
        if i != hoverIndex { hoverIndex = i; needsDisplay = true }
        if let i, openIndex != nil, i != openIndex { open(i); openedByHover = true }   // sliding across the strip switches menus
    }

    override func mouseExited(with event: NSEvent) { hoverIndex = nil; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        guard let i = index(at: convert(event.locationInWindow, from: nil)) else { return }
        if openIndex == i {
            if openedByHover { openedByHover = false } else { closeMenu() }   // first click on a hover-opened menu keeps it
        } else {
            open(i); openedByHover = false
        }
    }

    // MARK: opening and closing

    /// Dev hook (DebugHooks): the currently open dropdown, if any.
    var openPanelForDebug: DropdownPanel? { panel }
    func openForDebug(_ i: Int) { open(i) }

    private func open(_ i: Int) {
        closeMenu()
        guard let controller, let window else { return }
        let context = MenuContext(
            isChecked: { ActionRouter.shared.isChecked($0, in: controller) },
            isEnabled: { ActionRouter.shared.isEnabled($0, in: controller) },
            activate: { [weak self] action in
                self?.closeMenu()
                DispatchQueue.main.async { ActionRouter.shared.perform(action, in: controller) }
            },
            isSkinSelected: { SkinStore.shared.selectedName == $0 },
            selectSkin: { [weak self] name in
                self?.closeMenu(keepingSkinPreview: true)
                DispatchQueue.main.async { ActionRouter.shared.selectSkin(name) }
            },
            previewSkin: { name in if let name { SkinStore.shared.preview(name: name) } else { SkinStore.shared.endPreview() } },
            isThemeSelected: { PluginManager.shared.isThemeSelected($0) },
            selectTheme: { [weak self] id in
                self?.closeMenu()
                DispatchQueue.main.async { PluginManager.shared.selectTheme(id) }
            },
            openRecent: { [weak self] path in
                self?.closeMenu()
                DispatchQueue.main.async { ActionRouter.shared.openRecent(path: path) }
            },
            runCommand: { [weak self] id in
                self?.closeMenu()
                DispatchQueue.main.async { ActionRouter.shared.runPluginCommand(id) }
            })
        // Rebuilt on every open so View > Skins and File > Open Recent list what exists right now.
        let entries = MenuModel.appMenus(listing: true)[i].entries
        let p = DropdownPanel(entries: entries, context: context)
        let cell = window.convertToScreen(convert(cellRect(i), to: nil))
        p.show(topLeft: NSPoint(x: cell.minX, y: cell.minY))
        panel = p
        openIndex = i
        installMonitors()
        needsDisplay = true
    }

    func closeMenu(keepingSkinPreview: Bool = false) {
        if !keepingSkinPreview { SkinStore.shared.endPreview() }   // leaving the menu without a click undoes a hover preview
        panel?.closeAll()
        panel = nil
        openIndex = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        needsDisplay = true
    }

    private func installMonitors() {
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, self.panel != nil else { return event }
            #if DEVKIT
            if Inspect.shared.isOn { return event }   // an inspected menu stays open
            #endif
            if event.window is DropdownPanel { return event }
            if event.window === self.window, self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { return event }
            self.closeMenu()
            return nil   // a click that dismisses a menu does nothing else
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let top = self.panel?.deepest, let open = self.openIndex else { return event }
            #if DEVKIT
            if event.window !== self.window { return event }   // typing in the tools window while an inspected menu is open
            #endif
            switch event.keyCode {
            case 53: self.closeMenu()                                   // esc
            case 125: top.moveSelection(by: 1)                          // down
            case 126: top.moveSelection(by: -1)                         // up
            case 36, 76: top.activateSelection()                        // return, enter
            case 123:                                                   // left
                if top !== self.panel { self.panel?.closeChild() } else { self.open((open + self.menus.count - 1) % self.menus.count) }
            case 124:                                                   // right
                if top.selectedRowIsSubmenu { top.openSelectedSubmenu() } else if top === self.panel { self.open((open + 1) % self.menus.count) }
            default: return event
            }
            return nil
        } as Any)
        let nc = NotificationCenter.default
        let close: (Notification) -> Void = { [weak self] _ in self?.closeMenu() }
        let leave: (Notification) -> Void = { note in
            #if DEVKIT
            if Inspect.shared.isOn { return }
            #endif
            close(note)
        }
        observers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: leave))
        observers.append(nc.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main, using: leave))
        observers.append(nc.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main, using: close))
        observers.append(nc.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main, using: close))
    }
}

#if DEVKIT
extension MenuStripView: PartReporting {
    var previewParts: [PreviewPart] { [PreviewPart(id: .menuStrip, rect: bounds)] + menus.indices.map { PreviewPart(id: .menuItem, rect: cellRect($0)) } }
}
#endif
