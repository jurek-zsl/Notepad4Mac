import AppKit
import NotepadCore

extension Notification.Name {
    static let themeDidChange = Notification.Name("Notepad4Mac.themeDidChange")
}

extension RGB {
    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }
}

/// Owns the Light/Dark/System preference and the resolved Theme. Every custom view reads `theme`
/// when it draws and redraws on `.themeDidChange`.
final class AppearanceManager {
    static let shared = AppearanceManager()
    private static let defaultsKey = "appearance"

    /// Debug hooks switch this off so test runs do not rewrite the user's saved preference.
    var persistsPreference = true
    private var observation: NSKeyValueObservation?

    var preference: AppearancePreference {
        didSet {
            if persistsPreference { UserDefaults.standard.set(preference.rawValue, forKey: Self.defaultsKey) }
            applyAppAppearance()
            themeInputsChanged()
        }
    }

    private var cachedTheme: Theme?

    /// The Light/Dark/System theme, or the active skin's theme (built on top of it, so low-contrast skins fall back to it).
    var theme: Theme {
        if let cachedTheme { return cachedTheme }
        let base = Theme.resolve(preference, systemIsDark: systemIsDark)
        let resolved = SkinStore.shared.theme(fallback: base) ?? base
        cachedTheme = resolved
        return resolved
    }

    /// Call after anything the theme depends on changed (preference, system appearance, active skin).
    func themeInputsChanged() {
        cachedTheme = nil
        NotificationCenter.default.post(name: .themeDidChange, object: nil)
    }

    private var systemIsDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.defaultsKey)
        preference = raw.flatMap(AppearancePreference.init(rawValue:)) ?? .system
        applyAppAppearance()
        observation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            guard let self, self.preference == .system else { return }
            self.themeInputsChanged()
        }
    }

    /// System sheets and alerts follow the chosen appearance (nil = follow macOS).
    private func applyAppAppearance() {
        switch preference {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
