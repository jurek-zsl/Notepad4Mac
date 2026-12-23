#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// What the DevKit starts with: make a skin, open one, or go on with a recent one.
final class WelcomeWindow: NSWindowController {
    static let shared = WelcomeWindow()
    private let recent = NSStackView()
    private var paths: [String] = []

    var isVisible: Bool { isWindowLoaded && window?.isVisible == true }

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 380), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Notepad4Mac DevKit"
        window.isReleasedWhenClosed = false
        super.init(window: window)

        SystemLook.follow(window)

        let title = NSTextField(labelWithString: "Make a skin, theme or plugin")
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        let detail = NSTextField(wrappingLabelWithString: "A project is a folder. Edit a skin here, or let Claude or Codex make a skin, theme or plugin, and see every change at once.")
        detail.textColor = .secondaryLabelColor
        let new = NSButton(title: "New Skin…", target: DevKitController.shared, action: #selector(DevKitController.newSkin))
        new.keyEquivalent = "\r"
        let open = NSButton(title: "Open…", target: DevKitController.shared, action: #selector(DevKitController.openProject))
        let connect = NSButton(title: "Connect Claude or Codex…", target: DevKitController.shared, action: #selector(DevKitController.connectAssistant))
        [new, open, connect].forEach { $0.controlSize = .large }
        let buttons = NSStackView(views: [new, open, connect])
        recent.orientation = .vertical
        recent.alignment = .leading
        recent.spacing = 4

        let stack = NSStackView(views: [title, detail, buttons, recent])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(18, after: detail)
        stack.setCustomSpacing(22, after: buttons)
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: 420),
            detail.widthAnchor.constraint(equalToConstant: 372),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show() {
        fill()
        if let content = window?.contentView { window?.setContentSize(content.fittingSize) }
        window?.center()
        showWindow(nil)
    }

    private func fill() {
        paths = DevKitController.shared.recentProjects
        recent.arrangedSubviews.forEach { $0.removeFromSuperview() }
        recent.isHidden = paths.isEmpty
        let heading = NSTextField(labelWithString: "Recent")
        heading.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        recent.addArrangedSubview(heading)
        for (index, path) in paths.enumerated() {
            let name = NSMutableAttributedString(string: (path as NSString).lastPathComponent, attributes: [.foregroundColor: NSColor.labelColor])
            let parent = ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
            name.append(NSAttributedString(string: "  " + parent, attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]))
            let button = NSButton(title: "", target: self, action: #selector(openRecent(_:)))
            button.attributedTitle = name
            button.image = NSImage(named: NSImage.folderName)
            button.image?.size = NSSize(width: 16, height: 16)
            button.imagePosition = .imageLeading
            button.isBordered = false
            button.lineBreakMode = .byTruncatingMiddle
            button.toolTip = path
            button.tag = index
            recent.addArrangedSubview(button)
            button.widthAnchor.constraint(lessThanOrEqualToConstant: 372).isActive = true
        }
    }

    @objc private func openRecent(_ sender: NSButton) { DevKitController.shared.open(URL(fileURLWithPath: paths[sender.tag])) }
}

/// Asks for a new skin's name, author, start and place.
enum NewSkinDialog {
    struct Choice {
        let name: String
        let author: String
        /// The bundled skin to copy; nil for a blank one.
        let start: URL?
        let place: URL
    }

    private static let authorKey = "skinAuthor", placeKey = "projectPlace"

    /// The skins shipped with the app.
    static var bundledSkins: [URL] {
        let folder = Bundle.main.resourceURL?.appendingPathComponent("Skins", isDirectory: true)
        let files = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        return files.filter { SkinFormat.format(ofFileName: $0.lastPathComponent) == .npsz }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func run() -> Choice? {
        let skins = bundledSkins
        if let script = DevKitDialogs.script {   // name|author|start or empty|place
            guard let p = script.answer("new skin: Blank, \(skins.map { $0.deletingPathExtension().lastPathComponent }.joined(separator: ", "))")?.components(separatedBy: "|"), p.count == 4 else { return nil }
            return Choice(name: p[0], author: p[1], start: skins.first { $0.deletingPathExtension().lastPathComponent == p[2] }, place: URL(fileURLWithPath: p[3], isDirectory: true))
        }
        let form = Form(skins: skins)
        return form.run()
    }

    private final class Form: NSObject, NSTextFieldDelegate {
        private let alert = NSAlert()
        private let name = NSTextField(string: "My Skin"), author = NSTextField(string: UserDefaults.standard.string(forKey: authorKey) ?? "")
        private let start = NSPopUpButton(), place = NSPathControl(), message = NSTextField(wrappingLabelWithString: "")
        private let skins: [URL]

        init(skins: [URL]) {
            self.skins = skins
            super.init()
            start.addItem(withTitle: "Blank")
            start.menu?.addItem(.separator())
            skins.forEach { start.addItem(withTitle: $0.deletingPathExtension().lastPathComponent) }
            place.pathStyle = .popUp
            place.allowedTypes = ["public.folder"]
            let saved = UserDefaults.standard.string(forKey: placeKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
            place.url = saved.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            message.textColor = .secondaryLabelColor
            message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            name.delegate = self

            func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
            let grid = NSGridView(views: [[label("Name:"), name], [label("Author:"), author], [label("Start from:"), start], [label("Place:"), place], [NSGridCell.emptyContentView, message]])
            grid.column(at: 0).xPlacement = .trailing
            grid.rowAlignment = .firstBaseline
            grid.rowSpacing = 8
            [name, author, start, place, message].forEach { $0.widthAnchor.constraint(equalToConstant: 260).isActive = true }
            grid.frame = NSRect(origin: .zero, size: grid.fittingSize)
            grid.frame.size.height += 16   // a message can take two lines

            alert.messageText = "New Skin"
            alert.informativeText = "Its files go into a new folder with this name."
            alert.accessoryView = grid
            alert.addButton(withTitle: "Create")
            alert.addButton(withTitle: "Cancel")
            alert.window.initialFirstResponder = name
            check()
        }

        func controlTextDidChange(_ notification: Notification) { check() }

        private func check() {
            var problem = ""
            do { _ = try SkinPacker.fileName(for: name.stringValue) } catch { problem = DevKitDialogs.describe(error) }
            message.stringValue = problem
            alert.buttons[0].isEnabled = problem.isEmpty
        }

        func run() -> Choice? {
            guard alert.runModal() == .alertFirstButtonReturn, let url = place.url else { return nil }
            UserDefaults.standard.set(author.stringValue, forKey: authorKey)
            UserDefaults.standard.set(url.path, forKey: placeKey)
            let index = start.indexOfSelectedItem
            return Choice(name: name.stringValue.trimmingCharacters(in: .whitespaces), author: author.stringValue,
                          start: index >= 2 ? skins[index - 2] : nil, place: url)
        }
    }
}
#endif
