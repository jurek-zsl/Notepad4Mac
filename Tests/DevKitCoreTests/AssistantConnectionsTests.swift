import Foundation
import Testing
@testable import DevKitCore

@Suite final class AssistantConnectionsTests {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
    private let program = "/Applications/Notepad4Mac DevKit.app/Contents/MacOS/Notepad4Mac DevKit"
    private lazy var connections = AssistantConnections(home: home, program: program, programFolders: [home.appendingPathComponent("bin")])

    init() throws { try FileManager.default.createDirectory(at: home.appendingPathComponent("bin"), withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: home) }

    private func write(_ text: String, _ path: String, executable: Bool = false) throws {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        if executable { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
    }
    private func read(_ path: String) -> String { (try? String(contentsOf: home.appendingPathComponent(path), encoding: .utf8)) ?? "" }
    private let desktop = "Library/Application Support/Claude/claude_desktop_config.json"

    @Test func whatIsNotInstalledIsSaid() {
        for app in AssistantApp.allCases { #expect(connections.state(of: app) == .notInstalled) }
    }

    @Test func theToolsAddTheConnectionThemselves() throws {
        for (app, name, add, remove) in [(AssistantApp.claudeCode, "claude", "mcp add --scope user notepad4mac-devkit -- \(program) --mcp", "mcp remove --scope user notepad4mac-devkit"),
                                         (.codex, "codex", "mcp add notepad4mac-devkit -- \(program) --mcp", "mcp remove notepad4mac-devkit")] {
            try write("#!/bin/sh\necho \"$HOME $*\" >> \"$HOME/calls-\(name)\"\n", "bin/\(name)", executable: true)
            #expect(connections.state(of: app) == .notConnected)
            try connections.connect(app)
            #expect(read("calls-\(name)") == "\(home.path) \(add)\n")
            try connections.disconnect(app)
            #expect(read("calls-\(name)").hasSuffix("\(home.path) \(remove)\n"))
            #expect(connections.command(for: app)?.contains("'\(program)' --mcp") == true)
        }
    }

    @Test func statesComeFromTheToolsOwnSettings() throws {
        try write("#!/bin/sh\necho \"$*\" >> \"$HOME/calls\"\n", "bin/claude", executable: true); try write("#!/bin/sh\n", "bin/codex", executable: true)
        try write(#"{"mcpServers":{"notepad4mac-devkit":{"command":"\#(program)","args":["--mcp"]},"x":{"url":"u"}}}"#, ".claude.json")
        try write("model = \"a\"\n[mcp_servers.other]\ncommand = \"\(program)\"\n\n[mcp_servers.notepad4mac-devkit]\nargs = [\"--mcp\"]\ncommand = \"/Volumes/Old/DevKit\"\n[x]\n", ".codex/config.toml")
        #expect(connections.state(of: .claudeCode) == .connected && connections.state(of: .codex) == .connectedToAnotherCopy)
        try connections.connect(.claudeCode)
        #expect(read("calls").hasPrefix("mcp remove"), "an old entry goes first, or adding would fail")
    }

    @Test func aFailureIsReportedInTheToolsOwnWords() throws {
        try write("#!/bin/sh\necho 'config is locked' >&2\nexit 1\n", "bin/codex", executable: true)
        #expect(throws: ToolError("config is locked")) { try connections.connect(.codex) }
    }

    @Test func aToolThatHangsIsStopped() throws {
        try write("#!/bin/sh\nexec sleep 30\n", "bin/codex", executable: true)
        connections.patience = 0.3
        let start = Date()
        #expect(throws: ToolError.self) { try connections.connect(.codex) }
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func claudeDesktopKeepsEverythingElse() throws {
        let old = #"{"mcpServers":{"mine":{"command":"/a/b","env":{"K":"v/w"}}},"preferences":{"n":1.5,"on":true}}"#
        try write(old, desktop)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: home.appendingPathComponent(desktop).path)
        #expect(connections.state(of: .claudeDesktop) == .notConnected)
        try connections.connect(.claudeDesktop)
        #expect(connections.state(of: .claudeDesktop) == .connected && read(desktop + ".before-devkit") == old)
        #expect(try FileManager.default.attributesOfItem(atPath: home.appendingPathComponent(desktop).path)[.posixPermissions] as? Int == 0o600)
        #expect(read(desktop).contains("/a/b") && read(desktop).contains("--mcp"))
        try connections.disconnect(.claudeDesktop)
        let now = try JSONSerialization.jsonObject(with: Data(read(desktop).utf8)) as? NSDictionary
        #expect(now == (try JSONSerialization.jsonObject(with: Data(old.utf8)) as? NSDictionary))
    }

    @Test func claudeDesktopWithoutSettingsOrWithBrokenOnes() throws {
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Application Support/Claude"), withIntermediateDirectories: true)
        try connections.connect(.claudeDesktop)
        #expect(connections.state(of: .claudeDesktop) == .connected)
        for broken in ["{oops", "[]", #"{"mcpServers":[]}"#] {
            try write(broken, desktop)
            #expect(throws: ToolError.self) { try connections.connect(.claudeDesktop) }
            #expect(read(desktop) == broken, "a file that cannot be read is left alone")
        }
    }

    @Test func aLinkedSettingsFileStaysALink() throws {
        try write("{}", "dotfiles/claude.json")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(desktop).deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent(desktop), withDestinationURL: home.appendingPathComponent("dotfiles/claude.json"))
        try connections.connect(.claudeDesktop)
        #expect(read("dotfiles/claude.json").contains("--mcp"))
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: home.appendingPathComponent(desktop).path)) != nil)
    }

    @Test func aCopyThatWillMoveIsNoGoodPlace() {
        #expect(AssistantConnections.problem(withPlace: "/Volumes/Notepad4Mac DevKit/Notepad4Mac DevKit.app") != nil)
        #expect(AssistantConnections.problem(withPlace: "/private/var/folders/x/T/AppTranslocation/1/d/Notepad4Mac DevKit.app") != nil)
        #expect(AssistantConnections.problem(withPlace: "/Applications/Notepad4Mac DevKit.app") == nil)
        #expect(connections.settingsText.contains("\"--mcp\"") && connections.settingsText.contains(program))
    }
}
