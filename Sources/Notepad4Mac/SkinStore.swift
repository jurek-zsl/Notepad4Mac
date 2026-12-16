import AppKit
import NotepadCore

/// Owns the skins folder, which skin is active, and its persistence. Nothing is read until a skin is selected.
final class SkinStore {
    static let shared = SkinStore()
    private static let selectionKey = "skin"
    private static let seededKey = "skinsSeededV2"   // V2: the bundled skins are .npsz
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

    static var folderURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notepad4Mac/Skins", isDirectory: true)
    }

    /// Installed skins as file names (`Phosphor.npsz`, `spider5.wsz`), case-insensitively sorted. The name is the identity,
    /// so the same name in both formats stays distinguishable.
    var installedNames: [String] {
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
        let loaded = try Self.load(Self.folderURL.appendingPathComponent(name), format: format)
        apply(loaded, name: name)
        if persists { UserDefaults.standard.set(name, forKey: Self.selectionKey) }
    }

    /// Debug: applies a skin file from anywhere, without saving the choice.
    func selectFile(at url: URL) throws {
        apply(try Self.load(url, format: SkinFormat.format(ofFileName: url.lastPathComponent) ?? .wsz), name: nil)
    }

    func deselect() {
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
        package = loaded
        art = SkinArt(package: loaded)
        selectedName = name
        AppearanceManager.shared.themeInputsChanged()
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
        return fileName
    }

    /// Copies the skins shipped inside the app into the skins folder, once. Does nothing (and does not use up the
    /// one-time flag) if this build ships no skins.
    func seedBundledSkins() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.seededKey),
              let bundled = Bundle.main.resourceURL?.appendingPathComponent("Skins", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(at: bundled, includingPropertiesForKeys: nil) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.folderURL, withIntermediateDirectories: true)
        for file in files where SkinFormat(fileExtension: file.pathExtension) != nil {
            let destination = Self.folderURL.appendingPathComponent(file.lastPathComponent)
            if !fm.fileExists(atPath: destination.path) { try? fm.copyItem(at: file, to: destination) }
        }
        defaults.set(true, forKey: Self.seededKey)
    }
}
