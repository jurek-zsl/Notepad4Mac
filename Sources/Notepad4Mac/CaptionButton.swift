import AppKit
import NotepadCore

/// Caption button (minimize / maximize / close). Default look: Windows-style, 46 x 32. In a skinned bar it is the
/// skin's 9x9 sprite, or, when the skin has a title row but no sprite for it, the default glyph in a compact 20 x 20 box.
final class CaptionButton: ThemedView {
    enum Kind { case minimize, zoom, close }

    static let defaultSize = NSSize(width: 46, height: 32)
    static let compactSize = NSSize(width: 20, height: 20)

    let kind: Kind
    var onClick: (() -> Void)?
    private var isHovered = false
    private var isPressed = false
    private var widthConstraint: NSLayoutConstraint!
    private var heightConstraint: NSLayoutConstraint!

    init(kind: Kind) {
        self.kind = kind
        super.init()
        widthConstraint = widthAnchor.constraint(equalToConstant: Self.defaultSize.width)
        heightConstraint = heightAnchor.constraint(equalToConstant: Self.defaultSize.height)
        NSLayoutConstraint.activate([widthConstraint, heightConstraint])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: skin

    private var isInSkinnedBar: Bool { SkinStore.shared.art?.titleActive != nil }

    private var sprites: (normal: Sprite, pressed: Sprite)? {
        guard let art = SkinStore.shared.art, art.titleActive != nil else { return nil }
        let pair: (Sprite?, Sprite?)
        switch kind {
        case .minimize: pair = (art.minimize, art.minimizePressed)
        case .zoom: pair = (art.maximize, art.maximizePressed)
        case .close: pair = (art.close, art.closePressed)
        }
        guard let normal = pair.0 else { return nil }
        return (normal, pair.1 ?? normal)
    }

    var preferredSize: NSSize {
        if let s = sprites { return s.normal.size }
        return isInSkinnedBar ? Self.compactSize : Self.defaultSize
    }

    /// Re-reads the active skin: size follows the sprite (or the compact / default box).
    func applyMetrics() {
        widthConstraint.constant = preferredSize.width
        heightConstraint.constant = preferredSize.height
        needsDisplay = true
    }

    // MARK: mouse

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

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        if let s = sprites {
            Crisp.sprite(isPressed ? s.pressed : s.normal, at: .zero)   // no hover fill: the sprite is the button
            return
        }
        let t = theme
        let isClose = kind == .close
        if isHovered {
            Crisp.fill(bounds, (isClose ? t.closeHover : t.hover).nsColor)
        }
        let glyph = (isHovered && isClose ? t.closeHoverGlyph : t.captionGlyph).nsColor
        // Glyphs are laid out for a 46 x 32 box and shifted to stay centred in a compact one.
        let ox = ((bounds.width - Self.defaultSize.width) / 2).rounded(.down)
        let oy = ((bounds.height - Self.defaultSize.height) / 2).rounded(.down)
        switch kind {
        case .minimize:
            Crisp.fill(NSRect(x: 18 + ox, y: 16 + oy, width: 10, height: 1), glyph)
        case .zoom:
            Crisp.outline(NSRect(x: 18 + ox, y: 11 + oy, width: 10, height: 10), glyph)
        case .close:
            Crisp.diagonal(x: 18 + ox, y: 11 + oy, dx: 1, dy: 1, steps: 10, glyph)
            Crisp.diagonal(x: 28 + ox, y: 11 + oy, dx: -1, dy: 1, steps: 10, glyph)
        }
    }
}

#if DEVKIT
extension CaptionButton: PartReporting {
    var previewParts: [PreviewPart] {
        switch kind {
        case .minimize: return [PreviewPart(id: .minimizeButton, rect: bounds)]
        case .zoom: return [PreviewPart(id: .zoomButton, rect: bounds)]
        case .close: return [PreviewPart(id: .closeButton, rect: bounds)]
        }
    }
}
#endif
