import AppKit
import NotepadCore

/// A small palette: type to filter (fuzzy), arrows to move, Return to choose, Escape to cancel.
final class QuickPickPanel: NSPanel, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = QuickPickPanel()

    private let field = NSTextField()
    private let table = NSTableView()
    private var items: [(label: String, detail: String)] = []
    private var shown: [(index: Int, positions: [Int])] = []
    private var completion: (@Sendable (Int?) -> Void)?

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 340), styleMask: [.titled, .fullSizeContentView, .utilityWindow],
                   backing: .buffered, defer: true)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        level = .floating
        animationBehavior = .none

        field.frame = NSRect(x: 12, y: 340 - 44, width: 536, height: 28)
        field.font = .systemFont(ofSize: 15)
        field.focusRingType = .none
        field.delegate = self
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 340 - 52))
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.width = 540
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 24
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(choose)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 340))
        content.addSubview(field)
        content.addSubview(scroll)
        contentView = content
    }

    override var canBecomeKey: Bool { true }

    /// `completion` gets the index in `items` that was chosen, or nil. Must be called on the main thread.
    func show(items: [(String, String)], placeholder: String, completion: @escaping @Sendable (Int?) -> Void) {
        finish(nil)
        self.items = items.map { (label: $0.0, detail: $0.1) }
        self.completion = completion
        field.stringValue = ""
        field.placeholderString = placeholder
        refilter()
        if let parent = ActionRouter.shared.activeController?.window {
            setFrameOrigin(NSPoint(x: parent.frame.midX - frame.width / 2, y: parent.frame.maxY - 90 - frame.height))
        } else { center() }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
    }

    private func refilter() {
        let ranked = FuzzyMatcher.rank(query: field.stringValue, candidates: items.map { $0.label + " " + $0.detail })
        shown = ranked.prefix(200).map { ($0.index, $0.positions) }
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
    }

    func controlTextDidChange(_ obj: Notification) { refilter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): move(1); return true
        case #selector(NSResponder.moveUp(_:)): move(-1); return true
        case #selector(NSResponder.insertNewline(_:)): choose(); return true
        case #selector(NSResponder.cancelOperation(_:)): finish(nil); return true
        default: return false
        }
    }

    private func move(_ delta: Int) {
        guard !shown.isEmpty else { return }
        let next = min(max(table.selectedRow + delta, 0), shown.count - 1)
        table.selectRowIndexes([next], byExtendingSelection: false)
        table.scrollRowToVisible(next)
    }

    @objc private func choose() {
        guard table.selectedRow >= 0, table.selectedRow < shown.count else { return finish(nil) }
        finish(shown[table.selectedRow].index)
    }

    override func resignKey() {
        super.resignKey()
        finish(nil)
    }

    private func finish(_ index: Int?) {
        let done = completion
        completion = nil
        orderOut(nil)
        done?(index)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[shown[row].index]
        let text = NSMutableAttributedString(string: item.label, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        if !item.detail.isEmpty { text.append(NSAttributedString(string: "  " + item.detail, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])) }
        for p in shown[row].positions where p < item.label.count {
            text.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 13), range: NSRange(location: p, length: 1))
        }
        let label = NSTextField(labelWithAttributedString: text)
        label.lineBreakMode = .byTruncatingTail
        return label
    }
}
