import CoreGraphics
import Foundation
import ImageIO
import NotepadCore

/// A small picture drawn from rows of characters, each standing for a colour.
public struct PixelPicture {
    public static let maxSide = SkinPackage.maxBitmapDimension
    public let size: PixelSize
    private let rgba: [UInt8]
    private let isOpaque: Bool

    /// A dot or a space is transparent unless the palette says otherwise.
    public init(rows: [String], palette: [String: String], scale: Int = 1) throws {
        guard (1...32).contains(scale) else { throw ToolError("“scale” must be 1 to 32.") }
        guard let width = rows.first?.count, width > 0 else { throw ToolError("“rows” is empty.") }
        if let wrong = rows.firstIndex(where: { $0.count != width }) { throw ToolError("All rows must have the same length. Row 1 has \(width) characters, row \(wrong + 1) has \(rows[wrong].count).") }
        guard width * scale <= Self.maxSide, rows.count * scale <= Self.maxSide else { throw ToolError("The picture would be larger than \(Self.maxSide) x \(Self.maxSide). Use fewer rows or a smaller scale.") }
        var colors: [Character: [UInt8]] = [".": [0, 0, 0, 0], " ": [0, 0, 0, 0]]
        for (key, value) in palette {
            guard key.count == 1, let character = key.first else { throw ToolError("“\(key)” in the palette must be a single character.") }
            colors[character] = try Self.color(value)
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * rows.count * scale * scale * 4)
        for row in rows {
            var line: [UInt8] = []
            for character in row {
                guard let color = colors[character] else { throw ToolError("“\(character)” is not in the palette.") }
                for _ in 0..<scale { line += color }
            }
            for _ in 0..<scale { bytes += line }
        }
        rgba = bytes
        isOpaque = stride(from: 3, to: bytes.count, by: 4).allSatisfy { bytes[$0] == 255 }
        size = PixelSize(width: width * scale, height: rows.count * scale)
    }

    private static func color(_ text: String) throws -> [UInt8] {
        if text.lowercased() == "transparent" { return [0, 0, 0, 0] }
        var hex = text.hasPrefix("#") ? String(text.dropFirst()) : text
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        if hex.count == 6 { hex += "FF" }
        guard hex.count == 8, hex.allSatisfy(\.isHexDigit), let value = UInt32(hex, radix: 16) else { throw ToolError("“\(text)” is not a colour. Write #RRGGBB, #RRGGBBAA or transparent.") }
        return [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> UInt32($0)) }
    }

    public func png() throws -> Data {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: size.width, height: size.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let data = Self.png(of: image) else { throw ToolError("The picture could not be made.") }
        return data
    }

    /// 24 bits per pixel, as classic skins have.
    public func bmp() throws -> Data {
        guard isOpaque else { throw ToolError("A BMP cannot be transparent. Give every character a full colour, or draw a .png.") }
        let row = (size.width * 3 + 3) / 4 * 4
        var data = Data([0x42, 0x4D])
        func add(_ value: Int, _ bytes: Int) { for i in 0..<bytes { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        for (value, bytes) in [(54 + row * size.height, 4), (0, 4), (54, 4), (40, 4), (size.width, 4), (size.height, 4), (1, 2), (24, 2), (0, 4), (row * size.height, 4), (2835, 4), (2835, 4), (0, 4), (0, 4)] { add(value, bytes) }
        for y in stride(from: size.height - 1, through: 0, by: -1) {
            for x in 0..<size.width { let i = (y * size.width + x) * 4; data.append(contentsOf: [rgba[i + 2], rgba[i + 1], rgba[i]]) }
            data.append(contentsOf: [UInt8](repeating: 0, count: row - size.width * 3))
        }
        return data
    }

    static func png(of image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Any PNG or BMP of a reasonable size as a PNG, to look at.
    static func png(from data: Data) -> Data? {
        guard let size = ImageInfo.size(of: data) ?? BMPInfo.size(of: data), size.width <= maxSide, size.height <= maxSide,
              let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return png(of: image)
    }
}
