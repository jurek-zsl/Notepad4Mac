import AppKit
import NotepadCore

/// The custom title bar row: icon, "<document> - Notepad4Mac", and the caption buttons. With a skin that has a title row
/// it becomes 20 pt of skin artwork (corners, tiled top, caption sprites) with the title on a plate so it stays readable.
final class TitleBarView: ThemedView {
    static let defaultHeight: CGFloat = 32
    static let skinnedHeight: CGFloat = 20
    static let appName = "Notepad4Mac"
    private static let nameFont = NSFont.systemFont(ofSize: 12)
    private static let skinnedFont = NSFont.systemFont(ofSize: 11)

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
    private var barHeight: CGFloat { isSkinned ? Self.skinnedHeight : Self.defaultHeight }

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
        for (i, b) in buttons.enumerated() {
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

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.skinnedFont, .foregroundColor: theme.menuText.nsColor, .paragraphStyle: paragraph]
        let title = "\(isEdited ? "*" : "")\(documentName) - \(Self.appName)"
        let textSize = (title as NSString).size(withAttributes: attrs)
        // Plate in the menu colours keeps the text readable over busy artwork; it stops short of the caption buttons.
        let plateWidth = min(ceil(textSize.width) + 8, max(0, bounds.width - 29 - 50))
        let plate = NSRect(x: 29, y: 3, width: plateWidth, height: 14)
        Crisp.fill(plate, theme.titleBar.nsColor)
        (title as NSString).draw(in: NSRect(x: plate.minX + 4, y: plate.minY + (plate.height - textSize.height) / 2,
                                            width: max(0, plateWidth - 8), height: textSize.height), withAttributes: attrs)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let row = skinRow { drawSkinned(row); return }
        drawIcon(in: NSRect(x: 10, y: 8, width: 16, height: 16))
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.nameFont, .foregroundColor: theme.menuText.nsColor]
        let title = "\(isEdited ? "*" : "")\(documentName) - \(Self.appName)"
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: 34, y: (Self.defaultHeight - size.height) / 2), withAttributes: attrs)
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
