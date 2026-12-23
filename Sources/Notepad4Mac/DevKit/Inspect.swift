#if DEVKIT
import AppKit
import DevKitCore

/// A part of the window that is on screen now.
struct PreviewPart {
    let id: PartID
    /// In the coordinates of the view that reports it.
    let rect: NSRect
}

/// A view that knows where its parts are. The smallest part under the pointer is the one that is meant.
protocol PartReporting: NSView { var previewParts: [PreviewPart] { get } }

/// Shows which part of the preview is under the pointer, and picks one with a click instead of pressing it.
final class Inspect: NSObject {
    static let shared = Inspect()
    static let didChange = Notification.Name("Notepad4Mac.inspectDidChange")

    /// A reported part with the window it is in; `rect` is in that window.
    private struct Found {
        let id: PartID
        let rect: NSRect
        let window: NSWindow
        /// Which one of the parts with this id, for example the third menu item.
        let index: Int
    }

    var isOn = false { didSet { if isOn != oldValue { turned() } } }
    private(set) var pinned: PartID?
    private var pinnedIndex = 0
    private var hovered: Found?
    private var isSwallowing = false   // the rest of a click that was used to pick a part
    private var dragged: (part: Found, from: NSPoint)?
    private let pinnedOutline = OutlinePanel(isPinned: true), hoveredOutline = OutlinePanel(isPinned: false)

    private override init() {
        super.init()
        let center = NotificationCenter.default
        for name in [NSWindow.didResizeNotification, NSView.boundsDidChangeNotification, DevKitController.didChange, .themeDidChange] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, self.isOn || self.pinned != nil, !(note.object is OutlinePanel) else { return }
                DispatchQueue.main.async { self.hovered = nil; self.redraw() }   // after the new layout
            }
        }
    }

    private func turned() {
        if !isOn {
            hovered = nil
            pinned = nil
            isSwallowing = false
            DevKitController.shared.preview?.menuStrip.closeMenu()
        }
        redraw()
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: events

    /// Called with every event of the preview's windows. Returns true if Inspect used it up.
    func handles(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard isOn, DevKitController.shared.project != nil else { return false }
        let goesThrough = event.modifierFlags.contains(.option)
        switch event.type {
        case .mouseMoved:
            prepare(window)
            hover(part(at: event.locationInWindow, in: window))
            return !goesThrough
        case .mouseEntered:
            return !goesThrough
        case .mouseExited:
            if event.trackingArea?.owner === self { hover(nil); return true }
            return false   // lets a control that was under the pointer let go of it
        case .leftMouseDown:
            let part = part(at: event.locationInWindow, in: window)
            // The window's buttons reach into the corner. They must not be pressed there either.
            if goesThrough || isResizeEdge(event.locationInWindow, of: window) && !(part?.id.isCaptionButton ?? false) { return false }
            isSwallowing = true
            pick(part)
            if let part, case .art = part.id { dragged = (part, event.locationInWindow) }
            return true
        case .leftMouseDragged:
            if let dragged { hoveredOutline.show((dragged.part.window, dragged.part.rect.offsetBy(dx: event.locationInWindow.x - dragged.from.x, dy: event.locationInWindow.y - dragged.from.y), nil)) }
            return isSwallowing
        case .leftMouseUp:
            defer { isSwallowing = false; dragged = nil }
            if let dragged, case .art(let slot) = dragged.part.id {
                let dx = Int((event.locationInWindow.x - dragged.from.x).rounded()), dy = Int((dragged.from.y - event.locationInWindow.y).rounded())
                hovered = nil
                if dx != 0 || dy != 0 { DevKitController.shared.movePicture(slot, by: dx, dy) }
                redraw()
            }
            return isSwallowing
        default: return false
        }
    }

    /// The last few points at the border belong to resizing the window.
    private func isResizeEdge(_ point: NSPoint, of window: NSWindow) -> Bool {
        window.styleMask.contains(.resizable) && !window.styleMask.contains(.fullScreen) && !NSRect(origin: .zero, size: window.frame.size).insetBy(dx: 3, dy: 3).contains(point)
    }

    /// Makes the window report the pointer everywhere, and also when it leaves.
    private func prepare(_ window: NSWindow) {
        window.acceptsMouseMovedEvents = true
        guard let view = window.contentView, !view.trackingAreas.contains(where: { $0.owner === self }) else { return }
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    private func hover(_ part: Found?) {
        if let part, let old = hovered, part.id == old.id, part.rect == old.rect, part.window === old.window { return }
        hovered = part
        redraw()
    }

    private func pick(_ part: Found?) {
        guard let part else { return }
        pinned = part.id
        pinnedIndex = part.index
        redraw()
        ToolsWindowController.shared.select(part: part.id)
    }

    /// Marks a part in the preview, if it can be seen; nil takes the mark away.
    func outline(_ id: PartID?) {
        if id != pinned { pinnedIndex = 0 }
        pinned = id
        redraw()
    }

    // MARK: finding parts

    private func parts(in window: NSWindow) -> [Found] {
        var found: [Found] = [], counts: [PartID: Int] = [:]
        func look(_ view: NSView) {
            guard !view.isHidden else { return }
            if let reporting = view as? PartReporting {
                for part in reporting.previewParts {
                    let rect = view.convert(part.rect.intersection(view.visibleRect), to: nil)
                    guard rect.width > 0, rect.height > 0 else { continue }
                    let index = counts[part.id, default: 0]
                    counts[part.id] = index + 1
                    found.append(Found(id: part.id, rect: rect, window: window, index: index))
                }
            }
            view.subviews.forEach(look)
        }
        if let view = window.contentView { look(view) }
        return found
    }

    private func part(at point: NSPoint, in window: NSWindow) -> Found? {
        parts(in: window).filter { $0.rect.contains(point) }.reversed().min { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
    }

    /// The preview and the menus open in it, front first.
    private var windows: [NSWindow] {
        guard let preview = DevKitController.shared.preview, let window = preview.window else { return [] }
        var list: [NSWindow] = []
        var menu = preview.menuStrip.openPanelForDebug
        while let open = menu { list.insert(open, at: 0); menu = open.child }
        return list + [window]
    }

    private func redraw() {
        if isOn, let window = DevKitController.shared.preview?.window { prepare(window) }
        var pin: Found?
        if let id = pinned {
            let all = windows.flatMap { parts(in: $0) }.filter { $0.id == id }
            pin = all.first { $0.index == pinnedIndex } ?? all.first
        }
        let shows = DevKitController.shared.project != nil
        let hover = shows ? hovered : nil
        pinnedOutline.show(shows ? pin.map { ($0.window, $0.rect, hover == nil ? label($0) : nil) } : nil)
        hoveredOutline.show(hover.map { ($0.window, $0.rect, label($0)) })
    }

    private func label(_ part: Found) -> String { "\(SkinCatalog.part(part.id).name) · \(Int(part.rect.width.rounded())) × \(Int(part.rect.height.rounded()))" }

    // MARK: checks

    /// How large a part is on screen now.
    func size(of id: PartID) -> NSSize? {
        let all = windows.flatMap { parts(in: $0) }.filter { $0.id == id }
        return (all.first { $0.index == pinnedIndex } ?? all.first)?.rect.size
    }

    /// What is marked, for the debug hook.
    var report: String {
        func text(_ part: Found?) -> String { part.map { p in "\(label(p)) at \(Int(p.rect.minX)), \(Int(p.window.frame.height - p.rect.maxY))" } ?? "none" }
        let pin = pinned.flatMap { id in windows.flatMap { parts(in: $0) }.first { $0.id == id && $0.index == pinnedIndex } }
        return "hovered: \(text(hovered)) pinned: \(pinned.map { SkinCatalog.part($0).name } ?? "none") \(text(pin))"
    }

    var outlineWindows: [NSWindow] { [pinnedOutline, hoveredOutline].filter(\.isVisible) }
}

/// A frame and a label over a part. It lies above its window and lets the mouse through.
private final class OutlinePanel: NSPanel {
    private final class Drawing: NSView {
        var part = NSRect.zero, room = NSRect.zero, label: String?, isPinned = false

        override func draw(_ dirtyRect: NSRect) {
            let color = NSColor.controlAccentColor
            NSColor.white.withAlphaComponent(0.85).setStroke()
            let outer = NSBezierPath(rect: part.insetBy(dx: 0.5, dy: 0.5))
            outer.lineWidth = 1
            outer.stroke()
            color.setStroke()
            let frame = NSBezierPath(rect: part.insetBy(dx: -1, dy: -1))
            frame.lineWidth = 2
            if !isPinned { color.withAlphaComponent(0.15).setFill(); part.fill() }
            frame.stroke()

            guard let label else { return }
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white]
            let size = (label as NSString).size(withAttributes: attributes), box = NSSize(width: ceil(size.width) + 12, height: 18)
            // Below the part, or above it, or inside when it fills the window.
            var y = part.minY - box.height - 3
            if y < room.minY { y = part.maxY + 3 }
            if y + box.height > room.maxY { y = part.minY + 4 }
            let x = max(room.minX, min(part.minX, room.maxX - box.width))
            color.setFill()
            NSBezierPath(roundedRect: NSRect(origin: NSPoint(x: x, y: y), size: box), xRadius: 4, yRadius: 4).fill()
            (label as NSString).draw(at: NSPoint(x: x + 6, y: y + (box.height - size.height) / 2), withAttributes: attributes)
        }
    }

    private let drawing = Drawing()

    init(isPinned: Bool) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        drawing.isPinned = isPinned
        contentView = drawing
    }

    override var canBecomeKey: Bool { false }

    /// `rect` is in the coordinates of `window`.
    func show(_ part: (window: NSWindow, rect: NSRect, label: String?)?) {
        guard let part, part.window.isVisible else {
            parent?.removeChildWindow(self)
            orderOut(nil)
            return
        }
        let margin: CGFloat = 220   // so that the label of a narrow menu is not cut off
        level = part.window.level
        setFrame(part.window.frame.insetBy(dx: -margin, dy: -margin), display: false)
        drawing.part = part.rect.offsetBy(dx: margin, dy: margin)
        drawing.room = NSRect(origin: NSPoint(x: margin, y: margin), size: part.window.frame.size)
        drawing.label = part.label
        drawing.needsDisplay = true
        if parent !== part.window {
            parent?.removeChildWindow(self)
            part.window.addChildWindow(self, ordered: .above)
        }
    }
}

private extension PartID {
    var isCaptionButton: Bool { self == .closeButton || self == .zoomButton || self == .minimizeButton }
}
#endif
