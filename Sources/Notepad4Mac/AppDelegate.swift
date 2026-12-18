import AppKit
import NotepadCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controllers: [NotepadWindowController] = []
    /// Set when the system handed us files before launch finished (`notepad4mac file.txt`, double-click): those win over
    /// bringing back last time's files.
    private var openedFilesAtLaunch = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        DebugHooks.applyEnvironmentAppearance()
        SkinStore.shared.seedBundledSkins()
        SkinStore.shared.restoreSelection()
        PluginManager.shared.start()
        NSApp.mainMenu = ActionRouter.shared.buildMainMenu()
        NotificationCenter.default.addObserver(forName: .pluginsDidChange, object: nil, queue: .main) { _ in
            NSApp.mainMenu = ActionRouter.shared.buildMainMenu()
        }
        DebugHooks.schedulePluginReport()
        restoreRecoveredDocuments()
        reopenLastSession()
        if controllers.isEmpty { newWindow() }
        GlobalHotKey.shared.onPressed = { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.newWindow()
        }
        if AppSettings.globalHotkey, !GlobalHotKey.shared.register() { AppSettings.globalHotkey = false }   // another app owns the keys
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
            guard let self else { return }
            // Closing the last window ends the app, so what is open now (including that window) is what to bring back.
            let remaining = self.controllers.filter { $0 !== controller }
            AppSettings.lastSession = Self.sessionPaths(remaining.isEmpty ? self.controllers : remaining)
            self.controllers.removeAll { $0 === controller }
        }
        DebugHooks.install(for: controller)
        return controller
    }

    func controller(showing url: URL) -> NotepadWindowController? {
        controllers.first { $0.doc.url?.standardizedFileURL == url.standardizedFileURL }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if controllers.isEmpty { openedFilesAtLaunch = true }
        let target = ActionRouter.shared.activeController ?? controllers.last ?? newWindow()
        target.documentIO.open(urls: urls)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for controller in controllers where !controller.confirmClose() { return .terminateCancel }
        // Every document was saved or knowingly discarded, so nothing is left to recover.
        controllers.forEach { $0.discardRecovery() }
        if !controllers.isEmpty { AppSettings.lastSession = Self.sessionPaths(controllers) }   // not when the last window already closed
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

    /// Saved files in the windows that are open (untitled ones have nothing to reopen).
    private static func sessionPaths(_ list: [NotepadWindowController]) -> [String] { list.compactMap { $0.doc.url?.path } }

    /// Brings back the files that were open when the app last closed, unless we were started to open particular files.
    private func reopenLastSession() {
        guard AppSettings.reopenLastFiles, !openedFilesAtLaunch else { return }
        let paths = SessionRestore.pathsToReopen(saved: AppSettings.lastSession, alreadyOpen: controllers.compactMap { $0.doc.url?.path }) { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }
        guard !paths.isEmpty else { return }
        let target = controllers.first { $0.isPristine } ?? newWindow()
        target.documentIO.open(urls: paths.map { URL(fileURLWithPath: $0) })
    }

    func setGlobalHotkey(_ on: Bool) {
        if on {
            guard GlobalHotKey.shared.register() else {
                let alert = NSAlert()
                alert.messageText = "The hotkey is taken"
                alert.informativeText = "Another app already uses Control-Option-N, so it cannot be used for new windows."
                alert.runModal()
                return
            }
        } else {
            GlobalHotKey.shared.unregister()
        }
        AppSettings.globalHotkey = on
    }

    /// With the hotkey on the app keeps running with no windows, so the hotkey has something to answer.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !AppSettings.globalHotkey }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if controllers.isEmpty { newWindow() }   // clicked in the Dock while it has no windows
        return true
    }
}
