#if DEVKIT
import AppKit
import UniformTypeIdentifiers

/// The DevKit's questions and file panels, in one place so that a check can answer them (see `DevKitHooks`).
enum DevKitDialogs {
    /// Set by the debug hook: answers waiting to be given, and what was asked.
    static var script: DevKitScript?

    /// Shows an alert and returns the index of the chosen button. `esc` is what Esc does, the last button if not given: it must never be one
    /// that loses work.
    @discardableResult
    static func ask(_ message: String, _ detail: String = "", _ buttons: [String] = ["OK"], esc: Int? = nil) -> Int {
        let esc = esc ?? buttons.count - 1
        if let script { return script.answer("\(message) \(detail) [\(buttons.joined(separator: " | "))]").flatMap { answer in buttons.firstIndex(of: answer) } ?? esc }
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        buttons.forEach { alert.addButton(withTitle: $0) }
        if esc > 0 { alert.buttons[esc].keyEquivalent = "\u{1B}" }
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    static func show(_ error: Error, _ message: String) { ask(message, describe(error)) }

    /// A folder, or also a file of one of these types.
    static func open(_ message: String, types: [String] = [], button: String = "Open", files: Bool = false) -> URL? {
        if let script { return script.answer("open: \(message)").map { URL(fileURLWithPath: $0) } }
        let panel = NSOpenPanel()
        panel.message = message
        panel.prompt = button
        panel.canChooseDirectories = !files
        panel.canChooseFiles = !types.isEmpty
        panel.canCreateDirectories = true
        panel.allowedContentTypes = types.compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func save(_ message: String, name: String, in folder: URL?, button: String = "Save") -> URL? {
        if let script { return script.answer("save: \(message) \(name)").map { URL(fileURLWithPath: $0) } }
        let panel = NSSavePanel()
        panel.message = message
        panel.prompt = button
        panel.nameFieldStringValue = name
        panel.directoryURL = folder
        panel.isExtensionHidden = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
#endif
