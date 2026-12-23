import AppKit
import NotepadCore
import UniformTypeIdentifiers

/// Opening, saving and the "save changes?" sheet for one window.
final class DocumentIO {
    private unowned let controller: NotepadWindowController

    init(controller: NotepadWindowController) { self.controller = controller }

    // MARK: open

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if runSheet(panel) == .OK { open(urls: panel.urls) }
    }

    /// Opens each file in this window if it is still an empty untitled document, otherwise in a new window (or as a new tab, when a
    /// plugin turned tabs on). A file that is already open just brings its window and tab forward.
    func open(urls: [URL]) {
        for url in urls {
            if let existing = (NSApp.delegate as? AppDelegate)?.controller(showing: url) {
                existing.showDocument(at: url)
                continue
            }
            do {
                if let large = try LargeEditor.open(url) {
                    if controller.tabsEnabled { controller.openAsTab(large); continue }
                    (controller.isPristine ? controller : ((NSApp.delegate as? AppDelegate)?.newWindow() ?? controller)).load(large)
                    continue
                }
                let decoded = TextCodec.decode(try Data(contentsOf: url))
                if controller.tabsEnabled {
                    controller.openAsTab(decoded, from: url)
                    controller.appendLogStampIfNeeded()
                    continue
                }
                let target = controller.isPristine ? controller : ((NSApp.delegate as? AppDelegate)?.newWindow() ?? controller)
                target.load(decoded, from: url)
                target.appendLogStampIfNeeded()
            } catch {
                showError("Cannot open \(url.lastPathComponent)", error.localizedDescription)
            }
        }
    }

    // MARK: save

    @discardableResult
    func save() -> Bool {
        let tab = controller.doc
        guard let url = tab.url else { return saveAs() }
        return write(tab, to: url)
    }

    @discardableResult
    func saveAs() -> Bool {
        let tab = controller.doc
        let panel = NSSavePanel()
        panel.nameFieldStringValue = tab.url?.lastPathComponent ?? "Untitled.txt"
        if let dir = tab.url?.deletingLastPathComponent() { panel.directoryURL = dir }
        panel.allowedContentTypes = [.plainText]
        panel.allowsOtherFileTypes = true
        panel.isExtensionHidden = false
        let formatPicker = FormatPicker(current: tab.format)
        if controller.editor.large == nil { panel.accessoryView = formatPicker.view }       // a large file is never converted
        guard runSheet(panel) == .OK, let url = panel.url else { return false }
        return write(tab, to: url, as: formatPicker.format)
    }

    func write(_ tab: TabItem, to url: URL, as format: TextFormat? = nil) -> Bool {
        if let large = controller.editor.large {
            guard large.save(to: url) else { return false }
            saved(tab, to: url, format: large.document.text.format.textFormat)
            return true
        }
        let wanted = format ?? tab.format
        let encoded = TextCodec.encode(controller.editor.text, format: wanted)
        if encoded.format.encoding != wanted.encoding {
            note("Saved as UTF-8", "The text has characters that \(wanted.encoding.displayName) cannot represent, so \(url.lastPathComponent) was saved as UTF-8 instead.")
        }
        do {
            try FileWriter.write(encoded.data, to: url)
        } catch {
            showError("Cannot save \(url.lastPathComponent)", error.localizedDescription)
            return false
        }
        controller.discardRecovery(for: tab.id)
        saved(tab, to: url, format: encoded.format)
        return true
    }

    private func saved(_ tab: TabItem, to url: URL, format: TextFormat) {
        controller.tabs.update(tab.id) { $0.url = url; $0.isDirty = false; $0.format = format }
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        controller.refreshTitle()
        controller.emitDocumentEvent("save")
    }

    // MARK: unsaved changes

    /// True when every document of the window may be closed: each is clean, or the user saved it or chose Don't Save.
    func confirmClose() -> Bool {
        for tab in controller.tabs.tabs where tab.isDirty { if !confirmClose(tab) { return false } }
        return true
    }

    /// The same for one document, which is brought to the front first so the user sees what the question is about.
    func confirmClose(_ tab: TabItem) -> Bool {
        guard tab.isDirty else { return true }
        #if DEVKIT
        if DevKitController.shared.isSample(tab, in: controller) { return true }
        #endif
        controller.selectTab(tab.id)
        let alert = NSAlert()
        alert.messageText = "Do you want to save changes to \(tab.title)?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch runSheet(alert) {
        case .alertFirstButtonReturn: return save()
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    // MARK: dialogs (app-modal, so close and quit flows can run one after another)

    private func runSheet(_ panel: NSSavePanel) -> NSApplication.ModalResponse { panel.runModal() }
    private func runSheet(_ alert: NSAlert) -> NSApplication.ModalResponse { alert.runModal() }

    private func showError(_ message: String, _ detail: String) { note(message, detail, style: .warning) }

    private func note(_ message: String, _ detail: String, style: NSAlert.Style = .informational) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = message
        alert.informativeText = detail
        _ = runSheet(alert)
    }
}

/// The "Encoding" and "Line endings" menus under the Save As file list, starting at the document's current format.
final class FormatPicker {
    let view = NSView()
    private let encoding = NSPopUpButton(frame: .zero, pullsDown: false)
    private let lineEnding = NSPopUpButton(frame: .zero, pullsDown: false)

    init(current: TextFormat) {
        encoding.addItems(withTitles: TextEncoding.allCases.map(\.displayName))
        lineEnding.addItems(withTitles: LineEnding.allCases.map(\.displayName))
        encoding.selectItem(at: TextEncoding.allCases.firstIndex(of: current.encoding) ?? 0)
        lineEnding.selectItem(at: LineEnding.allCases.firstIndex(of: current.lineEnding) ?? 0)

        let labels = [NSTextField(labelWithString: "Encoding:"), NSTextField(labelWithString: "Line endings:")]
        let rows = zip(labels, [encoding, lineEnding]).map { label, popup -> NSStackView in
            label.alignment = .right
            label.widthAnchor.constraint(equalToConstant: 90).isActive = true
            popup.widthAnchor.constraint(equalToConstant: 170).isActive = true
            let row = NSStackView(views: [label, popup])
            row.spacing = 8
            return row
        }
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 0, bottom: 12, right: 0)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
        view.frame = NSRect(x: 0, y: 0, width: 300, height: 84)
    }

    var format: TextFormat {
        TextFormat(encoding: TextEncoding.allCases[max(0, encoding.indexOfSelectedItem)],
                   lineEnding: LineEnding.allCases[max(0, lineEnding.indexOfSelectedItem)])
    }
}
