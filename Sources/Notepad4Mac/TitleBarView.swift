import AppKit
import NotepadCore

/// The custom title bar row: icon, "<document> - Notepad4Mac", and the caption buttons. With a skin that has a title row
/// it becomes 20 pt of skin artwork (corners, tiled top, caption sprites) with the title on a plate so it stays readable.
final class TitleBarView: ThemedView {
    static let defaultHeight: CGFloat = 32
    static let skinnedHeight: CGFloat = 20
    static let appName = "Notepad4Mac"
    private static var nameFont: NSFont { SkinFont.interface() }

    var documentName = "Untitled" { didSet { needsDisplay = true } }
    var isEdited = false { didSet { needsDisplay = true } }
    private let minimizeButton = CaptionButton(kind: .minimize)
    private let zoomButton = CaptionButton(kind: .zoom)
    private let closeButton = CaptionButton(kind: .close)
    private var heightConstraint: NSLayoutConstraint!
    private var buttonTops: [NSLayoutConstraint] = []
    private var buttonTrails: [NSLayoutConstraint] = []
    private var keyObservers: [NSObjectProtocol] = []

    private var buttons: [CaptionButton] { [closeButton, zoomButton, minimizeButton] }   // right to left
    private var isSkinned: Bool { SkinStore.shared.art?.titleActive != nil }
    /// A plugin can hide the row, or replace it with the real window controls (then this view is only a spacer under them).
    var mode: TitleBarMode = .default { didSet { if mode != oldValue { applyMetrics(); needsDisplay = true } } }
    /// Height of the real title bar in `.native` mode (set by the window controller).
    var nativeHeight: CGFloat = 28 { didSet { if mode == .native { applyMetrics() } } }
    private var barHeight: CGFloat {
        switch mode {
        case .hidden: return 0
        case .native: return nativeHeight
        case .default:
            if isSkinned { return Self.skinnedHeight }
            return CGFloat(AppearanceManager.shared.extras.titleBarHeight ?? Int(Self.defaultHeight))
        }
    }

    init() {
        super.init(background: { $0.titleBar })
        heightConstraint = heightAnchor.constraint(equalToConstant: Self.defaultHeight)
        heightConstraint.isActive = true

        var previous: CaptionButton?
        for b in buttons {
            addSubview(b)
            let top = b.topAnchor.constraint(equalTo: topAnchor)
            let trail = previous.map { b.trailingAnchor.constraint(equalTo: $0.leadingAnchor) } ?? b.trailingAnchor.constraint(equalTo: trailingAnchor)
            NSLayoutConstraint.activate([top, trail])
            buttonTops.append(top)
            buttonTrails.append(trail)
            previous = b
        }
        minimizeButton.onClick = { [weak self] in self?.window?.miniaturize(nil) }
        zoomButton.onClick = { [weak self] in self?.window?.zoom(nil) }
        closeButton.onClick = { [weak self] in self?.window?.performClose(nil) }
        applyMetrics()
    }

    /// Bar height and caption button sizes/positions for the current look (default or skinned).
    private func applyMetrics() {
        heightConstraint.constant = barHeight
        isHidden = mode == .hidden
        for (i, b) in buttons.enumerated() {
            b.isHidden = mode != .default
            b.applyMetrics()
            buttonTops[i].constant = ((barHeight - b.preferredSize.height) / 2).rounded(.down)
            buttonTrails[i].constant = isSkinned ? (i == 0 ? -4 : -3) : 0
        }
    }

    override func themeChanged() {
        applyMetrics()
        super.themeChanged()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        keyObservers = []
        guard let window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            keyObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                self?.needsDisplay = true
            })
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
    }

    private var skinRow: TitleRow? {
        guard let art = SkinStore.shared.art, let active = art.titleActive else { return nil }
        return (window?.isKeyWindow ?? true) ? active : (art.titleInactive ?? active)
    }

    private func drawSkinned(_ row: TitleRow) {
        // The right corner art has the skin's own caption glyphs painted in, which would double up with the caption
        // sprites we draw, so the tile runs to the right edge instead of using that corner.
        let left = row.left.size.width
        Crisp.sprite(row.left, at: .zero)
        Crisp.tile(row.tile, in: NSRect(x: left, y: 0, width: bounds.width - left, height: Self.skinnedHeight), axis: .horizontal)
        // No title text here: it would cover the artwork. The file name is in the status bar (or the menu strip).
    }

    override func draw(_ dirtyRect: NSRect) {
        SkinFont.render { drawContents(dirtyRect) }
    }

    private func drawContents(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if mode != .default { return }
        if let row = skinRow { drawSkinned(row); return }
        drawIcon(in: NSRect(x: 10, y: ((barHeight - 16) / 2).rounded(.down), width: 16, height: 16))
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.nameFont, .foregroundColor: theme.menuText.nsColor]
        (title as NSString).draw(at: titleRect.origin, withAttributes: attrs)
    }

    private var title: String { "\(isEdited ? "*" : "")\(documentName) - \(Self.appName)" }
    private var titleRect: NSRect {
        let size = (title as NSString).size(withAttributes: [.font: Self.nameFont])
        return NSRect(origin: NSPoint(x: 34, y: (barHeight - size.height) / 2), size: size)
    }

    /// Original small notepad drawing (paper, blue header band, ruled lines), square and pixel-snapped.
    private func drawIcon(in r: NSRect) {
        let r = Crisp.snapped(r)
        Crisp.fill(r.insetBy(dx: 1, dy: 0), NSColor(srgbRed: 0.93, green: 0.96, blue: 1, alpha: 1))
        Crisp.outline(r.insetBy(dx: 1, dy: 0), NSColor(srgbRed: 0.29, green: 0.45, blue: 0.65, alpha: 1))
        Crisp.fill(NSRect(x: r.minX + 2, y: r.minY + 1, width: r.width - 4, height: 4), NSColor(srgbRed: 0.25, green: 0.53, blue: 0.80, alpha: 1))
        for i in 0..<3 {
            Crisp.fill(NSRect(x: r.minX + 4, y: r.minY + 7 + CGFloat(i) * 3, width: r.width - 8, height: 1),
                       NSColor(srgbRed: 0.45, green: 0.58, blue: 0.75, alpha: 1))
        }
    }
}

#if DEVKIT
extension TitleBarView: PartReporting {
    var previewParts: [PreviewPart] {
        guard mode == .default else { return [] }
        return [PreviewPart(id: .titleBar, rect: bounds)] + (isSkinned ? [] : [PreviewPart(id: .titleText, rect: titleRect)])
    }
}
#endif
