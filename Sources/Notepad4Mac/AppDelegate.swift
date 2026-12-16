import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controllers: [NotepadWindowController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        DebugHooks.applyEnvironmentAppearance()
        SkinStore.shared.seedBundledSkins()
        SkinStore.shared.restoreSelection()
        NSApp.mainMenu = ActionRouter.shared.buildMainMenu()
        restoreRecoveredDocuments()
        if controllers.isEmpty { newWindow() }
        NSApp.activate(ignoringOtherApps: true)
        // Launch-time measurement hook: quit as soon as the first window is on screen.
        if ProcessInfo.processInfo.environment["NOTEPAD_EXIT_AFTER_SHOW"] != nil {
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    @discardableResult
    func newWindow() -> NotepadWindowController {
        let isFirst = controllers.isEmpty
        let controller = NotepadWindowController(restoreFrame: isFirst)
        controllers.append(controller)
        if !isFirst, let top = ActionRouter.shared.activeController?.window {
            controller.window?.setFrameTopLeftPoint(controller.window!.cascadeTopLeft(from: NSPoint(x: top.frame.minX, y: top.frame.maxY)))
        }
        controller.showWindow(nil)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: controller.window, queue: .main) { [weak self, weak controller] _ in
            self?.controllers.removeAll { $0 === controller }
        }
        DebugHooks.install(for: controller)
        return controller
    }

    func controller(showing url: URL) -> NotepadWindowController? {
        controllers.first { $0.doc.url?.standardizedFileURL == url.standardizedFileURL }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let target = ActionRouter.shared.activeController ?? controllers.last ?? newWindow()
        target.documentIO.open(urls: urls)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for controller in controllers where !controller.confirmClose() { return .terminateCancel }
        // Every document was saved or knowingly discarded, so nothing is left to recover.
        controllers.forEach { $0.discardRecovery() }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) { NotepadWindowController.flushRecovery() }

    /// Text that was still unsaved when the app last stopped without a normal quit comes back as unsaved documents.
    private func restoreRecoveredDocuments() {
        for snapshot in NotepadWindowController.recovery.loadAll() {
            if snapshot.text.isEmpty && snapshot.path == nil {
                NotepadWindowController.recovery.remove(id: snapshot.id)
                continue
            }
            let target = controllers.first { $0.isPristine } ?? newWindow()
            target.restore(snapshot)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
