import AppKit
import Sparkle

/// Updates through Sparkle: Edit > Check for Updates… and Edit > Automatically Check for Updates.
///
/// Only a build that carries Sparkle's settings in its Info.plist (the app bundle made by `Scripts/build-app.sh`) does anything;
/// a bare `swift run` binary has none, so both menu items are greyed out there. Automatic checks are off until the user turns
/// them on, so the app makes no network connection on its own.
///
/// Each architecture has its own feed (`appcast-arm64.xml`, `appcast-x86_64.xml`), so an Apple Silicon Mac is only offered the Apple Silicon
/// download and an Intel Mac the Intel one. The architecture is the one this slice of the program was compiled for, so a universal
/// build on an Apple Silicon Mac also reads the Apple Silicon feed and so moves to the smaller download on its next update.
final class Updater {
    static let shared = Updater()
    private var controller: SPUStandardUpdaterController?
    private let feed = FeedChooser()

    private init() {}

    /// NOTEPAD_NOUPDATER=1 keeps the updater out of test runs.
    func start() {
        let info = Bundle.main.infoDictionary ?? [:]
        guard controller == nil, info["SUFeedURL"] != nil, info["SUPublicEDKey"] != nil,
              ProcessInfo.processInfo.environment["NOTEPAD_NOUPDATER"] == nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: feed, userDriverDelegate: nil)
    }

    var isAvailable: Bool { controller != nil }
    var canCheck: Bool { controller?.updater.canCheckForUpdates ?? false }

    func checkForUpdates() { controller?.checkForUpdates(nil) }

    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }
}

/// Picks the update feed for this build's architecture.
private final class FeedChooser: NSObject, SPUUpdaterDelegate {
    #if arch(arm64)
    static let arch = "arm64"
    #else
    static let arch = "x86_64"
    #endif

    /// `N4MFeedBase` in Info.plist moves the feeds to another folder; only update tests use it.
    static func feedURL(base: String?) -> String {
        #if DEVKIT
        let name = "devkit-appcast"
        #else
        let name = "appcast"
        #endif
        let folder = base ?? "https://github.com/jurek-zsl/Notepad4Mac/releases/latest/download"
        return "\(folder)/\(name)-\(arch).xml"
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        Self.feedURL(base: Bundle.main.infoDictionary?["N4MFeedBase"] as? String)
    }
}
