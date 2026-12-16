import AppKit
import NotepadCore

/// The editor's text view. Besides the page colour it paints the skin's pictures in the corners of the visible text area
/// (fixed while the text scrolls), before the glyphs, so text is always drawn on top of them.
final class ArtTextView: NSTextView {
    /// NOTEPAD_ARTSTRENGTH (0...1) overrides the skin's strength for snapshots.
    private static let strengthOverride: CGFloat? = {
        ProcessInfo.processInfo.environment["NOTEPAD_ARTSTRENGTH"].flatMap(Double.init).map { CGFloat(min(max($0, 0), 1)) }
    }()

    /// Called when files are dropped on the text: they open as documents instead of pasting their path.
    var onFileDrop: (([URL]) -> Void)?

    private func droppedFiles(_ sender: NSDraggingInfo) -> [URL] {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFiles(sender).isEmpty ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFiles(sender).isEmpty ? super.draggingUpdated(sender) : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = droppedFiles(sender)
        guard !files.isEmpty else { return super.performDragOperation(sender) }
        onFileDrop?(files)
        return true
    }

    /// Corners first so they win, then the centre watermark; a picture that would overlap one already placed is left out.
    private static let drawOrder: [ArtCorner] = [.topLeft, .topRight, .bottomLeft, .bottomRight, .center]

    override func draw(_ dirtyRect: NSRect) { SkinFont.render { super.draw(dirtyRect) } }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let art = SkinStore.shared.art, SkinStore.shared.showsArt, art.hasBackdrop else { return }
        let v = visibleRect
        let strength = Self.strengthOverride ?? art.strength
        var placed: [NSRect] = []
        for slot in Self.drawOrder {
            guard let sprite = art.corners[slot], let placement = art.placements[slot] else { continue }
            // Fixed pictures sit in the visible area; scrolling ones in the whole document, so they move with the text.
            let area = placement.scrolls ? NSRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, v.height)) : v
            guard let f = placement.frame(spriteWidth: Int(sprite.size.width), spriteHeight: Int(sprite.size.height),
                                          areaWidth: Int(area.width), areaHeight: Int(area.height)) else { continue }   // too small a window: show nothing
            let r = NSRect(x: area.minX + CGFloat(f.x), y: area.minY + CGFloat(f.y), width: CGFloat(f.width), height: CGFloat(f.height))   // flipped view: minY is the top
            guard !placed.contains(where: { $0.intersects(r) }) else { continue }   // never two pictures on top of each other
            placed.append(r)
            Crisp.sprite(sprite, at: r.origin, alpha: strength, scale: placement.scale)
        }
    }
}
