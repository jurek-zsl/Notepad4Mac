import AppKit

/// Runs something that may take a while on another thread while the caller waits, as saving and replacing need. Most of it is over before
/// anyone notices; after a moment a small panel with a progress bar and Cancel comes up, and nothing else in the app can be used meanwhile.
///
/// The main queue is never used to report back: menu actions run inside it, so a block sent there would wait for this to return.
enum ModalProgress {
    private final class Job<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var _result: Result<T, Error>?
        private var _progress = 0.0
        private var _cancelled = false
        let done = DispatchSemaphore(value: 0)
        var result: Result<T, Error>? { get { lock.withLock { _result } } set { lock.withLock { _result = newValue } } }
        var progress: Double { get { lock.withLock { _progress } } set { lock.withLock { _progress = newValue } } }
        var isCancelled: Bool { get { lock.withLock { _cancelled } } set { lock.withLock { _cancelled = newValue } } }
    }

    /// Throws what `work` throws; `CancellationError` when the user pressed Cancel (and `work` honours it).
    static func run<T>(_ title: String, _ work: @escaping @Sendable (_ isCancelled: @escaping @Sendable () -> Bool, _ progress: @escaping @Sendable (Double) -> Void) throws -> T) throws -> T {
        let job = Job<T>()
        DispatchQueue.global(qos: .userInitiated).async {
            job.result = Result { try work({ job.isCancelled }, { job.progress = $0 }) }
            job.done.signal()
        }
        if job.done.wait(timeout: .now() + 0.25) == .success { return try job.result!.get() }

        let panel = ProgressPanel(title: title) { job.isCancelled = true }
        let session = NSApp.beginModalSession(for: panel)
        while job.result == nil {
            panel.progress = job.progress
            NSApp.runModalSession(session)
            RunLoop.main.run(mode: .modalPanel, before: Date(timeIntervalSinceNow: 0.03))
        }
        NSApp.endModalSession(session)
        panel.orderOut(nil)
        return try job.result!.get()
    }
}

private final class ProgressPanel: NSPanel {
    private let bar = NSProgressIndicator()
    private let onCancel: () -> Void
    var progress = 0.0 {
        didSet {
            guard progress > 0 else { return }
            if bar.isIndeterminate { bar.isIndeterminate = false }
            bar.doubleValue = progress
        }
    }

    init(title: String, onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
        super.init(contentRect: NSRect(x: 0, y: 0, width: 340, height: 104), styleMask: [.titled], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        animationBehavior = .none
        let label = NSTextField(labelWithString: title)
        bar.minValue = 0
        bar.maxValue = 1
        bar.isIndeterminate = true
        bar.startAnimation(nil)
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelPressed))
        cancel.keyEquivalent = "\u{1B}"
        let stack = NSStackView(views: [label, bar, cancel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 18, bottom: 14, right: 18)
        contentView = stack
        bar.widthAnchor.constraint(equalToConstant: 304).isActive = true
        center()
    }

    @objc private func cancelPressed(_ sender: NSButton) {
        sender.isEnabled = false
        onCancel()
    }
}
