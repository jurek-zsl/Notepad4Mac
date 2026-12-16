import AppKit

/// View > Window Opacity…: a small panel with a slider that changes every window's opacity as you drag.
final class OpacityPanel: NSPanel {
    static let shared = OpacityPanel()

    private let slider = FlatSlider()
    private let readout = ThemedLabel("")
    private lazy var titleBar = DialogTitleBar { [weak self] in self?.orderOut(nil) }

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 130), styleMask: [.borderless], backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        hasShadow = true
        animationBehavior = .none
        build()
        applyThemeColors()
        NotificationCenter.default.addObserver(self, selector: #selector(applyThemeColors), name: .themeDidChange, object: nil)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    @objc private func applyThemeColors() { backgroundColor = AppearanceManager.shared.theme.menuStrip.nsColor }

    private func build() {
        titleBar.title = "Window Opacity"
        slider.onChange = { [weak self] v in self?.sliderMoved(v) }
        let reset = FlatButton(title: "Reset")
        reset.onClick = { [weak self] in self?.setOpacity(1) }
        let done = FlatButton(title: "Close", isDefault: true)
        done.onClick = { [weak self] in self?.orderOut(nil) }
        let buttons = NSStackView(views: [reset, done])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let body = NSStackView(views: [readout, slider, buttons])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 12
        body.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 18, right: 14)
        slider.widthAnchor.constraint(equalToConstant: 272).isActive = true

        let root = ThemedView(background: { $0.menuStrip })
        root.translatesAutoresizingMaskIntoConstraints = true
        let frame = FrameOverlay()
        [titleBar, body, frame].forEach { v in v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 300),
            titleBar.topAnchor.constraint(equalTo: root.topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            frame.topAnchor.constraint(equalTo: root.topAnchor),
            frame.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            frame.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            frame.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        contentView = root
    }

    func present() {
        refresh()
        contentView?.needsLayout = true
        contentView?.layoutSubtreeIfNeeded()
        setContentSize(contentView?.fittingSize ?? frame.size)
        if !isVisible { center() }
        makeKeyAndOrderFront(nil)
    }

    private func sliderMoved(_ v: Double) {
        let span = AppSettings.opacityRange.upperBound - AppSettings.opacityRange.lowerBound
        setOpacity(AppSettings.opacityRange.lowerBound + v * span)
    }

    private func setOpacity(_ opacity: Double) {
        AppSettings.windowOpacity = (opacity * 100).rounded() / 100
        refresh()
    }

    private func refresh() {
        let span = AppSettings.opacityRange.upperBound - AppSettings.opacityRange.lowerBound
        slider.value = (AppSettings.windowOpacity - AppSettings.opacityRange.lowerBound) / span
        readout.stringValue = "Opacity: \(Int((AppSettings.windowOpacity * 100).rounded()))%"
    }
}
