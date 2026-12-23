import Foundation

/// The nine places a picture can be pinned to inside the text area.
public enum ArtAnchor: String, CaseIterable, Sendable {
    case topLeft = "top-left", topCenter = "top-center", topRight = "top-right"
    case centerLeft = "center-left", center = "center", centerRight = "center-right"
    case bottomLeft = "bottom-left", bottomCenter = "bottom-center", bottomRight = "bottom-right"
}

/// A picture's rectangle inside the text area, in points from its top-left corner.
public struct ArtFrame: Equatable, Sendable {
    public var x, y, width, height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Where and how large one skin picture is drawn. A slot's default is its own corner at 1x with an 8 point margin (the
/// centre slot sits in the middle); a skin can change each setting in `notepad.txt`, for the slot `ArtTopRight` say:
///
///     ArtTopRight.Anchor=center-right   top-left, top-center, top-right, center-left, center, center-right, bottom-...
///     ArtTopRight.OffsetX=-24           points to move right (negative: left) from the anchor
///     ArtTopRight.OffsetY=40            points to move down (negative: up)
///     ArtTopRight.Scale=2               1 to 4, whole numbers, so pixel art stays crisp
///     ArtTopRight.Scroll=scroll         `fixed` (default) stays put while the text scrolls
///
/// Bad values are ignored. The result is always kept inside the text area.
public struct ArtPlacement: Equatable, Sendable {
    public static let margin = 8
    public static let maxOffset = 4000
    public static let maxScale = 4

    public var anchor: ArtAnchor
    public var offsetX = 0, offsetY = 0
    public var scale = 1
    public var scrolls = false

    public init(anchor: ArtAnchor, offsetX: Int = 0, offsetY: Int = 0, scale: Int = 1, scrolls: Bool = false) {
        self.anchor = anchor
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.scale = scale
        self.scrolls = scrolls
    }

    static func defaultAnchor(for slot: ArtCorner) -> ArtAnchor {
        switch slot {
        case .topLeft: return .topLeft
        case .topRight: return .topRight
        case .bottomLeft: return .bottomLeft
        case .bottomRight: return .bottomRight
        case .center: return .center
        }
    }

    /// What this slot's keys in `notepad.txt` start with.
    public static func prefix(for slot: ArtCorner) -> String {
        switch slot {
        case .topLeft: return "ArtTopLeft"
        case .topRight: return "ArtTopRight"
        case .bottomLeft: return "ArtBottomLeft"
        case .bottomRight: return "ArtBottomRight"
        case .center: return "ArtCenter"
        }
    }

    public init(slot: ArtCorner, ini: SkinIni?) {
        let p = Self.prefix(for: slot)
        anchor = ini?.value("\(p).Anchor").flatMap { ArtAnchor(rawValue: $0.lowercased()) } ?? Self.defaultAnchor(for: slot)
        func number(_ key: String) -> Int? { ini?.value("\(p).\(key)").flatMap { Int($0) } }
        offsetX = min(max(number("OffsetX") ?? 0, -Self.maxOffset), Self.maxOffset)
        offsetY = min(max(number("OffsetY") ?? 0, -Self.maxOffset), Self.maxOffset)
        scale = min(max(number("Scale") ?? 1, 1), Self.maxScale)
        scrolls = ini?.value("\(p).Scroll")?.lowercased() == "scroll"
    }

    /// The picture's frame inside an area of the given size, or nil when the picture with its margins does not fit.
    public func frame(spriteWidth: Int, spriteHeight: Int, areaWidth: Int, areaHeight: Int) -> ArtFrame? {
        let w = spriteWidth * scale, h = spriteHeight * scale, m = Self.margin
        guard w > 0, h > 0, areaWidth >= w + 2 * m, areaHeight >= h + 2 * m else { return nil }
        let column: Int, row: Int
        switch anchor {
        case .topLeft, .centerLeft, .bottomLeft: column = 0
        case .topCenter, .center, .bottomCenter: column = 1
        case .topRight, .centerRight, .bottomRight: column = 2
        }
        switch anchor {
        case .topLeft, .topCenter, .topRight: row = 0
        case .centerLeft, .center, .centerRight: row = 1
        case .bottomLeft, .bottomCenter, .bottomRight: row = 2
        }
        let x0 = [m, (areaWidth - w) / 2, areaWidth - w - m][column]
        let y0 = [m, (areaHeight - h) / 2, areaHeight - h - m][row]
        return ArtFrame(x: min(max(x0 + offsetX, 0), areaWidth - w), y: min(max(y0 + offsetY, 0), areaHeight - h), width: w, height: h)
    }
}

/// A skin picture's size in pixels and where it wants to go.
public struct ArtPicture: Equatable, Sendable {
    public var width, height: Int
    public var placement: ArtPlacement

    public init(width: Int, height: Int, placement: ArtPlacement) {
        self.width = width
        self.height = height
        self.placement = placement
    }
}

/// What became of one picture.
public enum ArtResult: Equatable, Sendable {
    /// Drawn here, in the text view's (flipped) coordinates.
    case shown(CGRect)
    /// The text area is too small for the picture and its margins.
    case tooSmall
    /// It would cover this picture, which was placed first.
    case overlaps(ArtCorner)
}

/// Places a skin's pictures in the text area.
public enum ArtLayout {
    /// Corners first so they win, then the centre watermark; a picture that would overlap one already placed is left out.
    public static let order: [ArtCorner] = [.topLeft, .topRight, .bottomLeft, .bottomRight, .center]

    /// Fixed pictures go in the visible area, scrolling ones in the whole document, so they move with the text.
    public static func place(_ pictures: [ArtCorner: ArtPicture], visible: CGRect, document: CGRect) -> [ArtCorner: ArtResult] {
        var results: [ArtCorner: ArtResult] = [:]
        var placed: [(ArtCorner, CGRect)] = []
        for slot in order {
            guard let picture = pictures[slot] else { continue }
            let area = picture.placement.scrolls ? document : visible
            guard let f = picture.placement.frame(spriteWidth: picture.width, spriteHeight: picture.height,
                                                  areaWidth: Int(area.width), areaHeight: Int(area.height)) else { results[slot] = .tooSmall; continue }
            let r = CGRect(x: area.minX + CGFloat(f.x), y: area.minY + CGFloat(f.y), width: CGFloat(f.width), height: CGFloat(f.height))
            if let other = placed.first(where: { $0.1.intersects(r) }) { results[slot] = .overlaps(other.0); continue }
            placed.append((slot, r))
            results[slot] = .shown(r)
        }
        return results
    }
}
