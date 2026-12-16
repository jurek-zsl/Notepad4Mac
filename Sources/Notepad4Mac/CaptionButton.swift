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
            (isClose ? t.closeHover : t.hover).nsColor.setFill()
            bounds.fill()
        }
        (isHovered && isClose ? t.closeHoverGlyph : t.captionGlyph).nsColor.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1
        switch kind {
        case .minimize:
            path.move(to: NSPoint(x: 18, y: 16.5)); path.line(to: NSPoint(x: 28, y: 16.5))
        case .zoom:
            path.appendRect(NSRect(x: 18.5, y: 11.5, width: 9, height: 9))
        case .close:
            path.move(to: NSPoint(x: 18, y: 11)); path.line(to: NSPoint(x: 28, y: 21))
            path.move(to: NSPoint(x: 28, y: 11)); path.line(to: NSPoint(x: 18, y: 21))
        }
        path.stroke()
    }
}
