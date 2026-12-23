public struct RGB: Equatable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init(hex: UInt32) {
        r = UInt8((hex >> 16) & 0xFF)
        g = UInt8((hex >> 8) & 0xFF)
        b = UInt8(hex & 0xFF)
    }
}

public enum AppearancePreference: String, CaseIterable, Sendable {
    case system, light, dark
}

public struct Theme: Equatable, Sendable {
    public let page, pageText: RGB
    public let titleBar, inactiveTab, activeTab, menuStrip, menuText: RGB
    public let hover, border: RGB
    public let scrollTrack, scrollThumb, scrollThumbHover, arrow: RGB
    public let captionGlyph, closeHover, closeHoverGlyph: RGB
    public let selection: RGB
    /// Caret, status bar background and status bar text (separate fields so skins can set them).
    public let caret, statusBar, statusText: RGB

    /// Windows 10 Notepad. The title bar is light grey (not the screenshot's white) so tabs have contrast.
    public static let light = Theme(
        page: RGB(hex: 0xFFFFFF), pageText: RGB(hex: 0x000000),
        titleBar: RGB(hex: 0xF3F3F3), inactiveTab: RGB(hex: 0xF3F3F3),
        activeTab: RGB(hex: 0xFFFFFF), menuStrip: RGB(hex: 0xFFFFFF), menuText: RGB(hex: 0x000000),
        hover: RGB(hex: 0xE5E5E5), border: RGB(hex: 0xD9D9D9),
        scrollTrack: RGB(hex: 0xF0F0F0), scrollThumb: RGB(hex: 0xCDCDCD),
        scrollThumbHover: RGB(hex: 0xA6A6A6), arrow: RGB(hex: 0x606060),
        captionGlyph: RGB(hex: 0x000000), closeHover: RGB(hex: 0xE81123), closeHoverGlyph: RGB(hex: 0xFFFFFF),
        selection: RGB(hex: 0x0078D7),
        caret: RGB(hex: 0x000000), statusBar: RGB(hex: 0xFFFFFF), statusText: RGB(hex: 0x000000))

    /// Modelled on Windows 11 Notepad's dark theme; values tuned by eye.
    public static let dark = Theme(
        page: RGB(hex: 0x1F1F1F), pageText: RGB(hex: 0xFFFFFF),
        titleBar: RGB(hex: 0x2B2B2B), inactiveTab: RGB(hex: 0x2B2B2B),
        activeTab: RGB(hex: 0x1F1F1F), menuStrip: RGB(hex: 0x1F1F1F), menuText: RGB(hex: 0xFFFFFF),
        hover: RGB(hex: 0x3A3A3A), border: RGB(hex: 0x3F3F3F),
        scrollTrack: RGB(hex: 0x2B2B2B), scrollThumb: RGB(hex: 0x5A5A5A),
        scrollThumbHover: RGB(hex: 0x777777), arrow: RGB(hex: 0xBFBFBF),
        captionGlyph: RGB(hex: 0xFFFFFF), closeHover: RGB(hex: 0xE81123), closeHoverGlyph: RGB(hex: 0xFFFFFF),
        selection: RGB(hex: 0x264F78),
        caret: RGB(hex: 0xFFFFFF), statusBar: RGB(hex: 0x1F1F1F), statusText: RGB(hex: 0xFFFFFF))

    public static func resolve(_ preference: AppearancePreference, systemIsDark: Bool) -> Theme {
        switch preference {
        case .light: return .light
        case .dark: return .dark
        case .system: return systemIsDark ? .dark : .light
        }
    }
}

/// The colours of a `Theme` by name; plugin themes use the same names in their files.
public enum ThemeColor: String, CaseIterable, Sendable {
    case page, pageText, titleBar, inactiveTab, activeTab, menuStrip, menuText, hover, border
    case scrollTrack, scrollThumb, scrollThumbHover, arrow, captionGlyph, closeHover, closeHoverGlyph
    case selection, caret, statusBar, statusText
}

public extension Theme {
    init(_ color: (ThemeColor) -> RGB) {
        self.init(page: color(.page), pageText: color(.pageText), titleBar: color(.titleBar), inactiveTab: color(.inactiveTab),
                  activeTab: color(.activeTab), menuStrip: color(.menuStrip), menuText: color(.menuText), hover: color(.hover),
                  border: color(.border), scrollTrack: color(.scrollTrack), scrollThumb: color(.scrollThumb), scrollThumbHover: color(.scrollThumbHover),
                  arrow: color(.arrow), captionGlyph: color(.captionGlyph), closeHover: color(.closeHover), closeHoverGlyph: color(.closeHoverGlyph),
                  selection: color(.selection), caret: color(.caret), statusBar: color(.statusBar), statusText: color(.statusText))
    }

    subscript(color: ThemeColor) -> RGB {
        switch color {
        case .page: return page
        case .pageText: return pageText
        case .titleBar: return titleBar
        case .inactiveTab: return inactiveTab
        case .activeTab: return activeTab
        case .menuStrip: return menuStrip
        case .menuText: return menuText
        case .hover: return hover
        case .border: return border
        case .scrollTrack: return scrollTrack
        case .scrollThumb: return scrollThumb
        case .scrollThumbHover: return scrollThumbHover
        case .arrow: return arrow
        case .captionGlyph: return captionGlyph
        case .closeHover: return closeHover
        case .closeHoverGlyph: return closeHoverGlyph
        case .selection: return selection
        case .caret: return caret
        case .statusBar: return statusBar
        case .statusText: return statusText
        }
    }
}
