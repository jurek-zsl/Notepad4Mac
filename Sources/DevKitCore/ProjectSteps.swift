import Foundation

extension UndoManager {
    /// Makes what `body` registers one undo step. The undo manager must not open a step of its own around it: that one would stay open until the
    /// next event and take in later changes, and closing it early makes the undo manager refuse the next change that is typed.
    public func oneStep(_ body: () -> Void) {
        let automatic = groupsByEvent
        groupsByEvent = false
        beginUndoGrouping()
        body()
        endUndoGrouping()
        groupsByEvent = automatic
    }
}

/// The undo steps of a project. Changes with the same name that follow each other within a second, like the ticks of a colour that is being
/// dragged, become one step.
@preconcurrency @MainActor public final class ProjectSteps: NSObject {
    public let undo = UndoManager()
    private var last: (name: String, time: Date)?
    private var isTakingBack = false

    public override init() {
        super.init()
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(undone), name: name, object: undo)
        }
    }

    /// After ⌘Z the step before the last one is on top, which must stay as it is.
    @objc private func undone() { if !isTakingBack { last = nil } }

    /// Makes one step of what `edits` returns. It is asked after an earlier change of the same step was taken back, so the edits are for the text
    /// as it is when they are applied.
    public func change<Edit>(_ name: String, at time: Date = Date(), edits: () -> [Edit], apply: ([Edit]) -> Void) {
        if let last, last.name == name, time.timeIntervalSince(last.time) < 1, undo.canUndo {
            isTakingBack = true
            undo.undo()
            isTakingBack = false
        }
        last = nil
        let new = edits()
        guard !new.isEmpty else { return }
        undo.oneStep { apply(new) }
        last = (name, time)
    }

    /// The next change starts a new step.
    public func endStep() { last = nil }
}
