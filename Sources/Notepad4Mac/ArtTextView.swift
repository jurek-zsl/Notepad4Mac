import AppKit
import NotepadCore

/// The editor's text view. Besides the page colour it paints the skin's pictures in the corners of the visible text area
/// (fixed while the text scrolls), before the glyphs, so text is always drawn on top of them.
final class ArtTextView: NSTextView {
    private static let margin: CGFloat = 8
    /// NOTEPAD_ARTSTRENGTH (0...1) overrides the skin's strength for snapshots.
    private static let strengthOverride: CGFloat? = {
        ProcessInfo.processInfo.environment["NOTEPAD_ARTSTRENGTH"].flatMap(Double.init).map { CGFloat(min(max($0, 0), 1)) }
    }()

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let art = SkinStore.shared.art, SkinStore.shared.showsArt, art.hasBackdrop else { return }
        let v = visibleRect, m = Self.margin
        let strength = Self.strengthOverride ?? art.strength
        var placed: [NSRect] = []
        for corner in [ArtCorner.topLeft, .topRight, .bottomLeft, .bottomRight] {
            guard let sprite = art.corners[corner] else { continue }
            let w = sprite.size.width, h = sprite.size.height
            guard v.width >= w + 2 * m, v.height >= h + 2 * m else { continue }   // too small a window: show nothing
            let x = (corner == .topLeft || corner == .bottomLeft) ? v.minX + m : v.maxX - w - m
            let y = (corner == .topLeft || corner == .topRight) ? v.minY + m : v.maxY - h - m   // flipped view: minY is the top
            let r = NSRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
            guard !placed.contains(where: { $0.intersects(r) }) else { continue }   // never two pictures on top of each other
            placed.append(r)
            Crisp.sprite(sprite, at: r.origin, alpha: strength)
        }
    }
}
