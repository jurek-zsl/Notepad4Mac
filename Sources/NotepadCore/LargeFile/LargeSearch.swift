import Foundation

/// Finds text in a large document by comparing bytes, many chunks at a time. Ignoring case goes character by character (é is É, ß is not SS).
public struct LargeSearch: Sendable {
    static let chunkSize = 4 * 1_048_576
    /// A replacement of more than this is refused: every one adds two pieces to the list an edit has to go through.
    public static let maxReplacements = 500_000

    /// For every character of the query, the byte sequences that count as it.
    private let characters: [[[UInt8]]]
    private let maxLength: Int
    /// The bytes a match can start with; with a fixed length, also those it can end with. They rule out nearly every place quickly.
    private let first: [UInt8]
    private let last: [UInt8]?
    private let chunkSize: Int

    /// nil when the query is empty or has a character the file's encoding lacks (so it cannot be there).
    public init?(query: String, matchCase: Bool, format: LargeFormat) { self.init(query: query, matchCase: matchCase, format: format, chunkSize: Self.chunkSize) }

    init?(query: String, matchCase: Bool, format: LargeFormat, chunkSize: Int) {
        func bytes(_ s: String) -> [UInt8]? {
            format.isUTF8 ? Array(s.utf8) : s.data(using: format.encoding == .macRoman ? .macOSRoman : .windowsCP1252).map { Array($0) }
        }
        var characters: [[[UInt8]]] = []
        let query = query.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for scalar in query.unicodeScalars {
            if scalar == "\n" { characters.append([format.newline]); continue }
            guard let exact = bytes(String(scalar)) else { return nil }
            var forms = [exact]
            if !matchCase {
                for other in [scalar.properties.lowercaseMapping, scalar.properties.uppercaseMapping] where other.unicodeScalars.count == 1 {
                    if let b = bytes(other), !forms.contains(b) { forms.append(b) }
                }
            }
            characters.append(forms)
        }
        guard !characters.isEmpty else { return nil }
        self.characters = characters
        self.chunkSize = chunkSize
        maxLength = characters.reduce(0) { $0 + $1.map(\.count).max()! }
        first = Array(Set(characters[0].map { $0[0] }))
        last = characters.allSatisfy { forms in forms.allSatisfy { $0.count == forms[0].count } } ? Array(Set(characters.last!.map { $0.last! })) : nil
    }

    /// The length of the match that starts at `i`, if there is one.
    private func length(of p: UnsafeRawBufferPointer, at i: Int) -> Int? {
        var at = i
        next: for forms in characters {
            for form in forms where at + form.count <= p.count {
                var same = true
                for k in 0..<form.count where p[at + k] != form[k] { same = false; break }
                if same { at += form.count; continue next }
            }
            return nil
        }
        return at - i
    }

    /// Calls `found` with every match that starts in 0..<`starts`, also overlapping ones, until it returns false.
    private func scan(_ p: UnsafeRawBufferPointer, starts: Int, _ found: (Int, Int) -> Bool) {
        typealias V = SIMD32<UInt8>
        guard let base = p.baseAddress else { return }
        let a = V(repeating: first[0]), b = V(repeating: first.count > 1 ? first[1] : first[0]), c = V(repeating: first.last!)
        let ends = last ?? [0]
        let x = V(repeating: ends[0]), y = V(repeating: ends.count > 1 ? ends[1] : ends[0]), z = V(repeating: ends.last!)
        let distance = maxLength - 1
        var i = 0
        while i + V.scalarCount <= starts, i + distance + V.scalarCount <= p.count {
            let v = base.loadUnaligned(fromByteOffset: i, as: V.self)
            var mask = (v .== a) .| (v .== b) .| (v .== c)
            if last != nil, distance > 0 {
                let w = base.loadUnaligned(fromByteOffset: i + distance, as: V.self)
                mask = mask .& ((w .== x) .| (w .== y) .| (w .== z))
            }
            if any(mask) {
                for k in 0..<V.scalarCount where mask[k] {
                    if let n = length(of: p, at: i + k), !found(i + k, n) { return }
                }
            }
            i += V.scalarCount
        }
        while i < min(starts, p.count) {
            if first.contains(p[i]), let n = length(of: p, at: i), !found(i, n) { return }
            i += 1
        }
    }

    /// Reads one chunk with enough after it for a match that starts at its end, and looks at it.
    private func withChunk<T>(_ text: LargeText, _ chunk: Range<Int>, end: Int, _ body: (UnsafeRawBufferPointer) -> T) throws -> T {
        let to = min(end, chunk.upperBound + maxLength - 1)
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: to - chunk.lowerBound, alignment: 16)
        defer { buffer.deallocate() }
        try text.read(chunk.lowerBound..<to, into: buffer)
        return body(UnsafeRawBufferPointer(buffer))
    }

    /// Cuts `range` into chunks and runs `work` on a batch of them at once, in order (or from the end), until `handle` returns false.
    private func eachChunk<T>(of range: Range<Int>, size: Int, backwards: Bool, isCancelled: LargeCancel, progress: (Int) -> Void,
                              work: @Sendable (Range<Int>) throws -> T, handle: (T) throws -> Bool) throws {
        let total = (range.count + size - 1) / size
        var done = 0, batch = 1         // one chunk first: the next match is usually near
        while done < total {
            if isCancelled() { throw CancellationError() }
            let n = min(batch, total - done), before = done
            let results = Parallel.map(n) { k -> Result<T, Error> in
                let i = backwards ? total - 1 - before - k : before + k
                let start = range.lowerBound + i * size
                return Result { try work(start..<min(range.upperBound, start + size)) }
            }
            for r in results { if try !handle(try r.get()) { return } }
            done += n
            progress(min(range.count, done * size))
            batch = max(2, ProcessInfo.processInfo.activeProcessorCount)
        }
    }

    /// Forward: the first match that starts at or after `from`. Backwards: the last one that ends at or before it. With `wrap` the whole text is searched
    /// when there is none (the same rules as `FindEngine.find`).
    public func first(in text: LargeText, from: Int, backwards: Bool, wrap: Bool, isCancelled: LargeCancel = { false }, progress: LargeProgress? = nil) throws -> Range<Int>? {
        let from = min(max(0, from), text.count)
        let ranges = [backwards ? 0..<from : from..<text.count] + (wrap ? [0..<text.count] : [])
        let total = max(1, ranges.reduce(0) { $0 + $1.count })
        var finished = 0
        for range in ranges {
            var result: Range<Int>?
            try eachChunk(of: range, size: chunkSize, backwards: backwards, isCancelled: isCancelled, progress: { progress?(Double(finished + $0) / Double(total)) }) { chunk -> Range<Int>? in
                try withChunk(text, chunk, end: range.upperBound) { p in
                    var hit: Range<Int>?
                    scan(p, starts: chunk.count) { at, n in
                        hit = (chunk.lowerBound + at)..<(chunk.lowerBound + at + n)
                        return backwards           // keep going to the last one
                    }
                    return hit
                }
            } handle: { hit in
                result = hit
                return hit == nil
            }
            if let result { return result }
            finished += range.count
        }
        return nil
    }

    /// Every match from the top, none overlapping another. Throws `tooManyMatches` beyond `limit`.
    public func all(in text: LargeText, limit: Int = LargeSearch.maxReplacements, isCancelled: LargeCancel = { false }, progress: LargeProgress? = nil) throws -> [Range<Int>] {
        struct Hit { var offset, length: UInt32 }
        var matches: [Range<Int>] = []
        var free = 0         // the end of the last one taken
        try eachChunk(of: 0..<text.count, size: min(chunkSize, 1_048_576), backwards: false, isCancelled: isCancelled, progress: { progress?(Double($0) / Double(max(1, text.count))) }) { chunk -> (Int, [Hit]) in
            try withChunk(text, chunk, end: text.count) { p in
                var hits: [Hit] = []
                scan(p, starts: chunk.count) { at, n in hits.append(Hit(offset: UInt32(at), length: UInt32(n))); return true }
                return (chunk.lowerBound, hits)
            }
        } handle: { start, hits in
            // Which of several overlapping ones count depends on everything before them, so this is not done in the chunks.
            for hit in hits where start + Int(hit.offset) >= free {
                let at = start + Int(hit.offset)
                free = at + Int(hit.length)
                matches.append(at..<free)
                if matches.count > limit { throw LargeFileError.tooManyMatches(limit) }
            }
            return true
        }
        return matches
    }

    /// True when `range` is exactly one match.
    public func matches(_ text: LargeText, _ range: Range<Int>) throws -> Bool {
        guard !range.isEmpty, range.count <= maxLength else { return false }
        return try text.bytes(in: range).withUnsafeBytes { length(of: $0, at: 0) == range.count }
    }
}
