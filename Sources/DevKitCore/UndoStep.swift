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
