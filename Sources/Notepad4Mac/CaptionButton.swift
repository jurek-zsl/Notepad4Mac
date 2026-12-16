import AppKit
import NotepadCore

/// Windows-style caption button (minimize / maximize / close), 46 x 32.
final class CaptionButton: ThemedView {
    enum Kind { case minimize, zoom, close }

    let kind: Kind
    var onClick: (() -> Void)?
    private var isHovered = false
    private var isPressed = false

    init(kind: Kind) {
        self.kind = kind
        super.init()
        widthAnchor.constraint(equalToConstant: 46).isActive = true
        heightAnchor.constraint(equalToConstant: 32).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        let t = theme
        let isClose = kind == .close
        if isHovered {
            Crisp.fill(bounds, (isClose ? t.closeHover : t.hover).nsColor)
        }
        let glyph = (isHovered && isClose ? t.closeHoverGlyph : t.captionGlyph).nsColor
        switch kind {
        case .minimize:
            Crisp.fill(NSRect(x: 18, y: 16, width: 10, height: 1), glyph)
        case .zoom:
            Crisp.outline(NSRect(x: 18, y: 11, width: 10, height: 10), glyph)
        case .close:
            Crisp.diagonal(x: 18, y: 11, dx: 1, dy: 1, steps: 10, glyph)
            Crisp.diagonal(x: 28, y: 11, dx: -1, dy: 1, steps: 10, glyph)
        }
    }
}
