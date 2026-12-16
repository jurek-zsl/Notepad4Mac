import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controllers: [NotepadWindowController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        DebugHooks.applyEnvironmentAppearance()
        installMinimalMainMenu()
        newWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func newWindow() {
        let controller = NotepadWindowController()
        controllers.append(controller)
        controller.showWindow(nil)
        DebugHooks.install(for: controller)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Temporary: just enough for Cmd+Q until the model-driven main menu arrives in Task 10.
    private func installMinimalMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Notepad4Mac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = main
    }
}
