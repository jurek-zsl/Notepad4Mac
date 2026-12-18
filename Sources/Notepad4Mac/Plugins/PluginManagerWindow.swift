import AppKit
import NotepadCore

/// Plugins > Manage Plugins…: turn plugins on and off, see what each asks for, edit its settings.
final class PluginManagerWindow: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let shared = PluginManagerWindow()

    private var window: NSWindow?
    private let table = NSTableView()
    private let details = NSTextView()
    private let settingsStack = NSStackView()
    private let uninstallButton = NSButton(title: "Uninstall…", target: nil, action: nil)
    private var settingFields: [NSControl: String] = [:]

    private var plugins: [InstalledPlugin] { PluginManager.shared.plugins }
    private var selected: InstalledPlugin? { table.selectedRow >= 0 && table.selectedRow < plugins.count ? plugins[table.selectedRow] : nil }

    func show(selecting id: String? = nil) {
        if window == nil { build() }
        reloadAll()
        if let id, let row = plugins.firstIndex(where: { $0.id == id }) { table.selectRowIndexes([row], byExtendingSelection: false) }
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 540), styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "Manage Plugins"
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 560, height: 420)
        let content = w.contentView!

        for (id, title, width) in [("on", "On", 40.0), ("name", "Plugin", 220.0), ("version", "Version", 70.0), ("status", "Status", 360.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 22
        let tableScroll = NSScrollView(frame: NSRect(x: 0, y: 300, width: 720, height: 240))
        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true
        tableScroll.autoresizingMask = [.width, .minYMargin]

        let detailScroll = NSScrollView(frame: NSRect(x: 12, y: 150, width: 696, height: 140))
        details.isEditable = false
        details.font = .systemFont(ofSize: 12)
        details.autoresizingMask = [.width]
        detailScroll.documentView = details
        detailScroll.hasVerticalScroller = true
        detailScroll.borderType = .bezelBorder
        detailScroll.autoresizingMask = [.width, .minYMargin]

        settingsStack.orientation = .vertical
        settingsStack.alignment = .leading
        settingsStack.spacing = 6
        let settingsScroll = NSScrollView(frame: NSRect(x: 12, y: 46, width: 696, height: 96))
        settingsScroll.documentView = settingsStack
        settingsScroll.hasVerticalScroller = true
        settingsScroll.drawsBackground = false
        settingsScroll.autoresizingMask = [.width, .minYMargin]

        let reload = NSButton(title: "Reload Plugins", target: self, action: #selector(reloadPlugins))
        let folder = NSButton(title: "Open Plugins Folder", target: self, action: #selector(openFolder))
        let log = NSButton(title: "Show Log", target: self, action: #selector(showLog))
        uninstallButton.target = self
        uninstallButton.action = #selector(uninstall)
        var x: CGFloat = 12
        for button in [reload, folder, log, uninstallButton] {
            button.sizeToFit()
            button.frame.origin = NSPoint(x: x, y: 10)
            x += button.frame.width + 8
            content.addSubview(button)
        }
        [tableScroll, detailScroll, settingsScroll].forEach(content.addSubview)
        w.center()
        window = w
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .pluginsDidChange, object: nil)
    }

    @objc private func changed() {
        guard window?.isVisible == true else { return }
        reloadAll()
    }

    private func reloadAll() {
        let row = table.selectedRow
        table.reloadData()
        if row >= 0, row < plugins.count { table.selectRowIndexes([row], byExtendingSelection: false) } else if !plugins.isEmpty, row < 0 { table.selectRowIndexes([0], byExtendingSelection: false) }
        refreshDetails()
    }

    // MARK: table

    func numberOfRows(in tableView: NSTableView) -> Int { plugins.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let plugin = plugins[row]
        let status = PluginManager.shared.status(of: plugin)
        switch tableColumn?.identifier.rawValue {
        case "on":
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggled(_:)))
            box.tag = row
            box.state = PluginManager.shared.isEnabled(plugin.id) ? .on : .off
            box.isEnabled = plugin.manifest != nil && !PluginManager.shared.safeMode
            return box
        case "name": return NSTextField(labelWithString: plugin.name)
        case "version": return NSTextField(labelWithString: plugin.manifest?.version ?? "")
        default:
            let label = NSTextField(labelWithString: PluginManager.shared.safeMode && plugin.manifest != nil ? "Off (safe mode)" : status.text)
            label.lineBreakMode = .byTruncatingTail
            if case .quarantined = status { label.textColor = .systemRed } else if case .invalid = status { label.textColor = .systemRed }
            return label
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) { refreshDetails() }

    @objc private func toggled(_ sender: NSButton) {
        guard sender.tag < plugins.count else { return }
        let id = plugins[sender.tag].id
        if !PluginManager.shared.setEnabled(id, sender.state == .on) { sender.state = sender.state == .on ? .off : .on }
        reloadAll()
    }

    // MARK: details and settings

    private func refreshDetails() {
        settingsStack.arrangedSubviews.forEach { settingsStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        settingFields = [:]
        guard let plugin = selected else { details.string = plugins.isEmpty ? "No plugins are installed. Use Plugins > Install Plugin…, or put a plugin folder in the plugins folder." : ""; uninstallButton.isEnabled = false; return }
        uninstallButton.isEnabled = true
        guard let m = plugin.manifest else { details.string = "\(plugin.folder.lastPathComponent)\n\nThis plugin cannot be used: \(plugin.error ?? "unknown problem")."; return }
        var lines = ["\(m.name)  \(m.version)", "\(m.id)" + (m.author.map { "  ·  by \($0)" } ?? ""), ""]
        if let d = m.description, !d.isEmpty { lines += [d, ""] }
        lines.append(m.permissions.isEmpty ? "Permissions: none" : "Permissions:")
        lines += m.permissions.map { "  •  " + $0.summary }
        if !m.hosts.isEmpty { lines.append("  Internet hosts: " + m.hosts.joined(separator: ", ")) }
        if case let .quarantined(reason) = PluginManager.shared.status(of: plugin) { lines += ["", "Switched off for this session: \(reason)", "Use Reload Plugins to try again."] }
        lines += ["", "Folder: " + plugin.folder.path]
        details.string = lines.joined(separator: "\n")

        for (key, spec) in m.contributes.settings.sorted(by: { $0.key < $1.key }) {
            let current = PluginSettings.get(m, key)
            let row: NSView
            if spec.type == "boolean" {
                let box = NSButton(checkboxWithTitle: spec.label, target: self, action: #selector(settingChanged(_:)))
                box.state = (current as? Bool) == true ? .on : .off
                settingFields[box] = key
                row = box
            } else {
                let field = NSTextField(string: current.map { "\($0)" } ?? "")
                field.frame.size.width = 220
                field.delegate = self
                settingFields[field] = key
                let label = NSTextField(labelWithString: spec.label + ":")
                let stack = NSStackView(views: [label, field])
                stack.spacing = 8
                row = stack
            }
            settingsStack.addArrangedSubview(row)
        }
        settingsStack.frame.size = settingsStack.fittingSize
    }

    @objc private func settingChanged(_ sender: NSButton) {
        guard let key = settingFields[sender], let m = selected?.manifest else { return }
        PluginSettings.set(m, key, sender.state == .on)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, let key = settingFields[field], let m = selected?.manifest, let spec = m.contributes.settings[key] else { return }
        if spec.type == "number" {
            if let n = Double(field.stringValue.trimmingCharacters(in: .whitespaces)) { PluginSettings.set(m, key, n) } else { field.stringValue = PluginSettings.get(m, key).map { "\($0)" } ?? "" }
        } else {
            PluginSettings.set(m, key, field.stringValue)
        }
    }

    // MARK: buttons

    @objc private func reloadPlugins() { PluginManager.shared.reload(); reloadAll() }
    @objc private func openFolder() { ActionRouter.shared.perform(.pluginOpenFolder, in: nil) }
    @objc private func showLog() { PluginLogWindow.shared.show() }

    @objc private func uninstall() {
        guard let plugin = selected else { return }
        let alert = NSAlert()
        alert.messageText = "Uninstall “\(plugin.name)”?"
        alert.informativeText = "Its folder is moved to the Trash."
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        PluginManager.shared.uninstall(plugin.id)
        reloadAll()
    }
}
