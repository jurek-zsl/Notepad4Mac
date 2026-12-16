import AppKit
import NotepadCore

/// Windows-style status bar: right-aligned fields separated by thin lines.
final class StatusBarView: ThemedView {
    static let height: CGFloat = 22
    private var fields: [(text: String, width: CGFloat)] = []
    /// The file name, shown at the left. Only set under a skin, where the title bar carries no text.
    var documentName = "" { didSet { needsDisplay = true } }

    init() {
        super.init(background: { $0.statusBar })
        update(line: 1, column: 1, zoomPercent: 100, lineEnding: .lf, encoding: .utf8)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func update(line: Int, column: Int, zoomPercent: Int, lineEnding: LineEnding, encoding: TextEncoding) {
        fields = [
            ("Ln \(line), Col \(column)", 130),
            ("\(zoomPercent)%", 56),
            (lineEnding == .crlf ? "Windows (CRLF)" : "Unix (LF)", 118),
            (Self.name(of: encoding), 120),
        ]
        needsDisplay = true
    }

    private static func name(of e: TextEncoding) -> String {
        switch e {
        case .utf8: return "UTF-8"
        case .utf8BOM: return "UTF-8 with BOM"
        case .utf16LE: return "UTF-16 LE"
        case .utf16BE: return "UTF-16 BE"
        case .macRoman: return "Mac OS Roman"
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let tile = SkinStore.shared.art?.statusTile { Crisp.tile(tile, in: bounds, axis: .horizontal) }   // optional skin backdrop
        let t = theme
        t.border.nsColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: t.statusText.nsColor]
        var right = bounds.width
        for field in fields.reversed() {
            let left = right - field.width
            NSRect(x: left, y: 3, width: 1, height: bounds.height - 6).fill()
            let size = (field.text as NSString).size(withAttributes: attrs)
            (field.text as NSString).draw(at: NSPoint(x: left + 10, y: (bounds.height - size.height) / 2 + 0.5), withAttributes: attrs)
            right = left
        }
        if !documentName.isEmpty, right - 16 > 40 {
            let p = NSMutableParagraphStyle()
            p.lineBreakMode = .byTruncatingTail
            var named = attrs; named[.paragraphStyle] = p
            let size = (documentName as NSString).size(withAttributes: named)
            (documentName as NSString).draw(in: NSRect(x: 8, y: (bounds.height - size.height) / 2 + 0.5, width: right - 16, height: size.height), withAttributes: named)
        }
    }
}
