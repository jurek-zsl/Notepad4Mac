import AppKit

/// Plugins > Show Plugin Log: what plugins printed with console.log, and what went wrong.
final class PluginLogWindow: NSObject {
    static let shared = PluginLogWindow()
    private var window: NSWindow?
    private let textView = NSTextView()
    private var pending = false

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360), styleMask: [.titled, .closable, .resizable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "Plugin Log"
            w.isReleasedWhenClosed = false
            let scroll = NSScrollView(frame: w.contentView!.bounds)
            scroll.autoresizingMask = [.width, .height]
            scroll.hasVerticalScroller = true
            textView.isEditable = false
            textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            textView.autoresizingMask = [.width]
            scroll.documentView = textView
            w.contentView?.addSubview(scroll)
            w.center()
            window = w
            NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .pluginLogDidChange, object: nil)
        }
        refresh()
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func changed() {
        guard window?.isVisible == true, !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.pending = false; self?.refresh() }
    }

    private func refresh() {
        let text = PluginManager.shared.logText
        textView.string = text.isEmpty ? "Nothing logged yet." : text
        textView.scrollToEndOfDocument(nil)
    }
}
