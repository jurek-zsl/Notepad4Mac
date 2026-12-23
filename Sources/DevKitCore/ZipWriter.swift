import Compression
import Foundation
import NotepadCore

/// Writes a zip file in memory. Entries are deflated when that makes them smaller, and carry a fixed date, so the same files always give the same bytes.
public enum ZipWriter {
    public static func archive(_ files: [(name: String, data: Data)]) throws -> Data {
        guard files.count <= Int(UInt16.max), files.allSatisfy({ $0.data.count <= Int(Int32.max) && $0.name.utf8.count <= Int(UInt16.max) }) else { throw ZipError.tooLarge }
        var body = Data(), directory = Data()
        for (name, data) in files {
            let packed = deflated(data), nameBytes = Data(name.utf8)
            var header = Data()
            header.add16(20)                                       // version that can read it
            header.add16(name.allSatisfy(\.isASCII) ? 0 : 1 << 11) // the name is UTF-8
            header.add16(packed == nil ? 0 : 8)                    // stored or deflated
            header.add16(0); header.add16(0x21)                    // 1 January 1980, 0:00
            header.add32(crc32(data))
            header.add32(UInt32(packed?.count ?? data.count)); header.add32(UInt32(data.count))
            header.add16(UInt16(nameBytes.count)); header.add16(0) // no extra field

            directory.add32(0x02014b50); directory.add16(20)
            directory.append(header)
            directory.add16(0); directory.add16(0); directory.add16(0); directory.add32(0)   // no comment, disk 0, no attributes
            directory.add32(UInt32(body.count))
            directory.append(nameBytes)

            body.add32(0x04034b50)
            body.append(header); body.append(nameBytes); body.append(packed ?? data)
        }
        let start = body.count
        body.append(directory)
        body.add32(0x06054b50); body.add16(0); body.add16(0)
        body.add16(UInt16(files.count)); body.add16(UInt16(files.count))
        body.add32(UInt32(directory.count)); body.add32(UInt32(start)); body.add16(0)
        return body
    }

    /// The data deflated, or nil if that would not make it smaller.
    private static func deflated(_ data: Data) -> Data? {
        guard data.count > 1 else { return nil }
        var out = [UInt8](repeating: 0, count: data.count - 1)
        let written = data.withUnsafeBytes { compression_encode_buffer(&out, out.count, $0.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB) }
        return written == 0 ? nil : Data(out[0..<written])
    }

    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 } }

    static func crc32(_ data: Data) -> UInt32 {
        table.withUnsafeBufferPointer { table in ~data.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }
    }
}

private extension Data {
    mutating func add16(_ value: UInt16) { append(UInt8(value & 0xFF)); append(UInt8(value >> 8)) }
    mutating func add32(_ value: UInt32) { add16(UInt16(value & 0xFFFF)); add16(UInt16(value >> 16)) }
}
