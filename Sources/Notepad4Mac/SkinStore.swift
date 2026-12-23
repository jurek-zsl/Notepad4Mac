import AppKit
import NotepadCore

/// Owns the skins folder, which skin is active, and its persistence. Nothing is read until a skin is selected.
final class SkinStore {
    static let shared = SkinStore()
    private static let selectionKey = "skin"
    private static let seededKey = "skinsSeededV2"   // version 1.0's one-time flag; read only to migrate
    private static let seededNamesKey = "skinsSeededNames"
    private static let artChoicesKey = "skinArtChoices"
    /// Largest `.wsz` file read from disk (the zip reader separately limits what it inflates).
    private static let maxFileBytes = 64 * 1024 * 1024

    /// Debug hooks switch this off so test runs do not rewrite the user's saved choice.
    var persists = true

    /// "Show Skin Art", remembered per skin (by file name). A Winamp skin's pictures are off until asked for; an
    /// `.npsz` skin's are on, because its author made them for this app.
    var showsArt: Bool {
        get { (selectedName.flatMap { artChoices[$0] } ?? unnamedArtChoice) ?? defaultShowsArt }
        set {
            guard newValue != showsArt else { return }
            if let name = selectedName {
                artChoices[name] = newValue
                if persists { UserDefaults.standard.set(artChoices, forKey: Self.artChoicesKey) }
            } else { unnamedArtChoice = newValue }
            AppearanceManager.shared.themeInputsChanged()
        }
    }
    private var artChoices = UserDefaults.standard.dictionary(forKey: "skinArtChoices") as? [String: Bool] ?? [:]
    private var unnamedArtChoice: Bool?   // a skin applied from a file for this run only (debug hook)
    private var defaultShowsArt: Bool { package?.format == .npsz }
    /// True when the active skin has pictures to show (so the menu item means something).
    var hasBackdropArt: Bool { art?.hasBackdrop ?? false }

    private(set) var selectedName: String?
    private(set) var package: SkinPackage?
    private(set) var art: SkinArt?
    var isActive: Bool { package != nil }

    // MARK: previewing

    /// What was in effect before a hover preview started; nil when nothing is being previewed.
    private var beforePreview: (package: SkinPackage?, art: SkinArt?, name: String?)?
    private var previewCache: [String: (SkinPackage, SkinArt)] = [:]
    private static let maxPreviewFileBytes = 8 * 1024 * 1024

    /// Shows a skin without choosing it: nothing is saved, and `endPreview` brings the real look back. Used while the pointer
    /// rests on a skin in the Skins menu. A skin that cannot be loaded (or is large) is simply not previewed.
    func preview(name: String) {
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), let format = SkinFormat.format(ofFileName: name) else { return }
        if beforePreview == nil, name == selectedName { return }          // already showing it
        if beforePreview != nil, name == beforePreview?.name { endPreview(); return }
        let loaded: (SkinPackage, SkinArt)
        if let cached = previewCache[name] {
            loaded = cached
        } else {
            let url = Self.folderURL.appendingPathComponent(name)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? Int.max
            guard size <= Self.maxPreviewFileBytes, let package = try? Self.load(url, format: format) else { return }
            if previewCache.count >= 8 { previewCache.removeAll() }
            loaded = (package, SkinArt(package: package))
            previewCache[name] = loaded
        }
        if beforePreview == nil { beforePreview = (package, art, selectedName) }
        package = loaded.0; art = loaded.1; selectedName = name
        AppearanceManager.shared.themeInputsChanged()
    }

    func endPreview() {
        guard let before = beforePreview else { return }
        beforePreview = nil
        package = before.package; art = before.art; selectedName = before.name
        AppearanceManager.shared.themeInputsChanged()
    }

    static var folderURL: URL { AppPaths.support.appendingPathComponent("Skins", isDirectory: true) }

    /// Installed skins as file names (`Phosphor.npsz`, `spider5.wsz`), case-insensitively sorted. The name is the identity,
    /// so the same name in both formats stays distinguishable.
    var installedNames: [String] {
        #if DEVKIT
        if DevKitController.shared.project != nil { return [] }   // the preview shows the project and nothing else
        #endif
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folderURL, includingPropertiesForKeys: nil)) ?? []
        return files.filter { SkinFormat(fileExtension: $0.pathExtension) != nil }
            .map { $0.lastPathComponent }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func theme(fallback: Theme) -> Theme? { package?.theme(fallback: fallback) }

    // MARK: choosing

    /// Loads and applies a skin from the skins folder, by file name. On failure the current look is kept and the error thrown.
    func select(name: String) throws {
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), let format = SkinFormat.format(ofFileName: name) else { throw SkinError.notASkin }
        let url = Self.folderURL.appendingPathComponent(name)
        let loaded = try Self.load(url, format: format)
        apply(loaded, name: name)
        startWatching(url)
        if persists { UserDefaults.standard.set(name, forKey: Self.selectionKey) }
    }

    /// Debug: applies a skin file from anywhere, without saving the choice.
    func selectFile(at url: URL) throws {
        apply(try Self.load(url, format: SkinFormat.format(ofFileName: url.lastPathComponent) ?? .wsz), name: nil)
        startWatching(url)
    }

    func deselect() {
        beforePreview = nil
        startWatching(nil)
        package = nil; art = nil; selectedName = nil
        if persists { UserDefaults.standard.removeObject(forKey: Self.selectionKey) }
        AppearanceManager.shared.themeInputsChanged()
    }

    /// At launch: re-applies the saved skin. A missing or corrupt one is forgotten silently (back to Default).
    func restoreSelection() {
        guard persists, !isActive, let saved = UserDefaults.standard.string(forKey: Self.selectionKey) else { return }
        do { try select(name: Self.resolve(saved)) } catch { UserDefaults.standard.removeObject(forKey: Self.selectionKey) }
    }

    private func apply(_ loaded: SkinPackage, name: String?) {
        beforePreview = nil   // choosing a skin replaces any preview
        package = loaded
        art = SkinArt(package: loaded)
        selectedName = name
        AppearanceManager.shared.themeInputsChanged()
    }

    #if DEVKIT
    /// Shows the skin of the open project. It has no name, and nothing is saved.
    func showProject(_ project: SkinPackage) { apply(project, name: nil) }
    func endProject() { deselect() }
    #endif

    // MARK: live reload

    private var watchTimer: Timer?
    private var watchedURL: URL?
    private var watcher = FileChangeWatcher(initial: nil)

    /// Polls the active skin file (one `stat` every 0.6 s) so a skin that is saved again, for example by
    /// `Scripts/pack-skin.sh`, shows up in the open windows without choosing it again.
    private func startWatching(_ url: URL?) {
        watchTimer?.invalidate()
        watchTimer = nil
        watchedURL = url
        guard let url else { return }
        watcher = FileChangeWatcher(initial: FileStamp(url: url))
        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.checkForChange() }
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
    }

    private func checkForChange() {
        guard let url = watchedURL, beforePreview == nil else { return }   // a hover preview is showing: look again next tick
        guard watcher.observe(FileStamp(url: url)), let format = SkinFormat.format(ofFileName: url.lastPathComponent) else { return }
        do {
            let loaded = try Self.load(url, format: format)
            previewCache[url.lastPathComponent] = nil
            apply(loaded, name: selectedName)
        } catch {
            NSLog("Notepad4Mac: skin %@ was saved but could not be read, keeping the previous version: %@", url.lastPathComponent, "\(error)")
        }
    }

    /// Older versions saved the name without its extension (always a `.wsz`).
    private static func resolve(_ saved: String) -> String {
        if SkinFormat.format(ofFileName: saved) != nil { return saved }
        for format in [SkinFormat.wsz, .npsz] {
            let candidate = saved + "." + format.fileExtension
            if FileManager.default.fileExists(atPath: folderURL.appendingPathComponent(candidate).path) { return candidate }
        }
        return saved
    }

    private static func load(_ url: URL, format: SkinFormat) throws -> SkinPackage {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size <= maxFileBytes else { throw SkinError.zip(.tooLarge) }
        return try SkinPackage(archiveData: Data(contentsOf: url), format: format)
    }

    // MARK: installing

    /// Validates `url` as a skin and, only if it is usable, copies it into the skins folder (replacing a same-named file).
    /// A `.npsz` stays a `.npsz`; anything else (`.wsz`, `.zip`) is treated as a Winamp skin. Returns the stored file name.
    @discardableResult
    func install(from url: URL) throws -> String {
        let format = SkinFormat.format(ofFileName: url.lastPathComponent) ?? .wsz
        _ = try Self.load(url, format: format)
        let fileName = url.deletingPathExtension().lastPathComponent + "." + format.fileExtension
        guard !fileName.contains(":"), !fileName.contains("/") else { throw SkinError.notASkin }   // could be stored but never selected
        let fm = FileManager.default
        try fm.createDirectory(at: Self.folderURL, withIntermediateDirectories: true)
        try Data(contentsOf: url).write(to: Self.folderURL.appendingPathComponent(fileName), options: .atomic)
        previewCache[fileName] = nil
        return fileName
    }

    /// Copies the skins shipped inside the app into the skins folder, each one once (see `SkinSeeding`). Does nothing
    /// if this build ships no skins.
    func seedBundledSkins() {
        let defaults = UserDefaults.standard
        guard let bundled = Bundle.main.resourceURL?.appendingPathComponent("Skins", isDirectory: true),
              let found = try? FileManager.default.contentsOfDirectory(at: bundled, includingPropertiesForKeys: nil) else { return }
        let files = found.filter { SkinFormat(fileExtension: $0.pathExtension) != nil }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var seeded = Set(defaults.stringArray(forKey: Self.seededNamesKey) ?? [])
        if seeded.isEmpty, defaults.bool(forKey: Self.seededKey) { seeded = Set(SkinSeeding.originalNames) }   // version 1.0 seeded these three
        let plan = SkinSeeding.plan(bundled: files.map { $0.lastPathComponent }, alreadySeeded: seeded, existing: installedNames)
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.folderURL, withIntermediateDirectories: true)
        for file in files where plan.copy.contains(file.lastPathComponent) {
            try? fm.copyItem(at: file, to: Self.folderURL.appendingPathComponent(file.lastPathComponent))
        }
        defaults.set(plan.seeded.sorted(), forKey: Self.seededNamesKey)
    }
}
