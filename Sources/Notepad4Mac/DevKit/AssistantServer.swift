#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// The windowless side of the app that Claude, Codex and other assistants talk to over standard input and output.
enum AssistantServer {
    static func run() -> Never {
        signal(SIGPIPE, SIG_IGN)
        let resources = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        let tools = ProjectTools(resources: .init(guides: resources.appendingPathComponent("DevKit/Guides"), skins: resources.appendingPathComponent("Skins"), offLimits: [AppPaths.everydaySupport]),
                                 isFontInstalled: { SkinFont.installed($0, size: 11) != nil }, preview: PreviewPort.preview)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let server = MCPServer(name: "notepad4mac-devkit", version: version, instructions: ProjectTools.instructions, tools: tools.all)
        while let line = readLine() {
            guard !line.isEmpty else { continue }
            autoreleasepool {
                guard let reply = server.reply(to: Data(line.utf8)) else { return }
                do { try FileHandle.standardOutput.write(contentsOf: reply + [0x0A]) } catch { exit(0) }   // nobody is listening any more
            }
        }
        exit(0)
    }
}
#endif
