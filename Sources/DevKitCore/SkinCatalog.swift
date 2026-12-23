import CoreGraphics
import NotepadCore

/// A key a skin can set.
public struct SkinKey: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case color, number(ClosedRange<Int>), choice([String]), font, text
    }

    public let ref: SkinKeyRef
    public let kind: Kind
    /// What it changes, for people.
    public let summary: String
    /// What counts when the key is missing; nil for colours and names.
    public let standard: String?
}

/// Something in the window a skin can change, or that people may expect it to.
public enum PartID: Hashable, Sendable {
    case titleBar, titleText, minimizeButton, zoomButton, closeButton
    case menuStrip, menuItem, dropdown, tabStrip, leftEdge
    case textArea, selection, caret, art(ArtCorner)
    case scrollTrack, scrollThumb, scrollArrows, statusBar, statusItem
}

/// A piece of a picture sheet that the app cuts out.
public struct PartSprite: Equatable, Sendable {
    public let label, file: String
    public let rect: SpriteRect
}

public struct PartInfo: Sendable {
    public let id: PartID
    public let name: String
    public var colors: [(label: String, color: ThemeColor)] = []
    public var settings: [SkinKeyRef] = []
    /// The picture files that can be drawn here.
    public var pictures: [String] = []
    public var sprites: [PartSprite] = []
    /// Anything about the part that its values do not say.
    public var note: String?
}

/// Every key, part and file of a skin, and how they relate.
public enum SkinCatalog {
    private static func notepad(_ name: String) -> SkinKeyRef { SkinKeyRef(file: .notepad, name: name) }
    private static func pledit(_ name: String) -> SkinKeyRef { SkinKeyRef(file: .pledit, name: name) }

    // MARK: keys

    public static let keys: [SkinKey] = {
        func key(_ ref: SkinKeyRef, _ kind: SkinKey.Kind, _ summary: String, _ standard: String? = nil) -> SkinKey {
            SkinKey(ref: ref, kind: kind, summary: summary, standard: standard)
        }
        let single = [
            key(notepad("Name"), .text, "The skin's name"),
            key(notepad("Author"), .text, "Who made it"),
            key(notepad("ArtStrength"), .number(0...100), "How strongly the pictures show", "100"),
            key(notepad("MenuBG"), .color, "Menu strip"),
            key(notepad("MenuFG"), .color, "Menu text"),
            key(notepad("MenuHover"), .color, "Menu under the pointer"),
            key(notepad("StatusBG"), .color, "Status bar"),
            key(notepad("StatusFG"), .color, "Status bar text"),
            key(notepad("Border"), .color, "Lines and frames"),
            key(notepad("Font"), .font, "Font of the menus and the status bar"),
            key(notepad("FontSize"), .number(SkinFonts.interfaceSizes), "Its size", "12"),
            key(notepad("EditorFont"), .font, "Font of the text"),
            key(notepad("EditorFontSize"), .number(SkinFonts.editorSizes), "Its size", "13"),
            key(notepad("FontSmooth"), .choice(["on", "off"]), "Smooth the edges of letters", "on"),
            key(pledit("Normal"), .color, "Text"),
            key(pledit("NormalBG"), .color, "Page"),
            key(pledit("Current"), .color, "Caret"),
            key(pledit("SelectedBG"), .color, "Selection"),
            key(pledit("mbBG"), .color, "Menu strip, if MenuBG is not set"),
            key(pledit("mbFG"), .color, "Menu text, if MenuFG is not set"),
        ]
        let offsets = -ArtPlacement.maxOffset...ArtPlacement.maxOffset
        return single + ArtCorner.allCases.flatMap { slot in
            let standard = ArtPlacement(slot: slot, ini: nil), names = pictureKeys(for: slot)
            return [
                key(names[0], .choice(ArtAnchor.allCases.map(\.rawValue)), "Where it is pinned", standard.anchor.rawValue),
                key(names[1], .number(offsets), "Points to move right", "0"),
                key(names[2], .number(offsets), "Points to move down", "0"),
                key(names[3], .number(1...ArtPlacement.maxScale), "How many times larger", "1"),
                key(names[4], .choice(["fixed", "scroll"]), "Stay put, or move with the text", "fixed"),
            ]
        }
    }()

    /// Anchor, OffsetX, OffsetY, Scale and Scroll of one picture.
    public static func pictureKeys(for slot: ArtCorner) -> [SkinKeyRef] {
        ["Anchor", "OffsetX", "OffsetY", "Scale", "Scroll"].map { notepad("\(ArtPlacement.prefix(for: slot)).\($0)") }
    }

    private static func folded(_ ref: SkinKeyRef) -> SkinKeyRef { SkinKeyRef(file: ref.file, name: ref.name.lowercased()) }
    private static let keysByName = Dictionary(uniqueKeysWithValues: keys.map { (folded($0.ref), $0) })

    /// The key with this name, whatever its case.
    public static func key(_ ref: SkinKeyRef) -> SkinKey? { keysByName[folded(ref)] }

    /// Keys that belong to Winamp and mean nothing here, which is no mistake in a skin.
    public static func isIgnored(_ ref: SkinKeyRef) -> Bool { folded(ref) == pledit("font") }

    /// The keys that are about the skin as a whole.
    public static let details = ["Name", "Author", "ArtStrength", "Font", "FontSize", "EditorFont", "EditorFontSize", "FontSmooth"].map(notepad)

    /// The keys that set this colour. The first is the one to add when none is there; empty means a skin cannot set it.
    public static func ownKeys(for color: ThemeColor) -> [SkinKeyRef] {
        switch color {
        case .page: return [pledit("NormalBG")]
        case .pageText: return [pledit("Normal")]
        case .titleBar, .inactiveTab, .activeTab, .menuStrip: return [notepad("MenuBG"), pledit("mbBG")]
        case .menuText, .captionGlyph: return [notepad("MenuFG"), pledit("mbFG")]
        case .hover: return [notepad("MenuHover")]
        case .border: return [notepad("Border")]
        case .statusBar: return [notepad("StatusBG")]
        case .statusText: return [notepad("StatusFG")]
        case .selection: return [pledit("SelectedBG")]
        case .caret: return [pledit("Current")]
        case .scrollTrack, .scrollThumb, .scrollThumbHover, .arrow, .closeHover, .closeHoverGlyph: return []
        }
    }

    // MARK: parts

    public static func part(_ id: PartID) -> PartInfo { parts.first { $0.id == id }! }

    public static let parts: [PartInfo] = {
        func frame(_ label: String, _ rect: SpriteRect) -> PartSprite { PartSprite(label: label, file: "pledit.bmp", rect: rect) }
        func button(_ id: PartID, _ name: String, _ normal: SpriteRect, _ pressed: SpriteRect, extra: [(label: String, color: ThemeColor)] = []) -> PartInfo {
            PartInfo(id: id, name: name, colors: [("Symbol", .captionGlyph)] + extra, pictures: ["titlebar.bmp"],
                     sprites: [PartSprite(label: "Normal", file: "titlebar.bmp", rect: normal), PartSprite(label: "Pressed", file: "titlebar.bmp", rect: pressed)],
                     note: "The colours are used when titlebar.bmp has no picture for the button.")
        }
        let L = SkinLayout.self
        let window = [
            PartInfo(id: .titleBar, name: "Title bar", colors: [("Background", .titleBar)], pictures: ["pledit.bmp"], sprites: [
                frame("Left, active", L.topLeftActive), frame("Middle, active", L.topTileActive), frame("Right, active", L.topRightActive),
                frame("Left, inactive", L.topLeftInactive), frame("Middle, inactive", L.topTileInactive), frame("Right, inactive", L.topRightInactive),
            ], note: "The colour is used when pledit.bmp has no title row."),
            PartInfo(id: .titleText, name: "Title text", colors: [("Text", .menuText)],
                     note: "With a picture title row the document's name is shown in the menu strip or the status bar instead."),
            button(.minimizeButton, "Minimise button", L.minimize, L.minimizePressed, extra: [("Under the pointer", .hover)]),
            button(.zoomButton, "Maximise button", L.shade, L.shadePressed, extra: [("Under the pointer", .hover)]),
            button(.closeButton, "Close button", L.close, L.closePressed, extra: [("Under the pointer", .closeHover), ("Symbol under the pointer", .closeHoverGlyph)]),
            PartInfo(id: .menuStrip, name: "Menu strip", colors: [("Background", .menuStrip), ("Text", .menuText)], settings: [notepad("Font"), notepad("FontSize")],
                     pictures: ["npmenu.bmp"], note: "npmenu.bmp, if there is one, is repeated over the background."),
            PartInfo(id: .menuItem, name: "Menu item", colors: [("Text", .menuText), ("Under the pointer", .hover)]),
            PartInfo(id: .dropdown, name: "Open menu", colors: [("Background", .menuStrip), ("Text", .menuText), ("Under the pointer", .hover), ("Frame", .border)]),
            PartInfo(id: .tabStrip, name: "Tabs", colors: [("Background", .menuStrip), ("Text", .menuText), ("Selected tab", .page), ("Selected text", .pageText),
                                                            ("Line over the selected tab", .selection), ("Lines", .border),
                                                            ("Native frame, selected tab", .activeTab), ("Native frame, other tabs", .inactiveTab)],
                     note: "Shown when Format > Tabs is on."),
            PartInfo(id: .leftEdge, name: "Left edge", pictures: ["pledit.bmp"], sprites: [frame("Tile", L.leftTile)],
                     note: "Only there when pledit.bmp has the piece."),
            PartInfo(id: .textArea, name: "Text area", colors: [("Page", .page), ("Text", .pageText)], settings: [notepad("EditorFont"), notepad("EditorFontSize")]),
            PartInfo(id: .selection, name: "Selection", colors: [("Background", .selection)], note: "Selected text is always white."),
            PartInfo(id: .caret, name: "Caret", colors: [("Colour", .caret)]),
        ]
        let pictures = ArtCorner.allCases.map { slot in
            PartInfo(id: .art(slot), name: pictureName(slot), settings: pictureKeys(for: slot), pictures: ["\(slot.rawValue).png", "\(slot.rawValue).bmp"])
        }
        let rest = [
            PartInfo(id: .scrollTrack, name: "Scroll bar", colors: [("Background", .scrollTrack)], pictures: ["pledit.bmp"], sprites: [frame("Tile", L.rightTile)],
                     note: "The colour is used when pledit.bmp has no piece for it, and always for the horizontal bar."),
            PartInfo(id: .scrollThumb, name: "Scroll handle", colors: [("Colour", .scrollThumb), ("Under the pointer", .scrollThumbHover)], pictures: ["pledit.bmp"],
                     sprites: [frame("Normal", L.scrollHandle), frame("Pressed", L.scrollHandlePressed)]),
            PartInfo(id: .scrollArrows, name: "Scroll arrows", colors: [("Colour", .arrow)], note: "With a skin the scroll bars have no arrows."),
            PartInfo(id: .statusBar, name: "Status bar", colors: [("Background", .statusBar), ("Lines", .border)], pictures: ["npstatus.bmp"],
                     note: "npstatus.bmp, if there is one, is repeated over the background."),
            PartInfo(id: .statusItem, name: "Status bar text", colors: [("Text", .statusText)], settings: [notepad("Font"), notepad("FontSize")]),
        ]
        return window + pictures + rest
    }()

    public static func pictureName(_ slot: ArtCorner) -> String {
        switch slot {
        case .topLeft: return "Top left picture"
        case .topRight: return "Top right picture"
        case .bottomLeft: return "Bottom left picture"
        case .bottomRight: return "Bottom right picture"
        case .center: return "Middle picture"
        }
    }
}

public extension SkinCatalog {
    /// What a colour is used for, for a list such as "also colours: title bar, tabs".
    static func name(of color: ThemeColor) -> String {
        switch color {
        case .page: return "page"
        case .pageText: return "text"
        case .titleBar: return "title bar"
        case .inactiveTab, .activeTab: return "tabs"
        case .menuStrip: return "menu strip"
        case .menuText: return "menu text"
        case .hover: return "menu under the pointer"
        case .border: return "lines and frames"
        case .scrollTrack: return "scroll bar"
        case .scrollThumb, .scrollThumbHover: return "scroll handle"
        case .arrow: return "scroll arrows"
        case .captionGlyph, .closeHover, .closeHoverGlyph: return "window buttons"
        case .selection: return "selection"
        case .caret: return "caret"
        case .statusBar: return "status bar"
        case .statusText: return "status bar text"
        }
    }

    static func names(of colors: [ThemeColor]) -> [String] {
        colors.map(name).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

public extension ArtPicture {
    /// The offsets that put the picture this much further right and down, as far as the text area allows.
    func offsets(movedBy dx: Int, _ dy: Int, in area: CGSize) -> (x: Int, y: Int) {
        func frame(_ placement: ArtPlacement) -> ArtFrame? {
            placement.frame(spriteWidth: width, spriteHeight: height, areaWidth: Int(area.width), areaHeight: Int(area.height))
        }
        var pinned = placement
        (pinned.offsetX, pinned.offsetY) = (0, 0)
        guard let now = frame(placement), let start = frame(pinned) else { return (placement.offsetX, placement.offsetY) }
        let x = min(max(now.x + dx, 0), Int(area.width) - now.width), y = min(max(now.y + dy, 0), Int(area.height) - now.height)
        return (x - start.x, y - start.y)
    }
}

public extension ExplainedTheme {
    /// The colours a key changes, including those worked out from them.
    func colors(from key: SkinKeyRef) -> [ThemeColor] {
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

public extension SkinPackage {
    /// The names of every file the app reads from a skin, in lower case. Anything else is ignored.
    static let knownFileNames: Set<String> = Set(
        ["notepad.txt", "pledit.txt", "pledit.bmp", "titlebar.bmp", "npmenu.bmp", "npstatus.bmp", "main.bmp", "eqmain.bmp"]
            + ArtCorner.allCases.flatMap { ["\($0.rawValue).png", "\($0.rawValue).bmp"] })
}
