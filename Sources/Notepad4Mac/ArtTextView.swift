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

    /// Plugin-controlled editing aids (`n4m.editor.setOption`).
    var highlightsCurrentLine = false { didSet { if oldValue != highlightsCurrentLine { needsDisplay = true } } }
    var autoIndent = false
    var autoCloseBrackets = false

    /// View > Continue Lists: Return on a bullet or numbered item starts the next one.
    var continuesLists = false

    private(set) lazy var linkController = LinkController(textView: self)
    /// The tool tip texts of the rectangles added in `resetCursorRects` (AppKit keeps only a pointer to each).
    private var toolTipTexts: [LinkToolTip] = []

    override func draw(_ dirtyRect: NSRect) { SkinFont.render { super.draw(dirtyRect) } }

    // MARK: links (⌘-click opens an underlined address)

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 1, event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command,
           let link = linkController.link(at: convert(event.locationInWindow, from: nil)), LinkFinder.isOpenable(link.url) {
            NSWorkspace.shared.open(link.url)
            return
        }
        super.mouseDown(with: event)
    }

    /// The link pointer and a tool tip over each address that is on screen.
    func linksChanged() { window?.invalidateCursorRects(for: self) }

    override func resetCursorRects() {
        super.resetCursorRects()
        removeAllToolTips()
        toolTipTexts = []
        let visible = visibleRect
        for (rect, link) in linkController.rects() where rect.intersects(visible) {
            let tip = LinkToolTip(link.url)
            toolTipTexts.append(tip)
            addCursorRect(rect.intersection(visible), cursor: .pointingHand)
            addToolTip(rect, owner: self, userData: Unmanaged.passUnretained(tip).toOpaque())
        }
    }

    // MARK: lists

    /// Handles Return on a list line. False when the line is not a list item (or the caret is not after its marker).
    private func continueList(at caret: Int) -> Bool {
        let ns = string as NSString
        var line = ns.lineRange(for: NSRange(location: caret, length: 0))
        guard line.length <= 1000 else { return false }
        while line.length > 0, [0x0A, 0x0D].contains(ns.character(at: line.location + line.length - 1)) { line.length -= 1 }
        switch ListContinuation.newline(line: ns.substring(with: line), caret: caret - line.location) {
        case .none:
            return false
        case let .insert(text):
            insertText(text, replacementRange: NSRange(location: caret, length: 0))
        case let .clear(length):
            insertText("", replacementRange: NSRange(location: line.location, length: length))
        }
        return true
    }

    // MARK: current line

    private func currentLineRect() -> NSRect? {
        guard highlightsCurrentLine, selectedRange().length == 0, let lm = layoutManager, let container = textContainer else { return nil }
        let ns = string as NSString
        let caret = selectedRange().location
        if caret >= ns.length {
            // At the very end: the last line, which is empty when the text ends with a line break (or is empty).
            let extra = lm.extraLineFragmentRect
            if extra.height > 0 { return NSRect(x: 0, y: extra.minY + textContainerOrigin.y, width: bounds.width, height: extra.height) }
            guard lm.numberOfGlyphs > 0 else { return nil }
        }
        let paragraph = ns.paragraphRange(for: NSRange(location: min(caret, max(0, ns.length - 1)), length: 0))
        let glyphs = lm.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
        guard glyphs.length > 0 else { return nil }
        let r = lm.boundingRect(forGlyphRange: glyphs, in: container)
        return NSRect(x: 0, y: r.minY + textContainerOrigin.y, width: bounds.width, height: r.height)
    }

    // MARK: auto indent and auto close

    private func character(at index: Int) -> Character? {
        let ns = string as NSString
        guard index >= 0, index < ns.length else { return nil }
        return ns.substring(with: ns.rangeOfComposedCharacterSequence(at: index)).first
    }

    private func characterBefore(_ index: Int) -> Character? {
        let ns = string as NSString
        guard index > 0, index <= ns.length else { return nil }
        return ns.substring(with: ns.rangeOfComposedCharacterSequence(at: index - 1)).first
    }

    override func insertNewline(_ sender: Any?) {
        let sel = selectedRange()
        if continuesLists, sel.length == 0, !hasMarkedText(), continueList(at: sel.location) { return }
        guard autoIndent, sel.length == 0, !hasMarkedText() else { super.insertNewline(sender); return }
        let ns = string as NSString
        let lineStart = ns.lineRange(for: NSRange(location: sel.location, length: 0)).location
        let prefix = ns.substring(with: NSRange(location: lineStart, length: sel.location - lineStart))
        let r = AutoEdit.newline(linePrefix: prefix, before: characterBefore(sel.location), after: character(at: sel.location), unit: AutoEdit.indentUnit(forLine: prefix))
        insertText(r.text, replacementRange: sel)
        if r.caretFromEnd > 0 { setSelectedRange(NSRange(location: selectedRange().location - r.caretFromEnd, length: 0)) }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let sel = selectedRange()
        guard autoCloseBrackets, sel.length == 0, !hasMarkedText(), let typed = (string as? String)?.first, (string as? String)?.count == 1 else {
            super.insertText(string, replacementRange: replacementRange); return
        }
        switch AutoEdit.typed(typed, before: characterBefore(sel.location), after: character(at: sel.location)) {
        case let .insertPair(pair):
            super.insertText(pair, replacementRange: replacementRange)
            setSelectedRange(NSRange(location: selectedRange().location - 1, length: 0))
        case .skipOver: setSelectedRange(NSRange(location: sel.location + 1, length: 0))
        case .nothing: super.insertText(string, replacementRange: replacementRange)
        }
    }

    override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        if autoCloseBrackets, sel.length == 0, !hasMarkedText(), AutoEdit.deletesPair(before: characterBefore(sel.location), after: character(at: sel.location)) {
            insertText("", replacementRange: NSRange(location: sel.location - 1, length: 2))
            return
        }
        super.deleteBackward(sender)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        if let line = currentLineRect(), line.intersects(rect) {
            let x = AppearanceManager.shared.extras, t = AppearanceManager.shared.theme
            Crisp.fill(line, (x.lineHighlight ?? t.page.mixed(with: t.pageText, 0.07)).nsColor)
        }
        let v = visibleRect
        Self.drawArt(visible: v, document: NSRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, v.height)))
    }

    /// The skin's pictures: fixed ones in the visible area, scrolling ones in the whole document, so they move with the text.
    static func drawArt(visible v: NSRect, document: NSRect) {
        guard let art = SkinStore.shared.art, SkinStore.shared.showsArt, art.hasBackdrop else { return }
        let strength = strengthOverride ?? art.strength
        var placed: [NSRect] = []
        for slot in drawOrder {
            guard let sprite = art.corners[slot], let placement = art.placements[slot] else { continue }
            let area = placement.scrolls ? document : v
            guard let f = placement.frame(spriteWidth: Int(sprite.size.width), spriteHeight: Int(sprite.size.height),
                                          areaWidth: Int(area.width), areaHeight: Int(area.height)) else { continue }   // too small a window: show nothing
            let r = NSRect(x: area.minX + CGFloat(f.x), y: area.minY + CGFloat(f.y), width: CGFloat(f.width), height: CGFloat(f.height))   // flipped view: minY is the top
            guard !placed.contains(where: { $0.intersects(r) }) else { continue }   // never two pictures on top of each other
            placed.append(r)
            Crisp.sprite(sprite, at: r.origin, alpha: strength, scale: placement.scale)
        }
    }
}

/// Keeps a link's address alive for the tool tip rectangle that shows it.
final class LinkToolTip: NSObject {
    let text: String
    init(_ url: URL) { text = "⌘-click to open \(url.absoluteString)" }
}

extension ArtTextView: NSViewToolTipOwner {
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        guard let data else { return "" }
        return Unmanaged<LinkToolTip>.fromOpaque(data).takeUnretainedValue().text
    }
}
