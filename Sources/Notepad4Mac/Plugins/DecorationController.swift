import AppKit
import NotepadCore

/// Coloured ranges over an editor's text. All of them are drawn as the layout manager's temporary attributes (they never touch
/// the text storage, so they are not saved, not undone and not printed), and only for the visible part of the text plus a margin, so a
/// huge file with thousands of marks stays cheap. Layers apply in order; later ones are on top.
final class DecorationController: NSObject {
    struct Span {
        var range: Range<Int>
        var attributes: [NSAttributedString.Key: Any]
    }

    /// How far beyond the visible text attributes are applied, in characters.
    static let margin = 2000
    private static let keys: [NSAttributedString.Key] = [.backgroundColor, .foregroundColor, .underlineStyle, .underlineColor, .strikethroughStyle, .strikethroughColor]

    private weak var textView: NSTextView?
    private var layers: [String: [Span]] = [:]
    private var order: [String] = []
    private var applied: NSRange?
    private var pending = false

    init(textView: NSTextView) { self.textView = textView }

    var isEmpty: Bool { layers.values.allSatisfy(\.isEmpty) }

    static func attributes(for style: DecorationStyle) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [:]
        if let c = style.background { a[.backgroundColor] = c.nsColor }
        if let c = style.foreground { a[.foregroundColor] = c.nsColor }
        if let c = style.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue; a[.underlineColor] = c.nsColor }
        if style.strikethrough { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return a
    }

    func setLayer(_ key: String, ranges: [Range<Int>], attributes: [NSAttributedString.Key: Any]) {
        if ranges.isEmpty { removeLayer(key); return }
        if layers[key] == nil { order.append(key) }
        layers[key] = ranges.map { Span(range: $0, attributes: attributes) }
        scheduleApply()
    }

    /// Several looks in one layer (syntax colours). `below` puts it under every other layer.
    func setSpans(_ key: String, _ spans: [Span], below: Bool = false) {
        if layers[key] == nil { if below { order.insert(key, at: 0) } else { order.append(key) } }
        layers[key] = spans
        scheduleApply()
    }

    func removeLayer(_ key: String) {
        guard layers.removeValue(forKey: key) != nil else { return }
        order.removeAll { $0 == key }
        scheduleApply()
    }

    func removeLayers(withPrefix prefix: String) {
        for key in order where key.hasPrefix(prefix) { layers[key] = nil }
        order.removeAll { $0.hasPrefix(prefix) }
        scheduleApply()
    }

    /// Keeps every range on the same characters after an edit.
    func textEdited(_ edit: Range<Int>, newLength: Int) {
        for key in order {
            layers[key] = layers[key]?.compactMap { span in
                RangeMapper.shift(span.range, edit: edit, newLength: newLength).map { Span(range: $0, attributes: span.attributes) }
            }
        }
        scheduleApply()
    }

    func textReplaced() { layers = [:]; order = []; applied = nil; scheduleApply() }

    /// Redraws after the next turn of the run loop, so a burst of changes (typing, scrolling) is applied once.
    func scheduleApply() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in self?.apply() }
    }

    private func visibleWindow() -> NSRange {
        guard let tv = textView, let lm = tv.layoutManager, let container = tv.textContainer else { return NSRange(location: 0, length: 0) }
        let length = (tv.string as NSString).length
        let glyphs = lm.glyphRange(forBoundingRect: tv.visibleRect, in: container)
        let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let lower = max(0, chars.location - Self.margin), upper = min(length, chars.location + chars.length + Self.margin)
        return NSRange(location: lower, length: max(0, upper - lower))
    }

    private func apply() {
        pending = false
        guard let tv = textView, let lm = tv.layoutManager else { return }
        let length = (tv.string as NSString).length
        if let old = applied {
            let clipped = NSIntersectionRange(old, NSRange(location: 0, length: length))
            if clipped.length > 0 { for key in Self.keys { lm.removeTemporaryAttribute(key, forCharacterRange: clipped) } }
            applied = nil
        }
        guard !order.isEmpty else { return }
        let window = visibleWindow()
        guard window.length > 0 else { return }
        let lo = window.location, hi = window.location + window.length
        for key in order {
            for span in layers[key] ?? [] where span.range.upperBound > lo && span.range.lowerBound < hi {
                let r = NSRange(location: max(span.range.lowerBound, lo), length: min(span.range.upperBound, hi) - max(span.range.lowerBound, lo))
                lm.addTemporaryAttributes(span.attributes, forCharacterRange: r)
            }
        }
        applied = window
    }
}
