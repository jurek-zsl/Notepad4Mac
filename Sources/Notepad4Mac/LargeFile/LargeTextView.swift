import AppKit
import NotepadCore

/// The text area for large files. It only ever lays out the rows that are on screen, and knows its place in the file as "this many points into
/// the row that starts at this byte", so nothing it does depends on the size of the file or needs the height of all of it.
final class LargeTextView: NSView {
    unowned let editor: LargeEditor
    private var document: LargeDocument { editor.document }

    // What the window asked for.
    private var font: NSFont = .monospacedSystemFont(ofSize: 13, weight: .regular)
    private var lineHeight: CGFloat = 16
    private var baseline: CGFloat = 12
    private var wraps = false
    private var showsNumbers = false
    private var highlightsCurrentLine = false
    private var showsLinks = true

    /// The same margins as the ordinary text view: its inset of 3 x 2 and 5 of line padding.
    private static let margin = NSPoint(x: 8, y: 2)

    private struct Placed { var row: Row, layout: RowLayout, y: CGFloat }
    /// The rows on screen, top to bottom.
    private var placed: [Placed] = []
    private var top = (offset: 0, y: CGFloat(0))
    private var xOffset: CGFloat = 0
    /// The widest row seen so far.
    private var contentWidth: CGFloat = 0
    private var gutterWidth: CGFloat = 0

    private var reader: RowReader?
    /// Layouts by the bytes of the row: those on screen, and those that were a moment ago.
    private var layouts: [[UInt8]: RowLayout] = [:], olderLayouts: [[UInt8]: RowLayout] = [:], layoutBytes = 0
    private var style = RowLayout.Style(font: .systemFont(ofSize: 12), encoding: .utf8, wrapWidth: nil)
    private var end: (version: Int, size: NSSize, gutter: CGFloat, top: (offset: Int, y: CGFloat))?

    /// The caret is drawn at the end of the line before a wrap, not at the start of the one after it.
    private var upstream = false
    /// Where up and down arrows try to stay.
    private var goalX: CGFloat?
    /// Text an input method is still working on.
    private var marked: Range<Int>?

    private var blinkTimer: Timer?
    private var caretOn = true
    private var linkTimer: Timer?
    private var dragTimer: Timer?
    private var dragEvent: NSEvent?
    private var dragAnchor: Range<Int> = 0..<0
    private var dragClicks = 1
    private var toolTips: [NSString] = []
    var onFileDrop: (([URL]) -> Void)?

    init(editor: LargeEditor) {
        self.editor = editor
        super.init(frame: .zero)
        clipsToBounds = true
        registerForDraggedTypes([.fileURL])
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(settingsChanged), name: .themeDidChange, object: nil)
        center.addObserver(self, selector: #selector(settingsChanged), name: .pluginEditorStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(settingsChanged), name: AppSettings.didChange, object: nil)
        center.addObserver(self, selector: #selector(focusChanged), name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(focusChanged), name: NSWindow.didResignKeyNotification, object: nil)
        settingsChanged()
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    deinit { NotificationCenter.default.removeObserver(self); [blinkTimer, linkTimer, dragTimer].forEach { $0?.invalidate() } }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

    @objc private func settingsChanged() {
        showsNumbers = PluginManager.shared.isOn(.lineNumbers)
        highlightsCurrentLine = PluginManager.shared.isOn(.highlightCurrentLine)
        showsLinks = AppSettings.clickableLinks
        refresh()
    }

    func apply(wordWrap: Bool, font: NSFont) {
        wraps = wordWrap
        if wordWrap { xOffset = 0 }
        self.font = font
        lineHeight = NSLayoutManager().defaultLineHeight(for: font).rounded(.up)
        baseline = ((lineHeight - (font.ascender - font.descender)) / 2 + font.ascender).rounded()
        contentWidth = 0
        refresh()
    }

    // MARK: rows

    /// Runs `body` with the reader for the current text. Do not nest calls. nil when the file cannot be read.
    private func read<T>(_ body: (inout RowReader) throws -> T) -> T? {
        if reader?.text.version != document.text.version || reader?.text.format != document.text.format { reader = RowReader(document.text) }
        do { return try body(&reader!) } catch { editor.readFailed(error); return nil }
    }

    /// Lets go of the text before it is edited: as long as a copy is held here, changing it would mean copying everything that was typed.
    func releaseText() { reader = nil }

    private func layout(_ row: Row, _ reader: inout RowReader) throws -> RowLayout {
        let bytes = try reader.bytes(of: row)
        if let known = layouts[bytes] { return known }
        let made = olderLayouts[bytes] ?? RowLayout(bytes: bytes, style: style)
        layouts[bytes] = made
        layoutBytes += bytes.count
        return made
    }

    private func height(_ row: Row, _ reader: inout RowReader) throws -> CGFloat {
        wraps ? CGFloat(try layout(row, &reader).lines.count) * lineHeight : lineHeight
    }

    private var textWidth: CGFloat { max(20, bounds.width - gutterWidth - 2 * Self.margin.x) }

    /// The text, the size or the settings changed: find out again what is on screen, and draw it.
    func refresh() {
        updateGutterWidth()
        let wanted = RowLayout.Style(font: font, encoding: document.text.format.encoding, wrapWidth: wraps ? textWidth : nil)
        if wanted != style { style = wanted; layouts = [:]; olderLayouts = [:]; end = nil }
        guard bounds.height > 0, bounds.width > 0 else { return }
        if layouts.count > 400 || layoutBytes > 400_000 { olderLayouts = layouts; layouts = [:]; layoutBytes = 0 }        // laid out, a byte takes about 60
        read { reader in
            try settleTop(&reader)
            if try !place(&reader), top.offset > 0 || top.y > 0 {
                top = try endTop(&reader)          // scrolled past the end: the last row sits at the bottom
                _ = try place(&reader)
            }
        }
        contentWidth = placed.reduce(contentWidth) { max($0, $1.layout.width) }
        editor.updateScrollers()
        scheduleLinks()
        needsDisplay = true
    }

    /// Makes `top` a row's start and a distance inside that row.
    private func settleTop(_ reader: inout RowReader) throws {
        var row = try reader.row(containing: top.offset)
        while top.y < 0 {
            guard let before = try reader.row(before: row) else { top.y = 0; break }
            row = before
            top.y += try height(row, &reader)
        }
        while top.y > 0 {
            let h = try height(row, &reader)
            guard top.y >= h, let after = try reader.row(after: row) else { break }
            top.y -= h
            row = after
        }
        top.offset = row.start
    }

    /// Fills the view from `top`. False if the text ends before the bottom of it.
    private func place(_ reader: inout RowReader) throws -> Bool {
        placed = []
        var row = try reader.row(containing: top.offset), y = Self.margin.y - top.y
        while true {
            let layout = try self.layout(row, &reader)
            placed.append(Placed(row: row, layout: layout, y: y))
            y += CGFloat(layout.lines.count) * lineHeight
            if y >= bounds.height - Self.margin.y { return true }
            guard let after = try reader.row(after: row) else { return false }
            row = after
        }
    }

    /// Where the top is when the end of the text is at the bottom of the view.
    private func endTop(_ reader: inout RowReader) throws -> (offset: Int, y: CGFloat) {
        let version = document.text.version
        if let end, end.version == version, end.size == bounds.size, end.gutter == gutterWidth { return end.top }
        let room = bounds.height - 2 * Self.margin.y
        var row = try reader.row(containing: document.text.count), total = try height(row, &reader)
        while total < room, let before = try reader.row(before: row) {
            row = before
            total += try height(row, &reader)
        }
        let found = (row.start, max(0, total - room))
        end = (version, bounds.size, gutterWidth, found)
        return found
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { refresh() }
    }

    // MARK: scrolling

    func scroll(by delta: CGFloat) { top.y += delta; refresh() }

    func scroll(horizontallyBy delta: CGFloat) { scroll(toX: xOffset + delta) }

    private func scroll(toX x: CGFloat) {
        guard !wraps else { return }
        xOffset = min(max(0, x), max(0, contentWidth - textWidth)).rounded()
        editor.updateScrollers()
        needsDisplay = true
    }

    func scroll(toFraction fraction: CGFloat) {
        if fraction >= 1 { scrollToEnd(); return }
        let last = read { try self.endTop(&$0) }?.offset ?? 0
        top = (Int(Double(last) * Double(max(0, fraction))), 0)
        refresh()
    }

    private func scrollToEnd() {
        if let end = read({ try self.endTop(&$0) }) { top = end }
        refresh()
    }

    func scroll(toXFraction fraction: CGFloat) { scroll(toX: max(0, contentWidth - textWidth) * fraction) }

    var pageHeight: CGFloat { max(lineHeight, bounds.height - 2 * Self.margin.y - lineHeight) }
    var pageWidth: CGFloat { max(16, textWidth - 16) }

    /// What the scrollbars show: position and size of the thumb, 0 to 1.
    var verticalScroll: (value: Double, proportion: CGFloat) {
        guard let first = placed.first, let last = placed.last, let end = read({ try self.endTop(&$0) }), end.offset > 0 || end.y > 0 else { return (0, 1) }
        func position(_ p: (offset: Int, y: CGFloat), _ row: Row, _ layout: RowLayout?) -> Double {
            let height = CGFloat(layout?.lines.count ?? 1) * lineHeight
            return Double(p.offset) + Double(row.next - row.start) * Double(min(1, p.y / height))
        }
        let goal = read { r -> Double in let row = try r.row(containing: end.offset); return position(end, row, try self.layout(row, &r)) } ?? 1
        let value = goal > 0 ? position(top, first.row, first.layout) / goal : 0
        return (min(1, value), min(0.99, max(0.0001, CGFloat(last.row.next - first.row.start) / CGFloat(max(1, document.text.count)))))
    }

    var horizontalScroll: (value: Double, proportion: CGFloat) {
        let hidden = contentWidth - textWidth
        guard !wraps, hidden > 0 else { return (0, 1) }
        return (Double(min(1, xOffset / hidden)), textWidth / contentWidth)
    }

    override func scrollWheel(with event: NSEvent) {
        var dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas { dx *= 16; dy *= lineHeight }
        if abs(dy) >= abs(dx) { if dy != 0 { scroll(by: -dy) } } else { scroll(horizontallyBy: -dx) }
    }

    /// Brings the caret into view, by as little as possible or (`centered`) with some text around it when it is off screen.
    func scrollToCaret(centered: Bool = false) {
        let head = document.selection.head
        guard let at = locate(head, upstream: upstream) else { return }
        let lineY = CGFloat(at.line) * lineHeight, room = bounds.height - 2 * Self.margin.y
        var y: CGFloat?
        if let p = placed.first(where: { $0.row == at.row }) { y = p.y - Self.margin.y + lineY }
        if y == nil || y! < 0 || y! + lineHeight > room {
            let above = y.map { $0 < 0 } ?? (at.row.start < top.offset)
            // "Little" also means: not a jump of half a screen for something just outside.
            let near = y != nil || !centered
            top = (at.row.start, near ? (above ? lineY : lineY + lineHeight - room) : lineY - room / 2)
            refresh()
        }
        guard !wraps else { return }
        contentWidth = max(contentWidth, at.layout.width)
        let x = at.layout.x(of: at.layout.text.display(ofByte: head - at.row.start), in: at.line)
        if x < xOffset { scroll(toX: max(0, x - 40)) } else if x > xOffset + textWidth - 2 { scroll(toX: x - textWidth + 40) } else { editor.updateScrollers() }
    }

    // MARK: places

    private func locate(_ offset: Int, upstream: Bool) -> (row: Row, layout: RowLayout, line: Int)? {
        read { r in
            var row = try r.row(containing: offset)
            if upstream, row.start == offset, !row.startsLine, let before = try r.row(before: row) { row = before }
            let l = try self.layout(row, &r)
            return (row, l, l.lineIndex(of: l.text.display(ofByte: offset - row.start), upstream: upstream))
        }
    }

    /// The place nearest to `x` (points from the left end of the text) on a line.
    private func place(atX x: CGFloat, row: Row, layout: RowLayout, line: Int) -> (offset: Int, upstream: Bool) {
        let byte = layout.byte(atX: x, in: line)
        let atEnd = byte == layout.text.byte(ofDisplay: layout.lines[line].end) && layout.lines[line].end > layout.lines[line].start
        let continues = line < layout.lines.count - 1 || (!row.endsLine && row.next < document.text.count)
        return (row.start + byte, atEnd && continues)
    }

    private func place(at point: NSPoint) -> (offset: Int, upstream: Bool) {
        guard let first = placed.first, let last = placed.last else { return (0, false) }
        if point.y < first.y { return place(atX: textX(point.x), row: first.row, layout: first.layout, line: 0) }
        let p = placed.last { $0.y <= point.y } ?? last
        let line = min(p.layout.lines.count - 1, max(0, Int((point.y - p.y) / lineHeight)))
        return place(atX: textX(point.x), row: p.row, layout: p.layout, line: line)
    }

    private func textX(_ x: CGFloat) -> CGFloat { x - gutterWidth - Self.margin.x + xOffset }
    private func viewX(_ x: CGFloat) -> CGFloat { x + gutterWidth + Self.margin.x - xOffset }

    /// Where a place is on screen, if it is.
    private func rect(of offset: Int, upstream: Bool) -> NSRect? {
        guard let at = locate(offset, upstream: upstream), let p = placed.first(where: { $0.row == at.row }) else { return nil }
        let x = at.layout.x(of: at.layout.text.display(ofByte: offset - at.row.start), in: at.line)
        return NSRect(x: viewX(x).rounded(), y: p.y + CGFloat(at.line) * lineHeight, width: 1, height: lineHeight)
    }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) { SkinFont.render { drawContents(dirtyRect) } }

    private func drawContents(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let theme = AppearanceManager.shared.theme, extras = AppearanceManager.shared.extras
        theme.page.nsColor.setFill()
        dirty.fill()
        let selection = document.selection
        if highlightsCurrentLine, selection.isEmpty, let caret = locate(selection.head, upstream: upstream), let p = placed.first(where: { $0.row == caret.row }) {
            Crisp.fill(NSRect(x: 0, y: p.y, width: bounds.width, height: CGFloat(p.layout.lines.count) * lineHeight),
                       (extras.lineHighlight ?? theme.page.mixed(with: theme.pageText, 0.07)).nsColor)
        }
        ArtTextView.drawArt(visible: bounds, document: bounds)

        context.saveGState()
        context.clip(to: NSRect(x: gutterWidth, y: 0, width: bounds.width - gutterWidth, height: bounds.height))
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        let text = theme.pageText.nsColor, visible = dirty.minX...max(dirty.minX, dirty.maxX)
        for p in placed where p.y < dirty.maxY && p.y + CGFloat(p.layout.lines.count) * lineHeight > dirty.minY {
            for i in p.layout.lines.indices {
                let y = p.y + CGFloat(i) * lineHeight
                guard y < dirty.maxY, y + lineHeight > dirty.minY else { continue }
                let selected = selectedRect(p, i, y, selection.range)
                if let selected { Crisp.fill(selected, theme.selection.nsColor) }
                let at = CGPoint(x: viewX(0), y: y + baseline)
                text.setFill()
                p.layout.draw(i, at: at, visible: visible, in: context)
                for link in p.layout.links ?? [] where showsLinks { underline(p.layout, i, NSMaxRange(link.range), from: link.range.location, y) }
                if let marked, marked.lowerBound < p.row.next, marked.upperBound > p.row.start {
                    underline(p.layout, i, p.layout.text.display(ofByte: min(marked.upperBound, p.row.end) - p.row.start),
                              from: p.layout.text.display(ofByte: max(marked.lowerBound, p.row.start) - p.row.start), y)
                }
                if let selected {
                    context.saveGState()
                    context.clip(to: selected)
                    NSColor.white.setFill()
                    p.layout.draw(i, at: at, visible: visible, in: context)
                    context.restoreGState()
                }
            }
        }
        if caretOn, selection.isEmpty, hasFocus, let caret = rect(of: selection.head, upstream: upstream) {
            theme.caret.nsColor.setFill()
            caret.fill()
        }
        context.restoreGState()
        if gutterWidth > 0, dirty.minX < gutterWidth { drawGutter(theme, extras, selection) }
    }

    private func underline(_ layout: RowLayout, _ i: Int, _ to: Int, from: Int, _ y: CGFloat) {
        let line = layout.lines[i], a = max(from, line.start), b = min(to, line.end)
        guard a < b else { return }
        let x = viewX(layout.x(of: a, in: i))
        NSRect(x: x, y: y + baseline + 1, width: viewX(layout.x(of: b, in: i)) - x, height: 1).fill()
    }

    /// The selected part of line `i`; to the right edge when the selection goes on below.
    private func selectedRect(_ p: Placed, _ i: Int, _ y: CGFloat, _ selection: Range<Int>) -> NSRect? {
        guard !selection.isEmpty, selection.lowerBound < p.row.next || selection.lowerBound == p.row.start, selection.upperBound > p.row.start else { return nil }
        let t = p.layout.text, line = p.layout.lines[i]
        let from = t.display(ofByte: max(0, min(selection.lowerBound, p.row.end) - p.row.start)), to = t.display(ofByte: min(selection.upperBound, p.row.end) - p.row.start)
        let isLast = i == p.layout.lines.count - 1
        let goesOn = isLast ? selection.upperBound > p.row.end : to > line.end
        guard max(from, line.start) < min(to, line.end) || (goesOn && from <= line.end && (isLast || from < line.end)) else { return nil }
        let x = viewX(p.layout.x(of: max(from, line.start), in: i))
        let right = goesOn ? bounds.width : viewX(p.layout.x(of: min(to, line.end), in: i))
        return right > x ? NSRect(x: x, y: y, width: right - x, height: lineHeight) : nil
    }

    // MARK: line numbers

    private var gutterFont: NSFont { .monospacedDigitSystemFont(ofSize: max(9, (font.pointSize * 0.9).rounded()), weight: .regular) }

    private func updateGutterWidth() {
        guard showsNumbers else { gutterWidth = 0; return }
        // While the lines are being counted, room for a likely number of them, so the text does not shift when the count is known.
        let lines = document.text.lineCount ?? max(1000, document.text.count / 10)
        gutterWidth = (("0" as NSString).size(withAttributes: [.font: gutterFont]).width * CGFloat(max(3, String(lines).count)) + 14).rounded(.up)
    }

    private func drawGutter(_ theme: Theme, _ extras: ThemeExtras, _ selection: LargeSelection) {
        Crisp.fill(NSRect(x: 0, y: 0, width: gutterWidth, height: bounds.height), (extras.gutter ?? theme.page.mixed(with: theme.pageText, 0.04)).nsColor)
        Crisp.fill(NSRect(x: gutterWidth - 1, y: 0, width: 1, height: bounds.height), theme.border.nsColor)
        guard let first = placed.first, var number = (try? document.text.line(at: first.row.start)) ?? nil else { return }
        let font = gutterFont, dim = (extras.gutterText ?? theme.page.mixed(with: theme.pageText, 0.5)).nsColor
        for (i, p) in placed.enumerated() {
            if i > 0, p.row.startsLine { number += 1 }
            guard p.row.startsLine else { continue }
            let holdsCaret = highlightsCurrentLine && selection.head >= p.row.start && (selection.head < p.row.next || p.row.next == document.text.count)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: holdsCaret ? theme.pageText.nsColor : dim]
            let label = String(number) as NSString
            label.draw(at: NSPoint(x: (gutterWidth - 9 - label.size(withAttributes: attributes).width).rounded(), y: (p.y + (lineHeight - font.ascender + font.descender) / 2).rounded()), withAttributes: attributes)
        }
    }

    // MARK: caret

    private var hasFocus: Bool { window?.isKeyWindow == true && window?.firstResponder === self }

    @objc private func focusChanged() { restartBlinking() }
    override func becomeFirstResponder() -> Bool { DispatchQueue.main.async { [weak self] in self?.restartBlinking() }; return true }
    override func resignFirstResponder() -> Bool { unmarkText(); DispatchQueue.main.async { [weak self] in self?.restartBlinking() }; return true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); restartBlinking() }

    private func restartBlinking() {
        caretOn = true
        needsDisplay = true
        blinkTimer?.invalidate()
        blinkTimer = nil
        guard hasFocus else { return }
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.53, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.caretOn.toggle()
            if self.document.selection.isEmpty, let r = self.rect(of: self.document.selection.head, upstream: self.upstream) { self.setNeedsDisplay(r.insetBy(dx: -1, dy: 0)) }
        }
    }

    /// The selection is somewhere else (the document has it already).
    func selectionChanged(upstream: Bool = false, keepsGoal: Bool = false) {
        self.upstream = upstream
        if !keepsGoal { goalX = nil }
        restartBlinking()
        editor.onSelectionChange?()
    }

    // MARK: moving

    private func select(_ offset: Int?, extend: Bool, upstream: Bool = false, keepsGoal: Bool = false, scrolls: Bool = true) {
        guard let offset else { return }
        unmarkText()
        document.selection = LargeSelection(anchor: extend ? document.selection.anchor : offset, head: offset)
        selectionChanged(upstream: upstream, keepsGoal: keepsGoal)
        if scrolls { scrollToCaret() }
    }

    private var head: Int { document.selection.head }

    private func step(forward: Bool, extend: Bool) {
        let s = document.selection
        if !extend, !s.isEmpty { select(forward ? s.range.upperBound : s.range.lowerBound, extend: false); return }
        select(read { forward ? try $0.position(after: s.head) : try $0.position(before: s.head) }, extend: extend)
    }

    /// Where a move towards the start or the end of something begins: at that side of the selection, unless it is being extended.
    private func origin(forward: Bool, extend: Bool) -> Int { extend ? head : forward ? document.selection.range.upperBound : document.selection.range.lowerBound }

    /// Moves to an edge of something. Extending keeps all that is selected and adds what lies up to the edge.
    private func go(to edge: Int?, forward: Bool, extend: Bool, upstream: Bool = false) {
        guard var edge else { return }
        if extend {
            let r = document.selection.range
            if r.lowerBound < edge, edge < r.upperBound { return }        // selected already
            edge = forward ? max(edge, r.upperBound) : min(edge, r.lowerBound)
            document.selection.anchor = forward ? r.lowerBound : r.upperBound
        }
        select(edge, extend: extend, upstream: upstream)
    }

    private func word(forward: Bool, extend: Bool) {
        let from = origin(forward: forward, extend: extend)
        select(read { forward ? try $0.wordEnd(after: from) : try $0.wordStart(before: from) }, extend: extend)
    }

    private func vertical(_ delta: Int, extend: Bool) {
        let s = document.selection, from = origin(forward: delta > 0, extend: extend)
        guard var at = locate(from, upstream: upstream) else { return }
        let goal = goalX ?? at.layout.x(of: at.layout.text.display(ofByte: from - at.row.start), in: at.line)
        at.line += delta
        if at.line < 0 || at.line >= at.layout.lines.count {
            let next = read { r -> (Row, RowLayout)? in
                guard let row = delta < 0 ? try r.row(before: at.row) : try r.row(after: at.row) else { return nil }
                return (row, try self.layout(row, &r))
            } ?? nil
            guard let next else { select(delta < 0 ? 0 : document.text.count, extend: extend); return }
            at = (next.0, next.1, delta < 0 ? next.1.lines.count - 1 : 0)
        }
        let target = place(atX: goal, row: at.row, layout: at.layout, line: at.line)
        goalX = goal
        select(target.offset, extend: extend, upstream: target.upstream, keepsGoal: true)
    }

    private func lineEdge(end: Bool, extend: Bool) {
        guard let at = locate(edgeOrigin(end: end), upstream: upstream) else { return }
        let target = place(atX: end ? .greatestFiniteMagnitude / 4 : 0, row: at.row, layout: at.layout, line: at.line)
        go(to: target.offset, forward: end, extend: extend, upstream: end && target.upstream)
    }

    /// The line whose edge is meant: a selection that ends with a line break ends on the line with that break, not on the next one.
    private func edgeOrigin(end: Bool) -> Int {
        let r = document.selection.range, from = origin(forward: end, extend: false)
        guard end, !r.isEmpty, let before = read({ try $0.row(containing: from).startsLine && $0.row(containing: from).start == from ? $0.position(before: from) : from }) else { return from }
        return before
    }

    /// The ends of the whole line, also when it is wrapped.
    private func paragraphEdge(end: Bool) -> Int? {
        let from = edgeOrigin(end: end)
        return read { r in
            let line = try r.lineRange(at: from)
            if !end { return line.lowerBound }
            let last = try r.row(containing: max(line.lowerBound, line.upperBound - 1))
            return line.upperBound == self.document.text.count && !last.endsLine ? line.upperBound : last.end
        }
    }

    private func page(_ direction: CGFloat, extend: Bool) {
        if rect(of: head, upstream: upstream) == nil { scrollToCaret() }
        guard let caret = rect(of: head, upstream: upstream) else { return }
        let goal = goalX ?? textX(caret.minX), before = top
        scroll(by: direction * pageHeight)
        if top == before { select(direction < 0 ? 0 : document.text.count, extend: extend); return }
        goalX = goal
        let target = place(at: NSPoint(x: viewX(goal), y: min(max(caret.midY, Self.margin.y + 1), bounds.height - lineHeight)))
        select(target.offset, extend: extend, upstream: target.upstream, keepsGoal: true)
    }

    override func moveLeft(_ sender: Any?) { step(forward: false, extend: false) }
    override func moveRight(_ sender: Any?) { step(forward: true, extend: false) }
    override func moveBackward(_ sender: Any?) { step(forward: false, extend: false) }
    override func moveForward(_ sender: Any?) { step(forward: true, extend: false) }
    override func moveUp(_ sender: Any?) { vertical(-1, extend: false) }
    override func moveDown(_ sender: Any?) { vertical(1, extend: false) }
    override func moveWordLeft(_ sender: Any?) { word(forward: false, extend: false) }
    override func moveWordRight(_ sender: Any?) { word(forward: true, extend: false) }
    override func moveWordBackward(_ sender: Any?) { word(forward: false, extend: false) }
    override func moveWordForward(_ sender: Any?) { word(forward: true, extend: false) }
    override func moveToBeginningOfLine(_ sender: Any?) { lineEdge(end: false, extend: false) }
    override func moveToEndOfLine(_ sender: Any?) { lineEdge(end: true, extend: false) }
    override func moveToLeftEndOfLine(_ sender: Any?) { lineEdge(end: false, extend: false) }
    override func moveToRightEndOfLine(_ sender: Any?) { lineEdge(end: true, extend: false) }
    override func moveToBeginningOfParagraph(_ sender: Any?) { go(to: paragraphEdge(end: false), forward: false, extend: false) }
    override func moveToEndOfParagraph(_ sender: Any?) { go(to: paragraphEdge(end: true), forward: true, extend: false) }
    override func moveToBeginningOfDocument(_ sender: Any?) { select(0, extend: false) }
    override func moveToEndOfDocument(_ sender: Any?) { select(document.text.count, extend: false) }
    override func pageUp(_ sender: Any?) { page(-1, extend: false) }
    override func pageDown(_ sender: Any?) { page(1, extend: false) }
    override func moveLeftAndModifySelection(_ sender: Any?) { step(forward: false, extend: true) }
    override func moveRightAndModifySelection(_ sender: Any?) { step(forward: true, extend: true) }
    override func moveBackwardAndModifySelection(_ sender: Any?) { step(forward: false, extend: true) }
    override func moveForwardAndModifySelection(_ sender: Any?) { step(forward: true, extend: true) }
    override func moveUpAndModifySelection(_ sender: Any?) { vertical(-1, extend: true) }
    override func moveDownAndModifySelection(_ sender: Any?) { vertical(1, extend: true) }
    override func moveWordLeftAndModifySelection(_ sender: Any?) { word(forward: false, extend: true) }
    override func moveWordRightAndModifySelection(_ sender: Any?) { word(forward: true, extend: true) }
    override func moveWordBackwardAndModifySelection(_ sender: Any?) { word(forward: false, extend: true) }
    override func moveWordForwardAndModifySelection(_ sender: Any?) { word(forward: true, extend: true) }
    override func moveToBeginningOfLineAndModifySelection(_ sender: Any?) { lineEdge(end: false, extend: true) }
    override func moveToEndOfLineAndModifySelection(_ sender: Any?) { lineEdge(end: true, extend: true) }
    override func moveToLeftEndOfLineAndModifySelection(_ sender: Any?) { lineEdge(end: false, extend: true) }
    override func moveToRightEndOfLineAndModifySelection(_ sender: Any?) { lineEdge(end: true, extend: true) }
    override func moveToBeginningOfParagraphAndModifySelection(_ sender: Any?) { go(to: paragraphEdge(end: false), forward: false, extend: true) }
    override func moveToEndOfParagraphAndModifySelection(_ sender: Any?) { go(to: paragraphEdge(end: true), forward: true, extend: true) }
    override func moveParagraphBackwardAndModifySelection(_ sender: Any?) { select(read { try $0.lineRange(at: max(0, self.head - 1)).lowerBound }, extend: true) }
    override func moveParagraphForwardAndModifySelection(_ sender: Any?) { select(read { try $0.lineRange(at: self.head).upperBound }, extend: true) }
    override func moveToBeginningOfDocumentAndModifySelection(_ sender: Any?) { go(to: 0, forward: false, extend: true) }
    override func moveToEndOfDocumentAndModifySelection(_ sender: Any?) { go(to: document.text.count, forward: true, extend: true) }
    override func pageUpAndModifySelection(_ sender: Any?) { page(-1, extend: true) }
    override func pageDownAndModifySelection(_ sender: Any?) { page(1, extend: true) }
    override func scrollPageUp(_ sender: Any?) { scroll(by: -pageHeight) }
    override func scrollPageDown(_ sender: Any?) { scroll(by: pageHeight) }
    override func scrollLineUp(_ sender: Any?) { scroll(by: -lineHeight) }
    override func scrollLineDown(_ sender: Any?) { scroll(by: lineHeight) }
    override func scrollToBeginningOfDocument(_ sender: Any?) { top = (0, 0); refresh() }
    override func scrollToEndOfDocument(_ sender: Any?) { scrollToEnd() }
    override func centerSelectionInVisibleArea(_ sender: Any?) { scrollToCaret(centered: true) }
    override func selectAll(_ sender: Any?) {
        unmarkText()
        document.selection = LargeSelection(0..<document.text.count)
        selectionChanged()
    }
    override func selectLine(_ sender: Any?) {
        guard let line = read({ try $0.lineRange(at: self.head) }) else { return }
        document.selection = LargeSelection(line)
        selectionChanged()
    }
    override func selectWord(_ sender: Any?) {
        guard let word = read({ try $0.wordRange(at: self.head) }) else { return }
        document.selection = LargeSelection(word)
        selectionChanged()
    }

    // MARK: editing

    private func replaceSelection(with string: String, kind: LargeDocument.EditKind) { editor.edit(document.selection.range, with: string, kind: kind) }

    private func delete(_ other: Int?, kind: LargeDocument.EditKind) {
        let s = document.selection
        if !s.isEmpty { editor.edit(s.range, with: "", kind: .other); return }
        guard let other, other != s.head else { return }
        editor.edit(min(other, s.head)..<max(other, s.head), with: "", kind: kind)
    }

    override func deleteBackward(_ sender: Any?) { delete(read { try $0.position(before: self.head) }, kind: .deleting) }
    override func deleteForward(_ sender: Any?) { delete(read { try $0.position(after: self.head) }, kind: .deleting) }
    override func deleteWordBackward(_ sender: Any?) { delete(read { try $0.wordStart(before: self.head) }, kind: .other) }
    override func deleteWordForward(_ sender: Any?) { delete(read { try $0.wordEnd(after: self.head) }, kind: .other) }
    override func deleteToBeginningOfLine(_ sender: Any?) { delete(paragraphEdge(end: false), kind: .other) }
    override func deleteToBeginningOfParagraph(_ sender: Any?) { delete(paragraphEdge(end: false), kind: .other) }
    override func deleteToEndOfLine(_ sender: Any?) { delete(paragraphEdge(end: true), kind: .other) }
    override func deleteToEndOfParagraph(_ sender: Any?) { delete(paragraphEdge(end: true), kind: .other) }
    override func insertNewline(_ sender: Any?) { replaceSelection(with: "\n", kind: .typing) }
    override func insertLineBreak(_ sender: Any?) { replaceSelection(with: "\n", kind: .typing) }
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { replaceSelection(with: "\n", kind: .typing) }
    override func insertTab(_ sender: Any?) { replaceSelection(with: "\t", kind: .typing) }
    override func insertTabIgnoringFieldEditor(_ sender: Any?) { replaceSelection(with: "\t", kind: .typing) }

    @objc func undo(_ sender: Any?) { unmarkText(); editor.undo() }
    @objc func redo(_ sender: Any?) { unmarkText(); editor.redo() }
    @objc func copy(_ sender: Any?) { _ = editor.copySelection() }
    @objc func cut(_ sender: Any?) { if editor.copySelection() { delete(nil, kind: .other) } }
    @objc func paste(_ sender: Any?) {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        unmarkText()
        replaceSelection(with: s, kind: .other)
    }
    @objc func delete(_ sender: Any?) { delete(nil, kind: .other) }

    override func keyDown(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
        interpretKeyEvents([event])
    }

    // MARK: mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        unmarkText()
        let point = convert(event.locationInWindow, from: nil)
        if event.clickCount == 1, event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command, let link = link(at: point), LinkFinder.isOpenable(link.url) {
            NSWorkspace.shared.open(link.url)
            return
        }
        dragClicks = event.clickCount
        let hit = place(at: point)
        if event.modifierFlags.contains(.shift), dragClicks == 1 {
            dragAnchor = document.selection.anchor..<document.selection.anchor
        } else {
            dragAnchor = unit(at: hit.offset)
        }
        extendDrag(to: point)
    }

    /// What one step of a drag selects: a place, a word or a line.
    private func unit(at offset: Int) -> Range<Int> {
        switch dragClicks {
        case ...1: return offset..<offset
        case 2: return read { try $0.wordRange(at: offset) } ?? offset..<offset
        default: return read { try $0.lineRange(at: offset) } ?? offset..<offset
        }
    }

    private func extendDrag(to point: NSPoint) {
        let hit = place(at: point), now = unit(at: hit.offset)
        document.selection = now.lowerBound < dragAnchor.lowerBound ? LargeSelection(anchor: dragAnchor.upperBound, head: now.lowerBound)
            : LargeSelection(anchor: dragAnchor.lowerBound, head: max(now.upperBound, dragAnchor.upperBound))
        selectionChanged(upstream: dragClicks == 1 && hit.upstream)
    }

    override func mouseDragged(with event: NSEvent) {
        dragEvent = event
        extendDrag(to: convert(event.locationInWindow, from: nil))
        guard dragTimer == nil else { return }
        // Keeps scrolling while the mouse is held outside.
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            guard let self, let event = self.dragEvent else { return }
            let p = self.convert(event.locationInWindow, from: nil)
            let dy = p.y < 0 ? p.y : max(0, p.y - self.bounds.height), dx = p.x < self.gutterWidth ? p.x - self.gutterWidth : max(0, p.x - self.bounds.width)
            guard dy != 0 || dx != 0 else { return }
            if dy != 0 { self.scroll(by: min(max(dy, -300), 300)) }
            if dx != 0 { self.scroll(horizontallyBy: min(max(dx, -100), 100)) }
            self.extendDrag(to: p)
        }
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    override func mouseUp(with event: NSEvent) {
        dragTimer?.invalidate()
        dragTimer = nil
        dragEvent = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Cut", action: #selector(cut(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Paste", action: #selector(paste(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Select All", action: #selector(selectAll(_:)), keyEquivalent: "")
        menu.items.forEach { $0.target = self }
        return menu
    }

    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(cut(_:)), #selector(copy(_:)): return !document.selection.isEmpty
        case #selector(paste(_:)): return NSPasteboard.general.string(forType: .string) != nil
        default: return true
        }
    }

    // MARK: files dropped on the text open as documents

    private func droppedFiles(_ sender: NSDraggingInfo) -> [URL] {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { droppedFiles(sender).isEmpty ? [] : .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = droppedFiles(sender)
        if !files.isEmpty { onFileDrop?(files) }
        return !files.isEmpty
    }

    // MARK: links

    /// Looks for addresses in the rows on screen a moment after they stop moving.
    private func scheduleLinks() {
        guard showsLinks, linkTimer == nil, placed.contains(where: { $0.layout.links == nil }) else { return }
        linkTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.linkTimer = nil
            for p in self.placed where p.layout.links == nil {
                p.layout.links = LinkFinder.links(in: p.layout.text.string, range: NSRange(location: 0, length: p.layout.text.length))
            }
            self.window?.invalidateCursorRects(for: self)
            self.needsDisplay = true
        }
    }

    private func linkRects() -> [(NSRect, FoundLink)] {
        guard showsLinks else { return [] }
        return placed.flatMap { p in
            (p.layout.links ?? []).flatMap { link in
                p.layout.lines.indices.compactMap { i -> (NSRect, FoundLink)? in
                    let a = max(link.range.location, p.layout.lines[i].start), b = min(NSMaxRange(link.range), p.layout.lines[i].end)
                    guard a < b else { return nil }
                    let x = self.viewX(p.layout.x(of: a, in: i))
                    return (NSRect(x: x, y: p.y + CGFloat(i) * self.lineHeight, width: self.viewX(p.layout.x(of: b, in: i)) - x, height: self.lineHeight), link)
                }
            }
        }
    }

    private func link(at point: NSPoint) -> FoundLink? { linkRects().first { $0.0.contains(point) }?.1 }

    override func resetCursorRects() {
        addCursorRect(NSRect(x: gutterWidth, y: 0, width: bounds.width - gutterWidth, height: bounds.height), cursor: .iBeam)
        removeAllToolTips()
        toolTips = []
        for (rect, link) in linkRects() where rect.intersects(bounds) {
            let tip = "⌘-click to open \(link.url.absoluteString)" as NSString
            toolTips.append(tip)                       // the view does not keep it alive
            addCursorRect(rect.intersection(bounds), cursor: .pointingHand)
            addToolTip(rect, owner: tip, userData: nil)
        }
    }

    // MARK: accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    /// The text on screen: the whole of it could be gigabytes.
    override func accessibilityValue() -> Any? { placed.map(\.layout.text.string).joined(separator: "\n") }
    override func accessibilitySelectedText() -> String? {
        let r = document.selection.range
        return r.count <= 1_000_000 ? try? document.text.string(in: r) : nil
    }
    override func accessibilityInsertionPointLineNumber() -> Int { ((try? document.text.line(at: head)) ?? nil).map { $0 - 1 } ?? 0 }
}

// MARK: - input methods

/// An input method sees only the row with the caret, in UTF-16 units (see `InputWindow`).
extension LargeTextView: NSTextInputClient {
    private func inputWindow() -> InputWindow? {
        guard let at = locate(marked?.lowerBound ?? document.selection.head, upstream: upstream) else { return nil }
        return InputWindow(row: at.row, text: document.text)
    }

    private func plain(_ string: Any) -> String { (string as? NSAttributedString)?.string ?? string as? String ?? "" }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let s = plain(string)
        if let marked {
            self.marked = nil
            editor.edit(marked, with: s, kind: .composing)
            document.endGroup()
            return
        }
        let range = inputWindow()?.bytes(of: replacementRange) ?? document.selection.range
        editor.edit(range, with: s, kind: .typing)
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let s = plain(string)
        let range = marked ?? inputWindow()?.bytes(of: replacementRange) ?? document.selection.range
        guard !range.isEmpty || !s.isEmpty else { return }
        if marked == nil { document.endGroup() }
        marked = nil
        guard editor.edit(range, with: s, kind: .composing) else { return }
        let end = document.selection.head
        marked = s.isEmpty ? nil : range.lowerBound..<end
        if !s.isEmpty, let window = inputWindow() {
            let start = window.range(ofBytes: range.lowerBound..<range.lowerBound).location
            if let caret = window.bytes(of: NSRange(location: start + selectedRange.location, length: selectedRange.length)) {
                document.placeWhileComposing(LargeSelection(caret))
                selectionChanged()
            }
        }
        needsDisplay = true
    }

    func unmarkText() {
        guard marked != nil else { return }
        marked = nil
        document.endGroup()
        inputContext?.discardMarkedText()
        needsDisplay = true
    }

    func selectedRange() -> NSRange { inputWindow()?.range(ofBytes: document.selection.range) ?? NSRange(location: 0, length: 0) }
    func markedRange() -> NSRange { marked.flatMap { m in inputWindow()?.range(ofBytes: m) } ?? NSRange(location: NSNotFound, length: 0) }
    func hasMarkedText() -> Bool { marked != nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        guard let window = inputWindow(), range.location != NSNotFound else { return nil }
        let whole = window.string as NSString, r = NSIntersectionRange(range, NSRange(location: 0, length: whole.length))
        guard r.length > 0 else { return nil }
        actualRange?.pointee = r
        return NSAttributedString(string: whole.substring(with: r), attributes: [.font: font])
    }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let offset = inputWindow()?.bytes(of: range)?.lowerBound ?? head
        guard let window, let r = rect(of: offset, upstream: false) else { return .zero }
        actualRange?.pointee = range
        return window.convertToScreen(convert(r, to: nil))
    }

    func characterIndex(for point: NSPoint) -> Int {
        guard let window else { return NSNotFound }
        let offset = place(at: convert(window.convertPoint(fromScreen: point), from: nil)).offset
        return inputWindow()?.range(ofBytes: offset..<offset).location ?? NSNotFound
    }
}
