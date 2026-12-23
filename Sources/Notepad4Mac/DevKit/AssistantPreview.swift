#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// Shows a project in the DevKit's window for an assistant and takes a picture of it. The port asks for `reply` until it is ready.
final class AssistantPreview {
    static let shared = AssistantPreview()
    private(set) var reply = PreviewReply(.failed, "Nothing was asked for.")
    private var notes: [String] = []

    /// Returns at once. The work goes on in steps, so that the port can answer in between.
    func start(_ request: PreviewRequest) -> PreviewReply {
        guard reply.state != .working, reply.state != .waiting else { return reply }
        guard NSApp.modalWindow == nil else { return PreviewReply(.failed, "A question is open in the DevKit's window. Ask the person to answer it, then try again.") }
        reply = PreviewReply(.working)
        notes = []
        after(0.01) { [self] in
            do {
                try open(request)
                adjust(request)
                waitUntilItRuns(request, tries: 60)
            } catch { fail((error as? ToolError)?.message ?? DevKitDialogs.describe(error)) }
        }
        return reply
    }

    private func after(_ seconds: TimeInterval, _ action: @escaping () -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in action() }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func fail(_ text: String) { reply = PreviewReply(.failed, text) }

    private func open(_ request: PreviewRequest) throws {
        let devKit = DevKitController.shared, folder = URL(fileURLWithPath: request.folder, isDirectory: true).standardizedFileURL
        if let project = devKit.project, project.needsSaving {
            throw ToolError("The person has changes in “\(project.name)” in the DevKit that are not saved\(project.unsaved.isEmpty ? "" : " (\(project.unsaved.sorted().joined(separator: ", ")))"). Ask them to save or undo them, then try again.")
        }
        if devKit.preview?.window?.isVisible != true { devKit.showPreview() }
        ActionRouter.shared.activeController = devKit.preview   // where plugins act; in the background no window ever comes to the front
        guard request.kind != .skin else {
            if devKit.project?.folder.standardizedFileURL == folder { devKit.reload() } else { try devKit.openSkin(folder) }
            return
        }
        devKit.beginPlugin(folder)
        guard devKit.pluginNeedsPermission else { return }
        guard !devKit.pluginWasDeclined else {
            throw ToolError("The person did not allow this plugin to run. Talk to them about what it does and asks for. They can open the folder with DevKit > Open… to allow it.")
        }
        reply = PreviewReply(.waiting, "The DevKit is asking the person whether this plugin may run. Tell them to look at its window and answer, then call preview_project again.")
        NSApp.requestUserAttention(.criticalRequest)
        // Return must not say yes to a question that comes up while they are typing.
        guard devKit.askToRun(default: 0) else { throw ToolError("The person did not allow this plugin to run.") }
        reply = PreviewReply(.working)
        PluginManager.shared.reload()
    }

    private func adjust(_ request: PreviewRequest) {
        let devKit = DevKitController.shared
        guard let preview = devKit.preview, let window = preview.window else { return }
        if let wanted = request.appearance.flatMap(AppearancePreference.init(rawValue:)) {
            let manager = AppearanceManager.shared, persists = manager.persistsPreference
            manager.persistsPreference = false
            manager.preference = wanted
            manager.persistsPreference = persists
        }
        if let style = request.windowStyle, AppSettings.zenWindow != (style == "macos") { ActionRouter.shared.perform(.zenWindow, in: nil) }
        if request.windowStyle == "macos", request.kind == .skin { notes.append("A skin always has its own window frame, so window_style makes no difference.") }
        if let text = request.text, !devKit.showText(text) { notes.append("The text was not changed, because a document of the person is open in the window.") }
        if let type = request.textType?.lowercased() {
            let registry = GrammarStore.shared.registry
            if ["", "txt", "text"].contains(type) { preview.editor.setLanguage(.some(.none)) }
            else if let language = registry.language(forExtension: type) ?? registry.grammar(forLanguage: type)?.language { preview.editor.setLanguage(.some(.some(language))) }
            else { notes.append("There are no syntax colours for “\(type)”. Known: \(registry.grammars.map(\.language).sorted().joined(separator: ", ")).") }
        }
        if let theme = request.theme {
            let entries = PluginManager.shared.themeMenuEntries
            if let entry = entries.first(where: { $0.id == theme || $0.id.hasSuffix("/" + theme) }) { PluginManager.shared.selectTheme(entry.id) }
            else { notes.append("There is no usable theme “\(theme)”. There are: \(entries.map { $0.id.components(separatedBy: "/").last ?? "" }.joined(separator: ", ")).") }
        }
        if request.width != nil || request.height != nil {
            let old = window.contentRect(forFrameRect: window.frame).size
            window.setContentSize(NSSize(width: request.width.map(CGFloat.init) ?? old.width, height: request.height.map(CGFloat.init) ?? old.height))
        }
    }

    private func waitUntilItRuns(_ request: PreviewRequest, tries: Int) {
        let plugins = PluginManager.shared
        if let id = plugins.projectFolder == nil ? nil : plugins.plugins.first?.id, plugins.runtimeState(of: id) == .loading, tries > 0 {
            return after(0.1) { [self] in waitUntilItRuns(request, tries: tries - 1) }
        }
        if let command = request.command {
            if plugins.allCommands.contains(where: { $0.id == command }) { plugins.runCommand(command) }
            else { notes.append("The command “\(command)” cannot run. Available: \(plugins.allCommands.isEmpty ? "none" : plugins.allCommands.map(\.id).joined(separator: ", ")).") }
        }
        after(0.8) { [self] in finish(request) }
    }

    private func finish(_ request: PreviewRequest) {
        let devKit = DevKitController.shared, plugins = PluginManager.shared
        var text = notes
        if request.kind == .skin {
            text.append(ProjectTools.describe(devKit.problems.map(ProjectProblem.init)))
        } else {
            if let plugin = plugins.plugins.first { text.append("Status: \(plugins.status(of: plugin).text)") }
            text.append(ProjectTools.describe(devKit.pluginProblems))
            if !plugins.themeMenuEntries.isEmpty { text.append("Themes: " + plugins.themeMenuEntries.map { "\($0.title)\(plugins.isThemeSelected($0.id) ? " (shown)" : "")" }.joined(separator: ", ")) }
            if !plugins.allCommands.isEmpty { text.append("Commands: " + plugins.allCommands.map(\.id).joined(separator: ", ")) }
            // The app's own lines repeat the problems.
            let log = plugins.logText.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("[app] error: ") && !$0.hasPrefix("[app] warning: ") }
            text.append(log.isEmpty ? "The log is empty." : "Log:\n" + log.suffix(40).joined(separator: "\n"))
        }
        var window = devKit.preview?.window
        if let modal = NSApp.modalWindow { window = modal; text.append("The picture shows a dialog that is waiting for the person. Nothing else can be previewed until they answer it.") }
        guard let window, let png = WindowPicture.png(of: window) else { return reply = PreviewReply(.done, (text + ["No picture could be taken."]).joined(separator: "\n")) }
        let size = window.contentRect(forFrameRect: window.frame).size
        text.append("The window is \(Int(size.width)) x \(Int(size.height)) points.")
        reply = PreviewReply(.done, text.joined(separator: "\n"), png: png)
    }
}
#endif
