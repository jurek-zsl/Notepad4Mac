import AppKit
import NotepadCore

/// Query, replacement and options kept for the whole app session; Find Next (Cmd+G) reuses them.
final class SearchSession {
    static let shared = SearchSession()
    var query = ""
    var replacement = ""
    var options = FindOptions(matchCase: false, wrapAround: true, backwards: false)
}

/// Find / Replace dialog: a small non-modal panel like Notepad's, drawn with the app's own flat controls so it follows
/// the light, dark and skin themes.
final class FindReplacePanel: NSPanel {
    static let shared = FindReplacePanel()

    private let findField = FlatField()
    private let replaceField = FlatField()
    private let findLabel = ThemedLabel("Find what:")
    private let replaceLabel = ThemedLabel("Replace with:")
    private let matchCase = FlatToggle(title: "Match case")
    private let wrap = FlatToggle(title: "Wrap around")
    private let up = FlatToggle(title: "Up", isRadio: true)
    private let down = FlatToggle(title: "Down", isRadio: true)
    private let findNextButton = FlatButton(title: "Find Next", isDefault: true)
    private let replaceButton = FlatButton(title: "Replace")
    private let replaceAllButton = FlatButton(title: "Replace All")
    private let cancelButton = FlatButton(title: "Cancel")
    private let grid = NSGridView()
    private lazy var titleBar = DialogTitleBar { [weak self] in self?.orderOut(nil) }

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 440, height: 150), styleMask: [.borderless], backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        hasShadow = true
        animationBehavior = .none
        build()
        applyThemeColors()
        NotificationCenter.default.addObserver(self, selector: #selector(applyThemeColors), name: .themeDidChange, object: nil)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    @objc private func applyThemeColors() { backgroundColor = AppearanceManager.shared.theme.menuStrip.nsColor }

    private func build() {
        [findLabel, replaceLabel].forEach { $0.alignment = .right }
        findField.onReturn = { [weak self] in self?.findNext() }
        replaceField.onReturn = { [weak self] in self?.findNext() }
        for toggle in [up, down] { toggle.onChange = { [weak self] _ in self?.directionChanged(toggle) } }

        grid.addRow(with: [findLabel, findField])
        grid.addRow(with: [replaceLabel, replaceField])
        for field in [findField, replaceField] { field.widthAnchor.constraint(equalToConstant: 200).isActive = true }
        grid.rowSpacing = 8
        for row in 0..<2 { grid.row(at: row).height = 22; grid.row(at: row).yPlacement = .center }
        grid.columnSpacing = 8

        let checks = NSStackView(views: [matchCase, wrap])
        checks.orientation = .vertical
        checks.alignment = .leading
        checks.spacing = 4
        let direction = NSStackView(views: [up, down])
        direction.orientation = .horizontal
        direction.spacing = 14
        let options = NSStackView(views: [checks, direction])
        options.orientation = .horizontal
        options.alignment = .top
        options.spacing = 24
        let left = NSStackView(views: [grid, options])
        left.orientation = .vertical
        left.alignment = .leading
        left.spacing = 12

        let buttons = NSStackView(views: [findNextButton, replaceButton, replaceAllButton, cancelButton])
        buttons.orientation = .vertical
        buttons.spacing = 6
        for b in [findNextButton, replaceButton, replaceAllButton, cancelButton] { b.widthAnchor.constraint(equalToConstant: 96).isActive = true }
        findNextButton.onClick = { [weak self] in self?.findNext() }
        replaceButton.onClick = { [weak self] in self?.replaceOne() }
        replaceAllButton.onClick = { [weak self] in self?.replaceEverything() }
        cancelButton.onClick = { [weak self] in self?.orderOut(nil) }

        let body = NSStackView(views: [left, buttons])
        body.orientation = .horizontal
        body.alignment = .top
        body.spacing = 16
        body.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 20, right: 14)

        let root = ThemedView(background: { $0.menuStrip })
        root.translatesAutoresizingMaskIntoConstraints = true
        let frame = FrameOverlay()
        [titleBar, body, frame].forEach { v in v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: root.topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            frame.topAnchor.constraint(equalTo: root.topAnchor),
            frame.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            frame.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            frame.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        contentView = root
    }

    func present(replace: Bool) {
        let s = SearchSession.shared
        if let large = ActionRouter.shared.activeController?.editor.large {
            if let selected = large.shortSelection { s.query = selected }
        } else if let c = ActionRouter.shared.activeController, let editor = Optional(c.editor) {
            let sel = editor.textView.selectedRange()
            if sel.length > 0, sel.length < 200, !(editor.text as NSString).substring(with: sel).contains("\n") {
                s.query = (editor.text as NSString).substring(with: sel)
            }
        }
        findField.stringValue = s.query
        replaceField.stringValue = s.replacement
        matchCase.isOn = s.options.matchCase
        wrap.isOn = s.options.wrapAround
        up.isOn = s.options.backwards
        down.isOn = !s.options.backwards
        grid.row(at: 1).isHidden = !replace
        replaceButton.isHidden = !replace
        replaceAllButton.isHidden = !replace
        titleBar.title = replace ? "Replace" : "Find"
        grid.column(at: 0).width = ceil(max(findLabel.intrinsicContentSize.width, replaceLabel.intrinsicContentSize.width)) + 2   // follows the skin's font
        contentView?.needsLayout = true
        contentView?.layoutSubtreeIfNeeded()
        setContentSize(contentView?.fittingSize ?? frame.size)
        if !isVisible { center() }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(findField.textField)
        findField.textField.selectText(nil)
    }

    private func commit() {
        let s = SearchSession.shared
        s.query = findField.stringValue
        s.replacement = replaceField.stringValue
        s.options.matchCase = matchCase.isOn
        s.options.wrapAround = wrap.isOn
        s.options.backwards = up.isOn
    }

    private func directionChanged(_ sender: FlatToggle) {
        up.isOn = sender === up
        down.isOn = sender === down
    }

    private var target: NotepadWindowController? { ActionRouter.shared.activeController }

    private func findNext() { commit(); target?.findNext(backwards: nil) }
    private func replaceOne() { commit(); target?.replaceCurrent() }
    private func replaceEverything() { commit(); target?.replaceAll() }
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
        if let large = editor.large {
            if large.find(s.query, options: options) == false { alert("Cannot find \"\(s.query)\"") }
            return
        }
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
        if let large = editor.large {
            large.replaceSelection(s.query, with: s.replacement, matchCase: s.options.matchCase)
            var forward = s.options
            forward.backwards = false
            if large.find(s.query, options: forward) == false { alert("Cannot find \"\(s.query)\"") }
            return
        }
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
        if let large = editor.large {
            guard let count = large.replaceAll(s.query, with: s.replacement, matchCase: s.options.matchCase) else { return }
            alert(count == 0 ? "Cannot find \"\(s.query)\"" : "Replaced \(count) occurrence\(count == 1 ? "" : "s").")
            return
        }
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
        if let large = editor.large { large.edit(large.document.selection.range, with: Self.timeDateStamp(), kind: .other); return }
        editor.textView.insertText(Self.timeDateStamp(), replacementRange: editor.textView.selectedRange())
    }

    static func timeDateStamp(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.timeStyle = .short
        f.dateStyle = .short
        return f.string(from: date)
    }

    /// A file whose first line is `.LOG` gets the time and date added at its end every time it is opened, with the caret
    /// after it. The text counts as edited, as in Notepad, so closing asks whether to save.
    func appendLogStampIfNeeded() {
        guard let suffix = LogMode.stampSuffix(for: editor.text, stamp: Self.timeDateStamp()) else { return }
        let view = editor.textView
        let end = (view.string as NSString).length
        view.insertText(suffix, replacementRange: NSRange(location: end, length: 0))
        let newEnd = (view.string as NSString).length
        view.setSelectedRange(NSRange(location: newEnd, length: 0))
        view.scrollRangeToVisible(NSRange(location: newEnd, length: 0))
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
        if let large = editor.large {
            guard let line = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), line >= 1, large.goTo(line: line) else {
                alert("The line number is beyond the total number of lines")
                return
            }
            window?.makeFirstResponder(large.textView)
            return
        }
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
