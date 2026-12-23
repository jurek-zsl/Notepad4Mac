import AppKit
import NotepadCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controllers: [NotepadWindowController] = []
    /// One line per window with its documents (`*` marks the selected one, `!` unsaved), for the debug report.
    var windowSummary: [String] {
        controllers.map { c in "window: " + c.tabs.tabs.map { $0.title + ($0.id == c.tabs.selectedID ? "*" : "") + ($0.isDirty ? "!" : "") }.joined(separator: ", ") + (c.tabsEnabled ? " [tabs]" : "") }
    }
    #if DEVKIT
    var firstController: NotepadWindowController? { controllers.first }
    #endif
    /// Set when the system handed us files before launch finished (`notepad4mac file.txt`, double-click): those win over
    /// bringing back last time's files.
    private var openedFilesAtLaunch = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        DebugHooks.applyEnvironmentAppearance()
        #if !DEVKIT   // the DevKit shows the open project, never a skin or files from last time
        SkinStore.shared.seedBundledSkins()
        SkinStore.shared.restoreSelection()
        #endif
        PluginManager.shared.start()
        Updater.shared.start()
        NSApp.mainMenu = ActionRouter.shared.buildMainMenu()
        NotificationCenter.default.addObserver(forName: .pluginsDidChange, object: nil, queue: .main) { _ in
            NSApp.mainMenu = ActionRouter.shared.buildMainMenu()
        }
        DebugHooks.schedulePluginReport()
        restoreRecoveredDocuments()
        #if DEVKIT
        if controllers.isEmpty { newWindow() }
        DevKitController.shared.start()
        #else
        reopenLastSession()
        if controllers.isEmpty { newWindow() }
        GlobalHotKey.shared.onPressed = { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.newWindow()
        }
        if AppSettings.globalHotkey, !GlobalHotKey.shared.register() { AppSettings.globalHotkey = false }   // another app owns the keys
        #endif
        #if DEVKIT
        if !DevKitController.startsQuietly { NSApp.activate(ignoringOtherApps: true) }
        #else
        NSApp.activate(ignoringOtherApps: true)
        #endif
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
            AppSettings.lastSessionWindows = Self.sessionWindows(remaining.isEmpty ? self.controllers : remaining)
            self.controllers.removeAll { $0 === controller }
        }
        DebugHooks.install(for: controller)
        return controller
    }

    func controller(showing url: URL) -> NotepadWindowController? {
        controllers.first { $0.isShowing(url) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if controllers.isEmpty { openedFilesAtLaunch = true }
        let target = ActionRouter.shared.activeController ?? controllers.last ?? newWindow()
        target.documentIO.open(urls: urls)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for controller in controllers where !controller.confirmClose() { return .terminateCancel }
        #if DEVKIT
        guard DevKitController.shared.confirmClose() else {
            if controllers.isEmpty { DevKitController.shared.showPreview() }   // its last window is already gone
            return .terminateCancel
        }
        DevKitController.shared.willQuit()
        #endif
        // Every document was saved or knowingly discarded, so nothing is left to recover.
        controllers.forEach { $0.discardRecovery() }
        if !controllers.isEmpty { AppSettings.lastSessionWindows = Self.sessionWindows(controllers) }   // not when the last window already closed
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
        for journal in LargeEditor.recovery.loadAll() {
            guard let document = try? LargeDocument(restoring: journal, in: LargeEditor.recovery) else { continue }
            (controllers.first { $0.isPristine } ?? newWindow()).restore(document)
        }
        DispatchQueue.global(qos: .utility).async { LargeEditor.recovery.removeOrphans() }
    }

    /// The saved files of each open window, tabs in order (untitled documents have nothing to reopen; a window with none is left out).
    private static func sessionWindows(_ list: [NotepadWindowController]) -> [[String]] {
        list.map { $0.tabs.tabs.compactMap { $0.url?.path } }.filter { !$0.isEmpty }
    }

    /// Brings back the files that were open when the app last closed, unless we were started to open particular files.
    private func reopenLastSession() {
        guard AppSettings.reopenLastFiles, !openedFilesAtLaunch else { return }
        let windows = SessionRestore.windowsToReopen(saved: AppSettings.lastSessionWindows, alreadyOpen: controllers.flatMap { $0.tabs.tabs.compactMap { $0.url?.path } }) { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }
        // Each saved window comes back as a window; one that had tabs gets them again when tabs are on, otherwise its files open as windows.
        for files in windows {
            let target = controllers.first { $0.isPristine } ?? newWindow()
            target.documentIO.open(urls: files.map { URL(fileURLWithPath: $0) })
        }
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
        #if DEVKIT
        if controllers.isEmpty { DevKitController.shared.showPreview() }
        #else
        if controllers.isEmpty { newWindow() }   // clicked in the Dock while it has no windows
        #endif
        return true
    }
}
