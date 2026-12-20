import Foundation

/// A stretch of the document: bytes of the original file or of what was added since.
public struct Piece: Equatable, Sendable {
    private var position: Int      // below zero: ~position is an offset into the added bytes
    public private(set) var length: Int
    private var counted: Int       // line breaks inside; -1 while unknown

    init(isAdded: Bool, start: Int, length: Int, breaks: Int?) {
        position = isAdded ? ~start : start
        self.length = length
        counted = breaks ?? -1
    }

    public var isAdded: Bool { position < 0 }
    public var start: Int { position < 0 ? ~position : position }
    public var breaks: Int? { counted < 0 ? nil : counted }

    /// True when `next` goes on where this stops, in the same place.
    fileprivate func continues(with next: Piece) -> Bool { isAdded == next.isAdded && start + length == next.start }
}

/// One change, as the pieces it took away and the pieces it put there, so undoing a gigabyte costs a few bytes.
public struct LargeEdit: Sendable {
    public var offset: Int
    public var removed: [Piece]
    public var inserted: [Piece]

    public var removedLength: Int { removed.reduce(0) { $0 + $1.length } }
    public var insertedLength: Int { inserted.reduce(0) { $0 + $1.length } }
}

/// A text too big to hold in memory: a list of pieces of the file and of added bytes. Offsets are bytes from the start of the text (after a byte
/// order mark). It is a value: a copy is a snapshot that other threads can read while the original is edited.
public struct LargeText: Sendable {
    public private(set) var file: FileBytes
    public let index: BlockIndex
    public var format: LargeFormat
    public private(set) var pieces: [Piece] = []
    /// Everything ever added; it only grows, so old pieces stay true.
    public private(set) var added: [UInt8] = []
    /// Different after every change of the text, and from that of any other text.
    public private(set) var version = LargeText.newVersion()
    private static let versions = VersionCounter()
    private static func newVersion() -> Int { versions.next() }
    /// starts[i] is the offset of piece i, lines[i] the line breaks before it (-1 from the first unknown on). One more than there are pieces.
    private var starts = [0]
    private var lines = [0]

    public init(file: FileBytes, index: BlockIndex, format: LargeFormat) {
        self.file = file
        self.index = index
        self.format = format
        let length = file.size - format.bomLength
        if length > 0 { pieces = [Piece(isAdded: false, start: format.bomLength, length: length, breaks: try? index.breaks(in: format.bomLength..<file.size))] }
        updatePrefixes(from: 0)
    }

    /// Put back together from a crash journal. nil when a piece lies outside the file or the added bytes.
    init?(file: FileBytes, index: BlockIndex, format: LargeFormat, pieces: [Piece], added: [UInt8]) {
        guard pieces.allSatisfy({ $0.length > 0 && $0.start >= 0 && $0.start <= ($0.isAdded ? added.count : file.size) - $0.length }) else { return nil }
        self.init(file: file, index: index, format: format)
        self.added = added
        self.pieces = pieces.map { Piece(isAdded: $0.isAdded, start: $0.start, length: $0.length, breaks: nil) }
        updatePrefixes(from: 0)
    }

    /// The same text over another file with the same contents.
    func moved(to copy: FileBytes) -> LargeText {
        var moved = self
        moved.file = copy
        return moved
    }

    public var count: Int { starts[pieces.count] }
    /// nil while the index is being built.
    public var lineCount: Int? { lines[pieces.count] < 0 ? nil : lines[pieces.count] + 1 }

    private mutating func updatePrefixes(from first: Int) {
        let n = pieces.count
        if starts.count > n + 1 { starts.removeLast(starts.count - n - 1); lines.removeLast(lines.count - n - 1) }
        starts.reserveCapacity(n + 1); lines.reserveCapacity(n + 1)
        while starts.count < n + 1 { starts.append(0); lines.append(0) }
        pieces.withUnsafeBufferPointer { p in
            starts.withUnsafeMutableBufferPointer { s in
                lines.withUnsafeMutableBufferPointer { l in
                    for i in first..<n {
                        s[i + 1] = s[i] + p[i].length
                        let breaks = p[i].breaks ?? -1
                        l[i + 1] = l[i] < 0 || breaks < 0 ? -1 : l[i] + breaks
                    }
                }
            }
        }
    }

    /// The piece that has the byte at `offset`; the last one for the end of the text.
    private func piece(at offset: Int) -> Int {
        var low = 0, high = pieces.count          // starts[low] <= offset < starts[high]
        while high - low > 1 {
            let middle = (low + high) / 2
            if starts[middle] <= offset { low = middle } else { high = middle }
        }
        return low
    }

    // MARK: reading

    public func read(_ range: Range<Int>, into buffer: UnsafeMutableRawBufferPointer) throws {
        precondition(range.lowerBound >= 0 && range.upperBound <= count && buffer.count >= range.count)
        guard !range.isEmpty else { return }
        var i = piece(at: range.lowerBound), at = range.lowerBound
        while at < range.upperBound {
            let p = pieces[i], skip = at - starts[i], length = min(p.length - skip, range.upperBound - at)
            let target = UnsafeMutableRawBufferPointer(rebasing: buffer[(at - range.lowerBound)..<(at - range.lowerBound + length)])
            if p.isAdded {
                added.withUnsafeBytes { target.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[(p.start + skip)..<(p.start + skip + length)])) }
            } else {
                try file.read(at: p.start + skip, into: target)
            }
            at += length
            i += 1
        }
    }

    public func bytes(in range: Range<Int>) throws -> [UInt8] {
        try [UInt8](unsafeUninitializedCapacity: range.count) { buffer, filled in
            try read(range, into: UnsafeMutableRawBufferPointer(buffer))
            filled = range.count
        }
    }

    // MARK: editing

    private func breaks(isAdded: Bool, _ range: Range<Int>) throws -> Int? {
        guard isAdded else { return try index.breaks(in: range) }
        return added.withUnsafeBytes { ByteCount.count(format.breakByte, in: UnsafeRawBufferPointer(rebasing: $0[range])).count }
    }

    private func part(of p: Piece, from: Int, to: Int) throws -> Piece {
        from == 0 && to == p.length ? p
            : Piece(isAdded: p.isAdded, start: p.start + from, length: to - from, breaks: try breaks(isAdded: p.isAdded, (p.start + from)..<(p.start + to)))
    }

    /// Swaps the pieces of `range` for others and returns the ones taken out. Nothing changes if it throws.
    private mutating func splice(_ range: Range<Int>, _ new: [Piece]) throws -> [Piece] {
        precondition(range.lowerBound >= 0 && range.upperBound <= count)
        // Pieces that come back from an undo may date from before the index was finished.
        let new = try index.isComplete ? new.map { $0.breaks == nil ? Piece(isAdded: $0.isAdded, start: $0.start, length: $0.length, breaks: try breaks(isAdded: $0.isAdded, $0.start..<($0.start + $0.length))) : $0 } : new
        guard !pieces.isEmpty else {
            pieces = new
            updatePrefixes(from: 0)
            version = Self.newVersion()
            return []
        }
        let first = piece(at: range.lowerBound), last = range.isEmpty ? first : piece(at: range.upperBound - 1)
        var removed: [Piece] = [], region: [Piece] = []
        let head = range.lowerBound - starts[first], tail = range.upperBound - starts[last]
        if head > 0 { region.append(try part(of: pieces[first], from: 0, to: head)) }
        region += new
        if tail < pieces[last].length { region.append(try part(of: pieces[last], from: tail, to: pieces[last].length)) }
        if !range.isEmpty {
            for i in first...last {
                removed.append(try part(of: pieces[i], from: i == first ? head : 0, to: i == last ? tail : pieces[i].length))
            }
        }
        // Join what belongs together again, so that undoing leaves no trail of cuts.
        var from = first, to = last + 1
        if from > 0 { from -= 1; region.insert(pieces[from], at: 0) }
        if to < pieces.count { region.append(pieces[to]); to += 1 }
        pieces.replaceSubrange(from..<to, with: Self.joined(region))
        updatePrefixes(from: from)
        version = Self.newVersion()
        return removed
    }

    /// The same with pieces that follow each other in their source made one.
    static func joined(_ pieces: [Piece]) -> [Piece] {
        var joined: [Piece] = []
        joined.reserveCapacity(pieces.count)
        for p in pieces {
            if let before = joined.last, before.continues(with: p), (before.breaks == nil) == (p.breaks == nil) {
                joined[joined.count - 1] = Piece(isAdded: p.isAdded, start: before.start, length: before.length + p.length, breaks: before.breaks.flatMap { a in p.breaks.map { a + $0 } })
            } else { joined.append(p) }
        }
        return joined
    }

    /// Replaces the bytes of `range`. The result undoes it.
    public mutating func replace(_ range: Range<Int>, with bytes: [UInt8]) throws -> LargeEdit {
        var new: [Piece] = []
        if !bytes.isEmpty {
            let breaks = bytes.withUnsafeBytes { ByteCount.count(format.breakByte, in: $0).count }
            new = [Piece(isAdded: true, start: added.count, length: bytes.count, breaks: breaks)]
            added += bytes
        }
        return LargeEdit(offset: range.lowerBound, removed: try splice(range, new), inserted: new)
    }

    /// Takes an edit back. The result brings it back again.
    public mutating func revert(_ edit: LargeEdit) throws -> LargeEdit {
        let length = edit.insertedLength
        _ = try splice(edit.offset..<(edit.offset + length), edit.removed)
        return LargeEdit(offset: edit.offset, removed: edit.inserted, inserted: edit.removed)
    }

    /// Call when the index is complete: the line breaks of every piece are known from here on.
    public mutating func indexFinished() throws {
        for i in pieces.indices where pieces[i].breaks == nil {
            let p = pieces[i]
            pieces[i] = Piece(isAdded: p.isAdded, start: p.start, length: p.length, breaks: try breaks(isAdded: p.isAdded, p.start..<(p.start + p.length)))
        }
        updatePrefixes(from: 0)
    }

    /// The text with every one of `matches` (in order, not overlapping) replaced by the same bytes. Goes over the text once.
    public func replacing(_ matches: [Range<Int>], with bytes: [UInt8], isCancelled: LargeCancel = { false }, progress: LargeProgress? = nil) throws -> (text: LargeText, edit: LargeEdit) {
        var result = self
        let breaks = bytes.withUnsafeBytes { ByteCount.count(format.breakByte, in: $0).count }
        let replacement = Piece(isAdded: true, start: added.count, length: bytes.count, breaks: breaks)
        result.added += bytes
        var new: [Piece] = []
        new.reserveCapacity(pieces.count + 2 * matches.count)
        var i = 0, at = 0       // the next byte to keep, and its piece
        func keep(upTo end: Int) throws {
            while at < end {
                while starts[i + 1] <= at { i += 1 }
                let to = min(end, starts[i + 1])
                new.append(try part(of: pieces[i], from: at - starts[i], to: to - starts[i]))
                at = to
            }
        }
        for (n, match) in matches.enumerated() {
            if n & 0xFFF == 0 {
                if isCancelled() { throw CancellationError() }
                progress?(Double(n) / Double(matches.count))
            }
            try keep(upTo: match.lowerBound)
            if !bytes.isEmpty { new.append(replacement) }
            at = match.upperBound
        }
        try keep(upTo: count)
        result.pieces = new
        result.updatePrefixes(from: 0)
        result.version = Self.newVersion()
        return (result, LargeEdit(offset: 0, removed: pieces, inserted: new))
    }

    // MARK: lines (counting from 1)

    /// The line `offset` is on; nil if that is not known yet.
    public func line(at offset: Int) throws -> Int? {
        guard !pieces.isEmpty else { return 1 }
        let i = piece(at: offset), p = pieces[i]
        guard lines[i] >= 0, let inside = try breaks(isAdded: p.isAdded, p.start..<(p.start + offset - starts[i])) else { return nil }
        return lines[i] + inside + 1
    }

    /// Where a line starts; nil if there is no such line, or it is not known yet (then `lineCount` is nil too).
    public func offset(ofLine line: Int) throws -> Int? {
        guard line > 1 else { return line == 1 ? 0 : nil }
        let wanted = line - 1                      // the break to look for
        var low = 0, high = pieces.count           // the first piece with lines[piece + 1] >= wanted, or unknown
        while low < high {
            let middle = (low + high) / 2
            if lines[middle + 1] >= 0, lines[middle + 1] < wanted { low = middle + 1 } else { high = middle }
        }
        guard low < pieces.count, lines[low] >= 0 else { return nil }
        let p = pieces[low], n = wanted - lines[low]
        if p.isAdded {
            var left = n
            for i in p.start..<(p.start + p.length) where added[i] == format.breakByte {
                left -= 1
                if left == 0 { return starts[low] + i + 1 - p.start }
            }
            return nil
        }
        guard let before = try index.breaks(in: 0..<p.start), let found = try index.offset(afterBreak: before + n), found <= p.start + p.length else { return nil }
        return starts[low] + found - p.start
    }
}

private final class VersionCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.withLock { value += 1; return value } }
}
