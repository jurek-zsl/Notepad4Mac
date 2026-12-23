import Foundation

public enum AssistantApp: String, CaseIterable, Sendable {
    case claudeCode, codex, claudeDesktop

    public var name: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .claudeDesktop: return "Claude Desktop"
        }
    }
}

/// Tells Claude and Codex where to find the DevKit. Claude Code and Codex change their settings themselves; Claude Desktop has no command for
/// it, so one entry of its settings file is changed.
public final class AssistantConnections: @unchecked Sendable {
    public enum State: Equatable, Sendable { case notInstalled, notConnected, connected, connectedToAnotherCopy }

    public static let serverName = "notepad4mac-devkit"
    private let home: URL
    private let program: String
    private let folders: [URL]
    /// How long a command may take, in seconds.
    var patience: TimeInterval = 20

    public init(home: URL, program: String, programFolders: [URL]) { self.home = home; self.program = program; folders = programFolders }

    /// Where the commands usually are. An app does not get the search path of the person's terminal.
    public static func usualFolders(home: URL) -> [URL] {
        let inHome = [".local/bin", ".claude/local", ".codex/bin", ".npm-global/bin", ".bun/bin", ".volta/bin", ".asdf/shims", ".local/share/mise/shims"].map { home.appendingPathComponent($0) }
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm.path)) ?? []).sorted { $0.localizedStandardCompare($1) == .orderedDescending }
        return inHome + ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(fileURLWithPath: $0) } + versions.map { nvm.appendingPathComponent($0 + "/bin") }
            + ["/Applications/Codex.app/Contents/Resources"].map { URL(fileURLWithPath: $0) }
    }

    /// Why the app cannot be connected from where it is; nil if it can.
    public static func problem(withPlace path: String) -> String? {
        guard path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") else { return nil }
        return "Move Notepad4Mac DevKit to your Applications folder and open it from there. Claude and Codex would not find it here later."
    }

    // MARK: state

    private var desktopSettings: URL { home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json") }

    private func tool(_ app: AssistantApp) -> URL? {
        let name = app == .codex ? "codex" : "claude"
        return folders.map { $0.appendingPathComponent(name) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public func state(of app: AssistantApp) -> State {
        let command: String?
        switch app {
        case .claudeCode:
            guard tool(app) != nil else { return .notInstalled }
            command = Self.command(inJSON: home.appendingPathComponent(".claude.json"))
        case .codex:
            guard tool(app) != nil else { return .notInstalled }
            command = Self.command(inTOML: home.appendingPathComponent(".codex/config.toml"))
        case .claudeDesktop:
            guard FileManager.default.fileExists(atPath: desktopSettings.deletingLastPathComponent().path) else { return .notInstalled }
            command = Self.command(inJSON: desktopSettings)
        }
        return command.map { $0 == program ? .connected : .connectedToAnotherCopy } ?? .notConnected
    }

    private static func command(inJSON url: URL) -> String? {
        let root = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let entry = (root?["mcpServers"] as? [String: Any])?[serverName] as? [String: Any]
        return entry.map { $0["command"] as? String ?? "" }
    }

    /// Enough of TOML for the way Codex writes this table.
    private static func command(inTOML url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let start = lines.firstIndex(where: { ["[mcp_servers.\(serverName)]", "[mcp_servers.\"\(serverName)\"]"].contains($0) }) else { return nil }
        let table = lines[(start + 1)...].prefix { !$0.hasPrefix("[") }
        guard let line = table.first(where: { $0.hasPrefix("command") }), let from = line.firstIndex(of: "\""), let to = line.lastIndex(of: "\""), from < to else { return "" }
        return String(line[line.index(after: from)..<to]).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    // MARK: changing it

    private func arguments(adding app: AssistantApp) -> [String] {
        ["mcp", "add"] + (app == .claudeCode ? ["--scope", "user"] : []) + [Self.serverName, "--", program, "--mcp"]
    }

    /// What does the same in a terminal; nil for Claude Desktop, which has no command.
    public func command(for app: AssistantApp) -> String? {
        guard app != .claudeDesktop else { return nil }
        return ([app == .codex ? "codex" : "claude"] + arguments(adding: app)).map { $0 == program ? "'\($0.replacingOccurrences(of: "'", with: "'\\''"))'" : $0 }.joined(separator: " ")
    }

    /// The entry most other apps take.
    public var settingsText: String {
        let entry: [String: Any] = ["mcpServers": [Self.serverName: ["command": program, "args": ["--mcp"]] as [String: Any]]]
        return String(decoding: (try? JSONSerialization.data(withJSONObject: entry, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self)
    }

    /// May take a few seconds, so not for the main thread.
    public func connect(_ app: AssistantApp) throws {
        if app == .claudeDesktop { return try changeDesktopSettings { $0[Self.serverName] = ["command": self.program, "args": ["--mcp"]] as [String: Any] } }
        if [.connected, .connectedToAnotherCopy].contains(state(of: app)) { try disconnect(app) }
        try run(app, arguments(adding: app))
    }

    public func disconnect(_ app: AssistantApp) throws {
        if app == .claudeDesktop { return try changeDesktopSettings { $0[Self.serverName] = nil } }
        try run(app, ["mcp", "remove"] + (app == .claudeCode ? ["--scope", "user"] : []) + [Self.serverName])
    }

    private func changeDesktopSettings(_ change: (inout [String: Any]) -> Void) throws {
        let url = desktopSettings.resolvingSymlinksInPath(), manager = FileManager.default   // people keep such files elsewhere and link to them
        var root: [String: Any] = [:]
        let old = try? Data(contentsOf: url)
        if manager.fileExists(atPath: url.path) {
            guard let old, let object = try? JSONSerialization.jsonObject(with: old) as? [String: Any], object["mcpServers"] == nil || object["mcpServers"] is [String: Any] else {
                throw ToolError("Claude's settings file could not be read, so it was left as it is:\n\(desktopSettings.path)")
            }
            root = object
        }
        var servers = root["mcpServers"] as? [String: Any] ?? [:]
        change(&servers)
        root["mcpServers"] = servers
        let new = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let permissions = try? manager.attributesOfItem(atPath: url.path)[.posixPermissions]
        if let old {
            let backup = URL(fileURLWithPath: desktopSettings.path + ".before-devkit")
            try old.write(to: backup, options: .atomic)
            if let permissions { try manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: backup.path) }
        }
        try new.write(to: url, options: .atomic)
        if let permissions { try manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path) }
    }

    private func run(_ app: AssistantApp, _ arguments: [String]) throws {
        guard let tool = tool(app) else { throw ToolError("\(app.name) was not found on this Mac.") }
        let process = Process(), output = Pipe()
        process.executableURL = tool
        process.arguments = arguments
        process.currentDirectoryURL = home
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home.path
        // Installed with npm, the command needs to find node next to it.
        environment["PATH"] = (folders.map(\.path) + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        process.environment = environment
        process.standardOutput = output
        process.standardError = output
        process.standardInput = FileHandle.nullDevice
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        try process.run()
        guard ended.wait(timeout: .now() + patience) == .success else {
            process.terminate()
            throw ToolError("\(app.name) did not answer in time.")
        }
        guard process.terminationStatus != 0 else { return }
        let text = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        throw ToolError(text.isEmpty ? "\(app.name) reported a problem (\(process.terminationStatus))." : String(text.suffix(600)))
    }
}
