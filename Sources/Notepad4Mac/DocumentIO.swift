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

    /// Opens each file in this window if it is still an empty untitled document, otherwise in a new window.
    /// A file that is already open just brings its window forward.
    func open(urls: [URL]) {
        for url in urls {
            if let existing = (NSApp.delegate as? AppDelegate)?.controller(showing: url) {
                existing.window?.makeKeyAndOrderFront(nil)
                continue
            }
            do {
                let decoded = TextCodec.decode(try Data(contentsOf: url))
                let target = controller.isPristine ? controller : ((NSApp.delegate as? AppDelegate)?.newWindow() ?? controller)
                target.load(decoded, from: url)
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
        guard runSheet(panel) == .OK, let url = panel.url else { return false }
        return write(tab, to: url)
    }

    private func write(_ tab: TabItem, to url: URL) -> Bool {
        let encoded = TextCodec.encode(controller.editor.text, format: tab.format)
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: url.path), !fm.isWritableFile(atPath: url.path) {
                throw CocoaError(.fileWriteNoPermission)
            }
            try encoded.data.write(to: url, options: .atomic)
        } catch {
            showError("Cannot save \(url.lastPathComponent)", error.localizedDescription)
            return false
        }
        controller.tabs.update(tab.id) { $0.url = url; $0.isDirty = false; $0.format = encoded.format }
        controller.refreshTitle()
        return true
    }

    // MARK: unsaved changes

    /// True when the document may be closed: it is clean, or the user saved it or chose Don't Save.
    func confirmClose() -> Bool {
        let tab = controller.doc
        guard tab.isDirty else { return true }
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

    private func showError(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        _ = runSheet(alert)
    }
}
