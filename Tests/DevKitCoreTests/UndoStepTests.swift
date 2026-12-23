import Foundation
import Testing
@testable import DevKitCore

@MainActor struct UndoStepTests {
    private final class Log { var undone: [String] = [] }

    private func register(_ name: String, _ undo: UndoManager, _ log: Log) { undo.registerUndo(withTarget: log) { $0.undone.append(name) } }

    @Test func aStepLeavesTheUndoManagerReadyForTheNextChange() {
        let undo = UndoManager(), log = Log()
        undo.oneStep { register("inspector", undo, log); register("inspector too", undo, log) }
        // The undo manager must open a step by itself again when something is typed, also when no event came in between.
        #expect(undo.groupsByEvent && undo.groupingLevel == 0)
        register("typed", undo, log)
        #expect(undo.groupingLevel == 1)
        undo.undo()
        #expect(log.undone == ["typed"])
        undo.undo()
        #expect(log.undone == ["typed", "inspector too", "inspector"])
        #expect(!undo.canUndo)
    }

    @Test func twoStepsInARowStayTwoSteps() {
        let undo = UndoManager(), log = Log()
        for name in ["a", "b"] { undo.oneStep { register(name, undo, log) } }
        undo.undo()
        #expect(log.undone == ["b"])
    }
}
