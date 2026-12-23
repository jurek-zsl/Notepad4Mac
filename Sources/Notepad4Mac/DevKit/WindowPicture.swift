#if DEVKIT
import AppKit

/// Pictures of the app's own windows.
enum WindowPicture {
    /// The window as it is on the screen: drawing standard controls into a bitmap leaves out parts of them. An app may always look at its own
    /// windows this way, but the function is no longer declared, so it is looked up by name.
    static func onScreen(_ window: NSWindow, atHalfSize: Bool = false) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard window.isVisible, !window.isMiniaturized, let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let onlyThisWindow: UInt32 = 1 << 3, withoutShadow: UInt32 = 1, onePixelPerPoint: UInt32 = 1 << 4
        return unsafeBitCast(symbol, to: Capture.self)(.null, onlyThisWindow, UInt32(window.windowNumber), withoutShadow | (atHalfSize ? onePixelPerPoint : 0))?.takeRetainedValue()
    }

    /// Dialogs are see-through in such a picture, and their text could not be read.
    private static func onBackground(_ image: CGImage, of window: NSWindow) -> NSBitmapImageRep {
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return NSBitmapImageRep(cgImage: image) }
        window.effectiveAppearance.performAsCurrentDrawingAppearance { context.setFillColor(NSColor.windowBackgroundColor.cgColor) }
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage().map(NSBitmapImageRep.init(cgImage:)) ?? NSBitmapImageRep(cgImage: image)
    }

    /// A PNG for an assistant to look at. More pixels than `side` would only be scaled down again.
    static func png(of window: NSWindow, fitting side: CGFloat = 1600) -> Data? {
        let isLarge = max(window.frame.width, window.frame.height) * window.backingScaleFactor > side
        if let image = onScreen(window, atHalfSize: isLarge) { return onBackground(image, of: window).representation(using: .png, properties: [:]) }
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
#endif
