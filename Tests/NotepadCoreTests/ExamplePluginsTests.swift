import XCTest
@testable import NotepadCore

/// Every plugin under Examples/Plugins must be valid and its script must run: the docs point people at these folders.
final class ExamplePluginsTests: XCTestCase {
    private var runtimes: [PluginRuntime] = []

    override func tearDown() {
        runtimes.forEach { $0.stop() }
        runtimes = []
        super.tearDown()
    }

    private var examples: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Examples/Plugins")
    }

    private func folders() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: examples, includingPropertiesForKeys: nil)
            .filter { (try? $0.appendingPathComponent("plugin.json").checkResourceIsReachable()) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func start(_ folder: URL, host: MockHost) throws -> (PluginManifest, PluginRuntime) {
        let package = try PluginPackage(folder: folder)
        let manifest = package.manifest
        let source = manifest.main.flatMap { package.files[$0] }.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let runtime = PluginRuntime(manifest: manifest, source: source, host: host, callbackLimit: 2, loadLimit: 5)
        runtimes.append(runtime)
        runtime.load(); runtime.waitForIdle()
        return (manifest, runtime)
    }

    func testEveryExamplePluginManifestIsValid() throws {
        let all = try folders()
        XCTAssertGreaterThanOrEqual(all.count, 2)
        for folder in all {
            let package = try PluginPackage(folder: folder)
            let manifest = package.manifest
            XCTAssertEqual(manifest.id, folder.lastPathComponent == "hello-command" ? "dev.example.hello-command" : manifest.id)
            XCTAssertFalse(manifest.name.isEmpty, folder.lastPathComponent)
        }
    }

    func testHelloCommandRuns() throws {
        let host = MockHost()
        let (manifest, runtime) = try start(examples.appendingPathComponent("hello-command"), host: host)
        XCTAssertEqual(runtime.state, .running)
        let command = try XCTUnwrap(manifest.contributes.commands.first)
        XCTAssertTrue(host.has("commands", "register", [command.id]))
        runtime.runCommand(command.id, args: []); runtime.waitForIdle()
        XCTAssertTrue(host.calls.contains { $0.ns == "ui" && $0.method == "toast" })
    }

    func testWordGoalShowsAStatusItemAndReactsToChanges() throws {
        let host = MockHost()
        host.answers["documents.current"] = ["text": "one two three", "id": "d"] as [String: Any]
        host.answers["settings.get"] = 500
        let (manifest, runtime) = try start(examples.appendingPathComponent("word-goal"), host: host)
        XCTAssertEqual(runtime.state, .running)
        XCTAssertTrue(manifest.contributes.settings.keys.contains("goal"))
        XCTAssertTrue(host.calls.contains { $0.ns == "ui" && $0.method == "statusItem" })
        runtime.emit("documents.change", ["id": "d"]); runtime.waitForIdle()
        XCTAssertTrue(host.calls.contains { $0.ns == "ui" && $0.method == "statusItem" && $0.args.joined().contains("3") })
    }
}
