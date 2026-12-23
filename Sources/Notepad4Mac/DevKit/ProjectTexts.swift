#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// The project's text files as editable text. The code editor and the inspector both change a file through its one text view here, so ⌘Z takes back
/// their changes in the order they were made.
final class ProjectTexts: NSObject, NSTextViewDelegate {
    let undo = UndoManager()
    /// A text was changed, by typing, by the inspector or by undo.
    var onChange: ((_ name: String, _ byInspector: Bool) -> Void)?
    /// Makes the text view of a file; the code editor sets the one with line numbers and colours.
    var makeView: () -> NSTextView = { NSTextView(usingTextLayoutManager: false) }   // TextKit 2 does not report what undo changes

    private let project: SkinProject
    private var views: [String: NSTextView] = [:]
    private var isInspecting = false, isReloading = false
    /// The last change of the inspector: more of the same within a second becomes one undo step with it.
    private var lastStep: (name: String, time: Date)?

    init(project: SkinProject) {
        self.project = project
        super.init()
    }

    func view(for name: String) -> NSTextView {
        if let view = views[name] { return view }
        let view = makeView()
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.smartInsertDeleteEnabled = false
        view.string = project.text(of: name)?.string ?? ""
        view.delegate = self
        views[name] = view
        return view
    }

    /// Changes values. `step` names what is being changed.
    func change(_ edits: [(name: String, edit: TextEdit)], step: String) {
        guard !edits.isEmpty else { return }
        views.values.forEach { $0.breakUndoCoalescing() }
        undo.closeGroups()
        if let last = lastStep, last.name == step, Date().timeIntervalSince(last.time) < 1, undo.canUndo { undo.undo() }
        // One change can be several edits, and in more than one file. The marks around them make undo and redo count as the inspector's work too.
        undo.beginUndoGrouping()
        markInspecting()
        isInspecting = true
        for (name, edit) in edits {
            let view = view(for: name), range = NSRange(edit.range)
            guard view.shouldChangeText(in: range, replacementString: edit.replacement) else { continue }
            view.textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: edit.replacement, attributes: view.typingAttributes))
            view.didChangeText()
        }
        isInspecting = false
        markInspecting()
        undo.setActionName("Change")
        undo.closeGroups()
        lastStep = (step, Date())
    }

    private func markInspecting() {
        undo.registerUndo(withTarget: self) { texts in
            // Undo runs the marks at both ends of a change: the first one switches this on, and it is switched off when undo is done.
            texts.isInspecting = true
            DispatchQueue.main.async { texts.isInspecting = false }
            texts.markInspecting()
        }
    }

    /// Takes over what another program or `SkinProject.resolve` changed. Older steps would no longer fit, so they are forgotten.
    func reload() {
        isReloading = true
        defer { isReloading = false }
        for (name, view) in views {
            let text = project.text(of: name)?.string ?? ""
            guard view.string != text else { continue }
            let selection = view.selectedRange()
            view.string = text
            view.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
            undo.removeAllActions()
            lastStep = nil
        }
    }

    // MARK: text views

    func undoManager(for view: NSTextView) -> UndoManager? { undo }

    func textDidChange(_ notification: Notification) {
        guard !isReloading, let view = notification.object as? NSTextView, let name = views.first(where: { $0.value === view })?.key else { return }
        if !isInspecting { lastStep = nil }
        onChange?(name, isInspecting)
    }
}

private extension UndoManager {
    /// Ends the undo step that is open. The one the undo manager opens by itself lasts until the next event, which can take in several changes.
    func closeGroups() { while groupingLevel > 0 { endUndoGrouping() } }
}
#endif
