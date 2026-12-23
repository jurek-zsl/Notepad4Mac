import Foundation

/// What went wrong, in words for the assistant that called a tool.
public struct ToolError: Error, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

public enum MCPContent { case text(String), image(Data, String) }

public struct MCPResult {
    public let content: [MCPContent]
    public let isError: Bool
    public init(_ content: [MCPContent], isError: Bool = false) { self.content = content; self.isError = isError }
}

public struct MCPTool {
    public let name, title, description: String
    /// JSON schemas by argument name.
    public let properties: [String: [String: Any]]
    public let required: [String]
    public let readOnly: Bool
    public let call: ([String: Any]) throws -> MCPResult

    public init(name: String, title: String, description: String, properties: [String: [String: Any]], required: [String], readOnly: Bool, call: @escaping ([String: Any]) throws -> MCPResult) {
        self.name = name; self.title = title; self.description = description
        self.properties = properties; self.required = required; self.readOnly = readOnly; self.call = call
    }

    /// The first thing wrong with the arguments, so that the assistant can correct it.
    func problem(with arguments: [String: Any]) -> String? {
        if let missing = required.first(where: { arguments[$0] == nil }) { return "“\(missing)” is missing." }
        for (key, value) in arguments.sorted(by: { $0.key < $1.key }) {
            guard let schema = properties[key] else { return "There is no “\(key)”. Known: \(properties.keys.sorted().joined(separator: ", "))." }
            if let type = schema["type"] as? String, !Self.matches(value, type) { return "“\(key)” must be of type \(type)." }
            if let choices = schema["enum"] as? [String], let text = value as? String, !choices.contains(text) { return "“\(key)” must be one of: \(choices.joined(separator: ", "))." }
        }
        return nil
    }

    private static func matches(_ value: Any, _ type: String) -> Bool {
        let number = value as? NSNumber, isBool = number.map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false
        switch type {
        case "string": return value is String
        case "boolean": return isBool
        case "number": return number != nil && !isBool
        case "integer": return !isBool && number.map { $0.doubleValue == $0.doubleValue.rounded() } ?? false
        case "array": return value is [Any]
        case "object": return value is [String: Any]
        default: return true
        }
    }
}

/// The server side of the Model Context Protocol: one JSON message in, at most one out. Reading and writing the lines is up to the caller.
public final class MCPServer {
    /// Newest first.
    public static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private let name, version, instructions: String
    private let tools: [MCPTool]

    public init(name: String, version: String, instructions: String, tools: [MCPTool]) {
        self.name = name; self.version = version; self.instructions = instructions; self.tools = tools
    }

    /// Nil for a message that wants no answer.
    public func reply(to line: Data) -> Data? {
        guard let any = try? JSONSerialization.jsonObject(with: line, options: .fragmentsAllowed) else { return error(-32700, "This is not JSON.", id: NSNull()) }
        guard let message = any as? [String: Any] else { return error(-32600, "A message is one JSON object.", id: NSNull()) }
        guard let method = message["method"] as? String, let id = message["id"] else { return nil }   // a notification, or an answer
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            let wanted = params["protocolVersion"] as? String ?? ""
            return result(["protocolVersion": Self.protocolVersions.contains(wanted) ? wanted : Self.protocolVersions[0], "capabilities": ["tools": [String: Any]()],
                           "serverInfo": ["name": name, "version": version], "instructions": instructions], id: id)
        case "ping": return result([:], id: id)
        case "tools/list": return result(["tools": tools.map(describe)], id: id)
        case "tools/call":
            guard let tool = tools.first(where: { $0.name == params["name"] as? String }) else { return error(-32602, "There is no such tool.", id: id) }
            return result(describe(run(tool, params["arguments"] as? [String: Any] ?? [:])), id: id)
        default: return error(-32601, "“\(method)” is not supported.", id: id)
        }
    }

    private func run(_ tool: MCPTool, _ arguments: [String: Any]) -> MCPResult {
        if let problem = tool.problem(with: arguments) { return MCPResult([.text(problem)], isError: true) }
        do { return try tool.call(arguments) } catch { return MCPResult([.text((error as? ToolError)?.message ?? error.localizedDescription)], isError: true) }
    }

    private func describe(_ tool: MCPTool) -> [String: Any] {
        ["name": tool.name, "title": tool.title, "description": tool.description, "annotations": ["title": tool.title, "readOnlyHint": tool.readOnly, "openWorldHint": false],
         "inputSchema": ["type": "object", "properties": tool.properties, "required": tool.required, "additionalProperties": false] as [String: Any]]
    }

    private func describe(_ result: MCPResult) -> [String: Any] {
        ["isError": result.isError, "content": result.content.map { item -> [String: Any] in
            switch item {
            case .text(let text): return ["type": "text", "text": text]
            case .image(let data, let type): return ["type": "image", "data": data.base64EncodedString(), "mimeType": type]
            }
        }]
    }

    private func result(_ value: [String: Any], id: Any) -> Data? { encode(["jsonrpc": "2.0", "id": id, "result": value]) }
    private func error(_ code: Int, _ message: String, id: Any) -> Data? { encode(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message] as [String: Any]]) }
    private func encode(_ message: [String: Any]) -> Data? { try? JSONSerialization.data(withJSONObject: message, options: [.sortedKeys, .withoutEscapingSlashes]) }
}
