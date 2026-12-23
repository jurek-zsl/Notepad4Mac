import Foundation
import Testing
@testable import DevKitCore

@Suite struct MCPServerTests {
    private func server() -> MCPServer {
        let echo = MCPTool(name: "echo", title: "Echo", description: "Says it back.", properties: [
            "text": ["type": "string"], "times": ["type": "integer"], "mode": ["type": "string", "enum": ["a", "b"]],
        ], required: ["text"], readOnly: true) { arguments in
            if arguments["text"] as? String == "bad" { throw ToolError("That is bad.") }
            return MCPResult([.text(arguments["text"] as! String), .image(Data([1, 2]), "image/png")])
        }
        return MCPServer(name: "test", version: "1.2", instructions: "Do it well.", tools: [echo])
    }

    private func ask(_ json: String, _ server: MCPServer? = nil) throws -> [String: Any]? {
        guard let data = (server ?? self.server()).reply(to: Data(json.utf8)) else { return nil }
        #expect(!data.contains(0x0A), "one message is one line")
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func call(_ arguments: String) throws -> (text: String, isError: Bool) {
        let reply = try #require(try ask(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":\#(arguments)}}"#))
        let result = try #require(reply["result"] as? [String: Any]), content = try #require(result["content"] as? [[String: Any]])
        return (content[0]["text"] as? String ?? "", result["isError"] as? Bool ?? false)
    }

    @Test func itIntroducesItself() throws {
        let reply = try #require(try ask(#"{"jsonrpc":"2.0","id":"a","method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"x","version":"1"}}}"#))
        let result = try #require(reply["result"] as? [String: Any])
        #expect(reply["id"] as? String == "a" && reply["jsonrpc"] as? String == "2.0")
        #expect(result["protocolVersion"] as? String == "2025-06-18" && result["instructions"] as? String == "Do it well.")
        #expect((result["serverInfo"] as? [String: Any])?["version"] as? String == "1.2" && (result["capabilities"] as? [String: Any])?["tools"] != nil)
    }

    @Test func anUnknownProtocolVersionGetsTheNewestKnown() throws {
        let reply = try #require(try ask(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2099-01-01"}}"#))
        #expect((reply["result"] as? [String: Any])?["protocolVersion"] as? String == MCPServer.protocolVersions[0])
    }

    @Test func itListsItsTools() throws {
        let reply = try #require(try ask(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        let tool = try #require(((reply["result"] as? [String: Any])?["tools"] as? [[String: Any]])?.first), schema = try #require(tool["inputSchema"] as? [String: Any])
        #expect(tool["name"] as? String == "echo" && schema["required"] as? [String] == ["text"] && (schema["properties"] as? [String: Any])?.count == 3)
        #expect((tool["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true)
    }

    @Test func aToolAnswersWithTextAndPictures() throws {
        let reply = try #require(try ask(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo","arguments":{"text":"a\nb"}}}"#))
        let content = try #require((reply["result"] as? [String: Any])?["content"] as? [[String: Any]])
        #expect(content[0]["text"] as? String == "a\nb" && content[1]["data"] as? String == "AQI=" && content[1]["mimeType"] as? String == "image/png")
    }

    @Test func wrongArgumentsAreExplainedToTheAssistant() throws {
        #expect(try call(#"{"text":"fine"}"#).isError == false)
        #expect(try call(#"{"text":"bad"}"#) == ("That is bad.", true))
        for (arguments, word) in [("{}", "text"), (#"{"text":5}"#, "text"), (#"{"text":"x","times":"two"}"#, "times"), (#"{"text":"x","mode":"c"}"#, "a, b"), (#"{"text":"x","txet":"y"}"#, "txet")] {
            let answer = try call(arguments)
            #expect(answer.isError && answer.text.contains(word), "\(arguments): \(answer.text)")
        }
    }

    @Test func otherMessages() throws {
        func code(_ json: String) throws -> Int? { (try ask(json)?["error"] as? [String: Any])?["code"] as? Int }
        #expect(try ask(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(try ask(#"{"jsonrpc":"2.0","id":5,"result":{}}"#) == nil)
        #expect((try ask(#"{"jsonrpc":"2.0","id":4,"method":"ping"}"#))?["result"] as? [String: String] == [:])
        #expect(try code(#"{"jsonrpc":"2.0","id":4,"method":"nope"}"#) == -32601)
        #expect(try code(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"nope"}}"#) == -32602)
        #expect(try code("{not json") == -32700)
        #expect(try code("[]") == -32600)
    }
}
