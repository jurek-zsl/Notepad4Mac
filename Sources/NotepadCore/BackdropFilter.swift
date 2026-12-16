/// Turns a skin's player or equaliser picture into backdrop art by dropping the parts that are the skin's own UI.
///
/// Winamp skins leave black wherever the player draws a display or slider on top, and frame those areas with thin
/// lines and tiny labels. So: near-black pixels become transparent; shapes thinner than the kernel (lines, labels) are
/// removed (a morphological opening); and small gaps inside what is left (eyes, shading) are filled (a closing).
/// Colours are never changed, only alpha (0 or 255, hard-edged like the rest of the skin drawing).
public enum BackdropFilter {
    /// `rgba` is `width * height` pixels of 4 bytes, opaque. A buffer of any other size is returned untouched.
    public static func apply(rgba: [UInt8], width: Int, height: Int, kernel: Int = 5, dark: UInt8 = 20) -> [UInt8] {
        guard width > 0, height > 0, kernel >= 1, rgba.count == width * height * 4 else { return rgba }
        var mask = [Bool](repeating: false, count: width * height)
        for i in 0..<(width * height) {
            mask[i] = max(rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2]) > dark
        }
        let radius = kernel / 2
        let opened = grow(shrink(mask, width, height, radius), width, height, radius)
        let closed = shrink(grow(opened, width, height, radius), width, height, radius)
        var out = rgba
        for i in 0..<(width * height) { out[i * 4 + 3] = closed[i] ? 255 : 0 }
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
