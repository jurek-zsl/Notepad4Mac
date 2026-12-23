import Foundation

/// Where this app keeps its files. Notepad4Mac DevKit is built from the same code but has its own folder, so nothing done in it
/// reaches the skins, plugins and unsaved text of the everyday app.
enum AppPaths {
    private static let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]

    #if DEVKIT
    /// DEVKIT_SUPPORT moves it for tests.
    static let support: URL = {
        if let dir = ProcessInfo.processInfo.environment["DEVKIT_SUPPORT"] { return URL(fileURLWithPath: dir, isDirectory: true) }
        return applicationSupport.appendingPathComponent("Notepad4Mac DevKit", isDirectory: true)
    }()

    /// The everyday app's folder. Only "Install in Notepad4Mac" writes there; DEVKIT_EVERYDAYSUPPORT moves it for tests.
    static let everydaySupport: URL = {
        if let dir = ProcessInfo.processInfo.environment["DEVKIT_EVERYDAYSUPPORT"] { return URL(fileURLWithPath: dir, isDirectory: true) }
        return applicationSupport.appendingPathComponent("Notepad4Mac", isDirectory: true)
    }()
    #else
    static let support = applicationSupport.appendingPathComponent("Notepad4Mac", isDirectory: true)
    #endif
}
