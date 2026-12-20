import Darwin
import Foundation

/// Counting one byte value in memory.
enum ByteCount {
    /// How often `byte` occurs, and whether any byte is outside ASCII.
    static func count(_ byte: UInt8, in p: UnsafeRawBufferPointer) -> (count: Int, hasHighBytes: Bool) {
        guard let base = p.baseAddress else { return (0, false) }
        let low: UInt64 = 0x7F7F_7F7F_7F7F_7F7F
        let pattern = UInt64(byte) &* 0x0101_0101_0101_0101
        var total = 0, seen: UInt64 = 0, i = 0
        while i + 8 <= p.count {
            let word = base.loadUnaligned(fromByteOffset: i, as: UInt64.self)
            seen |= word
            let x = word ^ pattern
            total &+= (~(((x & low) &+ low) | x | low)).nonzeroBitCount   // one bit for every byte of x that is zero
            i += 8
        }
        while i < p.count {
            seen |= UInt64(p[i])
            if p[i] == byte { total += 1 }
            i += 1
        }
        return (total, seen & ~low != 0)
    }
}

/// How many line breaks come before every 64 KB of a file. That is enough to get from an offset to its line number and back by looking at one
/// block, for 130 KB of memory per GB of file. Built in the background; until then it answers for the part it has seen.
public final class BlockIndex: @unchecked Sendable {   // `lock` guards what changes
    typealias UTF8Count = UTF8Scan.Count
    static let blockSize = 65_536
    /// What one thread takes at a time.
    static let chunkSize = 64 * blockSize
    /// Ranges up to this long are counted by reading them.
    private static let direct = 2 * blockSize

    /// The same contents from here on, but from another file.
    func read(from copy: FileBytes) { lock.withLock { source = copy } }
    private var source: FileBytes
    var file: FileBytes { lock.withLock { source } }
    let breakByte: UInt8
    private let lock = NSLock()
    /// counts[i]: line breaks in the first i blocks.
    private var counts = [0]
    private var done = false
    private var totalUTF8 = UTF8Count()
    private var otherBreaks = false

    public init(file: FileBytes, breakByte: UInt8) {
        source = file
        self.breakByte = breakByte
        if file.size == 0 { done = true }
    }

    /// For a file that only grew since `old` was built: what `old` knows about whole blocks still holds.
    public init(file: FileBytes, breakByte: UInt8, continuing old: BlockIndex) {
        source = file
        self.breakByte = breakByte
        old.lock.lock()
        defer { old.lock.unlock() }
        guard old.breakByte == breakByte, old.done, let resume = old.resume else { return }
        counts = Array(old.counts.prefix(resume.blocks + 1))
        totalUTF8 = resume.utf8
        otherBreaks = resume.otherBreaks
    }
    /// The state a little before the end, for `init(continuing:)`.
    private var resume: (blocks: Int, utf8: UTF8Count, otherBreaks: Bool)?

    public var isComplete: Bool { lock.withLock { done } }
    public var covered: Int { lock.withLock { min(source.size, (counts.count - 1) * Self.blockSize) } }
    /// Characters and stray bytes; meaningful once complete.
    var utf8: UTF8Count { lock.withLock { totalUTF8 } }
    /// In a file read as having CR line breaks: there is an LF after all.
    public var sawLineFeed: Bool { lock.withLock { otherBreaks } }

    private struct Block { var breaks: Int, utf8: UTF8Count, sawLineFeed: Bool }
    private struct Part { var blocks: [Block] = []; var error: Error? }

    /// Reads the rest of the file on all cores. Throws `CancellationError` when cancelled; what was counted by then stays usable.
    public func build(isCancelled: @escaping LargeCancel = { false }, progress: LargeProgress? = nil) throws {
        let size = file.size
        let workers = max(2, ProcessInfo.processInfo.activeProcessorCount)
        while true {
            if isCancelled() { throw CancellationError() }
            let start = covered
            guard start < size else { break }
            let jobs = min(workers, (size - start + Self.chunkSize - 1) / Self.chunkSize)
            let parts = Parallel.map(jobs) { self.countChunk(at: start + $0 * Self.chunkSize) }
            if let error = parts.lazy.compactMap(\.error).first { throw error }
            lock.withLock {
                // Up to here an append changes nothing, not even a character cut by the former end of the file.
                let settled = (size - min(size, 8)) / Self.blockSize
                for block in parts.lazy.flatMap(\.blocks) {
                    if counts.count - 1 == settled { resume = (settled, totalUTF8, otherBreaks) }
                    counts.append(counts.last! + block.breaks)
                    totalUTF8.valid += block.utf8.valid
                    totalUTF8.invalid += block.utf8.invalid
                    otherBreaks = otherBreaks || block.sawLineFeed
                }
                if (counts.count - 1) * Self.blockSize >= size { done = true }
            }
            progress?(Double(covered) / Double(size))
        }
    }

    private func countChunk(at start: Int) -> Part {
        var part = Part()
        let file = self.file
        let end = min(file.size, start + Self.chunkSize), from = max(0, start - 3), to = min(file.size, end + 3)
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: to - from, alignment: 16)
        defer { buffer.deallocate() }
        do { try file.read(at: from, into: buffer) } catch { part.error = error; return part }
        let bytes = UnsafeRawBufferPointer(buffer)
        var at = start
        while at < end {
            let stop = min(end, at + Self.blockSize)
            let block = UnsafeRawBufferPointer(rebasing: bytes[(at - from)..<(stop - from)])
            let (count, high) = ByteCount.count(breakByte, in: block)
            let utf8 = high ? UTF8Scan.count(bytes.bindMemory(to: UInt8.self), starting: (at - from)..<(stop - from)) : UTF8Count()
            part.blocks.append(Block(breaks: count, utf8: utf8, sawLineFeed: breakByte != 10 && memchr(block.baseAddress!, 10, block.count) != nil))
            at = stop
        }
        return part
    }

    /// Line breaks in the file before `offset`; nil if that part has not been counted yet.
    private func breaks(before offset: Int) throws -> Int? {
        let block = min(offset / Self.blockSize, file.size / Self.blockSize)
        guard let known = lock.withLock({ block < counts.count ? counts[block] : nil }) else { return nil }
        return known + (try direct(block * Self.blockSize, offset))
    }

    private func direct(_ from: Int, _ to: Int) throws -> Int {
        guard to > from else { return 0 }
        return try withUnsafeTemporaryAllocation(byteCount: to - from, alignment: 16) { buffer in
            try file.read(at: from, into: buffer)
            return ByteCount.count(breakByte, in: UnsafeRawBufferPointer(buffer)).count
        }
    }

    /// Line breaks in a part of the file; nil while the index does not reach far enough to know.
    public func breaks(in range: Range<Int>) throws -> Int? {
        if range.count <= Self.direct { return try direct(range.lowerBound, range.upperBound) }
        guard let a = try breaks(before: range.lowerBound), let b = try breaks(before: range.upperBound) else { return nil }
        return b - a
    }

    /// The offset just after the `n`th line break of the file (counting from 1); nil if there is none, or none known yet.
    public func offset(afterBreak n: Int) throws -> Int? {
        precondition(n >= 1)
        let found: (block: Int, before: Int)? = lock.withLock {
            guard counts.last! >= n else { return nil }
            var low = 0, high = counts.count - 1          // counts[low] < n <= counts[high]
            while high - low > 1 {
                let middle = (low + high) / 2
                if counts[middle] < n { low = middle } else { high = middle }
            }
            return (low, counts[low])
        }
        guard let found else { return nil }
        let start = found.block * Self.blockSize
        let bytes = try file.read(at: start, count: min(Self.blockSize, file.size - start))
        var left = n - found.before
        for (i, byte) in bytes.enumerated() where byte == breakByte {
            left -= 1
            if left == 0 { return start + i + 1 }
        }
        return nil
    }
}

/// Runs the same work for 0..<count on all cores and returns the results in order.
enum Parallel {
    static func map<T>(_ count: Int, _ work: @Sendable (Int) -> T) -> [T] {
        if count == 1 { return [work(0)] }
        let results = UnsafeMutableBufferPointer<T?>.allocate(capacity: count)
        results.initialize(repeating: nil)
        defer { results.deinitialize(); results.deallocate() }
        nonisolated(unsafe) let slots = results   // every index is written by one thread only
        DispatchQueue.concurrentPerform(iterations: count) { slots[$0] = work($0) }
        return results.map { $0! }
    }
}
