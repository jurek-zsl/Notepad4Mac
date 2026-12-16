import AppKit
import NotepadCore

/// Query, replacement and options kept for the whole app session; Find Next (Cmd+G) reuses them.
final class SearchSession {
    static let shared = SearchSession()
    var query = ""
    var replacement = ""
    var options = FindOptions(matchCase: false, wrapAround: true, backwards: false)
}

/// Find / Replace dialog: a small non-modal utility panel like Notepad's.
final class FindReplacePanel: NSPanel {
    static let shared = FindReplacePanel()

    private let findField = NSTextField()
    private let replaceField = NSTextField()
    private let replaceLabel = NSTextField(labelWithString: "Replace with:")
    private let matchCase = NSButton(checkboxWithTitle: "Match case", target: nil, action: nil)
    private let wrap = NSButton(checkboxWithTitle: "Wrap around", target: nil, action: nil)
    private let up = NSButton(radioButtonWithTitle: "Up", target: nil, action: nil)
    private let down = NSButton(radioButtonWithTitle: "Down", target: nil, action: nil)
    private let findNextButton = NSButton(title: "Find Next", target: nil, action: nil)
    private let replaceButton = NSButton(title: "Replace", target: nil, action: nil)
    private let replaceAllButton = NSButton(title: "Replace All", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private var heightConstraint: NSLayoutConstraint!

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 440, height: 130),
                   styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        build()
    }

    private func build() {
        let findLabel = NSTextField(labelWithString: "Find what:")
        [findLabel, replaceLabel].forEach { $0.alignment = .right; $0.font = .systemFont(ofSize: 12) }
        [findField, replaceField].forEach { $0.font = .systemFont(ofSize: 12) }
        [matchCase, wrap, up, down].forEach { ($0 as NSButton).font = .systemFont(ofSize: 12) }
        up.target = self; up.action = #selector(directionChanged)
        down.target = self; down.action = #selector(directionChanged)

        let grid = NSGridView(views: [[findLabel, findField], [replaceLabel, replaceField]])
        grid.column(at: 0).width = 84
        grid.column(at: 1).width = 200
        grid.rowSpacing = 8
        grid.columnSpacing = 8

        let options = NSStackView(views: [NSStackView(views: [matchCase, wrap]), NSStackView(views: [up, down])])
        (options.views[0] as? NSStackView)?.orientation = .vertical
        (options.views[0] as? NSStackView)?.alignment = .leading
        (options.views[1] as? NSStackView)?.orientation = .horizontal
        options.orientation = .horizontal
        options.spacing = 24
        let left = NSStackView(views: [grid, options])
        left.orientation = .vertical
        left.alignment = .leading
        left.spacing = 10

        let buttons = NSStackView(views: [findNextButton, replaceButton, replaceAllButton, cancelButton])
        buttons.orientation = .vertical
        buttons.spacing = 6
        for b in [findNextButton, replaceButton, replaceAllButton, cancelButton] {
            b.widthAnchor.constraint(equalToConstant: 96).isActive = true
            b.font = .systemFont(ofSize: 12)
        }
        findNextButton.target = self; findNextButton.action = #selector(findNext)
        findNextButton.keyEquivalent = "\r"
        replaceButton.target = self; replaceButton.action = #selector(replaceOne)
        replaceAllButton.target = self; replaceAllButton.action = #selector(replaceEverything)
        cancelButton.target = self; cancelButton.action = #selector(cancel)
        cancelButton.keyEquivalent = "\u{1b}"

        let root = NSStackView(views: [left, buttons])
        root.orientation = .horizontal
        root.alignment = .top
        root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        root.translatesAutoresizingMaskIntoConstraints = false
        contentView = NSView()
        contentView?.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: contentView!.topAnchor),
            root.leadingAnchor.constraint(equalTo: contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: contentView!.trailingAnchor),
            root.bottomAnchor.constraint(equalTo: contentView!.bottomAnchor),
        ])
    }

    func present(replace: Bool) {
        let s = SearchSession.shared
        if let c = ActionRouter.shared.activeController, let editor = Optional(c.editor) {
            let sel = editor.textView.selectedRange()
            if sel.length > 0, sel.length < 200, !(editor.text as NSString).substring(with: sel).contains("\n") {
                s.query = (editor.text as NSString).substring(with: sel)
            }
        }
        findField.stringValue = s.query
        replaceField.stringValue = s.replacement
        matchCase.state = s.options.matchCase ? .on : .off
        wrap.state = s.options.wrapAround ? .on : .off
        up.state = s.options.backwards ? .on : .off
        down.state = s.options.backwards ? .off : .on
        replaceLabel.isHidden = !replace
        replaceField.isHidden = !replace
        replaceButton.isHidden = !replace
        replaceAllButton.isHidden = !replace
        title = replace ? "Replace" : "Find"
        contentView?.layoutSubtreeIfNeeded()
        setContentSize(contentView?.fittingSize ?? frame.size)
        if !isVisible { center() }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(findField)
        findField.selectText(nil)
    }

    private func commit() {
        let s = SearchSession.shared
        s.query = findField.stringValue
        s.replacement = replaceField.stringValue
        s.options.matchCase = matchCase.state == .on
        s.options.wrapAround = wrap.state == .on
        s.options.backwards = up.state == .on
    }

    @objc private func directionChanged(_ sender: NSButton) {
        up.state = sender === up ? .on : .off
        down.state = sender === down ? .on : .off
    }

    private var target: NotepadWindowController? { ActionRouter.shared.activeController }

    @objc private func findNext() { commit(); target?.findNext(backwards: nil) }
    @objc private func replaceOne() { commit(); target?.replaceCurrent() }
    @objc private func replaceEverything() { commit(); target?.replaceAll() }
    @objc private func cancel() { orderOut(nil) }
}

extension NotepadWindowController {
    private func alert(_ message: String) {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "OK")
        a.runModal()
    }

    /// Selects the next match after the selection (before it when searching up). `backwards` overrides the saved direction.
    func findNext(backwards: Bool?) {
        let s = SearchSession.shared
        guard !s.query.isEmpty else { FindReplacePanel.shared.present(replace: false); return }
        var options = s.options
        if let backwards { options.backwards = backwards }
        let tv = editor.textView
        let sel = tv.selectedRange()
        let from = options.backwards ? sel.location : NSMaxRange(sel)
        guard let found = FindEngine.find(s.query, in: tv.string, from: from, options: options) else {
            alert("Cannot find \"\(s.query)\"")
            return
        }
        tv.setSelectedRange(found)
        tv.scrollRangeToVisible(found)
        tv.showFindIndicator(for: found)
    }

    /// Replaces the selection if it is a match, then moves to the next one.
    func replaceCurrent() {
        let s = SearchSession.shared
        guard !s.query.isEmpty else { return }
        let tv = editor.textView
        let sel = tv.selectedRange()
        if FindEngine.selectionMatches(s.query, in: tv.string, range: sel, matchCase: s.options.matchCase),
           tv.shouldChangeText(in: sel, replacementString: s.replacement) {
            tv.textStorage?.replaceCharacters(in: sel, with: s.replacement)
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: sel.location + (s.replacement as NSString).length, length: 0))
        }
        var forward = s.options
        forward.backwards = false
        let from = tv.selectedRange().location
        if let found = FindEngine.find(s.query, in: tv.string, from: from, options: forward) {
            tv.setSelectedRange(found)
            tv.scrollRangeToVisible(found)
        } else {
            alert("Cannot find \"\(s.query)\"")
        }
    }

    /// One undoable edit for the whole replacement.
    func replaceAll() {
        let s = SearchSession.shared
        guard !s.query.isEmpty else { return }
        let tv = editor.textView
        let result = FindEngine.replaceAll(s.query, with: s.replacement, in: tv.string, matchCase: s.options.matchCase)
        guard result.count > 0 else { alert("Cannot find \"\(s.query)\""); return }
        let whole = NSRange(location: 0, length: (tv.string as NSString).length)
        if tv.shouldChangeText(in: whole, replacementString: result.text) {
            tv.textStorage?.replaceCharacters(in: whole, with: result.text)
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: 0, length: 0))
        }
        alert("Replaced \(result.count) occurrence\(result.count == 1 ? "" : "s").")
    }

    func insertTimeDate() {
        let f = DateFormatter()
        f.locale = .current
        f.timeStyle = .short
        f.dateStyle = .short
        let text = f.string(from: Date())
        editor.textView.insertText(text, replacementRange: editor.textView.selectedRange())
    }

    func goToLine() {
        let a = NSAlert()
        a.messageText = "Go To Line"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 180, height: 22))
        field.placeholderString = "Line number"
        a.accessoryView = field
        a.addButton(withTitle: "Go To")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let tv = editor.textView
        guard let line = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), line >= 1,
              let offset = FindEngine.utf16Offset(ofLine: line, in: tv.string) else {
            alert("The line number is beyond the total number of lines")
            return
        }
        tv.setSelectedRange(NSRange(location: offset, length: 0))
        tv.scrollRangeToVisible(NSRange(location: offset, length: 0))
        window?.makeFirstResponder(tv)
    }
}
