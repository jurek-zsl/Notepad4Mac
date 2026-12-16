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
