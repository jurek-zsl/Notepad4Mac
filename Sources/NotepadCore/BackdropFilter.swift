/// Turns a skin's player or equaliser picture into backdrop art by dropping the parts that are the skin's own UI.
///
/// Winamp skins leave black wherever the player draws a display or slider on top, and frame those areas with thin
/// lines and tiny labels. So: near-black pixels become transparent; shapes thinner than the kernel (lines, labels) are
/// removed (a morphological opening); and small gaps inside what is left (eyes, shading) are filled (a closing).
/// Finally, separate specks smaller than `minIslandArea` pixels are dropped (what is left of a figure's thin tips).
/// Colours are never changed, only alpha (0 or 255, hard-edged like the rest of the skin drawing).
public enum BackdropFilter {
    /// `rgba` is `width * height` pixels of 4 bytes, opaque. A buffer of any other size is returned untouched.
    public static func apply(rgba: [UInt8], width: Int, height: Int, kernel: Int = 5, dark: UInt8 = 20,
                             minIslandArea: Int = 150) -> [UInt8] {
        guard width > 0, height > 0, kernel >= 1, rgba.count == width * height * 4 else { return rgba }
        var mask = [Bool](repeating: false, count: width * height)
        for i in 0..<(width * height) {
            mask[i] = max(rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2]) > dark
        }
        let radius = kernel / 2
        let opened = grow(shrink(mask, width, height, radius), width, height, radius)
        let closed = dropIslands(shrink(grow(opened, width, height, radius), width, height, radius), width, height, minIslandArea)
        var out = rgba
        for i in 0..<(width * height) { out[i * 4 + 3] = closed[i] ? 255 : 0 }
        return out
    }

    /// Clears every 4-connected group of set pixels with fewer than `minArea` pixels.
    private static func dropIslands(_ m: [Bool], _ w: Int, _ h: Int, _ minArea: Int) -> [Bool] {
        guard minArea > 1 else { return m }
        var out = m
        var seen = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        for start in 0..<(w * h) where m[start] && !seen[start] {
            var group: [Int] = []
            seen[start] = true
            stack.append(start)
            while let i = stack.popLast() {
                group.append(i)
                let x = i % w, y = i / w
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < w && ny < h {
                    let j = ny * w + nx
                    if m[j] && !seen[j] { seen[j] = true; stack.append(j) }
                }
            }
            if group.count < minArea { for i in group { out[i] = false } }
        }
        return out
    }

    /// Erosion by a square of the given radius: a pixel stays set only if its whole neighbourhood is set.
    private static func shrink(_ m: [Bool], _ w: Int, _ h: Int, _ r: Int) -> [Bool] { slide(m, w, h, r, all: true) }

    /// Dilation by a square of the given radius: a pixel becomes set if anything in its neighbourhood is set.
    private static func grow(_ m: [Bool], _ w: Int, _ h: Int, _ r: Int) -> [Bool] { slide(m, w, h, r, all: false) }

    /// Separable square filter; coordinates are clamped at the border, so art touching an edge is not eaten away.
    private static func slide(_ m: [Bool], _ w: Int, _ h: Int, _ r: Int, all: Bool) -> [Bool] {
        func pass(_ input: [Bool], horizontal: Bool) -> [Bool] {
            var out = input
            for y in 0..<h {
                for x in 0..<w {
                    var result = all
                    for d in -r...r {
                        let xx = horizontal ? min(max(x + d, 0), w - 1) : x
                        let yy = horizontal ? y : min(max(y + d, 0), h - 1)
                        let v = input[yy * w + xx]
                        if all { if !v { result = false; break } } else if v { result = true; break }
                    }
                    out[y * w + x] = result
                }
            }
            return out
        }
        return pass(pass(m, horizontal: true), horizontal: false)
    }
}
