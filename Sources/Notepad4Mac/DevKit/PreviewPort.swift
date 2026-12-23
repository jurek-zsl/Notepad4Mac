#if DEVKIT
import AppKit
import DevKitCore

/// How the windowless program asks the app for a preview: a message port that only programs of the logged-in person can reach.
enum PreviewPort {
    private enum Message: Int32 { case start = 1, result }

    /// A check with its own support folder must not talk to the person's DevKit.
    private static let name: CFString = {
        let test = ProcessInfo.processInfo.environment["DEVKIT_SUPPORT"].map { "." + Data($0.utf8).reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1) }.description } ?? ""
        return "com.local.Notepad4Mac.DevKit.preview\(test)" as CFString
    }()

    // MARK: in the app

    private static var port: CFMessagePort?

    static func listen() {
        port = CFMessagePortCreateLocal(nil, name, { _, message, data, _ in
            let reply: PreviewReply
            switch Message(rawValue: message) {
            case .start:
                guard let data, let request = try? PropertyListDecoder().decode(PreviewRequest.self, from: data as Data) else { return nil }
                reply = AssistantPreview.shared.start(request)
            case .result: reply = AssistantPreview.shared.reply
            case nil: return nil
            }
            return (try? PropertyListEncoder().encode(reply)).map { Unmanaged.passRetained($0 as CFData) }
        }, nil, nil)
        guard let port, let source = CFMessagePortCreateRunLoopSource(nil, port, 0) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)   // also while a question is open
    }

    // MARK: in the windowless program

    private static let personMayTake: TimeInterval = 30

    static func preview(_ request: PreviewRequest) throws -> MCPResult {
        let port = try connect()
        var reply = try send(.start, try PropertyListEncoder().encode(request), to: port)
        let start = Date()
        while reply.state == .working || reply.state == .waiting && Date().timeIntervalSince(start) < personMayTake {
            guard Date().timeIntervalSince(start) < 50 else { throw ToolError("The DevKit took too long. Look at its window: it may be waiting for the person.") }
            Thread.sleep(forTimeInterval: 0.15)
            reply = try send(.result, nil, to: port)
        }
        switch reply.state {
        case .failed: throw ToolError(reply.text)
        case .waiting, .working: return MCPResult([.text(reply.text)])
        case .done: return MCPResult([.text(reply.text)] + (reply.png.map { [.image($0, "image/png")] } ?? []))
        }
    }

    private static func send(_ message: Message, _ data: Data?, to port: CFMessagePort) throws -> PreviewReply {
        var answer: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(port, message.rawValue, data as CFData?, 5, 15, CFRunLoopMode.defaultMode.rawValue, &answer)
        guard status == kCFMessagePortSuccess, let answer = answer?.takeRetainedValue(), let reply = try? PropertyListDecoder().decode(PreviewReply.self, from: answer as Data) else {
            throw ToolError("The DevKit does not answer. Ask the person to quit and reopen Notepad4Mac DevKit, then try again.")
        }
        return reply
    }

    private static func connect() throws -> CFMessagePort {
        if let port = CFMessagePortCreateRemote(nil, name) { return port }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        options.arguments = ["--quiet"]
        options.environment = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("DEVKIT_") }
        options.createsNewApplicationInstance = !options.environment.isEmpty
        var failure: Error?
        let opened = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: options) { _, error in failure = error; opened.signal() }
        _ = opened.wait(timeout: .now() + 20)
        if let failure { throw ToolError("The DevKit could not be opened: \(failure.localizedDescription)") }
        for _ in 0..<100 {
            if let port = CFMessagePortCreateRemote(nil, name) { return port }
            Thread.sleep(forTimeInterval: 0.2)
        }
        throw ToolError("The DevKit did not start. Ask the person to open Notepad4Mac DevKit, then try again.")
    }
}
#endif
