import Foundation

public struct SpriteRect: Equatable, Sendable {
    public var x, y, width, height: Int
    public init(x: Int, y: Int, width: Int, height: Int) { self.x = x; self.y = y; self.width = width; self.height = height }

    public func fits(in size: PixelSize) -> Bool {
        x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= size.width && y + height <= size.height
    }
}

/// Where each sprite sits inside a classic Winamp skin's `pledit.bmp` (playlist window) and `titlebar.bmp`.
/// Rectangles are from the published skin format; the one place the numbers live.
public enum SkinLayout {
    // pledit.bmp: top row, active (selected) window at y 0, inactive at y 21.
    public static let topLeftActive = SpriteRect(x: 0, y: 0, width: 25, height: 20)
    public static let topTileActive = SpriteRect(x: 127, y: 0, width: 25, height: 20)
    public static let topRightActive = SpriteRect(x: 153, y: 0, width: 25, height: 20)
    public static let topLeftInactive = SpriteRect(x: 0, y: 21, width: 25, height: 20)
    public static let topTileInactive = SpriteRect(x: 127, y: 21, width: 25, height: 20)
    public static let topRightInactive = SpriteRect(x: 153, y: 21, width: 25, height: 20)
    public static let leftTile = SpriteRect(x: 0, y: 42, width: 12, height: 29)
    public static let rightTile = SpriteRect(x: 31, y: 42, width: 20, height: 29)
    public static let scrollHandle = SpriteRect(x: 52, y: 53, width: 8, height: 18)
    public static let scrollHandlePressed = SpriteRect(x: 61, y: 53, width: 8, height: 18)

    // Backdrop art: the top-left 275 x 116 of main.bmp (player window) and of eqmain.bmp (equaliser window; the
    // rest of that sheet holds slider sprites). Shown as pictures at their own size behind the text.
    public static let mainArt = SpriteRect(x: 0, y: 0, width: 275, height: 116)
    public static let eqArt = SpriteRect(x: 0, y: 0, width: 275, height: 116)

    // titlebar.bmp: 9x9 buttons, pressed variant one row (or column) over.
    public static let minimize = SpriteRect(x: 9, y: 0, width: 9, height: 9)
    public static let minimizePressed = SpriteRect(x: 9, y: 9, width: 9, height: 9)
    public static let close = SpriteRect(x: 18, y: 0, width: 9, height: 9)
    public static let closePressed = SpriteRect(x: 18, y: 9, width: 9, height: 9)
    /// Winamp's window-shade button, used for maximise (Winamp has no zoom button).
    public static let shade = SpriteRect(x: 0, y: 18, width: 9, height: 9)
    public static let shadePressed = SpriteRect(x: 9, y: 18, width: 9, height: 9)

    public static let pleditRects: [SpriteRect] = [
        topLeftActive, topTileActive, topRightActive, topLeftInactive, topTileInactive, topRightInactive,
        leftTile, rightTile, scrollHandle, scrollHandlePressed,
    ]
    public static let titlebarRects: [SpriteRect] = [minimize, minimizePressed, close, closePressed, shade, shadePressed]
}
