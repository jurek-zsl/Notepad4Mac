import AppKit
import NotepadCore

// Flat, theme-aware controls for the Find / Replace dialog, drawn the same way as the rest of the window so they follow
// light, dark and every skin.

/// A label in the menu colours.
final class ThemedLabel: NSTextField {
    init(_ text: String) {
        super.init(frame: .zero)
        stringValue = text
        isEditable = false
        isBordered = false
        drawsBackground = false
        isSelectable = false
        lineBreakMode = .byClipping
        maximumNumberOfLines = 1
        cell?.wraps = false
        cell?.isScrollable = false
        translatesAutoresizingMaskIntoConstraints = false
        NotificationCenter.default.addObserver(self, selector: #selector(restyle), name: .themeDidChange, object: nil)
        restyle()
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func restyle() {
        textColor = AppearanceManager.shared.theme.menuText.nsColor
        font = SkinFont.interface()
    }

    override func draw(_ dirtyRect: NSRect) { SkinFont.render { super.draw(dirtyRect) } }
}

/// A push button: flat box, hover and pressed fills, and a heavier outline for the default button.
final class FlatButton: ThemedView {
    var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var onClick: (() -> Void)?
    let isDefault: Bool
    private var isHovered = false
    private var isPressed = false
    private static var font: NSFont { SkinFont.interface() }

    init(title: String, isDefault: Bool = false) {
        self.title = title
        self.isDefault = isDefault
        super.init(background: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: max(80, ceil((title as NSString).size(withAttributes: [.font: Self.font]).width) + 24), height: 24)
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside { onClick?() }
    }

    override func themeChanged() { invalidateIntrinsicContentSize(); super.themeChanged() }

    override func draw(_ dirtyRect: NSRect) { SkinFont.render { drawContents() } }

    private func drawContents() {
        let t = theme
        let base = t.menuStrip.mixed(with: t.menuText, 0.07)
        Crisp.fill(bounds, (isPressed ? t.border : isHovered ? t.hover : base).nsColor)
        Crisp.outline(bounds, (isDefault ? t.selection : t.border).nsColor)
        if isDefault { Crisp.outline(bounds.insetBy(dx: 1, dy: 1), t.selection.nsColor) }
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: t.menuText.nsColor]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded()), withAttributes: attrs)
    }
}

/// A check box or radio button with its label.
final class FlatToggle: ThemedView {
    var isOn = false { didSet { needsDisplay = true } }
    var onChange: ((Bool) -> Void)?
    private let title: String
    private let isRadio: Bool
    private static var font: NSFont { SkinFont.interface() }
    private static let box: CGFloat = 13

    init(title: String, isRadio: Bool = false) {
        self.title = title
        self.isRadio = isRadio
        super.init(background: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.box + 8 + ceil((title as NSString).size(withAttributes: [.font: Self.font]).width), height: 20)
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        if isRadio && isOn { return }
        isOn.toggle()
        onChange?(isOn)
    }

    override func themeChanged() { invalidateIntrinsicContentSize(); super.themeChanged() }

    override func draw(_ dirtyRect: NSRect) { SkinFont.render { drawContents() } }

    private func drawContents() {
        let t = theme
        let top = ((bounds.height - Self.box) / 2).rounded(.down)
        let r = NSRect(x: 0, y: top, width: Self.box, height: Self.box)
        if isRadio {
            drawDisc(in: r, theme: t)
        } else {
            Crisp.fill(r, t.page.nsColor)
            Crisp.outline(r, t.menuText.nsColor)
            if isOn {   // the same check mark the menus use, scaled up one step
                let c = t.menuText.nsColor
                Crisp.diagonal(x: r.minX + 3, y: r.minY + 5, dx: 1, dy: 1, steps: 2, c)
                Crisp.diagonal(x: r.minX + 5, y: r.minY + 7, dx: 1, dy: -1, steps: 4, c)
                Crisp.diagonal(x: r.minX + 3, y: r.minY + 6, dx: 1, dy: 1, steps: 2, c)
                Crisp.diagonal(x: r.minX + 5, y: r.minY + 8, dx: 1, dy: -1, steps: 4, c)
            }
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: t.menuText.nsColor]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: Self.box + 8, y: ((bounds.height - size.height) / 2).rounded()), withAttributes: attrs)
    }

    /// A round radio button built from whole-pixel squares, so it stays hard-edged.
    private func drawDisc(in r: NSRect, theme t: Theme) {
        let n = Int(Self.box), mid = Double(n - 1) / 2
        Crisp.draw {
            for y in 0..<n {
                for x in 0..<n {
                    let d = ((Double(x) - mid) * (Double(x) - mid) + (Double(y) - mid) * (Double(y) - mid)).squareRoot()
                    let color: NSColor?
                    if d > mid + 0.6 { color = nil }
                    else if d > mid - 0.6 { color = t.menuText.nsColor }
                    else if isOn && d < mid - 2.4 { color = t.menuText.nsColor }
                    else { color = t.page.nsColor }
                    guard let color else { continue }
                    color.setFill()
                    NSRect(x: r.minX + CGFloat(x), y: r.minY + CGFloat(y), width: 1, height: 1).fill()
                }
            }
        }
    }
}

/// An editable single-line field: page colours, a 1 pt box, a caret and selection in the skin's colours.
final class FlatField: ThemedView, NSTextFieldDelegate {
    private let field = FlatTextField()
    var onReturn: (() -> Void)?
    var stringValue: String { get { field.stringValue } set { field.stringValue = newValue } }
    var textField: NSTextField { field }

    init() {
        super.init(background: { $0.page })
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 22),
        ])
        restyle()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func themeChanged() { restyle(); super.themeChanged() }
    private func restyle() {
        field.textColor = theme.pageText.nsColor
        field.font = SkinFont.interface()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let focused = window?.firstResponder === field.currentEditor()
        Crisp.outline(bounds, (focused ? theme.selection : theme.border).nsColor)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) { onReturn?(); return true }
        return false
    }

    func controlTextDidBeginEditing(_ obj: Notification) { needsDisplay = true }
    func controlTextDidEndEditing(_ obj: Notification) { needsDisplay = true }
}

private final class FlatTextField: NSTextField {
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        let t = AppearanceManager.shared.theme
        if let editor = currentEditor() as? NSTextView {
            editor.insertionPointColor = t.caret.nsColor
            editor.selectedTextAttributes = [.backgroundColor: t.selection.nsColor, .foregroundColor: NSColor.white]
            editor.textColor = t.pageText.nsColor
        }
        (superview as? FlatField)?.needsDisplay = true
        return ok
    }
}

/// The dialog's own title bar: the title and a close button, or the skin's title row when a skin has one.
final class DialogTitleBar: ThemedView {
    var title = "" { didSet { needsDisplay = true } }
    private let closeButton = CaptionButton(kind: .close)
    private var heightConstraint: NSLayoutConstraint!
    private var buttonTop: NSLayoutConstraint!
    private var buttonTrail: NSLayoutConstraint!
    private var isSkinned: Bool { SkinStore.shared.art?.titleActive != nil }

    init(onClose: @escaping () -> Void) {
        super.init(background: { $0.titleBar })
        heightConstraint = heightAnchor.constraint(equalToConstant: TitleBarView.defaultHeight)
        addSubview(closeButton)
        buttonTop = closeButton.topAnchor.constraint(equalTo: topAnchor)
        buttonTrail = closeButton.trailingAnchor.constraint(equalTo: trailingAnchor)
        NSLayoutConstraint.activate([heightConstraint, buttonTop, buttonTrail])
        closeButton.onClick = onClose
        applyMetrics()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func applyMetrics() {
        let height = isSkinned ? TitleBarView.skinnedHeight : TitleBarView.defaultHeight
        heightConstraint.constant = height
        closeButton.applyMetrics()
        buttonTop.constant = ((height - closeButton.preferredSize.height) / 2).rounded(.down)
        buttonTrail.constant = isSkinned ? -4 : 0
    }

    override func themeChanged() { applyMetrics(); super.themeChanged() }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }

    override func draw(_ dirtyRect: NSRect) { SkinFont.render { drawContents(dirtyRect) } }

    private func drawContents(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let row = SkinStore.shared.art?.titleActive {
            Crisp.sprite(row.left, at: .zero)
            Crisp.tile(row.tile, in: NSRect(x: row.left.size.width, y: 0, width: bounds.width - row.left.size.width, height: TitleBarView.skinnedHeight), axis: .horizontal)
            return
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: SkinFont.interface(), .foregroundColor: theme.menuText.nsColor]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: 12, y: ((bounds.height - size.height) / 2).rounded()), withAttributes: attrs)
    }
}

/// A 1 pt frame drawn over everything, ignoring the mouse.
final class FrameOverlay: ThemedView {
    init() { super.init(background: nil) }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) { Crisp.outline(bounds, theme.border.nsColor) }
}

/// A horizontal slider: a flat track, filled up to a square handle. `value` is 0...1.
final class FlatSlider: ThemedView {
    var value: Double = 1 { didSet { value = min(max(value, 0), 1); needsDisplay = true } }
    var onChange: ((Double) -> Void)?
    private static let handle = NSSize(width: 10, height: 20)

    init() {
        super.init(background: nil)
        heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { track(event) }
    override func mouseDragged(with event: NSEvent) { track(event) }

    private func track(_ event: NSEvent) {
        let span = bounds.width - Self.handle.width
        guard span > 0 else { return }
        let x = convert(event.locationInWindow, from: nil).x - Self.handle.width / 2
        value = Double(x / span)
        onChange?(value)
    }

    override func draw(_ dirtyRect: NSRect) {
        let t = theme
        let span = bounds.width - Self.handle.width
        let track = NSRect(x: 0, y: ((bounds.height - 6) / 2).rounded(.down), width: bounds.width, height: 6)
        Crisp.fill(track, t.page.nsColor)
        Crisp.outline(track, t.border.nsColor)
        let x = (CGFloat(value) * span).rounded()
        Crisp.fill(NSRect(x: 1, y: track.minY + 1, width: x + Self.handle.width / 2, height: track.height - 2), t.selection.nsColor)
        let h = NSRect(x: x, y: ((bounds.height - Self.handle.height) / 2).rounded(.down), width: Self.handle.width, height: Self.handle.height)
        Crisp.fill(h, t.menuStrip.mixed(with: t.menuText, 0.12).nsColor)
        Crisp.outline(h, t.menuText.nsColor)
    }
}
