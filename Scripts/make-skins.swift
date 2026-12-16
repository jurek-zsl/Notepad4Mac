// Generates the three original skins into Resources/Skins/*.wsz (original pixel art, no Winamp artwork).
// Usage: swift Scripts/make-skins.swift
//
// Each skin is a Winamp-style zip: pledit.bmp (280x186) and titlebar.bmp (344x87) laid out like the published skin
// format (sprite rectangles are the same numbers as SkinLayout), pledit.txt for colours, plus the Notepad-only extras
// notepad.txt, npmenu.bmp (8x20 tile) and npstatus.bmp (8x22 tile).
import Foundation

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
    let pledit = "[Text]\r\nNormal=\(p.fg.hex)\r\nCurrent=\(p.current.hex)\r\nNormalBG=\(p.bg.hex)\r\nSelectedBG=\(p.selection.hex)\r\nFont=Courier New\r\nmbBG=\(p.menuBG.hex)\r\nmbFG=\(p.menuFG.hex)\r\n"
    let notepad = "[Notepad]\r\nMenuBG=\(p.menuBG.hex)\r\nMenuFG=\(p.menuFG.hex)\r\nMenuHover=\(p.hover.hex)\r\nStatusBG=\(p.statusBG.hex)\r\nStatusFG=\(p.statusFG.hex)\r\nBorder=\(p.border.hex)\r\n"
    try pledit.write(to: work.appendingPathComponent("pledit.txt"), atomically: true, encoding: .utf8)
    try notepad.write(to: work.appendingPathComponent("notepad.txt"), atomically: true, encoding: .utf8)

    let out = outDir.appendingPathComponent("\(p.name).wsz")
    try? fm.removeItem(at: out)
    let zip = Process()
    zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    zip.currentDirectoryURL = work
    zip.arguments = ["-q", "-9", "-X", out.path, "pledit.bmp", "titlebar.bmp", "pledit.txt", "notepad.txt", "npmenu.bmp", "npstatus.bmp"]
    try zip.run(); zip.waitUntilExit()
    guard zip.terminationStatus == 0 else { fatalError("zip failed for \(p.name)") }
    print("wrote", out.path, (try? fm.attributesOfItem(atPath: out.path)[.size] as? Int).flatMap { $0 } ?? 0, "bytes")
}
