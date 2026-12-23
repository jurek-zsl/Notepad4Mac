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

    /// A PNG for an assistant to look at. More pixels than `side` would only be scaled down again.
    static func png(of window: NSWindow, fitting side: CGFloat = 1600) -> Data? {
        let isLarge = max(window.frame.width, window.frame.height) * window.backingScaleFactor > side
        if let image = onScreen(window, atHalfSize: isLarge) { return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) }
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
#endif
