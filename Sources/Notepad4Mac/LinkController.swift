import AppKit
import NotepadCore

/// Underlines the web and mail addresses in the part of the text you can see and remembers where they are, so ⌘-click can open one.
/// Only the visible lines (and a margin around them) are searched, a moment after scrolling or typing stops.
final class LinkController {
    private unowned let textView: ArtTextView
    private(set) var links: [FoundLink] = []
    private var timer: Timer?
    var isEnabled = true { didSet { if oldValue != isEnabled { isEnabled ? schedule() : clear() } } }

    private static let margin = 3000
    private static let maxSpan = 400_000

    init(textView: ArtTextView) { self.textView = textView }

    func schedule() {
        guard isEnabled, timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in self?.refresh() }
    }

    /// The text was replaced: whatever was marked is gone with it.
    func reset() {
        timer?.invalidate(); timer = nil
        links = []
        schedule()
    }

    private func clear() {
        timer?.invalidate(); timer = nil
        remove(links)
        links = []
        textView.linksChanged()
    }

    private func remove(_ old: [FoundLink]) {
        guard let layout = textView.layoutManager else { return }
        let length = (textView.string as NSString).length
        for link in old where NSMaxRange(link.range) <= length { layout.removeTemporaryAttribute(.underlineStyle, forCharacterRange: link.range) }
    }

    private func refresh() {
        timer = nil
        guard isEnabled, let layout = textView.layoutManager, let container = textView.textContainer else { return }
        let text = textView.string as NSString
        guard text.length > 0 else { remove(links); links = []; textView.linksChanged(); return }
        let glyphs = layout.glyphRange(forBoundingRect: textView.visibleRect, in: container)
        var span = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let start = max(0, span.location - Self.margin)
        span = NSRange(location: start, length: min(text.length - start, min(span.length + 2 * Self.margin, Self.maxSpan)))
        let found = LinkFinder.links(in: text, range: span)
        guard found != links else { return }
        remove(links)
        for link in found { layout.addTemporaryAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, forCharacterRange: link.range) }
        links = found
        textView.linksChanged()
    }

    /// The link whose text is under `point` (in the text view's coordinates), if any.
    func link(at point: NSPoint) -> FoundLink? {
        guard isEnabled, let layout = textView.layoutManager, let container = textView.textContainer else { return nil }
        let origin = textView.textContainerOrigin
        let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        var fraction: CGFloat = 0
        let index = layout.characterIndex(for: local, in: container, fractionOfDistanceBetweenInsertionPoints: &fraction)
        guard let hit = links.first(where: { NSLocationInRange(index, $0.range) }) else { return nil }
        // Beyond the end of a short line AppKit answers with its last character: only count a click that is on the text itself.
        var onText = false
        layout.enumerateEnclosingRects(forGlyphRange: layout.glyphRange(forCharacterRange: hit.range, actualCharacterRange: nil),
                                       withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, stop in
            if rect.contains(local) { onText = true; stop.pointee = true }
        }
        return onText ? hit : nil
    }

    /// Where each link is drawn, for cursor rectangles and tool tips.
    func rects() -> [(NSRect, FoundLink)] {
        guard let layout = textView.layoutManager, let container = textView.textContainer else { return [] }
        let origin = textView.textContainerOrigin
        var result: [(NSRect, FoundLink)] = []
        for link in links {
            layout.enumerateEnclosingRects(forGlyphRange: layout.glyphRange(forCharacterRange: link.range, actualCharacterRange: nil),
                                           withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                result.append((rect.offsetBy(dx: origin.x, dy: origin.y), link))
            }
        }
        return result
    }
}
