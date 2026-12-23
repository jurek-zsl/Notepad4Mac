// Draws the Notepad4Mac icon (retro pixel art, see below) at every iconset size and builds Resources/AppIcon.icns with iconutil.
// Usage: swift Scripts/make-icon.swift [--devkit]
// --devkit adds an amber {} on the screen and writes Resources/DevKitIcon.icns, the icon of Notepad4Mac DevKit.
import AppKit

// The icon is pixel art on a 32 x 32 grid: a Winamp-style bevelled window with notepad binding rings on top and
// phosphor-green text on its screen. Sizes that are a multiple of 32 are plain enlargements (hard edges, no smoothing);
// 16 px averages 2 x 2 cells.
struct RGBA { var r, g, b, a: UInt8 }
func hex(_ v: UInt32, _ a: UInt8 = 255) -> RGBA { RGBA(r: UInt8(v >> 16 & 255), g: UInt8(v >> 8 & 255), b: UInt8(v & 255), a: a) }

let grid = 32
var cells = [RGBA](repeating: RGBA(r: 0, g: 0, b: 0, a: 0), count: grid * grid)
func put(_ x: Int, _ y: Int, _ c: RGBA) { if x >= 0, y >= 0, x < grid, y < grid { cells[y * grid + x] = c } }
func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: RGBA) { for yy in y..<(y + h) { for xx in x..<(x + w) { put(xx, yy, c) } } }

let steel = hex(0x5B6479), steelLight = hex(0xB7C0D4), steelDark = hex(0x262B3C), frame = hex(0x14182A)
let title = hex(0x323A52), grip = hex(0x8F9AB5), screen = hex(0x07140B)
let green = hex(0x58FF58), greenDim = hex(0x34C444), cursor = hex(0xE6FFE6), amber = hex(0xFFB000)

box(4, 6, 26, 24, hex(0x000000, 90))                        // hard shadow
box(3, 5, 26, 24, steel)                                    // bezel
box(3, 5, 26, 1, steelLight); box(3, 5, 1, 24, steelLight)  // bevel: light top and left
box(3, 28, 26, 1, steelDark); box(28, 5, 1, 24, steelDark)  // dark bottom and right
box(5, 7, 22, 4, title)                                     // title bar
box(6, 8, 11, 1, grip); box(6, 10, 11, 1, grip)             // grip lines
box(19, 8, 2, 2, steelLight); box(22, 8, 2, 2, steelLight); box(25, 8, 2, 2, amber)   // caption buttons
box(5, 12, 22, 15, frame); box(6, 13, 20, 13, screen)       // screen
func text(_ y: Int, _ runs: [(Int, Int)], _ c: RGBA) { for (x, w) in runs { box(x, y, w, 1, c) } }
text(15, [(8, 4), (13, 5), (19, 5)], green)
text(18, [(8, 6), (15, 4)], greenDim)
text(21, [(8, 3), (12, 8), (21, 3)], greenDim)
text(24, [(8, 5)], greenDim)
box(14, 23, 2, 2, cursor)                                   // cursor block
for i in 0..<6 {                                            // wire binding loops through the top edge, with punched holes
    let x = 5 + i * 4
    box(x, 2, 3, 1, hex(0xD5DBEA))                          // top of the loop
    box(x, 3, 1, 3, hex(0xD5DBEA)); box(x + 2, 3, 1, 3, hex(0x8E98B2))   // legs (the gap between shows the background)
    box(x, 6, 3, 1, frame)                                  // hole in the bezel
}

let devkit = CommandLine.arguments.contains("--devkit")
if devkit {
    box(16, 16, 9, 9, screen)
    let mark = [".XX.XX.", ".X...X.", ".X...X.", "X.....X", ".X...X.", ".X...X.", ".XX.XX."]
    for (y, row) in mark.enumerated() { for (x, c) in row.enumerated() where c == "X" { put(17 + x, 17 + y, amber) } }
}

func render(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: size, height: size)
    let data = rep.bitmapData!
    let stride = rep.bytesPerRow
    for y in 0..<size {
        for x in 0..<size {
            var r = 0, g = 0, b = 0, a = 0, n = 0
            // Size >= 32: one cell covers whole pixels. Size 16: each pixel averages the 2 x 2 cells under it.
            let cx0 = x * grid / size, cx1 = max(cx0 + 1, (x + 1) * grid / size)
            let cy0 = y * grid / size, cy1 = max(cy0 + 1, (y + 1) * grid / size)
            for cy in cy0..<cy1 { for cx in cx0..<cx1 {
                let c = cells[cy * grid + cx]
                r += Int(c.r) * Int(c.a); g += Int(c.g) * Int(c.a); b += Int(c.b) * Int(c.a); a += Int(c.a); n += 1
            } }
            let o = y * stride + x * 4
            // Premultiplied RGBA, which is what the bitmap rep stores.
            data[o] = UInt8(r / (n * 255)); data[o + 1] = UInt8(g / (n * 255)); data[o + 2] = UInt8(b / (n * 255)); data[o + 3] = UInt8(a / n)
        }
    }
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath)
let iconset = fm.temporaryDirectory.appendingPathComponent("AppIcon-\(ProcessInfo.processInfo.processIdentifier).iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try fm.createDirectory(at: root.appendingPathComponent("Resources"), withIntermediateDirectories: true)
let out = root.appendingPathComponent("Resources/\(devkit ? "DevKitIcon" : "AppIcon").icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try p.run(); p.waitUntilExit()
try? fm.removeItem(at: iconset)
exit(p.terminationStatus)
