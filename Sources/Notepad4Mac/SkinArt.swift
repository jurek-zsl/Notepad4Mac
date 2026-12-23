import AppKit
import ImageIO
import NotepadCore

/// One decoded sprite. One sprite pixel is drawn as one point (two device pixels on Retina), never smoothed.
struct Sprite {
    let image: CGImage
    var size: NSSize { NSSize(width: image.width, height: image.height) }
}

/// The three pieces of a skinned title bar row.
struct TitleRow {
    var left, tile, right: Sprite
}

/// Every sprite Notepad4Mac takes from a skin. A property is nil when its source bitmap is missing, cannot be decoded,
/// or is smaller than the sprite's rectangle, so callers fall back to the default drawing piece by piece.
final class SkinArt {
    let titleActive, titleInactive: TitleRow?
    let leftTile, rightTile: Sprite?
    let scrollHandle, scrollHandlePressed: Sprite?
    let minimize, minimizePressed, maximize, maximizePressed, close, closePressed: Sprite?
    let menuTile, statusTile: Sprite?
    /// Pictures for the corners of the text area, drawn behind the text when "Show Skin Art" is on. An `.npsz` skin supplies
    /// its own (used as made); for a `.wsz` they are Winamp's player picture (top right) and equaliser picture (bottom
    /// right) with the skin's own UI stripped out.
    let corners: [ArtCorner: Sprite]
    /// The size of each picture and where it goes (anchor, offsets, scale, scrolling). Only `.npsz` skins can change the defaults.
    let pictures: [ArtCorner: ArtPicture]
    /// How strongly the pictures show, 0...1.
    let strength: CGFloat
    var hasBackdrop: Bool { !corners.isEmpty }

    init(package: SkinPackage) {
        let pledit = package.pleditBMP.flatMap(Self.decode)
        let titlebar = package.titlebarBMP.flatMap(Self.decode)
        let main = package.mainBMP.flatMap(Self.decode)
        let eqmain = package.eqmainBMP.flatMap(Self.decode)

        func cut(_ sheet: CGImage?, _ r: SpriteRect) -> Sprite? {
            guard let sheet, r.fits(in: PixelSize(width: sheet.width, height: sheet.height)),
                  let image = sheet.cropping(to: CGRect(x: r.x, y: r.y, width: r.width, height: r.height)) else { return nil }
            return Sprite(image: image)
        }
        func row(_ l: SpriteRect, _ t: SpriteRect, _ r: SpriteRect) -> TitleRow? {
            guard let l = cut(pledit, l), let t = cut(pledit, t), let r = cut(pledit, r) else { return nil }
            return TitleRow(left: l, tile: t, right: r)
        }

        titleActive = row(SkinLayout.topLeftActive, SkinLayout.topTileActive, SkinLayout.topRightActive)
        titleInactive = row(SkinLayout.topLeftInactive, SkinLayout.topTileInactive, SkinLayout.topRightInactive)
        leftTile = cut(pledit, SkinLayout.leftTile)
        rightTile = cut(pledit, SkinLayout.rightTile)
        scrollHandle = cut(pledit, SkinLayout.scrollHandle)
        scrollHandlePressed = cut(pledit, SkinLayout.scrollHandlePressed)
        minimize = cut(titlebar, SkinLayout.minimize)
        minimizePressed = cut(titlebar, SkinLayout.minimizePressed)
        maximize = cut(titlebar, SkinLayout.shade)
        maximizePressed = cut(titlebar, SkinLayout.shadePressed)
        close = cut(titlebar, SkinLayout.close)
        closePressed = cut(titlebar, SkinLayout.closePressed)
        var pictures: [ArtCorner: Sprite] = [:]
        if package.format == .npsz {
            for (corner, data) in package.art {
                if let image = Self.decode(data), image.width <= SkinPackage.maxArtDimension, image.height <= SkinPackage.maxArtDimension {
                    pictures[corner] = Sprite(image: image)
                }
            }
            strength = CGFloat(package.artStrength ?? 100) / 100
        } else {
            if let player = Self.withoutSkinUI(cut(main, SkinLayout.mainArt)) { pictures[.topRight] = player }
            if let equaliser = Self.withoutSkinUI(cut(eqmain, SkinLayout.eqArt)) { pictures[.bottomRight] = equaliser }
            strength = CGFloat(package.artStrength ?? 60) / 100
        }
        corners = pictures
        self.pictures = Dictionary(uniqueKeysWithValues: pictures.map { slot, sprite in
            (slot, ArtPicture(width: sprite.image.width, height: sprite.image.height,
                              placement: package.format == .npsz ? package.artPlacements[slot]! : ArtPlacement(slot: slot, ini: nil)))
        })
        menuTile = package.npMenuBMP.flatMap(Self.decode).map(Sprite.init)
        statusTile = package.npStatusBMP.flatMap(Self.decode).map(Sprite.init)
    }

    /// Drops the skin's own UI (black display slots, frame lines, labels) from a player or equaliser picture so only the
    /// artwork is left; see `BackdropFilter`. Falls back to the picture as it is if pixels cannot be read.
    private static func withoutSkinUI(_ sprite: Sprite?) -> Sprite? {
        guard let sprite else { return nil }
        let w = sprite.image.width, h = sprite.image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return sprite }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(sprite.image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return sprite }
        var out = BackdropFilter.apply(rgba: bytes, width: w, height: h)
        for i in 0..<(w * h) where out[i * 4 + 3] == 0 { out[i * 4] = 0; out[i * 4 + 1] = 0; out[i * 4 + 2] = 0 }   // premultiplied
        guard let provider = CGDataProvider(data: Data(out) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return sprite }
        return Sprite(image: image)
    }

    private static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

extension Crisp {
    enum Axis { case horizontal, vertical }

    /// Draws `s` at whole-point `origin`, one sprite pixel per point, without smoothing. Works in flipped views.
    static func sprite(_ s: Sprite, at origin: NSPoint, alpha: CGFloat = 1, scale: Int = 1) {
        let rect = NSRect(x: origin.x.rounded(), y: origin.y.rounded(), width: s.size.width * CGFloat(scale), height: s.size.height * CGFloat(scale))
        let ctx = NSGraphicsContext.current
        let old = ctx?.imageInterpolation
        ctx?.imageInterpolation = .none
        NSImage(cgImage: s.image, size: s.size).draw(
            in: rect, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true,
            hints: [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)])
        if let old { ctx?.imageInterpolation = old }
    }

    /// Repeats `s` along `axis` across `rect`, clipped to it, starting at its top-left.
    static func tile(_ s: Sprite, in rect: NSRect, axis: Axis) {
        let r = snapped(rect)
        guard r.width > 0, r.height > 0, s.size.width > 0, s.size.height > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        switch axis {
        case .horizontal:
            for x in stride(from: r.minX, to: r.maxX, by: s.size.width) { sprite(s, at: NSPoint(x: x, y: r.minY)) }
        case .vertical:
            for y in stride(from: r.minY, to: r.maxY, by: s.size.height) { sprite(s, at: NSPoint(x: r.minX, y: y)) }
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
