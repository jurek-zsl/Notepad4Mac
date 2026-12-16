import AppKit
import NotepadCore

final class NotepadWindowController: NSWindowController {
    let tabs = TabStore()
    let titleBar = TitleBarView()
    /// Placeholder for the in-window menu strip (Task 10 fills it).
    let menuStrip = ThemedView(background: { $0.menuStrip })
    private let content = ThemedView(background: { $0.page })
    /// Container below the menu strip for the editor and status bar.
    var contentArea: NSView { content }

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "Untitled"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].forEach {
            window.standardWindowButton($0)?.isHidden = true
        }
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.minSize = NSSize(width: 360, height: 200)

        let root = ThemedView(background: { $0.page })
        root.translatesAutoresizingMaskIntoConstraints = true   // the window sizes its content view
        window.contentView = root
        [titleBar, menuStrip, content].forEach(root.addSubview)
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: root.topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            menuStrip.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            menuStrip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            menuStrip.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            menuStrip.heightAnchor.constraint(equalToConstant: 20),
            content.topAnchor.constraint(equalTo: menuStrip.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        if !window.setFrameUsingName("Main") { window.center() }
        window.setFrameAutosaveName("Main")
        applyThemeToWindow()
        NotificationCenter.default.addObserver(forName: .themeDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.applyThemeToWindow()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func applyThemeToWindow() {
        window?.backgroundColor = AppearanceManager.shared.theme.titleBar.nsColor
    }
}
