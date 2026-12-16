import AppKit
import NotepadCore

protocol TabStripDelegate: AnyObject {
    func tabStrip(_ strip: TabStripView, didSelect id: UUID)
    func tabStrip(_ strip: TabStripView, didRequestClose id: UUID)
    func tabStripDidRequestNewTab(_ strip: TabStripView)
    func tabStrip(_ strip: TabStripView, didMove id: UUID, toIndex: Int)
}

/// Windows 11 Notepad-style tabs drawn flat and square in the title bar. Empty space passes mouse events up
/// to the title bar so it still drags and double-click zooms the window.
final class TabStripView: ThemedView {
    weak var delegate: TabStripDelegate?

    private var tabs: [TabItem] = []
    private var selectedID: UUID?
    private var scrollOffset: CGFloat = 0
    private var hoverIndex: Int?
    private var hoverClose = false
    private var hoverPlus = false

    private enum Hit { case close(Int), tab(Int), plus, empty }
    private var pressedClose: UUID?
    private var pressedPlus = false
    private var dragID: UUID?
    private var dragStartX: CGFloat = 0
    private var isDragging = false

    private static let plusWidth: CGFloat = 32
    private static let maxTabWidth: CGFloat = 200
    private static let minTabWidth: CGFloat = 72
    private static let topInset: CGFloat = 4
    private static let font = NSFont.systemFont(ofSize: 12)

    init() {
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: model

    func reload(tabs: [TabItem], selectedID: UUID) {
        self.tabs = tabs
        self.selectedID = selectedID
        clampScroll()
        revealSelected()
        refreshHoverFromMouse()
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        clampScroll()
        revealSelected()
    }

    // MARK: geometry

    private var viewportWidth: CGFloat { max(0, bounds.width - Self.plusWidth) }

    private var tabWidth: CGFloat {
        guard !tabs.isEmpty else { return Self.maxTabWidth }
        return min(Self.maxTabWidth, max(Self.minTabWidth, viewportWidth / CGFloat(tabs.count)))
    }

    private var maxScroll: CGFloat { max(0, tabWidth * CGFloat(tabs.count) - viewportWidth) }

    private func clampScroll() { scrollOffset = min(max(0, scrollOffset), maxScroll) }

    private func revealSelected() {
        guard let id = selectedID, let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        let left = CGFloat(i) * tabWidth, right = left + tabWidth
        if left < scrollOffset { scrollOffset = left }
        else if right > scrollOffset + viewportWidth { scrollOffset = right - viewportWidth }
        clampScroll()
    }

    private func tabRect(_ i: Int) -> NSRect {
        NSRect(x: CGFloat(i) * tabWidth - scrollOffset, y: Self.topInset, width: tabWidth, height: bounds.height - Self.topInset)
    }

    private func closeRect(_ i: Int) -> NSRect {
        let r = tabRect(i)
        return NSRect(x: r.maxX - 26, y: r.minY + (r.height - 18) / 2, width: 18, height: 18)
    }

    private var plusRect: NSRect {
        let x = min(tabWidth * CGFloat(tabs.count) - scrollOffset, viewportWidth)
        return NSRect(x: x, y: Self.topInset, width: Self.plusWidth, height: bounds.height - Self.topInset)
    }

    private func hit(at p: NSPoint) -> Hit {
        if plusRect.contains(p) { return .plus }
        guard p.x < viewportWidth else { return .empty }
        for i in tabs.indices where tabRect(i).contains(p) {
            return closeRect(i).contains(p) ? .close(i) : .tab(i)
        }
        return .empty
    }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        let t = theme
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 0, y: 0, width: viewportWidth, height: bounds.height).clip()
        for i in tabs.indices { drawTab(i, t) }
        NSGraphicsContext.restoreGraphicsState()
        drawPlus(t)
    }

    private func drawTab(_ i: Int, _ t: Theme) {
        let tab = tabs[i]
        let r = tabRect(i)
        let selected = tab.id == selectedID
        let hovered = hoverIndex == i
        if selected {
            t.activeTab.nsColor.setFill(); r.fill()
        } else if hovered {
            t.hover.nsColor.setFill(); r.fill()
        }
        if !selected, i + 1 < tabs.count, tabs[i + 1].id != selectedID {
            t.border.nsColor.setFill()
            NSRect(x: r.maxX - 1, y: r.minY + 7, width: 1, height: r.height - 14).fill()
        }

        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: t.menuText.nsColor, .paragraphStyle: style]
        let textHeight = (tab.title as NSString).size(withAttributes: attrs).height
        (tab.title as NSString).draw(in: NSRect(x: r.minX + 10, y: r.minY + (r.height - textHeight) / 2,
                                                width: r.width - 10 - 32, height: textHeight), withAttributes: attrs)

        let c = closeRect(i)
        if hovered || (selected && !tab.isDirty) {
            if hovered && hoverClose {
                t.hover.nsColor.blended(withFraction: 0.5, of: t.border.nsColor)?.setFill()
                NSBezierPath(roundedRect: c, xRadius: 3, yRadius: 3).fill()
            }
            t.captionGlyph.nsColor.setStroke()
            let x = NSBezierPath()
            x.lineWidth = 1
            x.move(to: NSPoint(x: c.midX - 4, y: c.midY - 4)); x.line(to: NSPoint(x: c.midX + 4, y: c.midY + 4))
            x.move(to: NSPoint(x: c.midX + 4, y: c.midY - 4)); x.line(to: NSPoint(x: c.midX - 4, y: c.midY + 4))
            x.stroke()
        } else if tab.isDirty {
            t.captionGlyph.nsColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.midX - 3, y: c.midY - 3, width: 6, height: 6)).fill()
        }
    }

    private func drawPlus(_ t: Theme) {
        let r = plusRect
        if hoverPlus {
            t.hover.nsColor.setFill()
            NSBezierPath(roundedRect: r.insetBy(dx: 4, dy: 5), xRadius: 3, yRadius: 3).fill()
        }
        t.captionGlyph.nsColor.setStroke()
        let p = NSBezierPath()
        p.lineWidth = 1
        p.move(to: NSPoint(x: r.midX - 5, y: r.midY)); p.line(to: NSPoint(x: r.midX + 5, y: r.midY))
        p.move(to: NSPoint(x: r.midX, y: r.midY - 5)); p.line(to: NSPoint(x: r.midX, y: r.midY + 5))
        p.stroke()
    }

    // MARK: mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func point(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    private func refreshHoverFromMouse() {
        guard let window else { return }
        updateHover(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private func updateHover(at p: NSPoint) {
        var index: Int?, close = false, plus = false
        if bounds.contains(p) {
            switch hit(at: p) {
            case let .close(i): index = i; close = true
            case let .tab(i): index = i
            case .plus: plus = true
            case .empty: break
            }
        }
        if index != hoverIndex || close != hoverClose || plus != hoverPlus {
            hoverIndex = index; hoverClose = close; hoverPlus = plus
            needsDisplay = true
        }
    }

    override func mouseMoved(with event: NSEvent) { updateHover(at: point(event)) }
    override func mouseExited(with event: NSEvent) { hoverIndex = nil; hoverClose = false; hoverPlus = false; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        let p = point(event)
        updateHover(at: p)
        switch hit(at: p) {
        case let .close(i):
            pressedClose = tabs[i].id
        case let .tab(i):
            let id = tabs[i].id
            delegate?.tabStrip(self, didSelect: id)
            dragID = id
            dragStartX = p.x
            isDragging = false
        case .plus:
            pressedPlus = true
        case .empty:
            super.mouseDown(with: event)   // title bar: drag the window, double-click zooms
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let id = dragID else { return }
        let p = point(event)
        if !isDragging && abs(p.x - dragStartX) < 4 { return }
        isDragging = true
        guard let current = tabs.firstIndex(where: { $0.id == id }) else { return }
        let target = min(max(0, Int((p.x + scrollOffset) / tabWidth)), tabs.count - 1)
        if target != current { delegate?.tabStrip(self, didMove: id, toIndex: target) }
    }

    override func mouseUp(with event: NSEvent) {
        let p = point(event)
        if let id = pressedClose, case let .close(i) = hit(at: p), tabs[i].id == id {
            delegate?.tabStrip(self, didRequestClose: id)
        }
        if pressedPlus, plusRect.contains(p) { delegate?.tabStripDidRequestNewTab(self) }
        pressedClose = nil; pressedPlus = false; dragID = nil; isDragging = false
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return }
        switch hit(at: point(event)) {
        case let .close(i), let .tab(i): delegate?.tabStrip(self, didRequestClose: tabs[i].id)
        default: break
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard maxScroll > 0 else { return }
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        scrollOffset = min(max(0, scrollOffset - delta), maxScroll)
        needsDisplay = true
    }
}
