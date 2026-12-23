#if DEVKIT
import AppKit
import DevKitCore

/// DevKit > Connect Claude or Codex…: one row for each app that can work in the DevKit.
final class ConnectWindow: NSWindowController, NSWindowDelegate {
    static let shared = ConnectWindow()

    private let connections: AssistantConnections = {
        // DEVKIT_HOME keeps a check away from the person's own settings.
        let home = ProcessInfo.processInfo.environment["DEVKIT_HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.homeDirectoryForCurrentUser
        return AssistantConnections(home: home, program: Bundle.main.executablePath ?? "", programFolders: AssistantConnections.usualFolders(home: home))
    }()
    private let placeProblem = AssistantConnections.problem(withPlace: Bundle.main.bundlePath)
    private var rows: [AssistantApp: Row] = [:]
    private let message = NSTextField(wrappingLabelWithString: "")
    private var isWorking = false
    /// Said once, until something else is done.
    private var result: (text: String, isError: Bool)?

    private final class Row {
        let state = NSTextField(labelWithString: ""), button = NSButton(title: "Connect", target: nil, action: nil), copy = NSButton(title: "Copy Command", target: nil, action: nil)
    }

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 360), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Connect Claude or Codex"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        SystemLook.follow(window)

        let detail = NSTextField(wrappingLabelWithString: "Claude and Codex can make skins, themes and plugins here: they read the guide, write the files, look at the result in the DevKit and pack it. "
            + "What they read here, pictures of the preview too, goes to their service like the rest of your conversation. You decide whether a plugin runs, and they cannot install anything in your everyday Notepad4Mac.")
        let grid = NSGridView()
        grid.rowSpacing = 12
        grid.columnSpacing = 12
        for (index, app) in AssistantApp.allCases.enumerated() {
            let row = Row(), name = NSTextField(labelWithString: app.name)
            name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            row.state.textColor = .secondaryLabelColor
            for button in [row.button, row.copy] { button.target = self; button.tag = index }
            row.button.action = #selector(toggle(_:))
            row.copy.action = #selector(copyCommand(_:))
            row.button.setAccessibilityLabel("Connect \(app.name)")
            row.copy.setAccessibilityLabel("Copy the command for \(app.name)")
            row.button.widthAnchor.constraint(greaterThanOrEqualToConstant: 104).isActive = true
            grid.addRow(with: [name, row.state, connections.command(for: app) == nil ? NSGridCell.emptyContentView : row.copy, row.button])
            rows[app] = row
        }
        grid.addRow(with: [NSTextField(labelWithString: "Another app"), secondary("With MCP support"), NSGridCell.emptyContentView, NSButton(title: "Copy Settings", target: self, action: #selector(copySettings))])
        grid.rowAlignment = .firstBaseline
        grid.column(at: 1).width = 150
        for column in 2...3 { grid.column(at: column).xPlacement = .fill }

        let stack = NSStackView(views: [detail, grid, message])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 20
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = window.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor), stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor), stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            detail.widthAnchor.constraint(equalToConstant: 520), message.widthAnchor.constraint(equalTo: detail.widthAnchor), grid.widthAnchor.constraint(equalTo: detail.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func secondary(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        return label
    }

    func show() {
        result = nil
        refresh()
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
    }

    /// The person may have changed something in another app meanwhile.
    func windowDidBecomeKey(_ notification: Notification) { if !isWorking { refresh() } }

    private func refresh() {
        for (app, row) in rows {
            let state = connections.state(of: app)
            switch state {
            case .notInstalled: row.state.stringValue = "Not found on this Mac"
            case .notConnected: row.state.stringValue = "Not connected"
            case .connected: row.state.stringValue = "Connected"
            case .connectedToAnotherCopy: row.state.stringValue = "Uses another copy"
            }
            row.button.title = state == .connected ? "Disconnect" : state == .connectedToAnotherCopy ? "Reconnect" : "Connect"
            row.button.isEnabled = !isWorking && state != .notInstalled && (placeProblem == nil || state == .connected)
            row.copy.isEnabled = placeProblem == nil
        }
        message.stringValue = result?.text ?? placeProblem ?? "Once connected, start a new conversation and ask, for example: “Make a Notepad4Mac theme with the colours of a rainy evening.”"
        message.textColor = result?.isError == true || (result == nil && placeProblem != nil) ? .systemRed : .secondaryLabelColor
        window.map { window in window.contentView?.layoutSubtreeIfNeeded(); window.setContentSize(window.contentView!.fittingSize) }
    }

    @objc private func toggle(_ sender: NSButton) { change(AssistantApp.allCases[sender.tag]) }

    func change(_ app: AssistantApp) {
        guard !isWorking else { return }
        let connections = connections, disconnects = connections.state(of: app) == .connected
        isWorking = true
        result = (disconnects ? "Disconnecting \(app.name)…" : "Connecting \(app.name)…", false)
        refresh()
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            do { if disconnects { try connections.disconnect(app) } else { try connections.connect(app) } } catch { failure = (error as? ToolError)?.message ?? error.localizedDescription }
            DispatchQueue.main.async { [self] in
                isWorking = false
                if let failure { result = (failure, true) } else if !disconnects, connections.state(of: app) != .connected {
                    result = ("\(app.name) did not keep the connection. Copy the command and run it in Terminal to see why.", true)
                } else if disconnects { result = ("\(app.name) is disconnected.", false) } else {
                    result = ("\(app.name) is connected. " + (app == .claudeDesktop ? "Quit Claude and open it again" : "Start a new conversation in it")
                        + ", then ask, for example: “Make a Notepad4Mac theme with the colours of a rainy evening.”", false)
                }
                refresh()
            }
        }
    }

    private func copy(_ text: String, _ said: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        result = (said, false)
        refresh()
    }

    @objc private func copyCommand(_ sender: NSButton) {
        if let command = connections.command(for: AssistantApp.allCases[sender.tag]) { copy(command, "Copied. Paste it into Terminal and press Return.") }
    }

    @objc private func copySettings() { copy(connections.settingsText, "Copied. Paste it into the MCP settings of the other app.") }

    var report: String { AssistantApp.allCases.map { "\($0.name): \(rows[$0]!.state.stringValue) [\(rows[$0]!.button.title)\(rows[$0]!.button.isEnabled ? "" : ", off")]" }.joined(separator: "; ") + " | " + message.stringValue }
}
#endif
