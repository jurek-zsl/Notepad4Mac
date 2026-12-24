import AppKit
import NotepadCore

extension Notification.Name {
    /// Editor options, decorations or gutter marks a plugin set changed. `userInfo["plugin"]` names a plugin whose editor state must be dropped.
    static let pluginEditorStateDidChange = Notification.Name("Notepad4Mac.pluginEditorStateDidChange")
    static let pluginPanelsDidChange = Notification.Name("Notepad4Mac.pluginPanelsDidChange")
    /// Plugins were enabled, disabled, reloaded or switched off: menus, status items and key bindings must be rebuilt.
    static let pluginsDidChange = Notification.Name("Notepad4Mac.pluginsDidChange")
    static let pluginLogDidChange = Notification.Name("Notepad4Mac.pluginLogDidChange")
}

struct InstalledPlugin {
    enum Status: Equatable {
        case off
        case needsApproval       // enabled, but it asks for more than the user agreed to
        case running
        case quarantined(String)
        case invalid(String)

        var text: String {
            switch self {
            case .off: return "Off"
            case .needsApproval: return "Needs approval"
            case .running: return "On"
            case let .quarantined(reason): return "Switched off: \(reason)"
            case let .invalid(reason): return "Invalid: \(reason)"
            }
        }
    }

    var folder: URL
    var manifest: PluginManifest?
    var error: String?
    var id: String { manifest?.id ?? folder.lastPathComponent }
    var name: String { manifest?.name ?? folder.lastPathComponent }
}

struct PluginStatusItem {
    var plugin: String
    var id: String
    var text: String
    var tooltip: String
    var align: StatusAlign
}

struct PluginCommandInfo {
    var id: String
    var title: String
    var plugin: String
}

/// Finds installed plugins, keeps what the user enabled and agreed to, starts and stops their engines, and collects what they
/// contribute (menus, key bindings, status items). Main thread only, except where noted.
final class PluginManager {
    static let shared = PluginManager()

    private static let enabledKey = "pluginsEnabled"
    private static let consentKey = "pluginConsent"
    private static let seededKey = "pluginsSeeded"

    private let env = ProcessInfo.processInfo.environment
    /// `NOTEPAD_NOPLUGINS=1`: every plugin stays off for this run.
    let safeMode: Bool
    /// `NOTEPAD_PLUGINS=id,id`: these run for this run without asking and nothing is saved.
    private let envEnabled: Set<String>?
    private let callbackLimit: TimeInterval
    private let loadLimit: TimeInterval

    private(set) var plugins: [InstalledPlugin] = []
    private var runtimes: [String: PluginRuntime] = [:]
    private var bridges: [String: JSBridge] = [:]
    private var consent: PluginConsentStore
    private var started: Set<String> = []        // enabled plugins that are running (with or without an engine yet)
    private var dynamicCommands: [PluginCommandInfo] = []
    private(set) var statusItems: [PluginStatusItem] = []
    private var managerLog: [String] = []
    private var keyMonitor: Any?
    private var stamps: [String: Int] = [:]
    private var reloadTimer: Timer?

    private(set) var menuContributions: [PluginMenuContribution] = []
    private var startOrder: [String] = []         // the order plugins were turned on: for chrome, the last one wins
    private struct ThemeEntry { var id: String; var title: String; var source: Data }
    private var themes: [ThemeEntry] = []
    /// What plugins ask of the window frame, merged (see `ChromeSettings.merging`). Only plugins with `window` count.
    private(set) var chrome = ChromeSettings()
    private static let themeKey = "pluginTheme"
    /// The chosen theme (`<plugin>/<theme>`), kept even while its plugin is off so it returns with the plugin.
    private var chosenTheme: String? = ProcessInfo.processInfo.environment["NOTEPAD_PLUGINTHEME"] ?? UserDefaults.standard.string(forKey: PluginManager.themeKey)
    private(set) var bindings: [(plugin: String, command: String, shortcut: Shortcut, when: WhenClause?)] = []

    private init() {
        safeMode = env["NOTEPAD_NOPLUGINS"] != nil
        envEnabled = env["NOTEPAD_PLUGINS"].map { Set($0.split(separator: ",").map(String.init)) }
        let override = env["NOTEPAD_PLUGINLIMIT"].flatMap(TimeInterval.init)   // tests shorten the limits
        callbackLimit = override ?? 2
        loadLimit = override.map { $0 * 5 } ?? 10
        consent = PluginConsentStore(
            load: { UserDefaults.standard.dictionary(forKey: PluginManager.consentKey) as? [String: String] ?? [:] },
            save: { UserDefaults.standard.set($0, forKey: PluginManager.consentKey) })
    }

    // MARK: folders

    var pluginsFolder: URL {
        if let dir = env["NOTEPAD_PLUGINSDIR"] { return URL(fileURLWithPath: dir, isDirectory: true) }
        return AppPaths.support.appendingPathComponent("Plugins", isDirectory: true)
    }

    #if DEVKIT
    /// The theme or plugin that is being made. While it is set, it is the only one there is, and it runs right from its folder.
    var projectFolder: URL? { didSet { if projectFolder != oldValue { reload() } } }

    /// Starts the project again if its files changed or it is not running.
    func refreshProject() {
        if let id = plugins.first?.id, started.contains(id), !isQuarantined(id) { checkForEdits() } else { reload() }
    }

    func runtimeState(of id: String) -> PluginRuntimeState? { runtimes[id]?.state }
    #endif

    /// Plugins that ship inside the app are copied to the plugins folder once, so people can read and edit them (they stay off).
    private func seedBundledPlugins() {
        guard env["NOTEPAD_PLUGINSDIR"] == nil, let bundled = Bundle.main.resourceURL?.appendingPathComponent("Plugins", isDirectory: true),
              let names = try? FileManager.default.contentsOfDirectory(atPath: bundled.path) else { return }
        var seeded = Set(UserDefaults.standard.stringArray(forKey: Self.seededKey) ?? [])
        let fm = FileManager.default
        for name in names.sorted() where !name.hasPrefix(".") && !seeded.contains(name) {
            let destination = pluginsFolder.appendingPathComponent(name, isDirectory: true)
            if !fm.fileExists(atPath: destination.path) {
                try? fm.createDirectory(at: pluginsFolder, withIntermediateDirectories: true)
                try? fm.copyItem(at: bundled.appendingPathComponent(name), to: destination)
            }
            seeded.insert(name)
        }
        UserDefaults.standard.set(Array(seeded), forKey: Self.seededKey)
    }

    // MARK: lifecycle

    /// At launch: seeds bundled plugins, lists what is installed, starts what is enabled.
    func start() {
        seedBundledPlugins()
        ActionRouter.shared.pluginCommandHandler = { [weak self] id in self?.runCommand(id) }
        ActionRouter.shared.pluginActionHandler = { [weak self] in self?.perform($0) }
        reload()
    }

    /// Stops every plugin, reads the folder again and starts the enabled ones.
    func reload() {
        stopAll()
        #if DEVKIT
        if projectFolder != nil { managerLog = [] }   // the log is about the files as they are now
        #endif
        scan()
        for plugin in plugins where plugin.manifest != nil && isEnabled(plugin.id) { startPlugin(plugin) }
        rebuild()
        updateReloadTimer()
        #if DEVKIT
        if projectFolder != nil { DevKitController.shared.pluginWasReloaded() }
        #endif
    }

    private func stopAll() {
        runtimes.values.forEach { $0.stop() }
        runtimes = [:]
        bridges = [:]
        started = []
        startOrder = []
        for id in Set(layout.panels.map(\.pluginID)) { removePanels(of: id) }
        dynamicCommands = []
        statusItems = []
    }

    private func scan() {
        plugins = []
        let fm = FileManager.default
        var folders = ((try? fm.contentsOfDirectory(at: pluginsFolder, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") && (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        #if DEVKIT
        if let projectFolder { folders = [projectFolder] }
        #endif
        var seen: Set<String> = []
        for folder in folders {
            var plugin = InstalledPlugin(folder: folder)
            do {
                let url = folder.appendingPathComponent(PluginPackage.manifestName)
                guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { throw ManifestError.missing("plugin.json") }
                guard size <= PluginManifest.maxBytes else { throw ManifestError.tooLarge }
                let manifest = try PluginManifest.parse(try Data(contentsOf: url))
                guard seen.insert(manifest.id).inserted else { throw ManifestError.invalid("id (another folder has the same id)") }
                plugin.manifest = manifest
            } catch {
                plugin.error = Self.describe(error)
                log("Cannot use \(folder.lastPathComponent): \(plugin.error ?? "")")
            }
            plugins.append(plugin)
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ManifestError.notJSON: return "plugin.json is not valid JSON"
        case ManifestError.notObject: return "plugin.json must be a JSON object"
        case ManifestError.tooLarge: return "plugin.json is too large"
        case let ManifestError.missing(f): return "plugin.json has no “\(f)”"
        case let ManifestError.invalid(f): return "“\(f)” in plugin.json is not valid"
        case let ManifestError.unsupportedAPI(v): return "it needs plugin API \(v); this app has API \(PluginManifest.currentAPI)"
        default: return error.localizedDescription
        }
    }

    private func startPlugin(_ plugin: InstalledPlugin) {
        guard let manifest = plugin.manifest, isGranted(manifest) else { return }
        started.insert(manifest.id)
        startOrder.append(manifest.id)
        stamps[manifest.id] = Self.stamp(of: plugin.folder)
        if manifest.main != nil, manifest.activate == .startup { startRuntime(manifest, folder: plugin.folder) }
        if case .onLanguage = manifest.activate, let ext = ActionRouter.shared.activeController?.doc.url?.pathExtension { DispatchQueue.main.async { [weak self] in self?.documentLanguageSeen(extension: ext) } }
    }

    @discardableResult
    private func startRuntime(_ manifest: PluginManifest, folder: URL) -> PluginRuntime? {
        if let existing = runtimes[manifest.id] { return existing }
        guard let main = manifest.main else { return nil }
        let url = folder.appendingPathComponent(main)
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= 4 * 1024 * 1024,
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            log("\(manifest.name): cannot read \(main)")
            return nil
        }
        let bridge = JSBridge(manifest: manifest, folder: folder)
        let runtime = PluginRuntime(manifest: manifest, source: source, host: bridge, callbackLimit: callbackLimit, loadLimit: loadLimit)
        bridges[manifest.id] = bridge
        runtimes[manifest.id] = runtime
        runtime.load()
        return runtime
    }

    // MARK: enabled and consent

    func isEnabled(_ id: String) -> Bool {
        if safeMode { return false }
        #if DEVKIT
        if projectFolder != nil { return true }
        #endif
        if let envEnabled { return envEnabled.contains(id) }
        return (UserDefaults.standard.stringArray(forKey: Self.enabledKey) ?? []).contains(id)
    }

    private func isGranted(_ manifest: PluginManifest) -> Bool {
        #if DEVKIT
        if projectFolder != nil { return DevKitController.shared.mayRun(manifest) }
        #endif
        return envEnabled != nil || consent.isGranted(manifest)
    }

    func status(of plugin: InstalledPlugin) -> InstalledPlugin.Status {
        guard let manifest = plugin.manifest else { return .invalid(plugin.error ?? "unknown problem") }
        if case let .quarantined(reason)? = runtimes[manifest.id]?.state { return .quarantined(reason) }
        guard isEnabled(manifest.id) else { return .off }
        return started.contains(manifest.id) ? .running : .needsApproval
    }

    /// Turns a plugin on (asking first if it has not been approved) or off. False if the user declined.
    @discardableResult
    func setEnabled(_ id: String, _ on: Bool) -> Bool {
        #if DEVKIT
        if projectFolder != nil { return DevKitController.shared.setPluginRuns(on) }
        #endif
        guard let plugin = plugins.first(where: { $0.id == id }), let manifest = plugin.manifest else { return false }
        var enabled = Set(UserDefaults.standard.stringArray(forKey: Self.enabledKey) ?? [])
        if on {
            if !consent.isGranted(manifest) {
                guard ConsentPanel.ask(for: manifest) else { return false }
                consent.grant(manifest)
            }
            enabled.insert(id)
        } else {
            enabled.remove(id)
        }
        UserDefaults.standard.set(Array(enabled), forKey: Self.enabledKey)
        restart(plugin)
        return true
    }

    private func restart(_ plugin: InstalledPlugin) {
        stopPlugin(plugin.id)
        if isEnabled(plugin.id) { startPlugin(plugin) }
        rebuild()
        updateReloadTimer()
    }

    private func stopPlugin(_ id: String) {
        runtimes[id]?.stop()
        runtimes[id] = nil
        bridges[id] = nil
        started.remove(id)
        startOrder.removeAll { $0 == id }
        optionValues[id] = nil
        tabRequests.remove(id)
        cleanedQuarantine.remove(id)
        dropContributions(of: id)
    }

    /// Takes back what a plugin put on screen that is not recomputed from the manifest: its font, decorations and gutter,
    /// status items, commands registered from script and panels. Used when a plugin is stopped and when it is switched off.
    private func dropContributions(of id: String) {
        if pluginFonts.contains(where: { $0.plugin == id }) { pluginFonts.removeAll { $0.plugin == id }; DispatchQueue.main.async { NotificationCenter.default.post(name: .pluginsDidChange, object: nil) } }
        NotificationCenter.default.post(name: .pluginEditorStateDidChange, object: nil, userInfo: ["plugin": id])
        dynamicCommands.removeAll { $0.plugin == id }
        statusItems.removeAll { $0.plugin == id }
        removePanels(of: id)
    }

    func uninstall(_ id: String) {
        #if DEVKIT
        guard projectFolder == nil else {   // this would put the person's work into the Trash
            DevKitDialogs.ask("This is the open project, so it is not uninstalled.", "Open something else with DevKit > Open… to close it.")
            return
        }
        #endif
        guard let plugin = plugins.first(where: { $0.id == id }) else { return }
        stopPlugin(id)
        var enabled = Set(UserDefaults.standard.stringArray(forKey: Self.enabledKey) ?? [])
        enabled.remove(id)
        UserDefaults.standard.set(Array(enabled), forKey: Self.enabledKey)
        consent.revoke(id: id)
        try? FileManager.default.trashItem(at: plugin.folder, resultingItemURL: nil)
        reload()
    }

    // MARK: installing

    /// Installs a `.n4mplugin` (zip) or a plugin folder into the plugins folder; it stays off. Returns the plugin id.
    func install(from url: URL) throws -> String {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { throw PluginInstallError.noManifest }
        let id: String
        if isDirectory.boolValue {
            let package = try PluginPackage(folder: url)
            id = package.manifest.id
            let destination = pluginsFolder.appendingPathComponent(id, isDirectory: true)
            if fm.fileExists(atPath: destination.path) { guard Self.confirmReplace(package.manifest.name) else { throw CancellationError() } }
            try fm.createDirectory(at: pluginsFolder, withIntermediateDirectories: true)
            stopPlugin(id)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.copyItem(at: url, to: destination)
        } else {
            let data = try Data(contentsOf: url)
            let package = try PluginPackage(zip: data)
            let exists = fm.fileExists(atPath: pluginsFolder.appendingPathComponent(package.manifest.id).path)
            if exists { guard Self.confirmReplace(package.manifest.name) else { throw CancellationError() } }
            stopPlugin(package.manifest.id)
            id = try PluginInstaller.install(data, into: pluginsFolder, replace: exists)
        }
        reload()
        return id
    }

    private static func confirmReplace(_ name: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Replace “\(name)”?"
        alert.informativeText = "A plugin with the same id is already installed. Its settings are kept."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: commands

    var allCommands: [PluginCommandInfo] {
        var list: [PluginCommandInfo] = []
        for plugin in plugins where started.contains(plugin.id) && !isQuarantined(plugin.id) {
            for c in plugin.manifest?.contributes.commands ?? [] { list.append(PluginCommandInfo(id: c.id, title: c.title, plugin: plugin.id)) }
        }
        for c in dynamicCommands where started.contains(c.plugin) && !isQuarantined(c.plugin) && !list.contains(where: { $0.id == c.id }) { list.append(c) }
        return list
    }

    func registerDynamicCommand(plugin: String, id: String) {
        guard !allCommands.contains(where: { $0.id == id }) else { return }
        dynamicCommands.append(PluginCommandInfo(id: id, title: id, plugin: plugin))
    }

    func runCommand(_ id: String, args: [Any] = []) {
        guard let info = allCommands.first(where: { $0.id == id }), let plugin = plugins.first(where: { $0.id == info.plugin }),
              let manifest = plugin.manifest else { return }
        let runtime = runtimes[manifest.id] ?? startRuntime(manifest, folder: plugin.folder)
        runtime?.runCommand(id, args: args)
    }

    private var cleanedQuarantine: Set<String> = []

    private func isQuarantined(_ id: String) -> Bool {
        if case .quarantined? = runtimes[id]?.state { return true }
        return false
    }

    // MARK: contributions

    /// Recomputes menus, key bindings and the key monitor; tells the windows.
    private func rebuild() {
        var contributions: [PluginMenuContribution] = []
        var wanted: [(plugin: String, command: String, shortcut: Shortcut, when: WhenClause?)] = []
        var overridable: Set<String> = []
        let live = plugins.compactMap { p -> InstalledPlugin? in started.contains(p.id) && !isQuarantined(p.id) ? p : nil }
        for plugin in live {
            guard let m = plugin.manifest else { continue }
            if m.permissions.contains(.keysOverride) { overridable.insert(m.id) }
            for k in m.contributes.keybindings {
                guard let shortcut = KeyBinding.parse(k.key) else { log("\(m.name): “\(k.key)” is not a usable shortcut"); continue }
                let when = k.when.flatMap(WhenClause.init)
                if k.when != nil, when == nil { log("\(m.name): cannot read the condition “\(k.when ?? "")”"); continue }
                wanted.append((m.id, k.command, shortcut, when))
            }
        }
        let builtIn = Set(MenuModel.menus.flatMap { Self.shortcuts(in: $0.entries) })
        let verdict = PluginKeyResolver.accepted(wanted.map { ($0.plugin, $0.shortcut) }, builtIn: builtIn, overridable: overridable)
        var accepted: [(plugin: String, command: String, shortcut: Shortcut, when: WhenClause?)] = []
        var remaining = verdict.accepted
        for binding in wanted {
            if let i = remaining.firstIndex(where: { $0.0 == binding.plugin && $0.1 == binding.shortcut }) { accepted.append(binding); remaining.remove(at: i) }
            else { log("A shortcut of \(binding.plugin) is ignored: a built-in item already uses it") }
        }
        bindings = accepted

        for plugin in live {
            guard let m = plugin.manifest else { continue }
            let hide = m.permissions.contains(.window) ? m.contributes.hideMenuItems : []
            if !m.permissions.contains(.window), !m.contributes.hideMenuItems.isEmpty { log("\(m.name): hiding menu items needs the “window” permission") }
            var any = false
            for (menu, items) in m.contributes.menus.sorted(by: { $0.key < $1.key }) {
                var entries: [MenuEntry] = []
                for item in items {
                    if item.separatorBefore, !entries.isEmpty { entries.append(.separator) }
                    let title = m.contributes.commands.first { $0.id == item.command }?.title ?? item.command
                    let shortcut = bindings.first { $0.plugin == m.id && $0.command == item.command && $0.when == nil }?.shortcut
                    entries.append(.command(id: item.command, title: title, shortcut: shortcut))
                }
                contributions.append(PluginMenuContribution(menu: menu, entries: entries, hide: any ? [] : hide))
                any = true
            }
            if !any, !hide.isEmpty { contributions.append(PluginMenuContribution(menu: "Plugins", entries: [], hide: hide)) }
        }
        menuContributions = contributions
        for id in started where isQuarantined(id) && cleanedQuarantine.insert(id).inserted {
            dropContributions(of: id)   // a plugin that was switched off for hanging leaves nothing behind
        }
        for id in Set(layout.panels.map(\.pluginID)) where !live.contains(where: { $0.id == id }) { removePanels(of: id) }
        loadThemesAndChrome(live: live)
        loadGrammars(live: live)
        tabsEnabled = live.contains { p in
            guard let m = p.manifest, m.permissions.contains(.window) else { return false }
            return m.tabs || tabRequests.contains(m.id)
        }
        installKeyMonitor()
        NotificationCenter.default.post(name: .pluginsDidChange, object: nil)
        NotificationCenter.default.post(name: .pluginLogDidChange, object: nil)
    }

    // MARK: editor options

    /// What each running plugin asked for with `n4m.editor.setOption`; the plugin turned on last wins when they disagree.
    private var optionValues: [String: [EditorOption: Bool]] = [:]

    func isOn(_ option: EditorOption) -> Bool {
        var value = false
        for id in startOrder { if let v = optionValues[id]?[option] { value = v } }
        return value
    }

    func setEditorOption(plugin: String, option: EditorOption, value: Bool) {
        optionValues[plugin, default: [:]][option] = value
        NotificationCenter.default.post(name: .pluginEditorStateDidChange, object: nil)
    }

    /// True while any plugin is running: the app only builds document events then.
    var hasRunningPlugins: Bool { !runtimes.isEmpty }

    // MARK: panels

    /// Panels from the running plugins, and which regions are shown. Views read this and redraw on `.pluginPanelsDidChange`.
    private(set) var layout = LayoutModel()
    private var hiddenPanels: Set<String> = []

    func isPanelHidden(_ panel: PanelSpec) -> Bool { hiddenPanels.contains("\(panel.pluginID)/\(panel.id)") }

    private func panelsChanged(reveal key: String? = nil) {
        NotificationCenter.default.post(name: .pluginPanelsDidChange, object: nil, userInfo: key.map { ["reveal": $0] })
    }

    func setPanel(_ spec: PanelSpec) { layout.upsert(spec); hiddenPanels.remove("\(spec.pluginID)/\(spec.id)"); panelsChanged() }

    func updatePanel(plugin: String, id: String, view: ViewNode) {
        guard var spec = layout.panel(pluginID: plugin, id: id), !spec.view.diff(view).isEmpty else { return }
        spec.view = view
        layout.upsert(spec)
        panelsChanged()
    }

    func setPanelHidden(plugin: String, id: String, hidden: Bool) {
        if hidden { hiddenPanels.insert("\(plugin)/\(id)") } else { hiddenPanels.remove("\(plugin)/\(id)") }
        panelsChanged(reveal: hidden ? nil : "\(plugin)/\(id)")   // showing a panel also makes it the one its region displays
    }

    func disposePanel(plugin: String, id: String) { layout.remove(pluginID: plugin, id: id); hiddenPanels.remove("\(plugin)/\(id)"); panelsChanged() }

    func removePanels(of plugin: String) {
        guard layout.panels.contains(where: { $0.pluginID == plugin }) else { return }
        layout.removeAll(pluginID: plugin)
        hiddenPanels = hiddenPanels.filter { !$0.hasPrefix(plugin + "/") }
        panelsChanged()
    }

    func setRegionSize(_ region: Region, _ size: Double?, plugin: String) { layout.setSize(region, size, pluginID: plugin); panelsChanged() }

    /// The user is dragging the divider: their size wins over the plugin's.
    func dropRegionSize(_ region: Region) { if layout.sizes[region] != nil { layout.setSize(region, nil, pluginID: "") } }

    func setRegionVisible(_ region: Region, _ visible: Bool) { layout.setVisible(region, visible); panelsChanged() }

    /// A control in a panel was used: tell the plugin that owns it.
    func panelEvent(plugin: String, panel: String, node: String, kind: String, value: Any?) {
        runtimes[plugin]?.emit("ui.event", ["panel": panel, "node": node, "kind": kind, "value": value ?? NSNull()])
    }

    func pluginFolder(_ id: String) -> URL? { plugins.first { $0.id == id }?.folder }
    func plugin(_ id: String, mayRead path: String) -> Bool {
        guard let manifest = plugins.first(where: { $0.id == id })?.manifest, manifest.permissions.contains(.filesRead) else { return false }
        return manifest.fileScope == .any || workspace(of: id).allows(path)
    }
    func pluginAllowsHTML(_ id: String) -> Bool { plugins.first { $0.id == id }?.manifest?.permissions.contains(.uiHTML) == true }

    // MARK: themes and chrome

    /// Reads the theme files of the running plugins and merges their chrome; applies the chosen theme if it is still there.
    private func loadThemesAndChrome(live: [InstalledPlugin]) {
        var entries: [ThemeEntry] = []
        for plugin in live {
            guard let m = plugin.manifest else { continue }
            for spec in m.contributes.themes {
                let url = plugin.folder.appendingPathComponent(spec.file)
                guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= PluginTheme.maxBytes,
                      let data = try? Data(contentsOf: url) else { log("\(m.name): cannot read theme \(spec.file)"); continue }
                do {
                    _ = try PluginTheme.parse(data, fallback: .light)
                    entries.append(ThemeEntry(id: "\(m.id)/\(spec.id)", title: spec.label, source: data))
                } catch { log("\(m.name): theme \(spec.file) is not usable (\(error))") }
            }
        }
        themes = entries
        applyChosenTheme()

        var merged = ChromeSettings()
        for id in startOrder {
            guard let plugin = live.first(where: { $0.id == id }), let m = plugin.manifest else { continue }
            let wanted = m.contributes.chrome
            guard wanted != ChromeSettings() else { continue }
            guard m.permissions.contains(.window) else { log("\(m.name): changing the window needs the “window” permission"); continue }
            for key in merged.conflicts(with: wanted) { log("\(m.name) and an earlier plugin both set chrome “\(key)”; \(m.name) wins") }
            merged = merged.merging(wanted)
        }
        chrome = merged
    }

    /// True while a running plugin with the `window` permission wants windows to hold several documents: it declares `"tabs": true` or
    /// has called `n4m.window.enableTabs()`. Windows follow it (`.pluginsDidChange`); when it goes false their extra documents each get a window.
    private(set) var tabsEnabled = false
    private var tabRequests: Set<String> = []

    // MARK: editor font

    private var pluginFonts: [(plugin: String, name: String, size: Double)] = []

    /// The font a running plugin asked for (the one that asked last wins); the user's own choice in Format > Font beats it.
    var editorFont: NSFont? {
        pluginFonts.last.flatMap { NSFont(name: $0.name, size: CGFloat($0.size)) }
    }

    func setPluginFont(plugin id: String, name: String, size: Double) {
        pluginFonts.removeAll { $0.plugin == id }
        pluginFonts.append((id, name, size))
        NotificationCenter.default.post(name: .pluginsDidChange, object: nil)
    }

    // MARK: workspace folders

    private static let workspaceKey = "pluginWorkspaces"
    private var workspaces: [String: WorkspaceScope] = [:]

    /// The folders the user opened for a plugin (`n4m.workspace.openFolder()`), kept between launches. Debug runs can set
    /// NOTEPAD_WORKSPACE=/a:/b to start with folders and save nothing.
    func workspace(of id: String) -> WorkspaceScope {
        if let known = workspaces[id] { return known }
        var scope = WorkspaceScope(folders: [])
        if let debug = env["NOTEPAD_WORKSPACE"] {
            debug.split(separator: ":").forEach { scope.add(URL(fileURLWithPath: String($0))) }
        } else {
            let saved = UserDefaults.standard.dictionary(forKey: Self.workspaceKey)?[id] as? [String] ?? []
            saved.forEach { scope.add(URL(fileURLWithPath: $0)) }
        }
        workspaces[id] = scope
        return scope
    }

    func addWorkspaceFolder(_ url: URL, plugin id: String) {
        var scope = workspace(of: id)
        scope.add(url)
        saveWorkspace(scope, of: id)
    }

    func removeWorkspaceFolder(_ url: URL, plugin id: String) {
        var scope = workspace(of: id)
        scope.remove(url)
        saveWorkspace(scope, of: id)
    }

    private func saveWorkspace(_ scope: WorkspaceScope, of id: String) {
        workspaces[id] = scope
        guard env["NOTEPAD_WORKSPACE"] == nil, env["NOTEPAD_PLUGINSDIR"] == nil else { return }
        var all = UserDefaults.standard.dictionary(forKey: Self.workspaceKey) ?? [:]
        all[id] = scope.folders.map(\.path)
        UserDefaults.standard.set(all, forKey: Self.workspaceKey)
    }

    /// `n4m.window.enableTabs(on)`.
    func requestTabs(plugin id: String, on: Bool) {
        if on { tabRequests.insert(id) } else { tabRequests.remove(id) }
        rebuild()
    }

    /// Grammars plugins contribute (`contributes.grammars`), read from their folders. The last plugin turned on wins for a language.
    private func loadGrammars(live: [InstalledPlugin]) {
        var list: [(plugin: String, grammar: SyntaxGrammar)] = []
        for id in startOrder {
            guard let plugin = live.first(where: { $0.id == id }), let m = plugin.manifest else { continue }
            for spec in m.contributes.grammars {
                let url = plugin.folder.appendingPathComponent(spec.file)
                guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= SyntaxGrammar.maxBytes,
                      let data = try? Data(contentsOf: url) else { log("\(m.name): cannot read grammar \(spec.file)"); continue }
                do {
                    let g = try SyntaxGrammar.parse(data)
                    for warning in g.warnings { log("\(m.name): grammar \(spec.file), \(warning)") }
                    list.append((m.id, g.renamed(language: spec.language, extensions: spec.extensions)))
                } catch { log("\(m.name): grammar \(spec.file) is not usable (\(error))") }
            }
        }
        GrammarStore.shared.setContributed(list)
    }

    /// A document with this file extension is in front: start the plugins that wait for its language (`"activate": "onLanguage:x"`,
    /// where x is a grammar's language id or the extension itself).
    func documentLanguageSeen(extension ext: String) {
        guard !ext.isEmpty else { return }
        let language = GrammarStore.shared.registry.language(forExtension: ext)
        for plugin in plugins where started.contains(plugin.id) && runtimes[plugin.id] == nil {
            guard let m = plugin.manifest, m.main != nil, case let .onLanguage(wanted) = m.activate else { continue }
            if wanted == ext.lowercased() || wanted == language { startRuntime(m, folder: plugin.folder) }
        }
    }

    var themeMenuEntries: [(id: String, title: String)] { themes.map { ($0.id, $0.title) } }

    /// nil asks about "no plugin theme".
    func isThemeSelected(_ id: String?) -> Bool {
        let active = themes.first { $0.id == chosenTheme }?.id
        return active == id
    }

    /// `nil` goes back to Light/Dark/System.
    func selectTheme(_ id: String?) {
        chosenTheme = id
        if ProcessInfo.processInfo.environment["NOTEPAD_PLUGINTHEME"] == nil {
            if let id { UserDefaults.standard.set(id, forKey: Self.themeKey) } else { UserDefaults.standard.removeObject(forKey: Self.themeKey) }
        }
        applyChosenTheme()
    }

    private func applyChosenTheme() {
        AppearanceManager.shared.setPluginTheme(themes.first { $0.id == chosenTheme }?.source)
    }

    private static func shortcuts(in entries: [MenuEntry]) -> [Shortcut] {
        entries.flatMap { entry -> [Shortcut] in
            switch entry {
            case let .item(_, _, shortcut, _): return shortcut.map { [$0] } ?? []
            case let .submenu(_, sub): return shortcuts(in: sub)
            default: return []
            }
        }
    }

    private func installKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        guard !bindings.isEmpty else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let context = self.whenContext()
            for binding in self.bindings where binding.shortcut.matches(event) && (binding.when?.evaluate(context) ?? true) {
                self.runCommand(binding.command)
                return nil
            }
            return event
        }
    }

    func whenContext() -> [String: String] {
        let controller = ActionRouter.shared.activeController
        let textView = controller?.editor.focusView
        let focused = textView != nil && NSApp.keyWindow?.firstResponder === textView
        let selected = controller?.editor.large.map { !$0.document.selection.isEmpty } ?? ((controller?.editor.textView.selectedRange().length ?? 0) > 0)
        return ["editorFocus": focused ? "true" : "false", "hasSelection": selected ? "true" : "false",
                "documentDirty": controller?.doc.isDirty == true ? "true" : "false",
                "language": controller?.doc.url?.pathExtension.lowercased() ?? ""]
    }

    // MARK: status items

    func setStatusItem(plugin: String, id: String, text: String, tooltip: String) {
        let align = plugins.first { $0.id == plugin }?.manifest?.contributes.statusItems.first { $0.id == id }?.align ?? .right
        if let i = statusItems.firstIndex(where: { $0.plugin == plugin && $0.id == id }) {
            if text.isEmpty { statusItems.remove(at: i) } else { statusItems[i].text = text; statusItems[i].tooltip = tooltip }
        } else if !text.isEmpty {
            statusItems.append(PluginStatusItem(plugin: plugin, id: id, text: text, tooltip: tooltip, align: align))
        }
        NotificationCenter.default.post(name: .pluginsDidChange, object: nil)
    }

    func statusItemClicked(plugin: String, id: String) { runtimes[plugin]?.emit("ui.statusItemClick", ["id": id]) }

    // MARK: events from engines

    /// Called on the main thread by a plugin's bridge.
    func runtimeEvent(plugin: String, kind: PluginEventKind) {
        if kind == .state { rebuild() } else { NotificationCenter.default.post(name: .pluginLogDidChange, object: nil) }
    }

    func emit(to plugin: String, _ event: String, _ payload: [String: Any]) { runtimes[plugin]?.emit(event, payload) }

    func emitToAll(_ event: String, _ payload: [String: Any]) { runtimes.values.forEach { $0.emit(event, payload) } }

    // MARK: log and reports

    func log(_ line: String) {
        managerLog.append(line)
        if managerLog.count > 200 { managerLog.removeFirst(managerLog.count - 200) }
        NotificationCenter.default.post(name: .pluginLogDidChange, object: nil)
    }

    var logText: String {
        var lines = managerLog.map { "[app] \($0)" }
        for id in runtimes.keys.sorted() { lines += (runtimes[id]?.logLines ?? []).map { "[\(id)] \($0)" } }
        return lines.joined(separator: "\n")
    }

    /// Debug hook output: one line per plugin, then how many engines exist.
    func report() -> String {
        var lines = plugins.map { "\($0.id) | \(status(of: $0).text)" }
        lines.append("engines=\(PluginRuntime.liveCount)")
        lines += (NSApp.delegate as? AppDelegate)?.windowSummary ?? []
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: menu actions

    private func perform(_ action: AppAction) {
        switch action {
        case .pluginManager: PluginManagerWindow.shared.show()
        case .pluginLog: PluginLogWindow.shared.show()
        case .pluginReload: reload()
        case .pluginOpenFolder:
            try? FileManager.default.createDirectory(at: pluginsFolder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(pluginsFolder)
        case .pluginInstall: installFromPanel()
        default: break
        }
    }

    private func installFromPanel() {
        let panel = NSOpenPanel()
        panel.title = "Install Plugin"
        panel.message = "Choose a plugin file (.n4mplugin) or a plugin folder. It stays off until you turn it on."
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let id = try install(from: url)
            PluginManagerWindow.shared.show(selecting: id)
        } catch is CancellationError {
        } catch {
            let alert = NSAlert()
            alert.messageText = "Cannot install this plugin"
            alert.informativeText = Self.describe(error)
            alert.runModal()
        }
    }

    // MARK: hot reload

    /// Folder plugins that are on reload themselves when a file in them changes.
    private func updateReloadTimer() {
        reloadTimer?.invalidate()
        reloadTimer = nil
        guard !started.isEmpty else { return }
        reloadTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.checkForEdits() }
    }

    private func checkForEdits() {
        for plugin in plugins where started.contains(plugin.id) {
            let now = Self.stamp(of: plugin.folder)
            if let before = stamps[plugin.id], before != now {
                log("\(plugin.name) changed on disk: reloading")
                reload()
                return
            }
        }
    }

    private static func stamp(of folder: URL) -> Int {
        var hasher = Hasher()
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles])
        var count = 0
        while let url = walker?.nextObject() as? URL, count < 500 {
            let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            hasher.combine(url.lastPathComponent)
            hasher.combine(v?.contentModificationDate)
            hasher.combine(v?.fileSize)
            count += 1
        }
        return hasher.finalize()
    }
}

extension Shortcut {
    /// Whether a key-down event is this shortcut.
    func matches(_ event: NSEvent) -> Bool {
        var wanted: NSEvent.ModifierFlags = []
        if command { wanted.insert(.command) }
        if option { wanted.insert(.option) }
        if shift { wanted.insert(.shift) }
        if control { wanted.insert(.control) }
        guard event.modifierFlags.intersection([.command, .option, .shift, .control]) == wanted else { return false }
        if key.count == 1 { return event.charactersIgnoringModifiers?.lowercased() == key }
        let codes: [String: [UInt16]] = ["enter": [36, 76], "tab": [48], "escape": [53], "space": [49], "up": [126], "down": [125], "left": [123],
                                          "right": [124], "backspace": [51], "delete": [117],
                                          "f1": [122], "f2": [120], "f3": [99], "f4": [118], "f5": [96], "f6": [97], "f7": [98], "f8": [100],
                                          "f9": [101], "f10": [109], "f11": [103], "f12": [111]]
        return codes[key]?.contains(event.keyCode) ?? false
    }
}


extension MenuModel {
    /// The menus as this app shows them: plugin contributions and themes applied. `listing` also fills in the installed skins and
    /// recent files (done when a menu opens, so they are current).
    static func appMenus(listing: Bool = false) -> [MenuSpec] {
        #if DEVKIT
        let offersDevKit = false
        #else
        let offersDevKit = true
        #endif
        return menus(skinNames: listing ? SkinStore.shared.installedNames : [], recentPaths: listing ? ActionRouter.recentPaths : [],
              themes: PluginManager.shared.themeMenuEntries, offersDevKit: offersDevKit, plugins: PluginManager.shared.menuContributions)
    }
}
