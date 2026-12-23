import AppKit
import NotepadCore

/// The strip left of the text: line numbers and the short marks plugins put next to lines. It is the scroll view's vertical ruler,
/// drawn with whole points and the plugin theme's `gutter` and `gutterText` colours.
final class GutterRuler: NSRulerView {
    var showsNumbers = false { didSet { if oldValue != showsNumbers { refresh() } } }
    var highlightsCurrentLine = false
    private(set) var marks: [String: [Int: GutterMark]] = [:]
    private var index: LineIndex?
    private var observers: [NSObjectProtocol] = []
    private let palette: () -> EditorPalette

    override var isFlipped: Bool { true }

    init(scrollView: NSScrollView, textView: NSTextView, palette: @escaping () -> EditorPalette = { .app }) {
        self.palette = palette
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 0
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSText.didChangeNotification, object: textView, queue: .main) { [weak self] _ in self?.textChanged() })
        observers.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak self] _ in self?.needsDisplay = true })
        observers.append(center.addObserver(forName: NSTextView.didChangeSelectionNotification, object: textView, queue: .main) { [weak self] _ in
            if self?.highlightsCurrentLine == true { self?.needsDisplay = true }
        })
    }

    required init(coder: NSCoder) { fatalError("not used") }
    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    var hasContent: Bool { showsNumbers || marks.values.contains { !$0.isEmpty } }

    func setMarks(_ layer: String, _ value: [Int: GutterMark]) {
        marks[layer] = value.isEmpty ? nil : value
        refresh()
    }

    func removeMarks(withPrefix prefix: String) {
        for key in marks.keys where key.hasPrefix(prefix) { marks[key] = nil }
        refresh()
    }

    /// Shows or hides the ruler and sizes it for the current content.
    func refresh() {
        let visible = hasContent
        scrollView?.hasVerticalRuler = true
        scrollView?.rulersVisible = visible
        ruleThickness = visible ? thickness() : 0
        needsDisplay = true
    }

    /// The text changed (typing posts a notification; `NSTextView.string = …` does not, so loading calls this).
    func textChanged() {
        index = nil
        guard hasContent else { return }
        let wanted = thickness()
        if wanted != ruleThickness { ruleThickness = wanted }
        needsDisplay = true
    }

    private func currentIndex() -> LineIndex {
        if let index { return index }
        let built = LineIndex(String(clientView.flatMap { ($0 as? NSTextView)?.string } ?? ""))
        index = built
        return built
    }

    private var font: NSFont {
        let base = (clientView as? NSTextView)?.font ?? .monospacedSystemFont(ofSize: 12, weight: .regular)
        return NSFont.monospacedDigitSystemFont(ofSize: max(9, (base.pointSize * 0.9).rounded()), weight: .regular)
    }

    private func thickness() -> CGFloat {
        var width: CGFloat = 0
        if showsNumbers {
            let digits = max(3, String(currentIndex().lineCount).count)
            width += ("0" as NSString).size(withAttributes: [.font: font]).width * CGFloat(digits) + 14
        }
        if marks.values.contains(where: { !$0.isEmpty }) {
            let widest = marks.values.flatMap { $0.values }.map { ($0.text as NSString).size(withAttributes: [.font: font]).width }.max() ?? 8
            width += widest.rounded(.up) + 8
        }
        return width.rounded(.up)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = clientView as? NSTextView, let lm = tv.layoutManager, let container = tv.textContainer else { return }
        let theme = palette(), extras = theme.extras
        let background = (extras.gutter ?? theme.page.mixed(with: theme.pageText, 0.04)).nsColor
        let text = (extras.gutterText ?? theme.page.mixed(with: theme.pageText, 0.5)).nsColor
        let bright = theme.pageText.nsColor
        Crisp.fill(bounds, background)
        Crisp.fill(NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height), theme.border.nsColor)

        let index = currentIndex()
        let visible = tv.visibleRect
        let glyphs = lm.glyphRange(forBoundingRect: visible, in: container)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: text]
        let caretLine = highlightsCurrentLine ? index.line(at: tv.selectedRange().location) : 0
        let flat = marks.keys.sorted().flatMap { key in (marks[key] ?? [:]).map { ($0.key, $0.value) } }   // later layers win

        func draw(line: Int, y top: CGFloat, height: CGFloat) {
            let lineHeight = font.ascender - font.descender
            let baseY = (convert(NSPoint(x: 0, y: top), from: tv).y + (height - lineHeight) / 2).rounded()
            if showsNumbers {
                let label = String(line) as NSString
                var a = attrs
                if line == caretLine { a[.foregroundColor] = bright }
                let w = label.size(withAttributes: a).width
                label.draw(at: NSPoint(x: (bounds.width - 9 - w).rounded(), y: baseY), withAttributes: a)
            }
            if let mark = flat.last(where: { $0.0 == line })?.1 {
                var a = attrs
                a[.foregroundColor] = mark.color?.nsColor ?? text
                (mark.text as NSString).draw(at: NSPoint(x: 4, y: baseY), withAttributes: a)
            }
        }

        lm.enumerateLineFragments(forGlyphRange: glyphs) { fragment, _, _, glyphRange, _ in
            let chars = lm.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            let line = index.line(at: chars.location)
            // A wrapped line shows its number once, on its first piece.
            guard index.starts[line - 1] == chars.location else { return }
            draw(line: line, y: fragment.minY + tv.textContainerOrigin.y, height: fragment.height)
        }
        let extra = lm.extraLineFragmentRect
        if extra.height > 0, extra.intersects(visible) { draw(line: index.lineCount, y: extra.minY + tv.textContainerOrigin.y, height: extra.height) }
    }
}
