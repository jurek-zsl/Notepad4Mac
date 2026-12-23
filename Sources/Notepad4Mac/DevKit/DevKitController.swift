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
    private(set) var texts: ProjectTexts?
    private(set) var problems: [Problem] = []
    /// What became of each picture in the preview window.
    private(set) var art: [ArtCorner: ArtResult] = [:]
    private(set) weak var preview: NotepadWindowController?
    private var sampleTab: TabItem.ID?

    private let recovery = ProjectRecovery(store: RecoveryStore(directory: AppPaths.support.appendingPathComponent("ProjectRecovery", isDirectory: true)))
    private static let recentKey = "recentProjects"
    private var updateTimer: Timer?
    /// Files that only the inspector changed since they were last saved. They are saved without asking.
    private var savesItself: Set<String> = []
    private var saveTimer: Timer?
    private var checkIsScheduled = false
    private var isBusy = false   // a question is open, or files are being read: do not look at the folder now

    func start() {
        // Text of another window that came back after a crash must not end up in the preview, which is never saved.
        let app = NSApp.delegate as? AppDelegate
        preview = app?.firstController.flatMap { $0.isPristine ? $0 : nil } ?? app?.newWindow()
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
        PreviewPort.listen()
        if let path = ProcessInfo.processInfo.environment["DEVKIT_OPEN"] {
            open(URL(fileURLWithPath: path))
        } else if !offerUnsavedProjects(), !Self.startsQuietly {
            WelcomeWindow.shared.show()
        }
    }

    /// An assistant started the app to show something, so it must not come between the person and what they do.
    static let startsQuietly = CommandLine.arguments.contains("--quiet")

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
        sampleTab = preview.doc.id
    }

    /// The sample text, which nobody needs to save.
    func isSample(_ tab: TabItem, in controller: NotepadWindowController) -> Bool { controller === preview && tab.id == sampleTab && tab.url == nil }

    /// Puts this text into the preview. False if a document of the person is there.
    func showText(_ text: String) -> Bool {
        guard let preview, preview.isPristine || isSample(preview.doc, in: preview) else { return false }
        let decoded = TextCodec.decode(Data(text.utf8)), old = preview.editor.text.utf16.count
        preview.editor.load(decoded.text)
        preview.tabs.update(preview.doc.id) { $0.format = decoded.format }
        preview.refreshStatusBar()
        sampleTab = preview.doc.id
        preview.editor.onEdit?(0, old, decoded.text.utf16.count)   // loading is no edit, but plugins have to hear of it
        return true
    }

    @objc func showPreview() {
        if preview == nil {
            preview = (NSApp.delegate as? AppDelegate)?.newWindow()
            showSampleText()
            scheduleCheck()
        }
        preview?.window?.makeKeyAndOrderFront(nil)
    }

    /// Call after any change to the project. The preview follows 0.3 seconds after the last one, or at once for a value of the inspector.
    func projectChanged(byInspector: Bool = false) {
        if byInspector, updateTimer != nil { return }   // a colour that is being dragged is shown as it goes, not when it stops
        updateTimer?.invalidate()
        let timer = Timer(timeInterval: byInspector ? 0.05 : 0.3, repeats: false) { [weak self] _ in self?.updatePreview() }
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

    // MARK: values

    /// Where every colour of the skin comes from, as the files are now.
    var explained: ExplainedTheme? {
        guard let texts = project?.texts else { return nil }
        return SkinPalette.explain(pledit: texts[.pledit].map(SkinIni.init(text:)), notepad: texts[.notepad].map(SkinIni.init(text:)), fallback: AppearanceManager.shared.themeWithoutSkin)
    }

    /// The value a key has in the project; nil if it is missing or empty.
    func value(of key: SkinKeyRef) -> String? {
        guard let value = project?.texts[key.file].flatMap({ SkinIni(text: $0).value(key.name) }), !value.isEmpty else { return nil }
        return value
    }

    func setColor(_ color: ThemeColor, to value: RGB) {
        guard let project else { return }
        texts?.change(step: "\(color)") {
            guard let explained else { return [] }
            let edits = SkinValueEditor.edits(setting: color, to: value, texts: project.texts, explained: explained)
            return edits.flatMap { file, list in list.map { (project.fileName(for: file), $0) } }
        }
    }

    func setValue(_ key: SkinKeyRef, to value: String) { setValues(step: key.name, [(key, value)]) }

    /// Changes several values as one step. Those that are the same already are left alone.
    private func setValues(step: String, _ values: [(key: SkinKeyRef, value: String)]) {
        guard let project else { return }
        texts?.change(step: step) {
            var current = project.texts, edits: [(name: String, edit: TextEdit)] = []
            for (key, value) in values where self.value(of: key) ?? "" != value {
                let edit = SkinValueEditor.set(key.name, to: value, in: current[key.file] ?? "")
                current[key.file] = SkinValueEditor.apply([edit], to: current[key.file] ?? "")
                edits.append((project.fileName(for: key.file), edit))
            }
            return edits
        }
    }

    /// Moves a picture of the preview by this many points.
    func movePicture(_ slot: ArtCorner, by dx: Int, _ dy: Int) {
        guard let picture = SkinStore.shared.art?.pictures[slot], let text = preview?.currentEditor?.textView as? ArtTextView else { return }
        let area = picture.placement.scrolls ? text.artAreas.document : text.artAreas.visible
        let new = picture.offsets(movedBy: dx, dy, in: area.size), keys = SkinCatalog.pictureKeys(for: slot)
        // A picture that is not moved in one direction gets no key for it, unless it has one.
        setValues(step: "move \(slot)", [(keys[1], new.x), (keys[2], new.y)].filter { $1 != 0 || value(of: $0) != nil }.map { ($0, String($1)) })
    }

    func addPicture(to slot: ArtCorner) {
        guard let project, let url = DevKitDialogs.open("Choose a picture for this place. It is copied into the project.", types: ["png", "bmp"], button: "Add", files: true) else { return }
        do {
            let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0, limit = SkinPackage.maxArtDimension
            guard size <= ZipLimits().maxEntryBytes else { throw PictureError(errorDescription: "The file is too large. The limit is \(ZipLimits().maxEntryBytes / 1024 / 1024) MB.") }
            let data = try Data(contentsOf: url)
            guard let pixels = ImageInfo.size(of: data) else { throw PictureError(errorDescription: "It is not a readable PNG or BMP picture.") }
            guard pixels.width <= limit, pixels.height <= limit else { throw PictureError(errorDescription: "It is \(pixels.width) × \(pixels.height). The limit is \(limit) × \(limit).") }
            try project.addFile(data, named: "\(slot.rawValue).\(data.starts(with: [0x42, 0x4D]) ? "bmp" : "png")")
            updatePreview()
        } catch { DevKitDialogs.show(error, "“\(url.lastPathComponent)” could not be added.") }
    }

    private struct PictureError: LocalizedError { let errorDescription: String? }

    private func textChanged(_ name: String, byInspector: Bool) {
        guard let project, let text = texts?.view(for: name).string else { return }
        let wasSaved = !project.unsaved.contains(name)
        project.setText(text, of: name)
        if !byInspector { savesItself.remove(name) } else if wasSaved { savesItself.insert(name) }
        if savesItself.contains(name) {
            saveTimer?.invalidate()
            let timer = Timer(timeInterval: 0.3, repeats: false) { [weak self] _ in self?.saveInspected() }
            RunLoop.main.add(timer, forMode: .common)
            saveTimer = timer
        }
        projectChanged(byInspector: byInspector)
    }

    /// Saves what only the inspector changed.
    private func saveInspected() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard let project, !savesItself.isEmpty else { return }
        let names = savesItself.intersection(project.unsaved).sorted()
        savesItself = []
        if !names.isEmpty, !project.folderIsMissing { save(names) }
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
        if let url = DevKitDialogs.open("Choose the folder of a skin, theme or plugin, or a packed skin (.npsz).", types: [SkinFormat.npsz.fileExtension]) { open(url) }
    }

    /// Opens a project folder, or unpacks a packed skin into a new folder and opens that.
    func open(_ url: URL) {
        guard confirmClose() else { return }
        do {
            var folder = url
            if isFolder(url), let kind = ProjectKind.of(url), kind != .skin { return openPlugin(url.standardizedFileURL) }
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

    /// Opens a skin for an assistant. Nothing may be unsaved.
    func openSkin(_ folder: URL) throws { show(try SkinProject(folder: folder)) }

    private func isFolder(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeDirectory }

    private func show(_ project: SkinProject) {
        endProject()
        endPlugin()
        self.project = project
        let texts = ProjectTexts(project: project)
        texts.onChange = { [weak self] in self?.textChanged($0, byInspector: $1) }
        self.texts = texts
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
        [updateTimer, saveTimer].forEach { $0?.invalidate() }
        updateTimer = nil
        saveTimer = nil
        savesItself = []
        texts = nil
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
        ToolsWindowController.shared.inspector.commitEditing()
        saveInspected()
        guard let project, project.needsSaving else { return true }
        if project.folderIsMissing {
            switch DevKitDialogs.ask("The folder of “\(project.name)” was moved or deleted. Do you want to save the project somewhere else?", "Your work is only here now.", ["Save As…", "Don't Save", "Cancel"]) {
            case 0: return saveElsewhere()
            case 1: return true
            default: return false
            }
        }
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
            let files = left.texts.keys.sorted().joined(separator: ", "), name = left.folder.lastPathComponent
            let project = try? SkinProject(folder: left.folder)
            let answer = project != nil
                ? DevKitDialogs.ask("“\(name)” has changes that were not saved.", "The DevKit stopped before these files were saved: \(files)", ["Reopen", "Later", "Discard Changes"], esc: 1)
                : DevKitDialogs.ask("“\(name)” has changes that were not saved, but its folder is not there.",
                                    "If it is on a disk that is not connected, choose Later and connect it. Save As… puts what was not saved into a new folder: \(files)", ["Save As…", "Later", "Discard Changes"], esc: 1)
            switch answer {
            case 0:
                guard let project = project ?? rescue(left) else { continue }
                let newer = recovery.restore(left, into: project)
                show(project)
                newer.forEach { settleConflict($0, in: project) }
                projectChanged()
                return true
            case 2: recovery.forget(left)
            default: break
            }
        }
        return false
    }

    /// Text whose folder is gone, as a new project.
    private func rescue(_ left: ProjectRecovery.Left) -> SkinProject? {
        guard let place = DevKitDialogs.save("Choose a new folder for the project.", name: left.folder.lastPathComponent, in: nil) else { return nil }
        do {
            try SkinTemplates.create(left.texts.mapValues { Data($0.utf8) }, in: place)
            let project = try SkinProject(folder: place.standardizedFileURL)
            recovery.forget(left)
            return project
        } catch {
            DevKitDialogs.show(error, "The project could not be saved.")
            return nil
        }
    }

    // MARK: saving

    /// Saves these files, or all. A file that another program changed is asked about first.
    @discardableResult
    func save(_ names: [String]? = nil) -> Bool {
        guard let project else { return true }
        if project.folderIsMissing { return askAboutMissingFolder() }
        for name in names ?? project.unsaved.sorted() {
            do { try saveFile(name, of: project) } catch SkinProject.SaveError.folderMissing {
                return askAboutMissingFolder()
            } catch is DecideLater {
                return false
            } catch {
                DevKitDialogs.show(error, "“\(name)” could not be saved.")
                return false
            }
            savesItself.remove(name)
        }
        recovery.update(project)
        projectChanged()
        return true
    }

    private func saveFile(_ name: String, of project: SkinProject) throws {
        do { try project.save(name) } catch SkinProject.SaveError.changedOutside {
            guard settleConflict(name, in: project) else { throw DecideLater() }
            try project.save(name)
        }
    }

    private struct DecideLater: Error {}

    // MARK: themes and plugins

    /// The folder of the open theme or plugin. It is shown live, but not edited here.
    private(set) var pluginFolder: URL?
    /// What the person agreed to for each folder, until the app quits.
    private var accepted: [String: String] = [:]
    private var declined: Set<String> = []

    /// A program from a project folder only runs after the person agreed, and again when it asks for something else.
    func mayRun(_ manifest: PluginManifest) -> Bool {
        manifest.main == nil || pluginFolder.map { accepted[$0.path] == manifest.permissionFingerprint } ?? false
    }

    private func openPlugin(_ folder: URL) {
        beginPlugin(folder)
        declined.remove(folder.path)   // they opened it themselves, so they can be asked again
        if askToRun(default: 1) { PluginManager.shared.reload() }
        PluginLogWindow.shared.show()
    }

    func beginPlugin(_ folder: URL) {
        guard pluginFolder != folder else { return PluginManager.shared.refreshProject() }
        endProject()
        ToolsWindowController.shared.close()
        WelcomeWindow.shared.close()
        pluginFolder = folder
        remember(folder)
        PluginManager.shared.projectFolder = folder
    }

    private func endPlugin() {
        guard pluginFolder != nil else { return }
        pluginFolder = nil
        PluginManager.shared.projectFolder = nil
    }

    private var pluginManifest: PluginManifest? { pluginFolder == nil ? nil : PluginManager.shared.plugins.first?.manifest }
    var pluginNeedsPermission: Bool { pluginManifest.map { !mayRun($0) } ?? false }
    /// They said no. An assistant cannot have the question asked again, not even with other permissions.
    var pluginWasDeclined: Bool { pluginFolder.map { declined.contains($0.path) } ?? false }

    /// Asks whether the open plugin may run. True if it may now. `default` is the button Return presses: 0 is Cancel.
    func askToRun(default choice: Int) -> Bool {
        guard let folder = pluginFolder, let manifest = pluginManifest else { return false }
        if mayRun(manifest) { return true }
        var lines = [folder.path, "", manifest.permissions.isEmpty ? "It asks for no special permissions." : "It asks to:"]
        lines += manifest.permissionSummaries.map { "•  " + $0 }
        if manifest.permissions.contains(.network) { lines.append("    Hosts: " + (manifest.hosts.isEmpty ? "none, so it cannot connect anywhere" : manifest.hosts.joined(separator: ", "))) }
        lines += ["", "A plugin is a program that runs on your Mac. This one may have been written by an assistant such as Claude or Codex. It starts again whenever its files change, until you quit the DevKit."]
        let buttons = choice == 0 ? ["Cancel", "Run"] : ["Run", "Cancel"]
        let answer = DevKitDialogs.ask("Run the plugin “\(manifest.name)” in the DevKit?", lines.joined(separator: "\n"), buttons, esc: buttons.firstIndex(of: "Cancel"))
        // The files can have changed while the question was open, so what was shown is what counts.
        if buttons[answer] == "Run" { accepted[folder.path] = manifest.permissionFingerprint } else { declined.insert(folder.path) }
        return pluginManifest.map(mayRun) ?? false
    }

    /// The switch in Manage Plugins.
    func setPluginRuns(_ on: Bool) -> Bool {
        if on { guard askToRun(default: 1) else { return false } } else if let pluginFolder { accepted[pluginFolder.path] = nil }
        PluginManager.shared.reload()
        return true
    }

    var pluginProblems: [ProjectProblem] {
        guard let pluginFolder, let plugin = try? PluginFolder(pluginFolder) else { return [ProjectProblem(.error, nil, nil, "The folder cannot be read.")] }
        return PluginChecks.check(files: plugin.files, links: plugin.links, isTooLarge: plugin.isTooLarge) { SkinFont.installed($0, size: 11) != nil }
    }

    func pluginWasReloaded() {
        pluginProblems.forEach { PluginManager.shared.log($0.description) }
        if pluginNeedsPermission { PluginManager.shared.log("The plugin does not run yet. Turn it on in Plugins > Manage Plugins.") }
        // A theme is made to be looked at.
        let plugins = PluginManager.shared, themes = plugins.themeMenuEntries
        if let first = themes.first, !themes.contains(where: { plugins.isThemeSelected($0.id) }) { plugins.selectTheme(first.id) }
    }

    private func packPlugin(_ folder: URL) {
        let errors = pluginProblems.filter { $0.severity == .error }
        guard errors.isEmpty else { return _ = DevKitDialogs.ask("The project cannot be packed.", errors.prefix(10).map(\.description).joined(separator: "\n")) }
        do {
            let plugin = try PluginFolder(folder), data = try PluginPacker.pack(plugin.files)
            savePackage(data, name: pluginManifest?.id ?? folder.lastPathComponent, fileExtension: "n4mplugin", next: folder, message: "Everyone who installs this file in Notepad4Mac gets it.",
                        detail: plugin.links.isEmpty ? "" : "Left out, because they are links: " + plugin.links.joined(separator: ", "))
        } catch { DevKitDialogs.show(error, "The project cannot be packed.") }
    }

    // MARK: packing and installing

    /// The skin as one file, after saving what is not saved. Nil if the user cancelled or something is wrong, which has been said.
    private func packed(for purpose: String) -> PackedSkin? {
        ToolsWindowController.shared.inspector.commitEditing()
        saveInspected()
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
        if let pluginFolder { return packPlugin(pluginFolder) }
        guard let project, let skin = packed(for: "packing") else { return }
        savePackage(skin.data, name: project.name, fileExtension: SkinFormat.npsz.fileExtension, next: project.folder, message: "Everyone who opens this file in Notepad4Mac gets the skin.", detail: leftOutText(skin))
    }

    private func savePackage(_ data: Data, name: String, fileExtension: String, next folder: URL, message: String, detail: String) {
        guard var url = DevKitDialogs.save(message, name: "\(name).\(fileExtension)", in: folder.deletingLastPathComponent(), button: "Pack") else { return }
        do {
            if url.pathExtension.lowercased() != fileExtension {
                url.appendPathExtension(fileExtension)
                // The panel asked about the name without the ending.
                if FileManager.default.fileExists(atPath: url.path), DevKitDialogs.ask("Replace “\(url.lastPathComponent)”?", "A file with this name is already there.", ["Replace", "Cancel"]) != 0 { return }
            }
            _ = try SkinPacker.fileName(for: url.deletingPathExtension().lastPathComponent)
            try data.write(to: url, options: .atomic)
            if DevKitDialogs.ask("“\(url.lastPathComponent)” is ready.", detail, ["Show in Finder", "Done"]) == 0 { NSWorkspace.shared.activateFileViewerSelecting([url]) }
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
        texts?.reload()
        projectChanged()
    }

    /// Returns false if the user wants to decide later. Then saving the file asks again.
    @discardableResult
    private func settleConflict(_ name: String, in project: SkinProject) -> Bool {
        let answer = DevKitDialogs.ask("\(name) was changed by another program.", "It also has changes here that are not saved.", ["Keep My Version", "Use the Other Version", "Decide Later"])
        guard answer != 2 else { return false }
        project.resolve(name, keepMine: answer == 0)
        texts?.reload()
        return true
    }

    /// Returns true if the project was written to another folder.
    @discardableResult
    private func askAboutMissingFolder() -> Bool {
        switch DevKitDialogs.ask("The project folder was moved or deleted.", "Your work is only open here now. The DevKit asks again when you save or close it.", ["Save As…", "Close Project", "Later"]) {
        case 0: return saveElsewhere()
        case 1: closeProject()
        default: NotificationCenter.default.post(name: Self.didChange, object: self)
        }
        return false
    }

    /// Writes the whole project to a new folder and goes on there. Returns false if that did not happen.
    private func saveElsewhere() -> Bool {
        guard let project else { return false }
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
        if pluginFolder != nil { return PluginManager.shared.reload() }
        lookForOutsideChanges()
        lookForOutsideChanges()   // a change counts once two looks see the same
        updatePreview()
    }

    // MARK: menu

    /// The tools or welcome window if it is in front, and the code editor that is open in it.
    private var frontTool: (window: NSWindow, editor: CodeEditor?)? {
        guard let front = DevKitHooks.keyWindow ?? NSApp.keyWindow else { return nil }
        if front === ToolsWindowController.shared.window { return (front, ToolsWindowController.shared.frontEditor) }
        return front === WelcomeWindow.shared.window ? (front, nil) : nil
    }

    /// Whether a menu item can be used while a DevKit window is in front; nil if that makes no difference to it.
    func enables(_ action: AppAction) -> Bool? {
        guard let (_, editor) = frontTool else { return nil }
        switch action {
        case .save: return project?.needsSaving ?? false || ToolsWindowController.shared.inspector.hasPendingValue
        case .closeWindow, .undo, .redo, .cut, .copy, .paste, .delete, .selectAll: return true
        case .find, .replace, .findNext: return editor != nil
        case .saveAs, .print, .timeDate, .goTo: return false   // these would act on the sample text behind this window
        default: return nil
        }
    }

    /// Actions of the app's own menus that mean the project here. Returns false for all others.
    func handles(_ action: AppAction) -> Bool {
        // A DevKit window in front gets the actions that would otherwise go to the preview behind it.
        if let (front, editor) = frontTool {
            switch action {
            case .save:
                ToolsWindowController.shared.inspector.commitEditing()
                if editor != nil, let file = ToolsWindowController.shared.selectedFile { save([file]) } else { save() }
            case .closeWindow: front.performClose(nil)
            case .find: editor?.find(.showFindInterface)
            case .replace: editor?.find(.showReplaceInterface)
            case .findNext: editor?.find(.nextMatch)
            case .undo, .redo, .cut, .copy, .paste, .delete, .selectAll: NSApp.sendAction(Selector("\(action.rawValue):"), to: nil, from: nil)
            default: return false
            }
            return true
        }
        // With Inspect on, ⌘Z in the preview takes back what was done to the project, such as moving a picture.
        if Inspect.shared.isOn, action == .undo || action == .redo, let undo = texts?.undo {
            if action == .undo, undo.canUndo { undo.undo() } else if action == .redo, undo.canRedo { undo.redo() }
            return true
        }
        guard let project, action == .save, let active = ActionRouter.shared.activeController, isSample(active.doc, in: active) else { return false }
        if project.needsSaving { save() }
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
        menu.addItem(.separator())
        add("Connect Claude or Codex…", #selector(connectAssistant))
        let item = NSMenuItem(title: "DevKit", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @objc func connectAssistant() { ConnectWindow.shared.show() }

    @objc func toggleInspect() {
        Inspect.shared.isOn.toggle()
        if Inspect.shared.isOn { showPreview() }
    }

    @objc private func showTools() { if pluginFolder != nil { PluginLogWindow.shared.show() } else { ToolsWindowController.shared.show() } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleInspect):
            item.state = Inspect.shared.isOn ? .on : .off
            return project != nil
        case #selector(reload), #selector(showTools): return project != nil || pluginFolder != nil
        case #selector(pack) where pluginFolder != nil: return true
        case #selector(pack), #selector(install): return project != nil && !problems.contains { $0.severity == .error }
        default: return true
        }
    }
}
#endif
