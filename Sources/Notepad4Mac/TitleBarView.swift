import AppKit
import NotepadCore

/// The custom title bar row: icon, "Notepad4Mac", a host for the tab strip, and the caption buttons.
final class TitleBarView: ThemedView {
    static let height: CGFloat = 32
    private static let name = "Notepad4Mac"
    private static let nameFont = NSFont.systemFont(ofSize: 12)

    /// Empty region between the app name and the caption buttons.
    let tabStripHost = ThemedView()
    private let minimizeButton = CaptionButton(kind: .minimize)
    private let zoomButton = CaptionButton(kind: .zoom)
    private let closeButton = CaptionButton(kind: .close)

    init() {
        super.init(background: { $0.titleBar })
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true

        for b in [minimizeButton, zoomButton, closeButton] { addSubview(b) }
        addSubview(tabStripHost)
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: topAnchor),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            zoomButton.topAnchor.constraint(equalTo: topAnchor),
            zoomButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor),
            minimizeButton.topAnchor.constraint(equalTo: topAnchor),
            minimizeButton.trailingAnchor.constraint(equalTo: zoomButton.leadingAnchor),
            tabStripHost.topAnchor.constraint(equalTo: topAnchor),
            tabStripHost.bottomAnchor.constraint(equalTo: bottomAnchor),
            tabStripHost.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.nameEnd + 12),
            tabStripHost.trailingAnchor.constraint(equalTo: minimizeButton.leadingAnchor),
        ])
        minimizeButton.onClick = { [weak self] in self?.window?.miniaturize(nil) }
        zoomButton.onClick = { [weak self] in self?.window?.zoom(nil) }
        closeButton.onClick = { [weak self] in self?.window?.performClose(nil) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static var nameEnd: CGFloat {
        34 + (name as NSString).size(withAttributes: [.font: nameFont]).width
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawIcon(in: NSRect(x: 10, y: 8, width: 16, height: 16))
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.nameFont, .foregroundColor: theme.menuText.nsColor]
        let size = (Self.name as NSString).size(withAttributes: attrs)
        (Self.name as NSString).draw(at: NSPoint(x: 34, y: (Self.height - size.height) / 2), withAttributes: attrs)
    }

    /// Original small notepad drawing (paper, blue header band, ruled lines).
    private func drawIcon(in r: NSRect) {
        let paper = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 0.5), xRadius: 1, yRadius: 1)
        NSColor(srgbRed: 0.93, green: 0.96, blue: 1, alpha: 1).setFill(); paper.fill()
        NSColor(srgbRed: 0.29, green: 0.45, blue: 0.65, alpha: 1).setStroke(); paper.lineWidth = 1; paper.stroke()
        NSColor(srgbRed: 0.25, green: 0.53, blue: 0.80, alpha: 1).setFill()
        NSRect(x: r.minX + 2, y: r.minY + 1, width: r.width - 4, height: 3.5).fill()
        NSColor(srgbRed: 0.45, green: 0.58, blue: 0.75, alpha: 1).setFill()
        for i in 0..<3 {
            NSRect(x: r.minX + 4, y: r.minY + 7 + CGFloat(i) * 3, width: r.width - 8, height: 1).fill()
        }
    }
}
