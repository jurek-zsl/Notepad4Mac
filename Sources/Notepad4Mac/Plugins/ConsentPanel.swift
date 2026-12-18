import AppKit
import NotepadCore

/// The dialog shown before a plugin is switched on for the first time (or again after it asks for more).
enum ConsentPanel {
    static func ask(for manifest: PluginManifest) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Turn on “\(manifest.name)”?"
        var lines: [String] = []
        lines.append("\(manifest.id) · version \(manifest.version)" + (manifest.author.map { " · by \($0)" } ?? ""))
        if let description = manifest.description, !description.isEmpty { lines.append(description) }
        lines.append("")
        if manifest.permissions.isEmpty {
            lines.append("It asks for no special permissions.")
        } else {
            lines.append("It asks to:")
            lines += manifest.permissionSummaries.map { "•  " + $0 }
            if manifest.permissions.contains(.network) {
                lines.append(manifest.hosts.isEmpty ? "    (no internet hosts are listed, so it cannot connect anywhere)" : "    Hosts: " + manifest.hosts.joined(separator: ", "))
            }
        }
        lines.append("")
        lines.append(manifest.main == nil ? "It only changes how Notepad4Mac looks and what its menus contain."
                                          : "A plugin is a program that runs on your Mac. Only turn on plugins you trust.")
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: "Turn On")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}
