import Foundation
import NotepadCore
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

/// Text files that register their own undo, as the text views of the DevKit do.
@MainActor private final class Files {
    let steps = ProjectSteps()
    var texts: [SkinTextFile: String]
    var time = Date(timeIntervalSince1970: 0)
    init(_ texts: [SkinTextFile: String]) { self.texts = texts }

    private func replace(_ file: SkinTextFile, _ text: String) {
        let old = texts[file]
        steps.undo.registerUndo(withTarget: self) { files in MainActor.assumeIsolated { files.replace(file, old ?? "") } }
        texts[file] = text
    }

    private func apply(_ edits: [(SkinTextFile, TextEdit)]) {
        for (file, edit) in edits {
            let text = texts[file] ?? ""
            #expect(edit.range.upperBound <= text.utf16.count, "an edit outside of the text")
            guard edit.range.upperBound <= text.utf16.count else { return }
            replace(file, SkinValueEditor.apply([edit], to: text))
        }
    }

    func set(_ step: String, _ values: [(String, String)], in file: SkinTextFile = .notepad) {
        time += 0.03
        steps.change(step, at: time, edits: {
            var text = texts[file] ?? ""
            return values.compactMap { key, value in
                guard SkinIni(text: text).value(key) != value else { return nil }
                let edit = SkinValueEditor.set(key, to: value, in: text)
                text = SkinValueEditor.apply([edit], to: text)
                return (file, edit)
            }
        }, apply: apply)
    }

    func color(_ color: ThemeColor, _ hex: UInt32) {
        time += 0.03
        steps.change("\(color)", at: time, edits: {
            let explained = SkinPalette.explain(pledit: texts[.pledit].map(SkinIni.init(text:)), notepad: texts[.notepad].map(SkinIni.init(text:)), fallback: .light)
            return SkinValueEditor.edits(setting: color, to: RGB(hex: hex), texts: texts, explained: explained).flatMap { file, list in list.map { (file, $0) } }
        }, apply: apply)
    }
}

@MainActor struct ProjectStepsTests {
    @Test func draggingAColourThatIsNotSetYetWritesItOnce() {
        let start = [SkinTextFile.pledit: "Current=#FF0000\n"], files = Files(start), once = Files(start)
        for hex in [0x101112, 0x202122, 0x303132] as [UInt32] { files.color(.page, hex) }
        once.color(.page, 0x303132)
        #expect(files.texts == once.texts && files.texts != start)
        files.steps.undo.undo()
        #expect(files.texts == start && !files.steps.undo.canUndo)
    }

    @Test func aValueThatGetsLongerLeavesTheNextLineAlone() {
        let files = Files([.notepad: "FontSize=9\r\nEditorFont=Monaco\r\n"])
        for value in ["10", "11"] { files.set("FontSize", [("FontSize", value)]) }
        #expect(files.texts[.notepad] == "FontSize=11\r\nEditorFont=Monaco\r\n")
    }

    @Test func aStepOfTwoValuesKeepsTheOneThatDidNotChangeAgain() {
        let files = Files([.notepad: "X=-5\nY=0\n"])
        files.set("move", [("X", "-15"), ("Y", "7")])
        files.set("move", [("X", "-105"), ("Y", "7")])
        #expect(files.texts[.notepad] == "X=-105\nY=7\n")
    }

    @Test func goingBackToTheOldValueLeavesNothingToUndo() {
        let files = Files([.notepad: "A=1\n"])
        files.set("A", [("A", "2")])
        files.set("A", [("A", "1")])
        #expect(files.texts[.notepad] == "A=1\n" && !files.steps.undo.canUndo)
    }

    @Test func afterUndoTheSameChangeIsANewStep() {
        let files = Files([.notepad: "A=1\nB=1\n"])
        files.set("A", [("A", "2")])
        files.set("B", [("B", "2")])
        files.steps.undo.undo()
        files.set("B", [("B", "3")])
        #expect(files.texts[.notepad] == "A=2\nB=3\n")
        files.steps.undo.undo()
        #expect(files.texts[.notepad] == "A=2\nB=1\n")
    }

    @Test func changesFarApartAreStepsOfTheirOwn() {
        let files = Files([.notepad: "A=1\n"])
        files.set("A", [("A", "2")])
        files.time += 2
        files.set("A", [("A", "3")])
        files.steps.undo.undo()
        #expect(files.texts[.notepad] == "A=2\n")
    }
}
