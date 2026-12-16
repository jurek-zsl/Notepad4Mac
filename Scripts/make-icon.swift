// Draws the original Notepad4Mac icon (square notepad: paper, blue header band, spiral rings, ruled lines)
// at every iconset size and builds Resources/AppIcon.icns with iconutil.
// Usage: swift Scripts/make-icon.swift
import AppKit

func render(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(size) / 1024
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x * s, y: (1024 - y - h) * s, width: w * s, height: h * s) }
    func fill(_ rect: NSRect, _ c: NSColor) { c.setFill(); rect.fill() }

    let ink = NSColor(srgbRed: 0.16, green: 0.30, blue: 0.48, alpha: 1)
    let paper = NSColor(srgbRed: 0.96, green: 0.98, blue: 1, alpha: 1)
    let band = NSColor(srgbRed: 0.25, green: 0.53, blue: 0.80, alpha: 1)
    let line = NSColor(srgbRed: 0.45, green: 0.58, blue: 0.75, alpha: 1)

    fill(r(120, 150, 784, 800), ink)                  // outline
    fill(r(150, 180, 724, 740), paper)                // paper
    fill(r(150, 180, 724, 190), band)                 // header band
    for i in 0..<6 {                                   // spiral rings
        let x = 215 + CGFloat(i) * 120
        fill(r(x, 90, 50, 150), ink)
        fill(r(x + 12, 102, 26, 40), NSColor(srgbRed: 0.85, green: 0.9, blue: 0.97, alpha: 1))
    }
    for i in 0..<5 {                                   // ruled lines
        fill(r(215, 450 + CGFloat(i) * 92, 594, 28), line)
    }
    NSGraphicsContext.restoreGraphicsState()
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
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try p.run(); p.waitUntilExit()
try? fm.removeItem(at: iconset)
exit(p.terminationStatus)
