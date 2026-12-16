import Compression
import Foundation

public enum ZipError: Error, Equatable, Sendable {
    case notAZip, truncated, unsupportedCompression, tooLarge, tooManyEntries, corruptEntry
}

public struct ZipLimits: Sendable {
    public var maxEntryBytes = 8 * 1024 * 1024
    public var maxTotalBytes = 32 * 1024 * 1024
    public var maxEntries = 256
    public init() {}
}

/// Reads a zip file held in memory. Only stored and deflate entries are supported, sizes are checked against
/// `ZipLimits` before anything is inflated, and entry names are only ever dictionary keys (never paths).
public struct ZipArchive: Sendable {
    private struct Entry: Sendable {
        let method: UInt16
        let compressedSize: Int
        let size: Int
        let localOffset: Int
    }

    private let bytes: Data
    private let entries: [String: Entry]
    public let entryNames: [String]

    public init(data: Data, limits: ZipLimits = ZipLimits()) throws {
        let bytes = data.subdata(in: data.startIndex..<data.endIndex)   // zero-based indices
        self.bytes = bytes
        guard bytes.count >= 22 else { throw ZipError.notAZip }

        // End-of-central-directory record: scan back over at most a 64 KB comment.
        var eocd: Int?
        var i = bytes.count - 22
        let stop = max(0, bytes.count - 22 - 65535)
        while i >= stop {
            if Self.u32(bytes, i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard let eocd else { throw ZipError.notAZip }

        let count = Int(Self.u16(bytes, eocd + 10))
        let directorySize = Int(Self.u32(bytes, eocd + 12))
        let directoryOffset = Int(Self.u32(bytes, eocd + 16))
        guard count <= limits.maxEntries else { throw ZipError.tooManyEntries }
        guard directoryOffset >= 0, directoryOffset + directorySize <= eocd else { throw ZipError.truncated }

        var parsed: [String: Entry] = [:]
        var names: [String] = []
        var total = 0
        var p = directoryOffset
        let end = directoryOffset + directorySize
        for _ in 0..<count {
            guard p + 46 <= end, Self.u32(bytes, p) == 0x02014b50 else { throw ZipError.truncated }
            let method = Self.u16(bytes, p + 10)
            let compressed = Int(Self.u32(bytes, p + 20))
            let size = Int(Self.u32(bytes, p + 24))
            let nameLength = Int(Self.u16(bytes, p + 28))
            let extraLength = Int(Self.u16(bytes, p + 30))
            let commentLength = Int(Self.u16(bytes, p + 32))
            let offset = Int(Self.u32(bytes, p + 42))
            guard p + 46 + nameLength + extraLength + commentLength <= end else { throw ZipError.truncated }
            guard size <= limits.maxEntryBytes else { throw ZipError.tooLarge }
            total += size
            guard total <= limits.maxTotalBytes else { throw ZipError.tooLarge }
            let name = String(decoding: bytes[(p + 46)..<(p + 46 + nameLength)], as: UTF8.self)
            if parsed[name] == nil {
                parsed[name] = Entry(method: method, compressedSize: compressed, size: size, localOffset: offset)
                names.append(name)
            }
            p += 46 + nameLength + extraLength + commentLength
        }
        entries = parsed
        entryNames = names
    }

    public func contents(of name: String) throws -> Data {
        guard let e = entries[name] else { throw ZipError.corruptEntry }
        guard e.method == 0 || e.method == 8 else { throw ZipError.unsupportedCompression }
        let h = e.localOffset
        guard h >= 0, h + 30 <= bytes.count, Self.u32(bytes, h) == 0x04034b50 else { throw ZipError.truncated }
        let start = h + 30 + Int(Self.u16(bytes, h + 26)) + Int(Self.u16(bytes, h + 28))
        guard start + e.compressedSize <= bytes.count else { throw ZipError.truncated }
        let body = bytes.subdata(in: start..<(start + e.compressedSize))

        if e.method == 0 {
            guard e.compressedSize == e.size else { throw ZipError.corruptEntry }
            return body
        }
        if e.size == 0 { return Data() }
        // One spare byte so an over-long stream is detected instead of silently cut off.
        var out = [UInt8](repeating: 0, count: e.size + 1)
        let produced = body.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(&out, out.count, base, body.count, nil, COMPRESSION_ZLIB)
        }
        guard produced == e.size else { throw ZipError.corruptEntry }
        return Data(out[0..<produced])
    }

    private static func u16(_ d: Data, _ i: Int) -> UInt16 { UInt16(d[i]) | UInt16(d[i + 1]) << 8 }
    private static func u32(_ d: Data, _ i: Int) -> UInt32 {
        UInt32(d[i]) | UInt32(d[i + 1]) << 8 | UInt32(d[i + 2]) << 16 | UInt32(d[i + 3]) << 24
    }
}
