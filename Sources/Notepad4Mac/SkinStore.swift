import AppKit
import NotepadCore

/// Owns the skins folder, which skin is active, and its persistence. Nothing is read until a skin is selected.
final class SkinStore {
    static let shared = SkinStore()
    private static let selectionKey = "skin"
    private static let seededKey = "skinsSeeded"
    private static let showArtKey = "skinArt"
    /// Largest `.wsz` file read from disk (the zip reader separately limits what it inflates).
    private static let maxFileBytes = 64 * 1024 * 1024

    /// Debug hooks switch this off so test runs do not rewrite the user's saved choice.
    var persists = true

    /// "Show Skin Art": the skin's player and equaliser pictures behind the text. On unless the user turned it off.
    var showsArt = UserDefaults.standard.object(forKey: "skinArt") as? Bool ?? true {
        didSet {
            guard showsArt != oldValue else { return }
            if persists { UserDefaults.standard.set(showsArt, forKey: Self.showArtKey) }
            AppearanceManager.shared.themeInputsChanged()
        }
    }
    /// True when the active skin has art to show (so the menu item means something).
    var hasBackdropArt: Bool { art?.hasBackdrop ?? false }

    private(set) var selectedName: String?
    private(set) var package: SkinPackage?
    private(set) var art: SkinArt?
    var isActive: Bool { package != nil }

    static var folderURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notepad4Mac/Skins", isDirectory: true)
    }

    /// Installed skin names (file name without `.wsz`), case-insensitively sorted.
    var installedNames: [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folderURL, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "wsz" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func theme(fallback: Theme) -> Theme? { package?.theme(fallback: fallback) }

    // MARK: choosing

    /// Loads and applies the named skin from the skins folder. On failure the current look is kept and the error thrown.
    func select(name: String) throws {
        guard !name.isEmpty, !name.contains("/"), !name.contains(":") else { throw SkinError.notASkin }
        let loaded = try Self.load(Self.folderURL.appendingPathComponent(name + ".wsz"))
        apply(loaded, name: name)
        if persists { UserDefaults.standard.set(name, forKey: Self.selectionKey) }
    }

    /// Debug: applies a skin file from anywhere, without saving the choice.
    func selectFile(at url: URL) throws {
        apply(try Self.load(url), name: nil)
    }

    func deselect() {
        package = nil; art = nil; selectedName = nil
        if persists { UserDefaults.standard.removeObject(forKey: Self.selectionKey) }
        AppearanceManager.shared.themeInputsChanged()
    }

    /// At launch: re-applies the saved skin. A missing or corrupt one is forgotten silently (back to Default).
    func restoreSelection() {
        guard persists, !isActive, let name = UserDefaults.standard.string(forKey: Self.selectionKey) else { return }
        do { try select(name: name) } catch { UserDefaults.standard.removeObject(forKey: Self.selectionKey) }
    }

    private func apply(_ loaded: SkinPackage, name: String?) {
        package = loaded
        art = SkinArt(package: loaded)
        selectedName = name
        AppearanceManager.shared.themeInputsChanged()
    }

    private static func load(_ url: URL) throws -> SkinPackage {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size <= maxFileBytes else { throw SkinError.zip(.tooLarge) }
        return try SkinPackage(archiveData: Data(contentsOf: url))
    }

    // MARK: installing

    /// Validates `url` as a skin and, only if it is usable, copies it into the skins folder (replacing a same-named file).
    @discardableResult
    func install(from url: URL) throws -> String {
        _ = try Self.load(url)
        let name = url.deletingPathExtension().lastPathComponent
        let fm = FileManager.default
        try fm.createDirectory(at: Self.folderURL, withIntermediateDirectories: true)
        let destination = Self.folderURL.appendingPathComponent(name + ".wsz")
        try Data(contentsOf: url).write(to: destination, options: .atomic)
        return name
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
        for file in files where file.pathExtension.lowercased() == "wsz" {
            let destination = Self.folderURL.appendingPathComponent(file.lastPathComponent)
            if !fm.fileExists(atPath: destination.path) { try? fm.copyItem(at: file, to: destination) }
        }
        defaults.set(true, forKey: Self.seededKey)
    }
}
