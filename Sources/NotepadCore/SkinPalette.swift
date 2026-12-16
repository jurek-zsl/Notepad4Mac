import Foundation

public extension RGB {
    /// WCAG contrast ratio, 1...21.
    func contrastRatio(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Linear blend per channel: `t` 0 is `self`, 1 is `other`; each channel is rounded.
    func mixed(with other: RGB, _ t: Double) -> RGB {
        func mix(_ x: UInt8, _ y: UInt8) -> UInt8 { UInt8(max(0, min(255, (Double(x) * (1 - t) + Double(y) * t).rounded()))) }
        return RGB(r: mix(r, other.r), g: mix(g, other.g), b: mix(b, other.b))
    }

    private var luminance: Double {
        func lin(_ c: UInt8) -> Double {
            let v = Double(c) / 255
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
}

/// Turns a skin's colour files into a full `Theme`. Anything missing, garbled or unreadable falls back to `fallback`.
public enum SkinPalette {
    static let minimumContrast = 3.0

    public static func theme(pledit: SkinIni?, notepad: SkinIni?, fallback: Theme) -> Theme {
        var bg = fallback.page, fg = fallback.pageText
        if let b = pledit?.color("NormalBG"), let f = pledit?.color("Normal"), f.contrastRatio(with: b) >= minimumContrast {
            bg = b
            fg = f
        }
        var menuBG = notepad?.color("MenuBG") ?? pledit?.color("mbBG") ?? bg
        var menuFG = notepad?.color("MenuFG") ?? pledit?.color("mbFG") ?? fg
        if menuFG.contrastRatio(with: menuBG) < minimumContrast { menuBG = bg; menuFG = fg }

        return Theme(
            page: bg, pageText: fg,
            titleBar: menuBG, inactiveTab: menuBG,
            activeTab: menuBG, menuStrip: menuBG, menuText: menuFG,
            hover: notepad?.color("MenuHover") ?? pledit?.color("SelectedBG") ?? fallback.hover,
            border: notepad?.color("Border") ?? bg.mixed(with: fg, 0.35),
            scrollTrack: bg.mixed(with: fg, 0.10), scrollThumb: bg.mixed(with: fg, 0.40),
            scrollThumbHover: bg.mixed(with: fg, 0.60), arrow: fg,
            captionGlyph: menuFG, closeHover: fallback.closeHover, closeHoverGlyph: fallback.closeHoverGlyph,
            selection: pledit?.color("SelectedBG") ?? fallback.selection,
            caret: pledit?.color("Current") ?? fg,
            statusBar: notepad?.color("StatusBG") ?? menuBG,
            statusText: notepad?.color("StatusFG") ?? menuFG)
    }
}
