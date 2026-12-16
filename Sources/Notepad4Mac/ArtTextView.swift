import AppKit

/// The editor's text view. Besides the page colour it paints the skin's backdrop art (player picture top right, equaliser
/// picture bottom left of the visible area) at low strength, before the glyphs, so text always reads on top.
final class ArtTextView: NSTextView {
    private static let margin: CGFloat = 8
    private static let strength: CGFloat = 0.3

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let art = SkinStore.shared.art, SkinStore.shared.showsArt, art.hasBackdrop else { return }
        let v = visibleRect, m = Self.margin
        var placed: [NSRect] = []
        func place(_ sprite: Sprite?, x: (CGFloat) -> CGFloat, y: (CGFloat) -> CGFloat) {
            guard let sprite else { return }
            let w = sprite.size.width, h = sprite.size.height
            guard v.width >= w + 2 * m, v.height >= h + 2 * m else { return }   // too small a window: show nothing
            let r = NSRect(x: x(w).rounded(), y: y(h).rounded(), width: w, height: h)
            guard !placed.contains(where: { $0.intersects(r) }) else { return }   // never two pictures on top of each other
            placed.append(r)
            Crisp.sprite(sprite, at: r.origin, alpha: Self.strength)
        }
        place(art.mainArt, x: { v.maxX - $0 - m }, y: { _ in v.minY + m })   // flipped view: minY is the top
        place(art.eqArt, x: { _ in v.minX + m }, y: { v.maxY - $0 - m })
    }
}
