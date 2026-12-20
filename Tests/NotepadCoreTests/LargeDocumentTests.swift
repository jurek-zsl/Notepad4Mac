import Darwin
import Foundation
import Testing
@testable import NotepadCore

@MainActor @Suite struct LargeDocumentTests {
    let scratch = Scratch()
    var store: LargeRecoveryStore { LargeRecoveryStore(directory: scratch.url.appendingPathComponent("Recovery")) }

    private func open(_ url: URL, indexed: Bool = true) throws -> LargeDocument {
        let d = try #require(try LargeDocument.open(url, threshold: 1))
        if indexed { d.waitForIndex(); try d.finishIndexing() }
        return d
    }
    private func edit(_ d: LargeDocument, _ range: Range<Int>, _ s: String, _ kind: LargeDocument.EditKind = .other) throws {
        try d.prepareForEditing(in: store)
        try d.edit(range, with: s, kind: kind)
    }
    private func string(_ d: LargeDocument) throws -> String { try d.text.string(in: 0..<d.text.count) }
    private func save(_ d: LargeDocument, to url: URL) throws { d.didSave(to: url, identity: try LargeSaver.save(d.text, to: url)) }

    @Test func opensOnlyWhatItCanShow() throws {
        #expect(try LargeDocument.open(scratch.file("small"), threshold: 100) == nil)
        #expect(try LargeDocument.open(scratch.file([0xFF, 0xFE, 0x61, 0, 0x62, 0]), threshold: 1) == nil)
        #expect(throws: (any Error).self) { try LargeDocument.open(scratch.url.appendingPathComponent("missing"), threshold: 1) }
    }

    // MARK: saving

    @Test func savesExactBytes() throws {
        let odd: [UInt8] = [0xEF, 0xBB, 0xBF] + Array("a\r\nb\nc\rd".utf8) + [0, 0xFF, 0xC3, 10] + Array("end".utf8)
        let url = scratch.file(odd), d = try open(url), out = scratch.url.appendingPathComponent("out.txt")
        _ = try LargeSaver.save(d.text, to: out)
        #expect(try Array(Data(contentsOf: out)) == odd)
        try edit(d, 1..<1, "é\n")
        _ = try LargeSaver.save(d.text, to: out)
        #expect(try Array(Data(contentsOf: out)) == Array(odd[0..<4]) + Array("é\r\n".utf8) + Array(odd[4...]))
        try edit(d, 0..<d.text.count, "")
        _ = try LargeSaver.save(d.text, to: out)
        #expect(try Array(Data(contentsOf: out)) == [0xEF, 0xBB, 0xBF])
    }

    @Test func savingKeepsWhatBelongsToTheFile() throws {
        let url = scratch.file("text"), link = scratch.url.appendingPathComponent("link.txt")
        chmod(url.path, 0o640)
        setxattr(url.path, "com.example.tag", "x", 1, 0, 0)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
        let d = try open(link)
        try edit(d, 4..<4, "!")
        try save(d, to: link)
        #expect(try String(contentsOf: url, encoding: .utf8) == "text!")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == url.path)
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o640)
        #expect(getxattr(url.path, "com.example.tag", nil, 0, 0, 0) == 1)
        chmod(url.path, 0o444)
        #expect(throws: CocoaError.self) { try LargeSaver.save(d.text, to: url) }
        #expect(try String(contentsOf: url, encoding: .utf8) == "text!")
    }

    @Test func cancelledOrFailedSaveLeavesNoTrace() throws {
        let url = scratch.file("old"), d = try open(scratch.file("new text", "source.txt")), before = scratch.listing
        #expect(throws: CancellationError.self) { try LargeSaver.save(d.text, to: url, isCancelled: { true }) }
        truncate(scratch.url.appendingPathComponent("source.txt").path, 2)
        #expect(throws: LargeFileError.truncated) { try LargeSaver.save(d.text, to: url) }
        #expect(scratch.listing == before)
        #expect(try String(contentsOf: url, encoding: .utf8) == "old")
    }

    // MARK: undo

    @Test func undoGroupsTyping() throws {
        let d = try open(scratch.file("one two"))
        func type(_ s: String) throws { try edit(d, d.selection.range, s, .typing) }
        d.selection = LargeSelection(4..<7)
        for c in ["a", "b", "c"] { try type(c) }
        #expect(try string(d) == "one abc" && d.selection == LargeSelection(7..<7))
        try type("\n"); try type("x")
        #expect(try d.undo()); #expect(try string(d) == "one abc")
        #expect(try d.undo())
        #expect(try string(d) == "one two" && d.selection == LargeSelection(4..<7))
        #expect(try !d.undo())
        #expect(try d.redo()); #expect(try d.redo())
        #expect(try string(d) == "one abc\nx" && d.selection == LargeSelection(9..<9))
        #expect(try !d.redo())
        // Moving the caret ends a group.
        d.selection = LargeSelection(0..<0)
        try type("A"); try type("B")
        d.selection = LargeSelection(1..<1); d.selection = LargeSelection(2..<2)
        try type("C")
        _ = try d.undo()
        #expect(try string(d) == "ABone abc\nx")
        try type("D")
        #expect(!d.canRedo)
    }

    @Test func undoGroupsDeletingAndComposing() throws {
        let d = try open(scratch.file("abcdef"))
        for end in [6, 5, 4] { try edit(d, (end - 1)..<end, "", .deleting) }
        #expect(try string(d) == "abc")
        _ = try d.undo()
        #expect(try string(d) == "abcdef")
        for _ in 0..<2 { try edit(d, 0..<1, "", .deleting) }
        _ = try d.undo()
        #expect(try string(d) == "abcdef")
        try edit(d, 3..<3, "k", .composing)
        try edit(d, 3..<4, "か", .composing)
        try edit(d, 3..<6, "化", .composing)
        #expect(try string(d) == "abc化def")
        _ = try d.undo()
        #expect(try string(d) == "abcdef" && !d.canUndo)
    }

    @Test func undoWorksAcrossASave() throws {
        let url = scratch.file("first\nsecond\n"), d = try open(url)
        try edit(d, 0..<5, "1st")
        try save(d, to: url)
        #expect(try String(contentsOf: url, encoding: .utf8) == "1st\nsecond\n" && !d.isEdited)
        _ = try d.undo()
        #expect(try string(d) == "first\nsecond\n" && d.isEdited)
        try save(d, to: url)
        #expect(try String(contentsOf: url, encoding: .utf8) == "first\nsecond\n")
    }

    @Test func replaceAllIsOneStep() throws {
        let d = try open(scratch.file("a b a b a"))
        try d.prepareForEditing(in: store)
        let search = LargeSearch(query: "a", matchCase: true, format: d.text.format)!
        let before = d.text, result = try before.replacing(search.all(in: before), with: Array("xx".utf8))
        try d.adopt(result.text, edit: result.edit, from: before)
        #expect(try string(d) == "xx b xx b xx" && d.isEdited)
        #expect(throws: LargeFileError.sourceChanged) { try d.adopt(result.text, edit: result.edit, from: before) }   // the text has moved on
        _ = try d.undo()
        #expect(try string(d) == "a b a b a")
    }

    @Test func composingWithTheCaretInsideIsOneStep() throws {
        let d = try open(scratch.file("ab"))
        try edit(d, 1..<1, "かな", .composing)
        d.placeWhileComposing(LargeSelection(4..<4))
        try edit(d, 1..<7, "仮名", .composing)
        d.endGroup()
        try edit(d, 7..<7, "x", .typing)
        _ = try d.undo()
        #expect(try string(d) == "a仮名b")
        _ = try d.undo()
        #expect(try string(d) == "ab" && !d.canUndo)
    }

    // MARK: encoding

    @Test func encodingIsSettledByTheWholeFile() throws {
        let bytes = [UInt8](repeating: 97, count: LargeFilePolicy.sampleSize) + [10, 0xE9, 10]
        let d = try open(scratch.file(bytes), indexed: false)
        #expect(d.text.format.encoding == .utf8)
        #expect(d.mustIndex(before: "é") && !d.mustIndex(before: "e"))
        d.waitForIndex(); try d.finishIndexing()
        #expect(d.text.format.encoding == .windows1252 && !d.mustIndex(before: "é"))
        try edit(d, 0..<0, "é")
        #expect(try d.text.bytes(in: 0..<2) == [0xE9, 97])
        #expect(throws: LargeFileError.unencodable(.windows1252)) { try d.edit(0..<0, with: "日", kind: .typing) }
        // Typed into a file that turns out to be mostly broken: what was typed stays what it is.
        let typed = try open(scratch.file(bytes, "other.txt"), indexed: false)
        try edit(typed, 0..<0, "é")
        typed.waitForIndex(); try typed.finishIndexing()
        #expect(typed.text.format.encoding == .utf8)
        #expect(try typed.text.string(in: 0..<2) == "é")
    }

    @Test func aLateLineFeedWins() throws {
        let bytes = Array("50%\r".utf8) + [UInt8](repeating: 97, count: LargeFilePolicy.sampleSize) + Array("\nlast".utf8)
        let d = try open(scratch.file(bytes), indexed: false)
        #expect(d.text.format.breakByte == 13)
        for _ in 0..<2 { d.waitForIndex(); try d.finishIndexing() }
        #expect(d.text.format.breakByte == 10 && d.text.lineCount == 2)
    }

    // MARK: the file changing on disk

    @Test func cloneKeepsThePiecesValid() throws {
        for locked in [false, true] {
            let name = "file\(locked).txt", url = scratch.file("one\ntwo\nthree", name)
            if locked { chflags(url.path, UInt32(UF_IMMUTABLE)) }
            let d = try open(url)
            try edit(d, 0..<3, "1")
            if locked { chflags(url.path, 0) }
            truncate(url.path, 0)
            #expect(try string(d) == "1\ntwo\nthree")
            #expect(try d.text.line(at: d.text.count) == 3)
            let out = scratch.url.appendingPathComponent("out\(locked).txt")
            _ = try LargeSaver.save(d.text, to: out)
            #expect(try String(contentsOf: out, encoding: .utf8) == "1\ntwo\nthree")
            d.discardRecovery()
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path).isEmpty)
    }

    @Test func editAfterOutsideChangeIsRefused() throws {
        let url = scratch.file("before"), d = try open(url)
        try Data("after it".utf8).write(to: url)
        #expect(throws: LargeFileError.sourceChanged) { try d.prepareForEditing(in: store) }
        let replaced = try open(url)
        try Data("another file".utf8).write(to: url, options: .atomic)
        #expect(throws: LargeFileError.sourceChanged) { try replaced.prepareForEditing(in: store) }
    }

    @Test func reloadsWhatChangedOnceItSettles() throws {
        let url = scratch.file("one\ntwo\n"), d = try open(url)
        #expect(try !d.reloadIfChanged())
        try Data("something else entirely\n".utf8).write(to: url)
        #expect(try !d.reloadIfChanged())                     // may still be being written
        #expect(try d.reloadIfChanged())
        #expect(try string(d) == "something else entirely\n")
        // Something added at the end is there at once, and the caret stays.
        d.waitForIndex(); try d.finishIndexing()
        d.selection = LargeSelection(3..<3)
        let h = try FileHandle(forWritingTo: url); h.seekToEndOfFile(); h.write(Data("more\n".utf8)); try h.close()
        #expect(try d.reloadIfChanged())
        #expect(try string(d) == "something else entirely\nmore\n" && d.selection == LargeSelection(3..<3))
        // Shorter: the caret is put inside the text.
        try Data("ab".utf8).write(to: url)
        _ = try d.reloadIfChanged()
        #expect(try d.reloadIfChanged() && d.selection == LargeSelection(2..<2))
    }

    @Test func ownSaveIsNotAnOutsideChange() throws {
        let url = scratch.file("one"), d = try open(url)
        try edit(d, 0..<0, "zero ")
        try Data("not mine".utf8).write(to: url)
        #expect(try !d.reloadIfChanged() && !d.reloadIfChanged())       // edited: never thrown away
        #expect(d.changedOnDisk)
        try save(d, to: url)
        #expect(!d.changedOnDisk)
        #expect(try !d.reloadIfChanged() && !d.reloadIfChanged() && d.canUndo)
        try Data("not mine either".utf8).write(to: url)
        _ = try d.reloadIfChanged()
        #expect(try d.reloadIfChanged() && !d.canUndo)
        #expect(try string(d) == "not mine either")
    }

    // MARK: crash recovery

    @Test func journalRestores() throws {
        let url = scratch.file("one\r\ntwo\r\n"), d = try open(url)
        try edit(d, 0..<3, "1")
        try d.journal()?.write()
        try edit(d, 1..<1, "!")
        try d.journal()?.write()
        try save(d, to: url)
        #expect(store.loadAll().isEmpty)
        // The edits after a save are the ones that matter now, and they still point into the copy made before it.
        try edit(d, d.text.count..<d.text.count, "three\n")
        try d.journal()?.write()
        #expect(store.loadAll().isEmpty)                      // not while the document is open somewhere
        d.abandonForTesting()
        let journals = store.loadAll()
        #expect(journals.count == 1)
        let back = try LargeDocument(restoring: try #require(journals.first), in: store)
        back.waitForIndex(); try back.finishIndexing()
        #expect(try string(back) == "1!\ntwo\nthree\n")
        #expect(back.url == url && back.isEdited && back.text.format.newline == [13, 10] && back.text.lineCount == 4)
        try back.edit(0..<0, with: "x", kind: .other)
        try back.journal()?.write()
        back.discardRecovery()
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path).isEmpty)
    }

    @Test func aJournalWrittenLateDoesNotComeBack() throws {
        let url = scratch.file("one"), d = try open(url)
        try edit(d, 0..<0, "x")
        let late = try #require(d.journal())
        try save(d, to: url)
        try late.write()                     // was still waiting for its turn when the document was saved
        d.abandonForTesting()
        #expect(store.loadAll().isEmpty)
    }

    @Test func aLogThatKeepsGrowingStillGetsIndexed() throws {
        let url = scratch.file("one\n"), d = try open(url, indexed: false)
        let h = try FileHandle(forWritingTo: url); h.seekToEndOfFile(); h.write(Data("two\n".utf8)); try h.close()
        #expect(try !d.reloadIfChanged())     // first what is there
        d.waitForIndex(); try d.finishIndexing()
        #expect(try d.reloadIfChanged())
        #expect(try string(d) == "one\ntwo\n")
    }

    @Test func savingACopyMovesOverToIt() throws {
        let url = scratch.file("text"), copy = scratch.url.appendingPathComponent("copy.txt"), d = try open(url)
        try save(d, to: copy)
        _ = try d.reloadIfChanged()
        #expect(try d.reloadIfChanged())
        truncate(url.path, 0)
        #expect(try string(d) == "text" && d.url == copy)
    }

    @Test func damagedJournalsAreSkipped() throws {
        let d = try open(scratch.file("one"))
        try edit(d, 0..<0, "added text")
        try d.journal()?.write()
        d.abandonForTesting()
        let names = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        let added = store.directory.appendingPathComponent(try #require(names.first { $0.hasSuffix(".added") })).path
        truncate(added, 4)
        #expect(store.loadAll().isEmpty)
        let list = store.directory.appendingPathComponent(try #require(names.first { $0.hasSuffix(".large") }))
        try Data("junk".utf8).write(to: list)
        #expect(store.loadAll().isEmpty)
    }

    @Test func orphansAreRemovedButNotOnesInUse() throws {
        let inUse = try open(scratch.file("one")), crashed = try open(scratch.file("two", "2.txt"))
        try inUse.prepareForEditing(in: store)
        try crashed.prepareForEditing(in: store)
        crashed.abandonForTesting()
        func files() throws -> Int { try FileManager.default.contentsOfDirectory(atPath: store.directory.path).filter { $0.hasSuffix(".base") }.count }
        #expect(try files() == 2)
        store.removeOrphans()
        #expect(try files() == 1)
        #expect(try string(inUse) == "one")
    }
}
