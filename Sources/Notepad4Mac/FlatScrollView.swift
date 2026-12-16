import AppKit
import NotepadCore

/// A scroll view whose corner square (where the two scrollers meet) is painted in the theme's track colour.
/// AppKit paints that corner in system colours, which ignores a skin when the system appearance differs from it.
final class FlatScrollView: NSScrollView {
    private let corner = ThemedView(background: { $0.scrollTrack })

    override func tile() {
        super.tile()
        guard let v = verticalScroller, let h = horizontalScroller, hasVerticalScroller, hasHorizontalScroller,
              !v.isHidden, !h.isHidden else { corner.removeFromSuperview(); return }
        corner.translatesAutoresizingMaskIntoConstraints = true
        corner.frame = NSRect(x: v.frame.minX, y: h.frame.minY, width: v.frame.width, height: h.frame.height)
        if corner.superview !== self { addSubview(corner) }
    }
}
