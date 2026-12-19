import AppKit
import Sparkle

/// Updates through Sparkle: Edit > Check for Updates… and Edit > Automatically Check for Updates.
///
/// Only a build that carries Sparkle's settings in its Info.plist (the app bundle made by `Scripts/build-app.sh`) does anything;
/// a bare `swift run` binary has none, so both menu items are greyed out there. Automatic checks are off until the user turns
/// them on, so the app makes no network connection on its own.
final class Updater {
    static let shared = Updater()
    private var controller: SPUStandardUpdaterController?

    private init() {}

    /// NOTEPAD_NOUPDATER=1 keeps the updater out of test runs.
    func start() {
        let info = Bundle.main.infoDictionary ?? [:]
        guard controller == nil, info["SUFeedURL"] != nil, info["SUPublicEDKey"] != nil,
              ProcessInfo.processInfo.environment["NOTEPAD_NOUPDATER"] == nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    var isAvailable: Bool { controller != nil }
    var canCheck: Bool { controller?.updater.canCheckForUpdates ?? false }

    func checkForUpdates() { controller?.checkForUpdates(nil) }

    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }
}
