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

/// The two text files of a skin.
public enum SkinTextFile: String, CaseIterable, Sendable {
    case pledit = "pledit.txt", notepad = "notepad.txt"
}

/// A key in one of a skin's text files.
public struct SkinKeyRef: Hashable, Sendable {
    public let file: SkinTextFile
    public let name: String

    public init(file: SkinTextFile, name: String) {
        self.file = file
        self.name = name
    }
}

/// Where one colour of a skin's look comes from.
public enum ColorOrigin: Equatable, Sendable {
    /// The value of this key.
    case key(SkinKeyRef)
    /// Worked out from other colours, because the skin does not (or cannot) set it.
    case derived(from: [ThemeColor])
    /// The app's own light or dark colours.
    case base
}

/// Why a colour the skin does set is not used.
public enum SkinColorNote: Equatable, Sendable {
    /// The text could not be read on its background, so both were replaced. `keys` are the ones that set them.
    case tooFaint(text: ThemeColor, background: ThemeColor, keys: [SkinKeyRef])
    /// This key only counts together with the other one.
    case needsPartner(SkinKeyRef, missing: SkinKeyRef)
}

public struct ExplainedTheme: Sendable {
    public let theme: Theme
    public let origins: [ThemeColor: ColorOrigin]
    public let notes: [SkinColorNote]

    /// The colours a key changes, including those worked out from them.
    public func colors(from key: SkinKeyRef) -> [ThemeColor] {
        func comes(_ color: ThemeColor) -> Bool {
            switch origins[color] {
            case .key(let own): return own == key
            case .derived(let sources): return sources.contains(where: comes)
            case .base, nil: return false
            }
        }
        return ThemeColor.allCases.filter(comes)
    }
}

/// Turns a skin's colour files into a full `Theme`. Anything missing, garbled or unreadable falls back to `fallback`.
public enum SkinPalette {
    public static let minimumContrast = 3.0

    public static func theme(pledit: SkinIni?, notepad: SkinIni?, fallback: Theme) -> Theme {
        explain(pledit: pledit, notepad: notepad, fallback: fallback).theme
    }

    /// The theme together with where each colour comes from and why any was not used.
    public static func explain(pledit: SkinIni?, notepad: SkinIni?, fallback: Theme) -> ExplainedTheme {
        typealias Choice = (color: RGB, origin: ColorOrigin)
        /// The first of these keys that holds a colour.
        func set(_ keys: [(SkinTextFile, String)]) -> Choice? {
            for (file, name) in keys {
                if let color = (file == .pledit ? pledit : notepad)?.color(name) { return (color, .key(SkinKeyRef(file: file, name: name))) }
            }
            return nil
        }
        func key(_ choice: Choice?) -> SkinKeyRef? { if case .key(let ref) = choice?.origin { ref } else { nil } }
        var notes: [SkinColorNote] = []

        var page: Choice = (fallback.page, .base), pageText: Choice = (fallback.pageText, .base)
        switch (set([(.pledit, "NormalBG")]), set([(.pledit, "Normal")])) {
        case let (background?, text?):
            if text.color.contrastRatio(with: background.color) >= minimumContrast {
                (page, pageText) = (background, text)
            } else {
                notes.append(.tooFaint(text: .pageText, background: .page, keys: [key(text), key(background)].compactMap { $0 }))
            }
        case let (background?, nil): notes.append(.needsPartner(key(background)!, missing: SkinKeyRef(file: .pledit, name: "Normal")))
        case let (nil, text?): notes.append(.needsPartner(key(text)!, missing: SkinKeyRef(file: .pledit, name: "NormalBG")))
        case (nil, nil): break
        }

        let setMenu = set([(.notepad, "MenuBG"), (.pledit, "mbBG")]), setMenuText = set([(.notepad, "MenuFG"), (.pledit, "mbFG")])
        let plainMenu: Choice = (page.color, .derived(from: [.page])), plainMenuText: Choice = (pageText.color, .derived(from: [.pageText]))
        var menu = setMenu ?? plainMenu, menuText = setMenuText ?? plainMenuText
        if menuText.color.contrastRatio(with: menu.color) < minimumContrast {
            (menu, menuText) = (plainMenu, plainMenuText)
            notes.append(.tooFaint(text: .menuText, background: .menuStrip, keys: [key(setMenuText), key(setMenu)].compactMap { $0 }))
        }

        func mix(_ amount: Double) -> Choice { (page.color.mixed(with: pageText.color, amount), .derived(from: [.page, .pageText])) }
        func choice(_ color: ThemeColor) -> Choice {
            switch color {
            case .page: return page
            case .pageText: return pageText
            case .titleBar, .inactiveTab, .activeTab, .menuStrip: return menu
            case .menuText, .captionGlyph: return menuText
            case .hover: return set([(.notepad, "MenuHover"), (.pledit, "SelectedBG")]) ?? (fallback.hover, .base)
            case .border: return set([(.notepad, "Border")]) ?? mix(0.35)
            case .scrollTrack: return mix(0.10)
            case .scrollThumb: return mix(0.40)
            case .scrollThumbHover: return mix(0.60)
            case .arrow: return (pageText.color, .derived(from: [.pageText]))
            case .closeHover, .closeHoverGlyph: return (fallback[color], .base)
            case .selection: return set([(.pledit, "SelectedBG")]) ?? (fallback.selection, .base)
            case .caret: return set([(.pledit, "Current")]) ?? (pageText.color, .derived(from: [.pageText]))
            case .statusBar: return set([(.notepad, "StatusBG")]) ?? (menu.color, .derived(from: [.menuStrip]))
            case .statusText: return set([(.notepad, "StatusFG")]) ?? (menuText.color, .derived(from: [.menuText]))
            }
        }
        let choices = Dictionary(uniqueKeysWithValues: ThemeColor.allCases.map { ($0, choice($0)) })
        return ExplainedTheme(theme: Theme { choices[$0]!.color }, origins: choices.mapValues(\.origin), notes: notes)
    }
}
