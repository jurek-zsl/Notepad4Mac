import AppKit
import NotepadCore

/// The row of document tabs above the editor in a window whose plugin turned tabs on. Flat and square like the rest of the app:
/// the selected tab is drawn in the page colour so it joins the editor below it.
final class TabStripView: NSView {
    static let height: CGFloat = 28
    private static let minTabWidth: CGFloat = 64, maxTabWidth: CGFloat = 200, newButtonWidth: CGFloat = 28, closeSize: CGFloat = 14

    var onSelect: ((UUID) -> Void)?
    var onClose: ((UUID) -> Void)?
    var onNew: (() -> Void)?

    private(set) var tabs: [TabItem] = []
    private(set) var selectedID: UUID?
    private var hovered: Int?
    override var isFlipped: Bool { true }

    func set(tabs: [TabItem], selected: UUID) {
        self.tabs = tabs
        selectedID = selected
        needsDisplay = true
        setAccessibilityLabel("Open documents")
    }

    // MARK: geometry

    private var tabWidth: CGFloat {
        guard !tabs.isEmpty else { return Self.maxTabWidth }
        return min(Self.maxTabWidth, max(Self.minTabWidth, ((bounds.width - Self.newButtonWidth) / CGFloat(tabs.count)).rounded(.down)))
    }

    /// Tabs are cut off on the left when they do not fit, so the selected one is always in view.
    private var scrollOffset: CGFloat {
        let total = tabWidth * CGFloat(tabs.count), room = bounds.width - Self.newButtonWidth
        guard total > room, let selected = tabs.firstIndex(where: { $0.id == selectedID }) else { return 0 }
        let selectedEnd = tabWidth * CGFloat(selected + 1)
        return min(max(0, selectedEnd - room), total - room)
    }

    private func rect(of index: Int) -> NSRect { NSRect(x: tabWidth * CGFloat(index) - scrollOffset, y: 0, width: tabWidth, height: bounds.height) }
    private func closeRect(of index: Int) -> NSRect {
        let r = rect(of: index)
        return NSRect(x: r.maxX - Self.closeSize - 8, y: ((r.height - Self.closeSize) / 2).rounded(), width: Self.closeSize, height: Self.closeSize)
    }
    private var newRect: NSRect { NSRect(x: min(tabWidth * CGFloat(tabs.count) - scrollOffset, bounds.width - Self.newButtonWidth), y: 0, width: Self.newButtonWidth, height: bounds.height) }

    private func index(at point: NSPoint) -> Int? { tabs.indices.first { rect(of: $0).contains(point) } }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        let t = AppearanceManager.shared.theme, x = AppearanceManager.shared.extras
        let bar = x.tabInactive ?? x.sideBar ?? t.menuStrip
        func readable(_ candidate: RGB, on bg: RGB) -> RGB {
            for c in [candidate, t.pageText, t.menuText] where c.contrastRatio(with: bg) >= 3 { return c }
            return bg.contrastRatio(with: RGB(hex: 0xFFFFFF)) > bg.contrastRatio(with: RGB(hex: 0x000000)) ? RGB(hex: 0xFFFFFF) : RGB(hex: 0x000000)
        }
        bar.nsColor.setFill()
        bounds.fill()
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let font = SkinFont.interface(12)
        for (i, tab) in tabs.enumerated() {
            let r = rect(of: i)
            guard r.maxX > 0, r.minX < bounds.width else { continue }
            let selected = tab.id == selectedID
            let bg = selected ? (x.tabActive ?? t.page) : bar
            let text = readable(selected ? t.pageText : t.menuText, on: bg)
            if selected { Crisp.fill(r, bg.nsColor) }
            let dim = bg.mixed(with: text, 0.6)
            let name = tab.title as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: (selected ? text : dim).nsColor, .paragraphStyle: paragraph]
            let textHeight = name.size(withAttributes: attrs).height
            name.draw(in: NSRect(x: r.minX + 10, y: ((r.height - textHeight) / 2).rounded(), width: r.width - 10 - Self.closeSize - 14, height: textHeight), withAttributes: attrs)
            let c = closeRect(of: i)
            let glyph: String? = hovered == i ? "×" : (tab.isDirty ? "●" : (selected ? "×" : nil))
            if let glyph {
                let g = [NSAttributedString.Key.font: font, .foregroundColor: (hovered == i ? text : dim).nsColor]
                let size = (glyph as NSString).size(withAttributes: g)
                (glyph as NSString).draw(at: NSPoint(x: (c.midX - size.width / 2).rounded(), y: (c.midY - size.height / 2).rounded()), withAttributes: g)
            }
            if selected { Crisp.fill(NSRect(x: r.minX, y: 0, width: r.width, height: 2), (x.accent ?? t.selection).nsColor) }
            Crisp.fill(NSRect(x: r.maxX - 1, y: 0, width: 1, height: r.height), t.border.nsColor)
        }
        let plus = "+" as NSString
        let pa: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: readable(t.menuText, on: bar).nsColor]
        let ps = plus.size(withAttributes: pa)
        plus.draw(at: NSPoint(x: (newRect.midX - ps.width / 2).rounded(), y: ((bounds.height - ps.height) / 2).rounded()), withAttributes: pa)
        Crisp.fill(NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1), t.border.nsColor)
    }

    // MARK: mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if newRect.contains(p) { onNew?(); return }
        guard let i = index(at: p) else { return }
        if closeRect(of: i).insetBy(dx: -4, dy: -4).contains(p) { onClose?(tabs[i].id) } else { onSelect?(tabs[i].id) }
    }

    override func otherMouseDown(with event: NSEvent) {
        if let i = index(at: convert(event.locationInWindow, from: nil)) { onClose?(tabs[i].id) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { setHover(index(at: convert(event.locationInWindow, from: nil))) }
    override func mouseExited(with event: NSEvent) { setHover(nil) }
    private func setHover(_ i: Int?) { if i != hovered { hovered = i; needsDisplay = true } }
}

#if DEVKIT
extension TabStripView: PartReporting {
    var previewParts: [PreviewPart] { [PreviewPart(id: .tabStrip, rect: bounds)] }
}
#endif
