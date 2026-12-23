import AppKit
import NotepadCore

/// Moves the content of a view that is not in a scroll view.
protocol FlatScrollerDriver: AnyObject {
    /// `by` and `pageAmount` are in points.
    func scroller(_ scroller: FlatScroller, scrollBy delta: CGFloat)
    func scroller(_ scroller: FlatScroller, scrollToFraction fraction: CGFloat)
    func pageAmount(for scroller: FlatScroller) -> CGFloat
}

/// Windows-style flat scrollbar, 17 px: pale track, grey thumb, small arrow buttons at both ends.
/// Mouse handling is done here (arrows scroll a line, track clicks a page, thumb drags) by moving the
/// enclosing scroll view's clip view directly, so it does not depend on NSScroller's action protocol.
final class FlatScroller: NSScroller {
    /// 20 pt when the active skin supplies a right-edge tile (the track art), otherwise 17 pt.
    static var thickness: CGFloat { SkinStore.shared.art?.rightTile != nil ? 20 : 17 }
    private static let minThumb: CGFloat = 24
    private static let lineStep: CGFloat = 16

    let vertical: Bool
    /// Scrolls instead of the enclosing scroll view.
    weak var driver: FlatScrollerDriver?
    private var hovered = false
    private var draggingThumb = false
    private var dragOffset: CGFloat = 0
    private var repeatTimer: Timer?
    private var trackedAxis: CGFloat = 0   // last mouse position along the long axis while a button is held

    init(vertical: Bool) {
        self.vertical = vertical
        let size = Self.thickness
        super.init(frame: NSRect(x: 0, y: 0, width: vertical ? size : 100, height: vertical ? 100 : size))
        scrollerStyle = .legacy
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged), name: .themeDidChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { NotificationCenter.default.removeObserver(self); repeatTimer?.invalidate() }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        thickness
    }

    override var isFlipped: Bool { true }
    @objc private func themeChanged() { needsDisplay = true }

    // MARK: geometry (all along the scroller's long axis; 0 = top or left)

    /// With any skin active the scroller has no arrow buttons (Winamp's playlist has none).
    private var isSkinned: Bool { SkinStore.shared.art != nil }
    private var arrowLength: CGFloat { isSkinned ? 0 : 17 }
    /// The skin's fixed-size handle sprite, for the vertical scroller only.
    private var handleSprite: Sprite? {
        guard vertical, let art = SkinStore.shared.art else { return nil }
        return draggingThumb ? (art.scrollHandlePressed ?? art.scrollHandle) : art.scrollHandle
    }

    private var length: CGFloat { vertical ? bounds.height : bounds.width }
    private var slotLength: CGFloat { max(0, length - 2 * arrowLength) }
    private var canScroll: Bool { knobProportion > 0 && knobProportion < 1 && slotLength > Self.minThumb }
    private var thumbLength: CGFloat { handleSprite?.size.height ?? max(Self.minThumb, slotLength * knobProportion) }
    private var thumbStart: CGFloat { arrowLength + (slotLength - thumbLength) * CGFloat(doubleValue) }

    private func rect(along start: CGFloat, length len: CGFloat, inset: CGFloat = 0) -> NSRect {
        vertical
            ? NSRect(x: inset, y: start, width: bounds.width - 2 * inset, height: len)
            : NSRect(x: start, y: inset, width: len, height: bounds.height - 2 * inset)
    }

    private func handleRect(_ handle: Sprite) -> NSRect {
        NSRect(origin: NSPoint(x: ((bounds.width - handle.size.width) / 2).rounded(.down), y: thumbStart), size: handle.size)
    }

    var thumbRect: NSRect { rect(along: thumbStart, length: thumbLength, inset: 3) }
    private var decrementRect: NSRect { rect(along: 0, length: arrowLength) }
    private var incrementRect: NSRect { rect(along: length - arrowLength, length: arrowLength) }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        let t = theme
        if isSkinned {
            if vertical, let tile = SkinStore.shared.art?.rightTile {
                Crisp.tile(tile, in: bounds, axis: .vertical)
            } else {
                Crisp.fill(bounds, t.scrollTrack.nsColor)
            }
            guard canScroll else { return }
            if let handle = handleSprite {
                Crisp.sprite(handle, at: handleRect(handle).origin)
            } else {
                Crisp.fill(thumbRect, ((hovered || draggingThumb) ? t.scrollThumbHover : t.scrollThumb).nsColor)
            }
            return
        }
        Crisp.fill(bounds, t.scrollTrack.nsColor)
        let arrowColor = t.arrow.nsColor.withAlphaComponent(canScroll ? 1 : 0.4)
        drawArrow(in: decrementRect, towardStart: true, color: arrowColor)
        drawArrow(in: incrementRect, towardStart: false, color: arrowColor)
        if canScroll {
            Crisp.fill(thumbRect, ((hovered || draggingThumb) ? t.scrollThumbHover : t.scrollThumb).nsColor)
        }
    }

    /// Scrollers are direct subviews of their scroll view (enclosingScrollView does not return it for them).
    private var owningScrollView: NSScrollView? { superview as? NSScrollView }

    private var theme: Theme { AppearanceManager.shared.theme }

    private func drawArrow(in r: NSRect, towardStart: Bool, color: NSColor) {
        let dir: Crisp.Direction = vertical ? (towardStart ? .up : .down) : (towardStart ? .left : .right)
        Crisp.triangle(cx: r.midX, cy: r.midY, direction: dir, depth: 4, color)
    }

    // MARK: hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    // MARK: mouse

    private enum Zone { case decrementArrow, incrementArrow, thumb, pageBefore, pageAfter }

    private func axisPosition(of event: NSEvent) -> CGFloat {
        let p = convert(event.locationInWindow, from: nil)
        return vertical ? p.y : p.x
    }

    private func zone(at a: CGFloat) -> Zone {
        if a < arrowLength { return .decrementArrow }
        if a >= length - arrowLength { return .incrementArrow }
        let grow: CGFloat = handleSprite == nil ? 0 : 2   // a thin sprite handle gets a slightly larger hit area
        if a >= thumbStart - grow && a <= thumbStart + thumbLength + grow { return .thumb }
        return a < thumbStart ? .pageBefore : .pageAfter
    }

    override func mouseDown(with event: NSEvent) {
        guard canScroll else { return }
        let a = axisPosition(of: event)
        trackedAxis = a
        switch zone(at: a) {
        case .decrementArrow: startRepeating { [weak self] in self?.scroll(by: -Self.lineStep) }
        case .incrementArrow: startRepeating { [weak self] in self?.scroll(by: Self.lineStep) }
        case .pageBefore, .pageAfter:
            startRepeating { [weak self] in
                guard let self else { return }
                switch self.zone(at: self.trackedAxis) {
                case .pageBefore: self.scroll(by: -self.pageAmount)
                case .pageAfter: self.scroll(by: self.pageAmount)
                default: self.stopRepeating()
                }
            }
        case .thumb:
            draggingThumb = true
            dragOffset = a - thumbStart
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        trackedAxis = axisPosition(of: event)
        guard draggingThumb, slotLength > thumbLength else { return }
        let fraction = (axisPosition(of: event) - dragOffset - arrowLength) / (slotLength - thumbLength)
        scroll(toFraction: min(max(fraction, 0), 1))
    }

    override func mouseUp(with event: NSEvent) {
        draggingThumb = false
        stopRepeating()
        needsDisplay = true
    }

    private func startRepeating(_ action: @escaping () -> Void) {
        stopRepeating()
        action()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in action() }
        }
    }

    private func stopRepeating() { repeatTimer?.invalidate(); repeatTimer = nil }

    // MARK: scrolling the enclosing scroll view

    private var pageAmount: CGFloat {
        if let driver { return driver.pageAmount(for: self) }
        guard let clip = owningScrollView?.contentView else { return 100 }
        return max(Self.lineStep, (vertical ? clip.bounds.height : clip.bounds.width) - Self.lineStep)
    }

    private func scroll(by delta: CGFloat) {
        if let driver { driver.scroller(self, scrollBy: delta); return }
        guard let sv = owningScrollView else { return }
        let clip = sv.contentView
        move(clip, in: sv, to: (vertical ? clip.bounds.origin.y : clip.bounds.origin.x) + delta)
    }

    private func scroll(toFraction fraction: CGFloat) {
        if let driver { driver.scroller(self, scrollToFraction: fraction); return }
        guard let sv = owningScrollView, let doc = sv.documentView else { return }
        let clip = sv.contentView
        let maxOffset = vertical ? doc.frame.height - clip.bounds.height : doc.frame.width - clip.bounds.width
        move(clip, in: sv, to: max(0, maxOffset) * fraction)
    }

    private func move(_ clip: NSClipView, in sv: NSScrollView, to offset: CGFloat) {
        guard let doc = sv.documentView else { return }
        var origin = clip.bounds.origin
        if vertical {
            origin.y = min(max(0, offset), max(0, doc.frame.height - clip.bounds.height))
        } else {
            origin.x = min(max(0, offset), max(0, doc.frame.width - clip.bounds.width))
        }
        clip.scroll(to: origin)
        sv.reflectScrolledClipView(clip)
    }
}

#if DEVKIT
extension FlatScroller: PartReporting {
    var previewParts: [PreviewPart] {
        var parts = [PreviewPart(id: .scrollTrack, rect: bounds)]
        if arrowLength > 0 { parts += [decrementRect, incrementRect].map { PreviewPart(id: .scrollArrows, rect: $0) } }
        if canScroll { parts.append(PreviewPart(id: .scrollThumb, rect: handleSprite.map(handleRect) ?? thumbRect)) }
        return parts
    }
}
#endif
