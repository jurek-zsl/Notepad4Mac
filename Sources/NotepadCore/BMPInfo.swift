import Foundation

public struct PixelSize: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public init(width: Int, height: Int) { self.width = width; self.height = height }
}

/// Reads only the size from a BMP header, so hostile or enormous bitmaps can be rejected before anything decodes them.
public enum BMPInfo {
    public static func size(of data: Data) -> PixelSize? {
        let d = data.prefix(26)
        guard d.count >= 26, d[d.startIndex] == 0x42, d[d.startIndex + 1] == 0x4D else { return nil }
        let b = Array(d)
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func i32(_ i: Int) -> Int {
            Int(Int32(bitPattern: UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24))
        }
        let headerSize = i32(14)
        if headerSize == 12 { return PixelSize(width: u16(18), height: u16(20)) }
        guard headerSize >= 40 else { return nil }
        let w = i32(18), h = abs(i32(22))
        guard w > 0, h > 0 else { return nil }
        return PixelSize(width: w, height: h)
    }
}
