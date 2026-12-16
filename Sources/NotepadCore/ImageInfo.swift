import Foundation

/// Reads only the pixel size from the header of a PNG or BMP, so oversized or hostile pictures are rejected before decoding.
public enum ImageInfo {
    public static func size(of data: Data) -> PixelSize? {
        if let bmp = BMPInfo.size(of: data) { return bmp }
        let b = Array(data.prefix(24))
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard b.count == 24, Array(b[0..<8]) == signature, Array(b[12..<16]) == Array("IHDR".utf8) else { return nil }
        func be32(_ i: Int) -> Int { Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]) }
        let w = be32(16), h = be32(20)
        guard w > 0, h > 0 else { return nil }
        return PixelSize(width: w, height: h)
    }
}
