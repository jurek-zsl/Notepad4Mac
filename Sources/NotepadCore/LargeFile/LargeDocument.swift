import Darwin
import Foundation

/// Where the caret is (`head`) and where the selection was started (`anchor`), in bytes.
public struct LargeSelection: Equatable, Sendable {
    public var anchor: Int
    public var head: Int
    public init(anchor: Int, head: Int) { self.anchor = anchor; self.head = head }
    public init(_ range: Range<Int>) { self.init(anchor: range.lowerBound, head: range.upperBound) }
    public var range: Range<Int> { min(anchor, head)..<max(anchor, head) }
    public var isEmpty: Bool { anchor == head }
}

/// An open large file: its text, caret, undo history, the index being built, and the copy that keeps it safe from outside changes.
/// Use it from the main thread; hand `text` (a value) to other threads.
public final class LargeDocument {
    public enum EditKind: Sendable { case typing, deleting, composing, other }

    public private(set) var url: URL
    public private(set) var text: LargeText
    public var selection = LargeSelection(0..<0) { didSet { if selection != oldValue { groupOpen = false } } }
    /// Changed since it was opened or saved.
    public private(set) var isEdited = false
    /// Called on the main thread as the index grows and when it is finished.
    public var onIndex: (() -> Void)?

    private var identity: FileIdentity
    private var pending: FileIdentity?

    // MARK: opening

    /// nil when the file belongs in the ordinary editor: too small, or UTF-16.
    public static func open(_ url: URL, threshold: Int = LargeFilePolicy.threshold) throws -> LargeDocument? {
        let file = try FileBytes(url: url)
        let head = try file.read(at: 0, count: min(file.size, LargeFilePolicy.sampleSize))
        guard LargeFilePolicy.isLarge(size: file.size, head: head, threshold: threshold), let format = LargeFormat.detect(head: head, size: file.size) else { return nil }
        return LargeDocument(url: url, file: file, format: format)
    }

    private init(url: URL, file: FileBytes, format: LargeFormat) {
        self.url = url
        identity = file.identity
        text = LargeText(file: file, index: BlockIndex(file: file, breakByte: format.breakByte), format: format)
        startIndexing()
    }

    /// The document a crash left behind, still unsaved.
    public init(restoring journal: LargeJournal, in store: LargeRecoveryStore) throws {
        url = URL(fileURLWithPath: journal.path)
        text = journal.text
        identity = FileIdentity(url: url) ?? journal.text.file.identity
        isEdited = true
        encodingIsSettled = true
        recovery = Recovery(store: store, id: journal.id, writer: LargeJournalWriter(store: store, id: journal.id, written: journal.text.added.count))
        startIndexing()
    }

    deinit {
        indexing?.cancelled.set()
        discardRecovery()
    }

    // MARK: index

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set() { lock.withLock { value = true } }
        var isSet: Bool { lock.withLock { value } }
    }
    private struct Indexing { let cancelled = Flag(), group = DispatchGroup() }
    private var indexing: Indexing?
    private var indexed = false
    private var encodingIsSettled = false

    public var isIndexed: Bool { indexed }
    /// 0 to 1.
    public var indexProgress: Double { text.file.size == 0 ? 1 : Double(text.index.covered) / Double(text.file.size) }

    private func startIndexing() {
        indexing?.cancelled.set()
        let job = Indexing(), index = text.index
        indexing = job
        indexed = false
        job.group.enter()
        nonisolated(unsafe) weak var document = self          // looked at on the main thread only
        let notify: @Sendable () -> Void = {
            DispatchQueue.main.async {
                guard let document, document.text.index === index else { return }
                try? document.finishIndexing()
                document.onIndex?()
            }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            // Ten times a second is enough to show how far it is; each message redraws the window.
            nonisolated(unsafe) var last = DispatchTime.now()
            try? index.build(isCancelled: { job.cancelled.isSet }, progress: { _ in
                guard last + 0.1 < .now() else { return }
                last = .now()
                notify()
            })
            job.group.leave()
            notify()
        }
    }

    /// Blocks until the index is built (or has given up). For a background thread, or tests.
    public var indexWaiter: @Sendable (LargeCancel) -> Void {
        let group = indexing?.group
        return { isCancelled in while group?.wait(timeout: .now() + 0.02) == .timedOut, !isCancelled() {} }
    }
    public func waitForIndex() { indexWaiter { false } }

    /// Takes in what the finished index knows. Harmless to call at any time.
    public func finishIndexing() throws {
        let index = text.index
        guard !indexed, index.isComplete else { return }
        if text.format.breakByte == 13, index.sawLineFeed, !isEdited {
            // The start of the file had only CR (progress output, say), but it is not a classic Mac file.
            var format = text.format
            format.breakByte = 10
            format.newline = [10]
            text = LargeText(file: text.file, index: BlockIndex(file: text.file, breakByte: 10), format: format)
            startIndexing()
            return
        }
        try text.indexFinished()
        indexed = true
        if !encodingIsSettled, text.format.encoding != .utf8BOM {
            if text.format.isUTF8, !index.utf8.looksLikeUTF8 { text.format.encoding = .windows1252 }
            if !text.format.isUTF8, index.utf8.valid > 0, index.utf8.looksLikeUTF8 { text.format.encoding = .utf8 }
        }
        encodingIsSettled = true
    }

    /// Adding `string` would fix the encoding before the whole file has been looked at: wait for the index first.
    public func mustIndex(before string: String) -> Bool { !encodingIsSettled && !indexed && string.utf8.contains { $0 >= 0x80 } }

    // MARK: the file on disk

    private struct Recovery { let store: LargeRecoveryStore, id: UUID, writer: LargeJournalWriter }
    private var recovery: Recovery?

    /// True until the first edit: then the text has to be moved to a copy that nothing else writes to.
    public var needsPreparation: Bool { recovery == nil }

    /// Makes that copy (instantly where the file system can clone, otherwise by copying, which can take a while; it may run on another thread).
    /// Throws `sourceChanged` if the file is not what was opened any more.
    public func preparation(in store: LargeRecoveryStore) -> @Sendable (_ isCancelled: LargeCancel, _ progress: LargeProgress?) throws -> PreparedCopy {
        let file = text.file, url = self.url, identity = self.identity
        return { isCancelled, progress in
            func check() throws {
                guard file.currentIdentity() == file.identity, FileIdentity(url: url) == identity else { throw LargeFileError.sourceChanged }
            }
            let id = UUID()
            try store.makeDirectory()
            try check()
            do {
                let copy = try file.copy(to: store.base(id), isCancelled: isCancelled, progress: progress)
                try check()
                _ = copy.lock()
                return PreparedCopy(store: store, id: id, file: copy)
            } catch {
                unlink(store.base(id).path)
                throw error
            }
        }
    }

    public struct PreparedCopy: Sendable { let store: LargeRecoveryStore, id: UUID, file: FileBytes }

    public func use(_ copy: PreparedCopy) {
        guard recovery == nil else { return }
        recovery = Recovery(store: copy.store, id: copy.id, writer: LargeJournalWriter(store: copy.store, id: copy.id, written: 0))
        text.index.read(from: copy.file)
        text = text.moved(to: copy.file)
        // The index goes on from the copy. Only start again if it had given up; two at once would count everything twice.
        if !indexed, !text.index.isComplete, indexing?.group.wait(timeout: .now()) == .success { startIndexing() }
    }

    public func prepareForEditing(in store: LargeRecoveryStore) throws {
        guard needsPreparation else { return }
        use(try preparation(in: store)({ false }, nil))
    }

    /// The file is not the one that was opened or last saved.
    public var changedOnDisk: Bool { FileIdentity(url: url).map { $0 != identity } ?? false }

    /// Call now and then. Loads the file again if something else changed it and nothing was edited here: at once when it only grew, otherwise when
    /// it is the same on two calls in a row, so that a half-written file is not read. The undo history goes, the caret stays where it can.
    public func reloadIfChanged() throws -> Bool {
        guard !isEdited, let now = FileIdentity(url: url), now != identity else { pending = nil; return false }
        let file = try FileBytes(url: url)
        let grown = recovery == nil && file.isAppended(since: text.file)
        if grown, !indexed { return false }              // a busy log would never get its index finished
        guard grown || pending == file.identity else { pending = file.identity; return false }
        pending = nil
        let head = try file.read(at: 0, count: min(file.size, LargeFilePolicy.sampleSize))
        let old = text
        let format = grown ? old.format : LargeFormat.detect(head: head, size: file.size) ?? old.format
        let index = grown && indexed ? BlockIndex(file: file, breakByte: format.breakByte, continuing: old.index) : BlockIndex(file: file, breakByte: format.breakByte)
        discardRecovery()
        identity = file.identity
        text = LargeText(file: file, index: index, format: format)
        if !grown { encodingIsSettled = false }
        undoStack = []; redoStack = []
        var reader = RowReader(text)
        selection = LargeSelection(anchor: try reader.snapped(min(selection.anchor, text.count)), head: try reader.snapped(min(selection.head, text.count)))
        startIndexing()
        return true
    }

    /// The text is now what is in the file at `url`.
    public func didSave(to url: URL, identity: FileIdentity) {
        self.url = url
        // An unedited text still reads from the file it was opened from: make `reloadIfChanged` go over to the new one.
        self.identity = recovery == nil ? text.file.identity : identity
        isEdited = false
        groupOpen = false
        recovery?.writer.discard()                        // the copy stays: the text still reads from it
    }

    // MARK: crash recovery

    public struct Journal: Sendable {
        let writer: LargeJournalWriter, epoch: Int, text: LargeText, path: String
        public var pieceCount: Int { text.pieces.count }
        public func write() throws { try writer.write(text, path: path, epoch: epoch) }
    }

    /// What has to be written for the unsaved changes to survive a crash; call `write()` on one queue. nil when there are none.
    public func journal() -> Journal? {
        guard isEdited, let recovery else { return nil }
        return Journal(writer: recovery.writer, epoch: recovery.writer.currentEpoch, text: text, path: url.path)
    }

    /// The document is closed: nothing of it needs to be kept.
    public func discardRecovery() {
        recovery?.writer.discard()
        recovery.map { $0.store.remove(id: $0.id) }
        recovery = nil
    }

    /// Lets go of everything the way a crash does.
    func abandonForTesting() {
        waitForIndex()
        text.file.unlock()
        recovery = nil
    }

    // MARK: editing

    private struct Step { var edit: LargeEdit; var before: LargeSelection; var after: LargeSelection; var kind: EditKind }
    private var undoStack: [Step] = []
    private var redoStack: [Step] = []
    /// The next key may still belong to the last step.
    private var groupOpen = false

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// The next edit starts an undo step of its own.
    public func endGroup() { groupOpen = false }

    /// Moves the caret inside text that is still being composed, without ending the undo step it belongs to.
    public func placeWhileComposing(_ selection: LargeSelection) {
        let open = groupOpen
        self.selection = selection
        groupOpen = open
    }

    /// Replaces `range` with `string` and puts the caret after it. `prepareForEditing` must have been done.
    public func edit(_ range: Range<Int>, with string: String, kind: EditKind) throws {
        precondition(!needsPreparation)
        guard !range.isEmpty || !string.isEmpty else { return }
        guard let bytes = text.encode(string) else { throw LargeFileError.unencodable(text.format.encoding) }
        let before = selection
        let edit = try text.replace(range, with: bytes)
        if bytes.contains(where: { $0 >= 0x80 }) { encodingIsSettled = true }
        let after = LargeSelection(anchor: range.lowerBound + bytes.count, head: range.lowerBound + bytes.count)
        redoStack = []
        isEdited = true
        if groupOpen, let last = undoStack.last, last.kind == kind, let joined = Self.join(last.edit, edit, kind), !string.contains(where: \.isNewline) {
            undoStack[undoStack.count - 1].edit = joined
            undoStack[undoStack.count - 1].after = after
        } else {
            undoStack.append(Step(edit: edit, before: before, after: after, kind: kind))
        }
        selection = after
        groupOpen = kind != .other
    }

    /// Two edits in a row as one, if they are of the kind that belongs together.
    private static func join(_ a: LargeEdit, _ b: LargeEdit, _ kind: EditKind) -> LargeEdit? {
        switch kind {
        case .typing:
            guard b.removed.isEmpty, b.offset == a.offset + a.insertedLength else { return nil }
            return LargeEdit(offset: a.offset, removed: a.removed, inserted: LargeText.joined(a.inserted + b.inserted))
        case .deleting:
            guard a.inserted.isEmpty, b.inserted.isEmpty else { return nil }
            if b.offset + b.removedLength == a.offset { return LargeEdit(offset: b.offset, removed: LargeText.joined(b.removed + a.removed), inserted: []) }
            if b.offset == a.offset { return LargeEdit(offset: a.offset, removed: LargeText.joined(a.removed + b.removed), inserted: []) }
            return nil
        case .composing:
            guard b.offset == a.offset, b.removedLength == a.insertedLength else { return nil }
            return LargeEdit(offset: a.offset, removed: a.removed, inserted: b.inserted)
        case .other:
            return nil
        }
    }

    /// Takes over the result of `LargeText.replacing`, worked out elsewhere from `source`. Throws if the text has changed since.
    public func adopt(_ new: LargeText, edit: LargeEdit, from source: LargeText) throws {
        guard source.version == text.version else { throw LargeFileError.sourceChanged }
        let before = selection
        text = new
        try finishPieces()
        redoStack = []
        isEdited = true
        selection = LargeSelection(0..<0)
        undoStack.append(Step(edit: edit, before: before, after: selection, kind: .other))
        groupOpen = false
    }

    private func finishPieces() throws { if indexed, text.lineCount == nil { try text.indexFinished() } }

    public func undo() throws -> Bool {
        guard let step = undoStack.last else { return false }
        let inverse = try text.revert(step.edit)
        undoStack.removeLast()
        redoStack.append(Step(edit: inverse, before: step.after, after: step.before, kind: step.kind))
        try finish(step.before)
        return true
    }

    public func redo() throws -> Bool {
        guard let step = redoStack.last else { return false }
        let inverse = try text.revert(step.edit)
        redoStack.removeLast()
        undoStack.append(Step(edit: inverse, before: step.after, after: step.before, kind: step.kind))
        try finish(step.before)
        return true
    }

    private func finish(_ selection: LargeSelection) throws {
        isEdited = true
        self.selection = selection
        groupOpen = false
        try finishPieces()
    }
}
