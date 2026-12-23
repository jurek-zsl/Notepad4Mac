import AppKit

#if DEVKIT
// Claude, Codex and the like start the program this way: no window, only messages on standard input and output.
if CommandLine.arguments.contains("--mcp") { AssistantServer.run() }
#endif

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
