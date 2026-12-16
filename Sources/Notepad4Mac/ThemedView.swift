import AppKit
import NotepadCore

/// Base for custom-drawn views: top-left origin, themed background, redraws on theme changes.
class ThemedView: NSView {
    private let background: ((Theme) -> RGB)?
    var theme: Theme { AppearanceManager.shared.theme }
    override var isFlipped: Bool { true }

    init(background: ((Theme) -> RGB)? = nil) {
        self.background = background
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = true   // macOS 14+ no longer clips by default
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged), name: .themeDidChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc func themeChanged() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        guard let background else { return }
        background(theme).nsColor.setFill()
        bounds.fill()
    }
}

/// Hard-edged drawing, like Win32 GDI: no anti-aliasing, everything snapped to whole points, no rounding.
/// Shapes are built from 1 pt squares so diagonals stay stair-stepped ("edgy") instead of smoothed.
enum Crisp {
    /// Runs `body` with anti-aliasing off (text should be drawn outside of this).
    static func draw(_ body: () -> Void) {
        let ctx = NSGraphicsContext.current
        let old = ctx?.shouldAntialias ?? true
        ctx?.shouldAntialias = false
        body()
        ctx?.shouldAntialias = old
    }

    static func snapped(_ r: NSRect) -> NSRect {
        let x0 = r.minX.rounded(), y0 = r.minY.rounded()
        return NSRect(x: x0, y: y0, width: max(0, r.maxX.rounded() - x0), height: max(0, r.maxY.rounded() - y0))
    }

    static func fill(_ r: NSRect, _ color: NSColor) {
        color.setFill()
        draw { snapped(r).fill() }
    }

    /// 1 pt outline just inside `r`.
    static func outline(_ r: NSRect, _ color: NSColor) {
        let s = snapped(r)
        fill(NSRect(x: s.minX, y: s.minY, width: s.width, height: 1), color)
        fill(NSRect(x: s.minX, y: s.maxY - 1, width: s.width, height: 1), color)
        fill(NSRect(x: s.minX, y: s.minY, width: 1, height: s.height), color)
        fill(NSRect(x: s.maxX - 1, y: s.minY, width: 1, height: s.height), color)
    }

    /// Stair-stepped line from (x, y) moving `steps` points diagonally (dx, dy are +1 or -1).
    static func diagonal(x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat, steps: Int, _ color: NSColor) {
        color.setFill()
        draw {
            for i in 0...steps {
                NSRect(x: (x + dx * CGFloat(i)).rounded(), y: (y + dy * CGFloat(i)).rounded(), width: 1, height: 1).fill()
            }
        }
    }

    enum Direction { case up, down, left, right }

    /// Solid pixel triangle pointing `direction`, `depth` rows deep, centred on (cx, cy).
    static func triangle(cx: CGFloat, cy: CGFloat, direction: Direction, depth: Int, _ color: NSColor) {
        color.setFill()
        draw {
            let cx = cx.rounded(), cy = cy.rounded()
            for i in 0..<depth {
                let half = CGFloat(depth - 1 - i)          // widest row first, tip last
                let w = half * 2 + 1
                let off = CGFloat(i) - CGFloat(depth) / 2   // rows run from base to tip
                switch direction {
                case .up: NSRect(x: cx - half, y: (cy + CGFloat(depth - 1 - i) - CGFloat(depth) / 2 + 0.5).rounded(), width: w, height: 1).fill()
                case .down: NSRect(x: cx - half, y: (cy + off + 0.5).rounded(), width: w, height: 1).fill()
                case .left: NSRect(x: (cx + CGFloat(depth - 1 - i) - CGFloat(depth) / 2 + 0.5).rounded(), y: cy - half, width: 1, height: w).fill()
                case .right: NSRect(x: (cx + off + 0.5).rounded(), y: cy - half, width: 1, height: w).fill()
                }
            }
        }
    }
}
