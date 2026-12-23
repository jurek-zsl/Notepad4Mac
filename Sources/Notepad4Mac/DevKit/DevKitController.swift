#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// The DevKit's own part of the app: the open project, its live preview, and the actions of the DevKit menu.
final class DevKitController: NSObject, NSMenuItemValidation {
    static let shared = DevKitController()
    /// The project was opened, closed or changed, or its problems were worked out again.
    static let didChange = Notification.Name("Notepad4Mac.devKitDidChange")

    private(set) var project: SkinProject?
    private(set) var problems: [Problem] = []
    /// What became of each picture in the preview window.
    private(set) var art: [ArtCorner: ArtResult] = [:]
    private(set) weak var preview: NotepadWindowController?

    private let recovery = ProjectRecovery(store: RecoveryStore(directory: AppPaths.support.appendingPathComponent("ProjectRecovery", isDirectory: true)))
    private static let recentKey = "recentProjects"
    private var updateTimer: Timer?
    private var checkIsScheduled = false
    private var isBusy = false   // a question is open, or files are being read: do not look at the folder now

    func start() {
        preview = (NSApp.delegate as? AppDelegate)?.firstController
        showSampleText()
        let center = NotificationCenter.default
        // Whether a picture fits depends on the size of the text area.
        center.addObserver(forName: NSView.frameDidChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let view = note.object as? NSView, view.window != nil, view.window === self.preview?.window,
                  view is NSClipView || view is ArtTextView else { return }
            self.scheduleCheck()
        }
        center.addObserver(forName: .themeDidChange, object: nil, queue: .main) { [weak self] _ in self?.scheduleCheck() }
        every(0.6) { [weak self] in self?.lookForOutsideChanges() }
        every(2) { [weak self] in if let self, self.project != nil { self.recovery.update(self.project) } }

        DevKitHooks.install()
        if let path = ProcessInfo.processInfo.environment["DEVKIT_OPEN"] {
            open(URL(fileURLWithPath: path))
        } else if !offerUnsavedProjects() {
            WelcomeWindow.shared.show()
        }
    }

    private func every(_ seconds: TimeInterval, _ action: @escaping () -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { _ in action() }
        RunLoop.main.add(timer, forMode: .common)
    }

    // MARK: preview

    private static let sampleText = """
        The quick brown fox jumps over the lazy dog.
        Pack my box with five dozen liquor jugs.

        Select some text to see the selection colour.
        Open a menu, or make the window smaller.
        Links look like this: https://example.com

        1234567890  !?&@#%  ()[]{}
        This text is only a sample.
        It is never saved.
        """

    private func showSampleText() {
        guard let preview, preview.isPristine else { return }
        preview.editor.load(Self.sampleText)
    }

    /// The sample text, which nobody needs to save.
    func isSample(_ tab: TabItem, in controller: NotepadWindowController) -> Bool { controller === preview && tab.url == nil }

    @objc func showPreview() {
        if preview == nil {
            preview = (NSApp.delegate as? AppDelegate)?.newWindow()
            showSampleText()
            scheduleCheck()
        }
        preview?.window?.makeKeyAndOrderFront(nil)
    }

    /// Call after any change to the project. The preview follows 0.3 seconds after the last one.
    func projectChanged() {
        updateTimer?.invalidate()
        let timer = Timer(timeInterval: 0.3, repeats: false) { [weak self] _ in self?.updatePreview() }
        RunLoop.main.add(timer, forMode: .common)
        updateTimer = timer
    }

    func updatePreview() {
        updateTimer?.invalidate()
        updateTimer = nil
        guard let project else { return }
        // A project that cannot be read leaves the last good skin on screen; the problems say why.
        if let package = try? SkinPackage(files: project.files) { SkinStore.shared.showProject(package) }
        check()
    }

    private func scheduleCheck() {
        guard project != nil, !checkIsScheduled else { return }
        checkIsScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.checkIsScheduled = false
            self?.check()
        }
    }

    private func check() {
        guard let project else { return }
        art = [:]
        if let text = preview?.currentEditor?.textView as? ArtTextView, let pictures = SkinStore.shared.art?.pictures {
            art = ArtLayout.place(pictures, visible: text.artAreas.visible, document: text.artAreas.document)
        }
        let context = SkinCheckContext(base: AppearanceManager.shared.themeWithoutSkin, art: art) { SkinFont.installed($0, size: 11) != nil }
        problems = SkinChecks.check(files: project.files, oversized: project.oversized, unused: project.unused, skipped: project.skipped, context: context)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: opening and closing

    var recentProjects: [String] {
        (UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []).filter { FileManager.default.fileExists(atPath: $0) }
    }

    @objc func newSkin() {
        guard let choice = NewSkinDialog.run() else { return }
        do {
            let folder = choice.place.appendingPathComponent(choice.name, isDirectory: true)
            _ = try SkinPacker.fileName(for: choice.name)
            var files = SkinTemplates.blank(name: choice.name, author: choice.author)
            if let start = choice.start { files = SkinTemplates.renamed(try SkinPacker.unpack(Data(contentsOf: start)), name: choice.name, author: choice.author) }
            try SkinTemplates.create(files, in: folder)
            open(folder)
        } catch { DevKitDialogs.show(error, "The skin could not be created.") }
    }

    @objc func openProject() {
        if let url = DevKitDialogs.open("Choose a skin's folder, or a packed skin (.npsz).", types: [SkinFormat.npsz.fileExtension]) { open(url) }
    }

    /// Opens a project folder, or unpacks a packed skin into a new folder and opens that.
    func open(_ url: URL) {
        guard confirmClose() else { return }
        do {
            var folder = url
            if SkinFormat.format(ofFileName: url.lastPathComponent) == .npsz, !url.hasDirectoryPath, !isFolder(url) {
                let files = try SkinPacker.unpack(Data(contentsOf: url))
                let name = url.deletingPathExtension().lastPathComponent
                guard let place = DevKitDialogs.save("Choose a new folder for the skin's files.", name: name, in: url.deletingLastPathComponent(), button: "Unpack") else { return }
                try SkinTemplates.create(files, in: place)
                folder = place
            }
            show(try SkinProject(folder: folder.standardizedFileURL))
        } catch { DevKitDialogs.show(error, "“\(url.lastPathComponent)” could not be opened.") }
    }

    private func isFolder(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeDirectory }

    private func show(_ project: SkinProject) {
        endProject()
        self.project = project
        remember(project.folder)
        WelcomeWindow.shared.close()
        updatePreview()
        ToolsWindowController.shared.show()
    }

    private func remember(_ folder: URL) {
        UserDefaults.standard.set(RecentProjects.adding(folder.path, to: recentProjects), forKey: Self.recentKey)
    }

    private func endProject() {
        guard project != nil else { return }
        recovery.update(nil)
        updateTimer?.invalidate()
        updateTimer = nil
        project = nil
        Inspect.shared.isOn = false
        problems = []
        art = [:]
        SkinStore.shared.endProject()
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func closeProject() {
        endProject()
        WelcomeWindow.shared.show()
    }

    /// True when the project may be closed: nothing is unsaved, or the user saved it or chose Don't Save.
    func confirmClose() -> Bool {
        guard let project, !project.unsaved.isEmpty else { return true }
        let files = project.unsaved.sorted().joined(separator: ", ")
        switch DevKitDialogs.ask("Do you want to save the changes to “\(project.name)”?", "Not saved yet: \(files)", ["Save", "Don't Save", "Cancel"]) {
        case 0: return save()
        case 1: return true
        default: return false
        }
    }

    /// The app is about to quit and every question was answered.
    func willQuit() { if project != nil { recovery.update(nil) } }

    /// Text left by a crash: asks, and reopens the project with it. Returns whether a project was opened.
    private func offerUnsavedProjects() -> Bool {
        for left in recovery.left() {
            // A folder that is not there now, for example on a disk that is not connected, is asked about another time.
            guard let project = try? SkinProject(folder: left.folder) else { continue }
            let files = left.texts.keys.sorted().joined(separator: ", ")
            if DevKitDialogs.ask("“\(project.name)” has changes that were not saved.", "The DevKit stopped before these files were saved: \(files)", ["Reopen", "Discard Changes"]) == 0 {
                recovery.restore(left, into: project)
                show(project)
                return true
            }
            recovery.forget(left)
        }
        return false
    }

    // MARK: saving

    /// Saves these files, or all. A file that another program changed is asked about first.
    @discardableResult
    func save(_ names: [String]? = nil) -> Bool {
        guard let project else { return true }
        for name in names ?? project.unsaved.sorted() {
            do { try saveFile(name, of: project) } catch SkinProject.SaveError.folderMissing {
                return askAboutMissingFolder()
            } catch {
                DevKitDialogs.show(error, "“\(name)” could not be saved.")
                return false
            }
        }
        recovery.update(project)
        projectChanged()
        return true
    }

    private func saveFile(_ name: String, of project: SkinProject) throws {
        do { try project.save(name) } catch SkinProject.SaveError.changedOutside {
            settleConflict(name, in: project)
            try project.save(name)
        }
    }

    // MARK: packing and installing

    /// The skin as one file, after saving what is not saved. Nil if the user cancelled or something is wrong, which has been said.
    private func packed(for purpose: String) -> PackedSkin? {
        guard let project else { return nil }
        if !project.unsaved.isEmpty {
            let files = project.unsaved.sorted().joined(separator: ", ")
            guard DevKitDialogs.ask("Save the changes before \(purpose)?", "Not saved yet: \(files)", ["Save", "Cancel"]) == 0, save() else { return nil }
        }
        do {
            return try SkinPacker.pack(files: project.files, oversized: project.oversized, unused: project.unused, skipped: project.skipped)
        } catch {
            DevKitDialogs.show(error, "The skin cannot be packed.")
            return nil
        }
    }

    private func leftOutText(_ skin: PackedSkin) -> String {
        guard !skin.leftOut.isEmpty else { return "" }
        let more = skin.leftOut.count - 10
        return "Left out, because a skin does not use them: " + skin.leftOut.prefix(10).joined(separator: ", ") + (more > 0 ? " and \(more) more." : ".")
    }

    @objc func pack() {
        guard let project, let skin = packed(for: "packing") else { return }
        let proposed = "\(project.name).\(SkinFormat.npsz.fileExtension)"
        guard var url = DevKitDialogs.save("Everyone who opens this file in Notepad4Mac gets the skin.", name: proposed, in: project.folder.deletingLastPathComponent(), button: "Pack") else { return }
        do {
            if url.pathExtension.lowercased() != SkinFormat.npsz.fileExtension { url.appendPathExtension(SkinFormat.npsz.fileExtension) }
            _ = try SkinPacker.fileName(for: url.deletingPathExtension().lastPathComponent)
            try skin.data.write(to: url, options: .atomic)
            if DevKitDialogs.ask("“\(url.lastPathComponent)” is ready.", leftOutText(skin), ["Show in Finder", "Done"]) == 0 { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        } catch { DevKitDialogs.show(error, "The package could not be saved.") }
    }

    @objc func install() {
        guard let project, let skin = packed(for: "installing") else { return }
        let folder = AppPaths.everydaySupport.appendingPathComponent("Skins", isDirectory: true)
        do {
            do { _ = try SkinInstaller.install(skin, name: project.name, into: folder, replace: false) } catch CocoaError.fileWriteFileExists {
                guard DevKitDialogs.ask("Replace the skin “\(project.name)” in Notepad4Mac?", "A skin with this name is already installed.", ["Replace", "Cancel"]) == 0 else { return }
                _ = try SkinInstaller.install(skin, name: project.name, into: folder, replace: true)
            }
            DevKitDialogs.ask("“\(project.name)” is installed.", ["Choose it in Notepad4Mac under View > Skins.", leftOutText(skin)].filter { !$0.isEmpty }.joined(separator: "\n\n"))
        } catch { DevKitDialogs.show(error, "The skin could not be installed.") }
    }

    // MARK: changes made by other programs

    private func lookForOutsideChanges() {
        // A question of any window, or a panel, is open: look again later.
        guard let project, !isBusy, NSApp.modalWindow == nil else { return }
        isBusy = true
        defer { isBusy = false }
        let changes = project.refresh()
        guard !changes.isEmpty else { return }
        for change in changes {
            switch change {
            case .reloaded, .removed: break
            case .conflict(let name): settleConflict(name, in: project)
            case .folderMissing: askAboutMissingFolder(); return
            }
        }
        projectChanged()
    }

    private func settleConflict(_ name: String, in project: SkinProject) {
        let answer = DevKitDialogs.ask("\(name) was changed by another program.", "It also has changes here that are not saved.", ["Keep My Version", "Use the Other Version"])
        project.resolve(name, keepMine: answer == 0)
    }

    /// Returns true if the project was written to another folder.
    @discardableResult
    private func askAboutMissingFolder() -> Bool {
        guard let project else { return false }
        guard DevKitDialogs.ask("The project folder was moved or deleted.", "Your work is still open here.", ["Save As…", "Close Project"]) == 0 else {
            closeProject()
            return false
        }
        guard let place = DevKitDialogs.save("Choose a new folder for the project.", name: project.name, in: project.folder.deletingLastPathComponent()) else { return false }
        do {
            try project.move(to: place)
            remember(project.folder)
            recovery.update(project)
            updatePreview()
            return true
        } catch {
            DevKitDialogs.show(error, "The project could not be saved.")
            return false
        }
    }

    /// Reads the folder again now and shows what is in it.
    @objc func reload() {
        lookForOutsideChanges()
        lookForOutsideChanges()   // a change counts once two looks see the same
        updatePreview()
    }

    // MARK: menu

    /// Actions of the app's own menus that mean the project here. Returns false for all others.
    func handles(_ action: AppAction) -> Bool {
        // A DevKit window in front gets the actions that would otherwise go to the preview behind it.
        if let front = NSApp.keyWindow, front === ToolsWindowController.shared.window || front === WelcomeWindow.shared.window {
            switch action {
            case .save: save()
            case .closeWindow: front.performClose(nil)
            default: return false
            }
            return true
        }
        guard let project, action == .save, let active = ActionRouter.shared.activeController, isSample(active.doc, in: active) else { return false }
        if !project.unsaved.isEmpty { save() }
        return true
    }

    func makeMenu() -> NSMenuItem {
        let menu = NSMenu(title: "DevKit")
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            if !key.isEmpty { item.keyEquivalentModifierMask = [.command, .option] }
        }
        add("New Skin…", #selector(newSkin))
        add("Open…", #selector(openProject))
        menu.addItem(.separator())
        add("Show Tools", #selector(showTools))
        add("Show Preview", #selector(showPreview))
        menu.addItem(.separator())
        add("Inspect", #selector(toggleInspect), "i")
        add("Reload", #selector(reload), "r")
        menu.addItem(.separator())
        add("Pack…", #selector(pack), "p")
        add("Install in Notepad4Mac…", #selector(install))
        let item = NSMenuItem(title: "DevKit", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @objc func toggleInspect() {
        Inspect.shared.isOn.toggle()
        if Inspect.shared.isOn { showPreview() }
    }

    @objc private func showTools() { ToolsWindowController.shared.show() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleInspect):
            item.state = Inspect.shared.isOn ? .on : .off
            return project != nil
        case #selector(reload), #selector(showTools): return project != nil
        case #selector(pack), #selector(install): return project != nil && !problems.contains { $0.severity == .error }
        default: return true
        }
    }
}
#endif
