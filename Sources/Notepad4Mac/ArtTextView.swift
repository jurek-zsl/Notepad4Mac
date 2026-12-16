import AppKit

/// The editor's text view. Besides the page colour it paints the skin's backdrop art (player picture top right, equaliser
/// picture bottom right of the visible area) at low strength, before the glyphs, so text always reads on top.
final class ArtTextView: NSTextView {
    private static let margin: CGFloat = 8
    /// How strongly the art shows (0...1). NOTEPAD_ARTSTRENGTH overrides it for snapshots.
    static var strength: CGFloat = {
        if let raw = ProcessInfo.processInfo.environment["NOTEPAD_ARTSTRENGTH"], let v = Double(raw) { return CGFloat(min(max(v, 0), 1)) }
        return 0.6
    }()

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
        place(art.eqArt, x: { v.maxX - $0 - m }, y: { v.maxY - $0 - m })   // right side too: text starts on the left
    }
}
