import AppKit
import NotepadCore

/// Windows-style status bar: right-aligned fields separated by thin lines.
final class StatusBarView: ThemedView {
    static let height: CGFloat = 22
    private var fields: [(text: String, width: CGFloat)] = []
    /// The file name, shown at the left. Only set under a skin, where the title bar carries no text.
    var documentName = "" { didSet { needsDisplay = true } }
    /// The bar sits at the top of the window (a plugin asked for it), so its divider is on the bottom edge.
    var atTop = false { didSet { needsDisplay = true } }
    /// A short message from a plugin (`n4m.ui.toast`), shown at the left for a few seconds.
    private var flashText = ""
    private var flashTimer: Timer?
    /// Where plugin items were drawn last, for clicks.
    private var itemRects: [(rect: NSRect, plugin: String, id: String)] = []

    init() {
        super.init(background: { $0.statusBar })
        update(line: 1, column: 1, words: WordCount.label(words: 0, selected: nil), zoomPercent: 100, lineEnding: .lf, encoding: .utf8)
        NotificationCenter.default.addObserver(forName: .pluginsDidChange, object: nil, queue: .main) { [weak self] _ in self?.needsDisplay = true }
    }

    func flash(_ text: String) {
        flashText = text
        needsDisplay = true
        flashTimer?.invalidate()
        flashTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in self?.flashText = ""; self?.needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let hit = itemRects.first(where: { $0.rect.contains(p) }) { PluginManager.shared.statusItemClicked(plugin: hit.plugin, id: hit.id) } else { super.mouseDown(with: event) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func update(line: Int, column: Int, words: String, zoomPercent: Int, lineEnding: LineEnding, encoding: TextEncoding) {
        update(position: "Ln \(line), Col \(column)", words: words, zoomPercent: zoomPercent, lineEnding: lineEnding.displayName, encoding: encoding.displayName)
    }

    func update(position: String, words: String, zoomPercent: Int, lineEnding: String, encoding: String) {
        let positionWidth = max(130, ceil((position as NSString).size(withAttributes: [.font: SkinFont.interface()]).width) + 24)
        let wordsWidth = max(90, ceil((words as NSString).size(withAttributes: [.font: SkinFont.interface()]).width) + 24)
        fields = [
            (position, positionWidth),
            (words, wordsWidth),
            ("\(zoomPercent)%", 56),
            (lineEnding, 118),
            (encoding, 120),
        ]
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        SkinFont.render { drawContents(dirtyRect) }
    }

    private func drawContents(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let tile = SkinStore.shared.art?.statusTile { Crisp.tile(tile, in: bounds, axis: .horizontal) }   // optional skin backdrop
        let t = theme
        t.border.nsColor.setFill()
        NSRect(x: 0, y: atTop ? bounds.height - 1 : 0, width: bounds.width, height: 1).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: SkinFont.interface(), .foregroundColor: t.statusText.nsColor]
        var right = bounds.width
        for field in fields.reversed() {
            let left = right - field.width
            NSRect(x: left, y: 3, width: 1, height: bounds.height - 6).fill()
            let size = (field.text as NSString).size(withAttributes: attrs)
            (field.text as NSString).draw(at: NSPoint(x: left + 10, y: (bounds.height - size.height) / 2 + 0.5), withAttributes: attrs)
            right = left
        }
        // Plugin items: right-aligned ones sit left of the built-in fields, left-aligned ones start at the left edge.
        itemRects = []
        let items = PluginManager.shared.statusItems
        for item in items.filter({ $0.align == .right }).reversed() {
            let width = (item.text as NSString).size(withAttributes: attrs).width + 20
            guard right - width > 120 else { break }
            let left = right - width
            NSRect(x: left, y: 3, width: 1, height: bounds.height - 6).fill()
            (item.text as NSString).draw(at: NSPoint(x: left + 10, y: (bounds.height - (item.text as NSString).size(withAttributes: attrs).height) / 2 + 0.5), withAttributes: attrs)
            itemRects.append((NSRect(x: left, y: 0, width: width, height: bounds.height), item.plugin, item.id))
            right = left
        }
        var leftEdge: CGFloat = 8
        for item in items.filter({ $0.align == .left }) {
            let width = (item.text as NSString).size(withAttributes: attrs).width + 20
            guard leftEdge + width < right - 40 else { break }
            (item.text as NSString).draw(at: NSPoint(x: leftEdge + 2, y: (bounds.height - (item.text as NSString).size(withAttributes: attrs).height) / 2 + 0.5), withAttributes: attrs)
            NSRect(x: leftEdge + width - 1, y: 3, width: 1, height: bounds.height - 6).fill()
            itemRects.append((NSRect(x: leftEdge, y: 0, width: width, height: bounds.height), item.plugin, item.id))
            leftEdge += width
        }
        if !flashText.isEmpty, right - leftEdge > 40 {
            let size = (flashText as NSString).size(withAttributes: attrs)
            (flashText as NSString).draw(in: NSRect(x: leftEdge + 2, y: (bounds.height - size.height) / 2 + 0.5, width: right - leftEdge - 12, height: size.height), withAttributes: attrs)
        } else if !documentName.isEmpty, right - leftEdge - 16 > 40 {
            let p = NSMutableParagraphStyle()
            p.lineBreakMode = .byTruncatingTail
            var named = attrs; named[.paragraphStyle] = p
            let size = (documentName as NSString).size(withAttributes: named)
            (documentName as NSString).draw(in: NSRect(x: leftEdge, y: (bounds.height - size.height) / 2 + 0.5, width: right - leftEdge - 8, height: size.height), withAttributes: named)
        }
    }
}

#if DEVKIT
extension StatusBarView: PartReporting {
    var previewParts: [PreviewPart] {
        var parts = [PreviewPart(id: .statusBar, rect: bounds)], right = bounds.width
        for field in fields.reversed() {
            right -= field.width
            parts.append(PreviewPart(id: .statusItem, rect: NSRect(x: right, y: 0, width: field.width, height: bounds.height)))
        }
        if !documentName.isEmpty {
            let width = (documentName as NSString).size(withAttributes: [.font: SkinFont.interface()]).width
            parts.append(PreviewPart(id: .statusItem, rect: NSRect(x: 8, y: 0, width: min(width, max(0, right - 16)), height: bounds.height)))
        }
        return parts
    }
}
#endif
