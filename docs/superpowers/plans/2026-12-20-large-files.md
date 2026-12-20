# Large Files Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Files of 16 MB and more open, scroll, search, edit and save at a cost that depends on the screen, not on the file.

**Architecture:** `NotepadCore/LargeFile/` holds a byte-offset piece table over a file read with `pread`, a block index of line breaks, stateless row
splitting, parallel search and streaming save. `Notepad4Mac/LargeFile/` holds a Core Text view that lays out the rows on screen, hosted by the
existing `EditorViewController`.

**Tech Stack:** Swift 6, AppKit, Core Text, POSIX I/O, Swift Testing. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-20-large-files-design.md`

## Global Constraints

- macOS 14+. `NotepadCore` stays UI-free; `Notepad4Mac` is `swiftLanguageMode(.v5)`.
- Threshold 16,000,000 bytes, or any size when the first 1 MB has a line over 200,000 bytes; override `NOTEPAD_LARGE=<bytes>`.
- Index block 65,536 bytes. Row grid 8,192 bytes. Matches at most 500,000. Copy at most 256 MB. Progress panel after 250 ms.
- Offsets are byte offsets into the document, `Int`.
- No work proportional to the file on the main thread. `swift test` stays green (249 tests before this).
- Never drive `/Applications/Notepad4Mac.app`; tests use a copy with bundle id `com.local.Notepad4MacTest`.

## Review Focus

1. Edit, save, edit again, crash: the second edit is recovered. (Task 6)
2. A search match that lies across two pieces or two search chunks: found once. (Task 4)
3. CRLF files: the caret never stops between CR and LF, and deleting backwards at a line start removes both. (Task 3)
4. Undo back across a save: still correct, because pieces never point at the new file. (Task 5)
5. The disk fills up or the user cancels during a save: the original is whole and no temporary file is left. (Task 5)

---

### Task 1: File bytes, format detection, policy, block index

**Files:** Create `Sources/NotepadCore/LargeFile/FileBytes.swift`, `LargeFormat.swift`, `BlockIndex.swift`; Test `Tests/NotepadCoreTests/LargeFileTests.swift`

**Interfaces — Produces:**
- `final class FileBytes: Sendable { init(url: URL) throws; let size: Int; let stamp: FileStamp; func read(at: Int, count: Int) throws -> [UInt8]; func read(at: Int, into: UnsafeMutableRawBufferPointer) throws; func clone(to: URL) throws -> FileBytes; func isAppended(since old: FileBytes) -> Bool }`; `enum LargeFileError: Error { case truncated, io(Int32), notRegular, unsupported, unencodable, tooManyMatches(Int), noSpace(Int), sourceChanged }`
- `struct LargeFormat: Codable, Equatable, Sendable { var encoding: TextEncoding; var breakByte: UInt8; var newline: [UInt8]; var bomLength: Int; static func detect(head: [UInt8], size: Int) -> LargeFormat? }` (nil: UTF-16)
- `enum LargeFilePolicy { static func isLarge(size: Int, head: [UInt8], threshold: Int) -> Bool }`
- `final class BlockIndex: Sendable { init(file: FileBytes, breakByte: UInt8); func build(isCancelled:, progress:) throws; var covered: Int; var isComplete: Bool; func breaks(in: Range<Int>) throws -> Int?; func offset(afterBreak n: Int) throws -> Int?; var utf8: (valid: Int, invalid: Int) }`

Steps (each test first, seen failing, then the code, then `swift test --filter LargeFile`):

- [x] `readsAndThrowsWhenTruncated`: read past a file truncated after opening throws `.truncated`.
- [x] `detectsFormats`: ASCII and UTF-8 → `.utf8`, `\n`; BOM → `.utf8BOM`, `bomLength 3`; `caf\xE9` → `.windows1252`; byte `0x81` → `.macRoman`; `a\r\nb` → newline `[13,10]`; `a\rb` with no LF → breakByte 13; UTF-16 BOM → nil; a UTF-8 sequence cut by the end of the sample is still `.utf8`; one bad byte among two valid sequences → `.utf8`.
- [x] `policyPicksLargeFiles`: 15,999,999 no; 16,000,000 yes; 300,000 with a 200,001 byte line yes; with a 200,000 byte line no.
- [x] `indexMatchesNaiveCount`: random content of 1, 65,535, 65,536, 65,537 and 5,000,000 bytes: `breaks(in:)` and `offset(afterBreak:)` equal a naive scan at 200 random places.
- [x] `indexContinuesAfterAppend`: an index seeded from the old file equals a fresh one.
- [x] `indexCountsUTF8`: valid and invalid sequences, one lying across a block and a chunk boundary.
- [x] Commit `Large files: file reading, format detection and line index`.

### Task 2: Piece table

**Files:** Create `LargeText.swift`; Test `LargeTextTests.swift`

**Interfaces — Produces:**
- `struct Piece: Equatable, Sendable { var isAdded: Bool; var start: Int; var length: Int; var breaks: Int? }` (stored in 24 bytes)
- `struct LargeText: Sendable { init(file: FileBytes, index: BlockIndex, format: LargeFormat); var count: Int; private(set) var pieces: [Piece]; private(set) var version: Int; func bytes(in: Range<Int>) throws -> [UInt8]; func read(_: Range<Int>, into:) throws; mutating func replace(_ r: Range<Int>, with: [UInt8]) throws -> LargeEdit; mutating func apply(_ e: LargeEdit) -> LargeEdit; func line(at offset: Int) throws -> Int?; func offset(ofLine: Int) throws -> Int?; var lineCount: Int? ; mutating func indexFinished() throws }`
- `struct LargeEdit: Sendable { var offset: Int; var removed: [Piece]; var inserted: [Piece] }` (apply returns the inverse)

The BOM is part of the file but not of the document: the first piece starts at `bomLength`.

- [x] `editsMatchAModel`: 2,000 random replaces (seeded) against a `[UInt8]` model; after each 50, equal bytes, line count, and line/offset lookups; then apply every inverse backwards and get the original.
- [x] `typingExtendsOnePiece`: 1,000 one-byte inserts in a row leave at most 3 pieces.
- [x] `snapshotIsUnaffectedByLaterEdits`.
- [x] `linesAreUnknownUntilIndexed`: with an unbuilt index `line(at:)` past the covered part is nil; after `build` and `indexFinished()` it is right, edits included; and after undoing an edit made before the index finished.
- [x] Commit.

### Task 3: Rows, decoding, caret movement

**Files:** Create `LargeText+Rows.swift`, `RowText.swift`, `LargeText+Navigation.swift`; Test `LargeRowsTests.swift`

**Interfaces — Produces:**
- `struct Row: Equatable, Sendable { var start: Int; var end: Int; var next: Int; var startsLine: Bool }` (`end` excludes the break)
- `LargeText.row(containing: Int) throws -> Row`, `row(after: Row) throws -> Row?`, `row(before: Row) throws -> Row?`
- `struct RowText: Sendable { let string: String; func display(ofByte: Int) -> Int; func byte(ofDisplay: Int) -> Int; init(bytes: [UInt8], encoding: TextEncoding, tabWidth: Int = 4) }` (UTF-16 display indices; tabs become spaces)
- `LargeText.position(after: Int) throws -> Int`, `position(before:)`, `wordStart(before:)`, `wordEnd(after:)`, `wordRange(at:)`, `lineRange(at:)` (bounded to 1 MB each way), `string(in:) throws -> String`, `encode(_: String) -> [UInt8]?` (line breaks become `format.newline`)

- [x] `rowsCoverTheFile`: for LF, CRLF, CR, empty, no trailing break, a 100,000 byte line of `é`, and a mix: rows from 0 are contiguous and end at `count`; each is at most 16,384 bytes plus break; no row starts inside a UTF-8 sequence or between CR and LF; also for lengths of exactly k × 8,192, a CRLF and a multi-byte character on the multiple, and stray continuation bytes; `row(containing:)` of every offset is the row that has it; `row(before:)` inverts `row(after:)`.
- [x] `shortLinesAreNeverCut`: lines of 100 bytes over 64 KB: every row starts a line.
- [x] `rowTextMapsOffsets`: `"a\té\u{0}"` plus byte `0xFF`: display `a   é␀\u{FFFD}`, and both maps agree at every boundary.
- [x] `caretStepsOverClusters`: over `"e\u{301}👨‍👩‍👧\r\nb"` right then left visits the same 4 places and none between CR and LF.
- [x] `wordsAndLines`; `encodeRefusesWhat1252Lacks`.
- [x] Commit.

### Task 4: Search and replace

**Files:** Create `LargeSearch.swift`; Test `LargeSearchTests.swift`

**Interfaces — Produces:**
- `struct LargeSearch: Sendable { init?(query: String, matchCase: Bool, format: LargeFormat); func first(in: LargeText, from: Int, backwards: Bool, wrap: Bool, isCancelled:, progress:) throws -> Range<Int>?; func all(in: LargeText, limit: Int, isCancelled:, progress:) throws -> [Range<Int>]; func matches(_ text: LargeText, _ range: Range<Int>) throws -> Bool }`
- `LargeText.replacingAll(_: [Range<Int>], with: [UInt8]) throws -> [Piece]`; `mutating func setPieces(_:) -> LargeEdit`
- `typealias LargeCancel = @Sendable () -> Bool`, `LargeProgress = @Sendable (Double) -> Void`

- [x] `agreesWithFindEngine`: random ASCII text over `abAB \n`, queries of 1 to 5: forward, backward, wrapped, with and without case, equal `FindEngine.find`; `all` equals `FindEngine.replaceAll` count and text, including `aa` in runs of `a`, with 64-byte chunks.
- [x] `findsAcrossPiecesAndChunks`: chunk size injected as 64 bytes, a text cut into pieces every 7 bytes.
- [x] `foldsNonASCII`: `É` finds `é`; matchCase does not; query `a\nb` finds `a\r\nb` in a CRLF file.
- [x] `refusesTooManyMatches`; `cancelStops` (throws `CancellationError`).
- [x] Commit.

### Task 5: Document: undo, save, reload

**Files:** Create `LargeDocument.swift`, `LargeSaver.swift`; Test `LargeDocumentTests.swift`

**Interfaces — Produces:**
- `final class LargeDocument { init(url: URL) throws; private(set) var text: LargeText; var selection: LargeSelection; var onChange, onIndexProgress; func insert(_: String, replacing: Range<Int>) throws; func delete(_:) throws; func replaceAll(...)`; `func undo() throws; func redo() throws; canUndo, canRedo }`
- `struct LargeSelection: Equatable, Sendable { var anchor: Int; var head: Int; var range: Range<Int> }`
- `enum LargeSaver { static func save(_ text: LargeText, to: URL, isCancelled:, progress:) throws }` (writes the BOM, then the pieces)

- [x] `savesExactBytes`: an unedited file with mixed line endings, NUL and invalid bytes saves identical; with one edit, only that differs; with everything deleted, an empty file. Permissions 0640 and an extended attribute survive; a symlink stays a link; a 0444 file is refused.
- [x] `cancelledOrFailedSaveLeavesNoTrace`: target unchanged, directory listing unchanged.
- [x] `undoGroupsTyping`: typing `abc` is one step, a new line starts another, selection is restored; redo; undo across a save.
- [x] Commit.

### Task 6: Outside changes, clone, crash journal

**Files:** Create `LargeRecovery.swift`; Modify `LargeDocument.swift`; Test `LargeRecoveryTests.swift`

**Interfaces — Produces:** `LargeDocument.protect(in: LargeRecoveryStore, progress:) throws` before the first edit; `LargeDocument.reloadIfChanged() throws -> Bool`;
`struct LargeRecoveryStore { init(directory:); func write(_: LargeJournal) throws; func loadAll() -> [LargeJournal]; func discardJournal(id:); func remove(id:); func removeOrphans() }`

- [x] `cloneKeepsThePiecesValid`: edit, then truncate the original: the text reads as before and saves right. Also for a Finder-locked original, whose clone can be deleted.
- [x] `editAfterOutsideChangeIsRefused`: change the file, then `protect` throws `.sourceChanged`.
- [x] `ownSaveIsNotAnOutsideChange`; `appendIsPickedUp`; `rewriteReloads`.
- [x] `journalRestores`: edit, write, save, edit, write, load in a new store: same text, format, path. A damaged journal or one with truncated added bytes is skipped.
- [x] `orphansAreRemovedButNotLockedOnes`.
- [x] `encodingIsFrozenByTyping`: ASCII for 1 MB then Windows-1252: after the index it is `.windows1252`; with `é` typed before, the insert waits and is stored as `E9`.
- [x] Commit.

### Task 7: The view

**Files:** Create `Sources/Notepad4Mac/LargeFile/LargeTextView.swift`, `LargeTextView+Input.swift`, `RowLayout.swift`, `LargeEditor.swift` (view + two scrollers + document); Modify `FlatScroller.swift` (`var driver: FlatScrollerDriver?` used instead of the enclosing scroll view)

**Interfaces — Produces:** `final class LargeEditor: NSView { init(document: LargeDocument); let textView: LargeTextView; func apply(wordWrap:zoomPercent:font:); func reveal(_ range: Range<Int>); var onSelectionChange, onEdit, onFileDrop }`

- [x] Draw rows, scroll (wheel, keys, scrollers), selection, caret, gutter, theme; check with `NOTEPAD_SNAPSHOT`.
- [x] `InputWindow` in `NotepadCore` converts the caret's row between bytes and UTF-16, tested with kana and emoji.
- [x] Input: every selector in the standard key bindings for movement, selection and deletion; clipboard; undo; marked text.
- [x] Commit.

### Task 8: Integration

**Files:** Create `Sources/Notepad4Mac/LargeFile/ModalProgress.swift`; Modify `EditorViewController`, `DocumentIO`, `NotepadWindowController`, `FindReplacePanel`, `StatusBarView`, `JSBridge`, `AppDelegate`, `DebugHooks`, `Benchmark`, `FindEngine.lineColumn`, `ActionRouter`

- [x] `ModalProgress.run` started inside `DispatchQueue.main.async` finishes (debug hook check).
- [x] The large view is a subview of the editor's view; `focusView` replaces `editor.textView` in every `makeFirstResponder`; `isPristine` is false for a large document.
- [x] `DocumentIO.open` picks large mode; save, Save As (no format picker), close, tabs on and off, `.LOG`, session and crash restore work.
- [x] Find, Replace, Replace All, Go To and Time/Date branch on `editor.large`; Print is disabled; plugin text calls throw a clear `BridgeError`.
- [x] Status bar: line (or "…" until known), column, size and index progress in place of the word count.
- [x] `lineColumn` without walking a Swift string (the typing cost of the normal editor); its existing tests stay green.
- [x] Debug hooks `NOTEPAD_TYPE`, `NOTEPAD_DUMP`, `NOTEPAD_SELECT` work in large mode, for checks.
- [x] Commit.

### Task 9: Measure, verify, document

- [x] Run `Scripts/bench-large.py` again (20, 100, 1000, 2000 MB; crlf, win1252, oneline), fix what misses a target, write before and after into `docs/large-files.md`, README and CHANGELOG (Unreleased).
- [x] Drive a re-signed copy by hand: open, scroll, type, undo, find, save, tabs, Zen, a skin, crash and restore. Delete the copy.
- [x] Push, open the PR. No merge, no release.

## Done

All tasks are done. Some tests have other names than planned: clusters are in `caretStepsOverCharacters`, rows in `longLinesAreCutBetweenCharacters` and `linesThatEndOnTheGrid`,
reloading in `reloadsWhatChangedOnceItSettles` and `aLogThatKeepsGrowingStillGetsIndexed`, search limits in `limitsAndCancels`, search across pieces in `randomTexts`, encoding in
`encodesForTheFile` and `encodingIsSettledByTheWholeFile`. The app side (view, panels, prompts) has no unit tests; it was checked in the running app with the `NOTEPAD_DO` hook.
