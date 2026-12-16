// Generates the six original skins into Resources/Skins/*.npsz (original pixel art, no Winamp artwork).
// Usage: swift Scripts/make-skins.swift
//
// Each skin is a Notepad4Mac skin (.npsz, a zip laid out like a Winamp skin): pledit.bmp (280x186) and titlebar.bmp (344x87) laid out like the published skin
// format (sprite rectangles are the same numbers as SkinLayout), pledit.txt for colours, plus the Notepad-only extras
// notepad.txt, npmenu.bmp (8x20 tile) and npstatus.bmp (8x22 tile), and two pictures, art-top-right.png and
// art-bottom-right.png, drawn pixel for pixel in the corners of the text area.
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Color { var r, g, b: UInt8
    init(_ hex: UInt32) { r = UInt8((hex >> 16) & 255); g = UInt8((hex >> 8) & 255); b = UInt8(hex & 255) }
    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
    func mixed(_ o: Color, _ t: Double) -> Color {
        func m(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8((Double(a) * (1 - t) + Double(b) * t).rounded()) }
        var c = self; c.r = m(r, o.r); c.g = m(g, o.g); c.b = m(b, o.b); return c
    }
}

struct Canvas {
    let w, h: Int
    var px: [UInt8]
    init(_ w: Int, _ h: Int, _ c: Color) {
        self.w = w; self.h = h
        px = (0..<(w * h)).flatMap { _ in [c.r, c.g, c.b] }
    }
    mutating func dot(_ x: Int, _ y: Int, _ c: Color) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let i = (y * w + x) * 3
        px[i] = c.r; px[i + 1] = c.g; px[i + 2] = c.b
    }
    mutating func fill(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, _ c: Color) {
        for yy in y..<(y + rh) { for xx in x..<(x + rw) { dot(xx, yy, c) } }
    }
    /// 1 px bevel: light top/left, dark bottom/right, `face` inside.
    mutating func bevel(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, face: Color, light: Color, dark: Color, raised: Bool = true) {
        fill(x, y, rw, rh, face)
        let (tl, br) = raised ? (light, dark) : (dark, light)
        fill(x, y, rw, 1, tl); fill(x, y, 1, rh, tl)
        fill(x, y + rh - 1, rw, 1, br); fill(x + rw - 1, y, 1, rh, br)
    }

    /// 24-bit bottom-up BMP with BITMAPINFOHEADER.
    func bmp() -> Data {
        let rowBytes = (w * 3 + 3) & ~3
        let size = 54 + rowBytes * h
        var d = [UInt8]()
        func le32(_ v: Int) { for i in 0..<4 { d.append(UInt8((v >> (8 * i)) & 255)) } }
        func le16(_ v: Int) { for i in 0..<2 { d.append(UInt8((v >> (8 * i)) & 255)) } }
        d += [0x42, 0x4D]; le32(size); le32(0); le32(54)
        le32(40); le32(w); le32(h); le16(1); le16(24); le32(0); le32(rowBytes * h); le32(2835); le32(2835); le32(0); le32(0)
        for y in stride(from: h - 1, through: 0, by: -1) {
            for x in 0..<w { let i = (y * w + x) * 3; d += [px[i + 2], px[i + 1], px[i]] }   // BGR
            d += [UInt8](repeating: 0, count: rowBytes - w * 3)
        }
        return Data(d)
    }
}

struct Palette {
    let name: String
    let bg, fg, selection, current, menuBG, menuFG, hover, statusBG, statusFG, border: Color
    let frame, light, dark, accent: Color
    var artStrength = 55   // 0...100: how strongly the pictures show behind the text
}

let palettes: [Palette] = [
    Palette(name: "Phosphor", bg: Color(0x061406), fg: Color(0x4DFF6A), selection: Color(0x0E5A1E), current: Color(0xB6FFC0),
            menuBG: Color(0x0B260F), menuFG: Color(0x7DFF92), hover: Color(0x14441E), statusBG: Color(0x0B260F), statusFG: Color(0x7DFF92),
            border: Color(0x2E7A3B), frame: Color(0x143D1B), light: Color(0x2E7A3B), dark: Color(0x06140A), accent: Color(0x4DFF6A)),
    Palette(name: "Amber", bg: Color(0x1A1000), fg: Color(0xFFB000), selection: Color(0x5A3A00), current: Color(0xFFE08A),
            menuBG: Color(0x2A1A00), menuFG: Color(0xFFC84A), hover: Color(0x4A3000), statusBG: Color(0x2A1A00), statusFG: Color(0xFFC84A),
            border: Color(0x8A5A10), frame: Color(0x4A3000), light: Color(0x8A5A10), dark: Color(0x120A00), accent: Color(0xFFB000)),
    Palette(name: "Blueprint", bg: Color(0x0B3D91), fg: Color(0xFFFFFF), selection: Color(0x1E62C8), current: Color(0x9BE7FF),
            menuBG: Color(0x082C6B), menuFG: Color(0xFFFFFF), hover: Color(0x1553B5), statusBG: Color(0x082C6B), statusFG: Color(0xFFFFFF),
            border: Color(0x5C97E8), frame: Color(0x1553B5), light: Color(0x5C97E8), dark: Color(0x061E4C), accent: Color(0x9BE7FF)),
    Palette(name: "Midnight", bg: Color(0x0F1226), fg: Color(0xC9D1FF), selection: Color(0x2F3A7A), current: Color(0xFFE9A8),
            menuBG: Color(0x171B38), menuFG: Color(0xC9D1FF), hover: Color(0x2A3166), statusBG: Color(0x171B38), statusFG: Color(0xB4BEF5),
            border: Color(0x4A5496), frame: Color(0x232A5A), light: Color(0x4A5496), dark: Color(0x090B1A), accent: Color(0xFFE9A8)),
    Palette(name: "Paper", bg: Color(0xFBF6E9), fg: Color(0x2B2A27), selection: Color(0x3A6EA5), current: Color(0xB4531A),
            menuBG: Color(0xEFE6CF), menuFG: Color(0x2B2A27), hover: Color(0xDCCFAE), statusBG: Color(0xEFE6CF), statusFG: Color(0x4A4638),
            border: Color(0xB9A97F), frame: Color(0xE2D6B6), light: Color(0xFFFBEF), dark: Color(0x8F7F52), accent: Color(0xB4531A), artStrength: 65),
    Palette(name: "Sakura", bg: Color(0xFFF1F5), fg: Color(0x4A1F3A), selection: Color(0x9C3D6E), current: Color(0xC2185B),
            menuBG: Color(0xF8D7E3), menuFG: Color(0x4A1F3A), hover: Color(0xF0B9CF), statusBG: Color(0xF8D7E3), statusFG: Color(0x6B2D52),
            border: Color(0xD58AAA), frame: Color(0xF2C4D6), light: Color(0xFFF7FA), dark: Color(0xA85A7C), accent: Color(0xC2185B), artStrength: 65),
]

// MARK: pledit.bmp (280 x 186). Rectangles match SkinLayout.

func titleRow(_ c: inout Canvas, y: Int, p: Palette, dim: Double) {
    let face = p.frame.mixed(p.bg, dim), light = p.light.mixed(p.bg, dim), dark = p.dark, accent = p.accent.mixed(p.bg, dim)
    // top-left corner 25 x 20 (x 0), top tile 25 x 20 (x 127), top-right corner 25 x 20 (x 153); also the unused title strip.
    for x0 in [0, 26, 127, 153] {
        let width = x0 == 26 ? 100 : 25
        c.fill(x0, y, width, 20, face)
        c.fill(x0, y, width, 1, light)               // top highlight
        c.fill(x0, y + 19, width, 1, dark)           // bottom shadow
        c.fill(x0, y + 9, width, 1, dark)            // grip rules in the middle of the bar
        c.fill(x0, y + 11, width, 1, light)
        for dx in stride(from: 3, to: width, by: 8) { c.fill(x0 + dx, y + 5, 2, 2, accent) }   // dotted accent, period divides the 25 px tile
    }
    c.fill(0, y, 1, 20, light); c.fill(0, y + 19, 25, 1, dark)           // left corner edge
    c.fill(177, y, 1, 20, dark)                                           // right corner edge
}

func makePledit(_ p: Palette) -> Canvas {
    var c = Canvas(280, 186, p.dark)
    titleRow(&c, y: 0, p: p, dim: 0)       // active
    titleRow(&c, y: 21, p: p, dim: 0.45)   // inactive
    // left edge tile 12 x 29 at (0, 42): vertical rules only, so it tiles seamlessly.
    c.fill(0, 42, 12, 29, p.frame)
    c.fill(0, 42, 1, 29, p.light); c.fill(11, 42, 1, 29, p.dark); c.fill(10, 42, 1, 29, p.light.mixed(p.dark, 0.5))
    c.fill(4, 42 + 14, 3, 1, p.accent)   // one accent tick per tile
    // right edge / scroll track tile 20 x 29 at (31, 42).
    c.fill(31, 42, 20, 29, p.frame)
    c.fill(31, 42, 1, 29, p.light); c.fill(50, 42, 1, 29, p.dark)
    c.fill(35, 42, 12, 29, p.dark)                       // the track slot
    c.fill(35, 42, 1, 29, p.dark.mixed(p.light, 0.3)); c.fill(46, 42, 1, 29, p.light.mixed(p.dark, 0.6))
    // scroll handle 8 x 18 (normal at 52,53; pressed at 61,53).
    for (x, raised) in [(52, true), (61, false)] {
        c.bevel(x, 53, 8, 18, face: p.frame.mixed(p.light, 0.35), light: p.light, dark: p.dark, raised: raised)
        for dy in [6, 8, 10] { c.fill(x + 2, 53 + dy + (raised ? 0 : 1), 4, 1, p.accent) }   // grip lines
    }
    return c
}

// MARK: titlebar.bmp (344 x 87): 9 x 9 caption buttons, normal then pressed.

func makeTitlebar(_ p: Palette) -> Canvas {
    var c = Canvas(344, 87, p.dark)
    func button(_ x: Int, _ y: Int, pressed: Bool, glyph: (inout Canvas, Int, Int) -> Void) {
        c.bevel(x, y, 9, 9, face: p.frame, light: p.light, dark: p.dark, raised: !pressed)
        glyph(&c, x + (pressed ? 1 : 0), y + (pressed ? 1 : 0))
    }
    let a = p.accent
    let minimize: (inout Canvas, Int, Int) -> Void = { c, x, y in c.fill(x + 2, y + 6, 5, 1, a) }
    let close: (inout Canvas, Int, Int) -> Void = { c, x, y in for i in 0..<5 { c.dot(x + 2 + i, y + 2 + i, a); c.dot(x + 6 - i, y + 2 + i, a) } }
    let maximize: (inout Canvas, Int, Int) -> Void = { c, x, y in
        c.fill(x + 2, y + 2, 5, 1, a); c.fill(x + 2, y + 6, 5, 1, a); c.fill(x + 2, y + 2, 1, 5, a); c.fill(x + 6, y + 2, 1, 5, a)
    }
    button(9, 0, pressed: false, glyph: minimize); button(9, 9, pressed: true, glyph: minimize)
    button(18, 0, pressed: false, glyph: close); button(18, 9, pressed: true, glyph: close)
    button(0, 18, pressed: false, glyph: maximize); button(9, 18, pressed: true, glyph: maximize)
    return c
}

// MARK: Notepad extras: horizontal tiles (uniform across x, so they tile seamlessly).

func makeMenuTile(_ p: Palette) -> Canvas {
    var c = Canvas(8, 20, p.menuBG)
    c.fill(0, 0, 8, 1, p.light.mixed(p.menuBG, 0.5)); c.fill(0, 19, 8, 1, p.dark)
    return c
}

func makeStatusTile(_ p: Palette) -> Canvas {
    var c = Canvas(8, 22, p.statusBG)
    c.fill(0, 0, 8, 1, p.dark); c.fill(0, 1, 8, 1, p.light.mixed(p.statusBG, 0.5))
    return c
}


// MARK: pixel art (RGBA, transparent until painted)

struct Art {
    let w, h: Int
    var px: [UInt8]
    init(_ w: Int, _ h: Int) { self.w = w; self.h = h; px = [UInt8](repeating: 0, count: w * h * 4) }
    mutating func dot(_ x: Int, _ y: Int, _ c: Color) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let i = (y * w + x) * 4
        px[i] = c.r; px[i + 1] = c.g; px[i + 2] = c.b; px[i + 3] = 255
    }
    mutating func clear(_ x: Int, _ y: Int) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let i = (y * w + x) * 4
        px[i] = 0; px[i + 1] = 0; px[i + 2] = 0; px[i + 3] = 0
    }
    mutating func rect(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, _ c: Color, filled: Bool = true) {
        for yy in y..<(y + rh) { for xx in x..<(x + rw) where filled || xx == x || yy == y || xx == x + rw - 1 || yy == y + rh - 1 { dot(xx, yy, c) } }
    }
    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ c: Color, dash: Int = 0) {
        var x = x0, y = y0
        let dx = abs(x1 - x0), dy = -abs(y1 - y0), sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1
        var err = dx + dy, step = 0
        while true {
            if dash == 0 || (step / dash) % 2 == 0 { dot(x, y, c) }
            if x == x1 && y == y1 { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; x += sx }
            if e2 <= dx { err += dx; y += sy }
            step += 1
        }
    }
    mutating func disc(_ cx: Int, _ cy: Int, _ r: Int, _ c: Color) {
        for y in -r...r { for x in -r...r where x * x + y * y <= r * r { dot(cx + x, cy + y, c) } }
    }
    mutating func ring(_ cx: Int, _ cy: Int, _ r: Int, _ c: Color, from: Double = 0, to: Double = 2 * .pi) {
        var a = from
        while a <= to { dot(cx + Int((Double(r) * cos(a)).rounded()), cy + Int((Double(r) * sin(a)).rounded()), c); a += 0.5 / Double(r) }
    }

    func png() -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        precondition(CGImageDestinationFinalize(dest), "png encoding failed")
        return out as Data
    }
}

/// Top-right picture (about 90 x 70) and bottom-right picture (about 70 x 60) for a skin.
func makeArt(_ p: Palette) -> (topRight: Art, bottomRight: Art) {
    switch p.name {
    case "Phosphor": return (crt(p), floppy(p))
    case "Amber": return (mug(p), books(p))
    case "Midnight": return (moon(p), constellation(p))
    case "Paper": return (notebook(p), eraserAndClip(p))
    case "Sakura": return (blossomBranch(p), petals(p))
    default: return (compass(p), setSquare(p))
    }
}

func crt(_ p: Palette) -> Art {
    var a = Art(96, 72)
    let edge = p.light, body = p.frame, screen = p.bg, bright = p.fg, mid = p.fg.mixed(p.bg, 0.55), dim = p.fg.mixed(p.bg, 0.8)
    a.rect(4, 2, 88, 56, body); a.rect(4, 2, 88, 56, edge, filled: false)
    for (x, y) in [(4, 2), (91, 2), (4, 57), (91, 57)] { a.clear(x, y) }
    a.rect(12, 9, 72, 40, screen); a.rect(11, 8, 74, 42, p.dark, filled: false)
    for y in stride(from: 10, to: 48, by: 2) { a.line(13, y, 82, y, screen.mixed(bright, 0.07)) }
    a.line(18, 15, 23, 19, bright); a.line(23, 19, 18, 23, bright); a.line(18, 16, 22, 19, bright); a.line(22, 19, 18, 22, bright)   // ">"
    a.rect(28, 22, 7, 2, bright)                                                                                                        // cursor
    a.rect(18, 30, 32, 2, mid); a.rect(18, 35, 46, 2, mid); a.rect(18, 40, 22, 2, dim)
    a.line(8, 6, 11, 6, edge.mixed(.init(0xFFFFFF), 0.3)); a.dot(84, 53, bright); a.rect(76, 53, 4, 2, dim)
    a.rect(40, 58, 16, 6, body); a.rect(40, 58, 16, 6, edge, filled: false)
    a.rect(28, 64, 40, 5, body); a.rect(28, 64, 40, 5, edge, filled: false)
    return a
}

func floppy(_ p: Palette) -> Art {
    var a = Art(64, 64)
    let shell = p.frame.mixed(p.fg, 0.18), edge = p.fg.mixed(p.bg, 0.45), metal = p.fg.mixed(p.bg, 0.3), label = p.fg.mixed(.init(0xFFFFFF), 0.55)
    a.rect(4, 4, 56, 56, shell); a.rect(4, 4, 56, 56, edge, filled: false)
    for i in 0..<9 { for j in 0...i { a.clear(51 + i - j + (j > 0 ? 0 : 0), 4 + j) } }                                        // cut corner
    a.line(51, 4, 59, 12, edge)
    a.rect(18, 4, 26, 16, metal); a.rect(34, 7, 6, 10, p.dark); a.rect(18, 4, 26, 16, edge, filled: false)
    a.rect(10, 30, 44, 26, label); a.rect(10, 30, 44, 26, edge, filled: false)
    for y in [37, 42, 47] { a.rect(14, y, 36, 1, p.fg.mixed(p.bg, 0.6)) }
    a.rect(14, 33, 14, 2, p.fg.mixed(p.bg, 0.85)); a.rect(24, 52, 6, 1, edge); a.dot(8, 56, edge); a.dot(55, 56, edge)
    return a
}

func mug(_ p: Palette) -> Art {
    var a = Art(80, 72)
    let amber = p.fg, mid = p.fg.mixed(p.bg, 0.45), body = p.frame, dark = p.bg.mixed(p.dark, 0.5), shine = p.current
    for (x0, shift) in [(26, 0.0), (38, 1.6), (50, 3.2)] {                                                                         // steam
        for y in 4..<24 {
            let x = x0 + Int((sin(Double(y) / 2.5 + shift) * 2).rounded())
            a.dot(x, y, y < 12 ? mid.mixed(p.bg, 0.3) : mid); a.dot(x + 1, y, y < 12 ? mid.mixed(p.bg, 0.3) : mid)
        }
    }
    a.ring(63, 45, 10, amber); a.ring(63, 45, 9, amber); a.ring(63, 45, 8, mid)                                                      // handle
    a.rect(14, 26, 44, 38, body); a.rect(14, 26, 44, 38, amber, filled: false)
    a.rect(15, 27, 42, 4, mid); a.rect(16, 31, 40, 3, dark)                                                                        // rim and coffee
    a.rect(20, 38, 3, 22, shine.mixed(body, 0.2)); a.rect(26, 38, 1, 22, mid)
    a.rect(8, 64, 56, 4, mid); a.rect(8, 64, 56, 4, amber, filled: false); a.rect(12, 68, 48, 2, body)
    return a
}

func books(_ p: Palette) -> Art {
    var a = Art(72, 56)
    let amber = p.fg, mid = p.fg.mixed(p.bg, 0.5)
    func book(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ fill: Color, _ band: Color) {
        a.rect(x, y, w, h, fill); a.rect(x, y, w, h, amber, filled: false)
        a.rect(x + 5, y + 3, w - 18, 2, band); a.rect(x + 5, y + h - 5, w - 34, 2, band)
        a.rect(x + w - 8, y + 2, 5, h - 4, p.current.mixed(p.bg, 0.75))                                                            // page edge
    }
    book(2, 40, 66, 14, p.frame.mixed(p.fg, 0.15), amber)
    book(8, 27, 58, 13, p.frame.mixed(p.fg, 0.3), mid)
    book(14, 15, 50, 12, p.frame.mixed(p.fg, 0.1), amber)
    a.line(60, 2, 50, 14, amber); a.line(61, 2, 51, 14, amber); a.dot(49, 15, mid); a.rect(60, 1, 3, 2, mid)                      // pencil
    return a
}

func compass(_ p: Palette) -> Art {
    var a = Art(88, 72)
    let white = p.fg, cyan = p.current, mid = p.border
    a.line(44, 20, 44, 66, mid, dash: 3)                                                                                           // centre line
    a.ring(44, 11, 5, white); a.rect(42, 1, 5, 4, cyan, filled: false)                                                             // hinge and handle
    for d in [0, 1] { a.line(44 + d, 16, 22 + d, 64, white); a.line(44 + d, 16, 66 + d, 64, white) }                               // legs
    a.line(22, 64, 21, 69, cyan); a.line(23, 64, 21, 69, cyan); a.rect(65, 64, 4, 4, cyan, filled: false)                          // needle and pencil
    a.ring(44, 11, 34, cyan, from: 1.2, to: 1.95)                                                                                  // angle arc
    a.line(22, 70, 67, 70, mid, dash: 3); a.line(22, 67, 22, 71, cyan); a.line(66, 67, 66, 71, cyan)                               // dimension line
    return a
}

func setSquare(_ p: Palette) -> Art {
    var a = Art(72, 64)
    let white = p.fg, cyan = p.current, mid = p.border
    a.line(4, 60, 68, 60, white); a.line(4, 60, 4, 8, white); a.line(4, 8, 68, 60, white)                                          // outline
    a.line(14, 52, 48, 52, mid); a.line(14, 52, 14, 26, mid); a.line(14, 26, 48, 52, mid)                                          // cut-out
    for x in stride(from: 8, through: 64, by: 4) { a.line(x, 60, x, (x - 8) % 16 == 0 ? 55 : 57, cyan) }                           // ruler ticks
    a.ring(4, 60, 18, cyan, from: -1.5708, to: 0)                                                                                  // protractor arc
    a.line(52, 4, 52, 56, mid, dash: 3); a.line(49, 4, 55, 4, cyan)                                                                // dimension line
    return a
}

func moon(_ p: Palette) -> Art {
    var a = Art(88, 72)
    let glow = p.current, star = p.fg
    for y in 0..<72 { for x in 0..<88 {
        let inMoon = (x - 34) * (x - 34) + (y - 38) * (y - 38) <= 26 * 26
        let inBite = (x - 46) * (x - 46) + (y - 32) * (y - 32) <= 22 * 22
        if inMoon && !inBite { a.dot(x, y, glow.mixed(p.bg, Double(x + y) / 400)) }
    } }
    func sparkle(_ x: Int, _ y: Int, _ r: Int) {
        a.dot(x, y, star)
        for d in 1...r { for (dx, dy) in [(d, 0), (-d, 0), (0, d), (0, -d)] { a.dot(x + dx, y + dy, star.mixed(p.bg, Double(d) / Double(r + 1))) } }
    }
    sparkle(70, 14, 5); sparkle(80, 38, 3); sparkle(60, 52, 2); sparkle(74, 64, 3); sparkle(54, 6, 2)
    return a
}

func constellation(_ p: Palette) -> Art {
    var a = Art(72, 56)
    let star = p.fg, mid = p.border
    let points = [(6, 44), (18, 34), (30, 37), (42, 28), (50, 12), (64, 18), (58, 36)]
    for (i, q) in points.enumerated() where i + 1 < points.count { a.line(q.0, q.1, points[i + 1].0, points[i + 1].1, mid, dash: 2) }
    a.line(58, 36, 42, 28, mid, dash: 2)
    for (x, y) in points {
        a.dot(x, y, p.current)
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] { a.dot(x + dx, y + dy, star) }
    }
    for i in 0..<14 { a.dot(66 - i, 2 + i / 2, star.mixed(p.bg, Double(i) / 14)) }   // shooting star
    a.dot(67, 2, p.current)
    return a
}

func notebook(_ p: Palette) -> Art {
    var a = Art(84, 72)
    let sheet = Color(0xFFFFFF).mixed(p.bg, 0.25), edge = p.border, ruled = Color(0x9CB4D8), margin = Color(0xD9776B)
    a.rect(14, 4, 60, 64, sheet); a.rect(14, 4, 60, 64, edge, filled: false)
    for y in stride(from: 16, to: 64, by: 6) { a.line(18, y, 70, y, ruled) }
    a.line(26, 5, 26, 66, margin)
    for y in stride(from: 10, to: 64, by: 9) { a.disc(14, y, 3, p.dark); a.disc(14, y, 1, sheet) }                      // spiral holes
    let ink = p.fg.mixed(p.bg, 0.3)
    a.line(31, 14, 50, 14, ink); a.line(31, 20, 44, 20, ink); a.line(31, 26, 58, 26, ink)                                // handwriting
    // a pencil lying across the lower right
    let wood = Color(0xE8B93A), tip = Color(0xF2D8A0), lead = Color(0x444444), rubber = Color(0xE58A8A)
    for d in 0..<3 { a.line(48 + d, 70, 78 + d, 40, wood) }
    for d in 0..<3 { a.line(46 + d, 72, 49 + d, 69, tip) }
    a.dot(46, 72, lead); a.dot(47, 71, lead)
    for d in 0..<3 { a.line(78 + d, 40, 82 + d, 36, rubber) }
    return a
}

func eraserAndClip(_ p: Palette) -> Art {
    var a = Art(68, 48)
    let edge = p.dark, blue = Color(0x5B7DB1), pink = Color(0xE58A8A), steel = p.border.mixed(p.dark, 0.3)
    a.rect(4, 26, 34, 16, blue); a.rect(24, 26, 14, 16, pink); a.rect(4, 26, 34, 16, edge, filled: false); a.line(24, 26, 24, 41, edge)
    // paperclip: three nested loops
    func path(_ pts: [(Int, Int)]) { for (i, q) in pts.enumerated() where i + 1 < pts.count { a.line(q.0, q.1, pts[i + 1].0, pts[i + 1].1, steel) } }
    path([(46, 40), (46, 8), (54, 2), (62, 8), (62, 36), (54, 42), (50, 36), (50, 14)])
    path([(47, 40), (47, 8), (54, 3), (61, 8), (61, 36), (54, 41)])
    return a
}

func blossomBranch(_ p: Palette) -> Art {
    var a = Art(96, 72)
    let bark = Color(0x6B3A2A), petal = Color(0xF7A1C0), light = Color(0xFFD3E2), rim = Color(0xD5648F), heart = Color(0xE8B93A)
    for d in 0..<2 { a.line(95, 4 + d, 46, 30 + d, bark); a.line(46, 30 + d, 24, 40 + d, bark) }
    a.line(72, 16, 66, 6, bark); a.line(56, 25, 50, 12, bark); a.line(40, 34, 44, 50, bark)
    func flower(_ cx: Int, _ cy: Int, _ r: Int) {
        for k in 0..<5 {
            let angle = Double(k) * 2 * .pi / 5 - .pi / 2
            let px = cx + Int((Double(r) * cos(angle)).rounded()), py = cy + Int((Double(r) * sin(angle)).rounded())
            a.disc(px, py, max(2, r * 2 / 3), rim); a.disc(px, py, max(1, r * 2 / 3 - 1), k % 2 == 0 ? petal : light)
        }
        a.disc(cx, cy, 2, heart)
    }
    flower(66, 5, 4); flower(50, 12, 5); flower(26, 40, 6); flower(44, 52, 5); flower(80, 22, 4); flower(60, 30, 3)
    return a
}

func petals(_ p: Palette) -> Art {
    var a = Art(72, 56)
    let petal = Color(0xF7A1C0), light = Color(0xFFD3E2), rim = Color(0xD5648F)
    for (x, y, tilt) in [(12, 40, 0), (30, 22, 1), (50, 44, 1), (58, 12, 0), (20, 10, 1), (40, 6, 0), (64, 30, 1)] {
        for (dx, dy) in [(0, 0), (1, tilt == 0 ? 1 : -1), (2, tilt == 0 ? 2 : -2)] { a.disc(x + dx, y + dy, 3, rim) }
        for (dx, dy) in [(0, 0), (1, tilt == 0 ? 1 : -1), (2, tilt == 0 ? 2 : -2)] { a.disc(x + dx, y + dy, 2, (x + y) % 2 == 0 ? petal : light) }
    }
    return a
}

// MARK: write

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let outDir = root.appendingPathComponent("Resources/Skins")
let fm = FileManager.default
try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

for p in palettes {
    let work = fm.temporaryDirectory.appendingPathComponent("skin-\(p.name)-\(UUID().uuidString)")
    try fm.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: work) }
    try makePledit(p).bmp().write(to: work.appendingPathComponent("pledit.bmp"))
    try makeTitlebar(p).bmp().write(to: work.appendingPathComponent("titlebar.bmp"))
    try makeMenuTile(p).bmp().write(to: work.appendingPathComponent("npmenu.bmp"))
    try makeStatusTile(p).bmp().write(to: work.appendingPathComponent("npstatus.bmp"))
    let art = makeArt(p)
    try art.topRight.png().write(to: work.appendingPathComponent("art-top-right.png"))
    try art.bottomRight.png().write(to: work.appendingPathComponent("art-bottom-right.png"))
    let pledit = "[Text]\r\nNormal=\(p.fg.hex)\r\nCurrent=\(p.current.hex)\r\nNormalBG=\(p.bg.hex)\r\nSelectedBG=\(p.selection.hex)\r\nFont=Courier New\r\nmbBG=\(p.menuBG.hex)\r\nmbFG=\(p.menuFG.hex)\r\n"
    let notepad = "[Notepad]\r\nName=\(p.name)\r\nAuthor=Notepad4Mac\r\nArtStrength=\(p.artStrength)\r\nMenuBG=\(p.menuBG.hex)\r\nMenuFG=\(p.menuFG.hex)\r\nMenuHover=\(p.hover.hex)\r\nStatusBG=\(p.statusBG.hex)\r\nStatusFG=\(p.statusFG.hex)\r\nBorder=\(p.border.hex)\r\n" + (p.name == "Phosphor" ? "Font=Monaco\r\nFontSize=11\r\nEditorFont=Monaco\r\nEditorFontSize=12\r\nFontSmooth=off\r\n" : "")
    try pledit.write(to: work.appendingPathComponent("pledit.txt"), atomically: true, encoding: .utf8)
    try notepad.write(to: work.appendingPathComponent("notepad.txt"), atomically: true, encoding: .utf8)

    let out = outDir.appendingPathComponent("\(p.name).npsz")
    try? fm.removeItem(at: outDir.appendingPathComponent("\(p.name).wsz"))   // the earlier, picture-less version
    try? fm.removeItem(at: out)
    let zip = Process()
    zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    zip.currentDirectoryURL = work
    zip.arguments = ["-q", "-9", "-X", out.path, "pledit.bmp", "titlebar.bmp", "pledit.txt", "notepad.txt", "npmenu.bmp", "npstatus.bmp", "art-top-right.png", "art-bottom-right.png"]
    try zip.run(); zip.waitUntilExit()
    guard zip.terminationStatus == 0 else { fatalError("zip failed for \(p.name)") }
    print("wrote", out.path, (try? fm.attributesOfItem(atPath: out.path)[.size] as? Int).flatMap { $0 } ?? 0, "bytes")
}
