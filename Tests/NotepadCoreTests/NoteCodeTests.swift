import XCTest
@testable import NotepadCore

/// NoteCode is an example plugin in Examples/Plugins/notecode (it is not bundled with the app). These tests keep the manifest honest and prove the script runs and wires up every command.
final class NoteCodeTests: XCTestCase {
    private var runtimes: [PluginRuntime] = []

    override func tearDown() {
        runtimes.forEach { $0.stop(); $0.waitForIdle() }   // finish stopping so the live-engine count other tests read is settled
        runtimes = []
        super.tearDown()
    }

    private var folder: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Examples/Plugins/notecode")
    }

    private func start(_ host: MockHost) throws -> (PluginManifest, PluginRuntime) {
        let package = try PluginPackage(folder: folder)
        let source = try XCTUnwrap(package.manifest.main.flatMap { package.files[$0] }.flatMap { String(data: $0, encoding: .utf8) })
        let runtime = PluginRuntime(manifest: package.manifest, source: source, host: host, callbackLimit: 2, loadLimit: 5)
        runtimes.append(runtime)
        runtime.load(); runtime.waitForIdle()
        return (package.manifest, runtime)
    }

    func testManifestIsValidAndAsksForWhatItUses() throws {
        let manifest = try PluginPackage(folder: folder).manifest
        XCTAssertEqual(manifest.id, "dev.notepad4mac.notecode")
        XCTAssertEqual(manifest.fileScope, .workspace, "a code editor reaches into the folders you open, not your whole disk")
        XCTAssertEqual(Set(manifest.permissions), [.window, .filesRead, .filesWrite, .process, .keysOverride])
        XCTAssertFalse(manifest.permissions.contains(.network))
        XCTAssertTrue(manifest.tabs)
    }

    func testThemesParseAndTheSettingNamesThem() throws {
        let package = try PluginPackage(folder: folder)
        XCTAssertEqual(package.manifest.contributes.themes.count, (package.manifest.contributes.raw["themes"]?.array ?? []).count)
        XCTAssertEqual(package.manifest.contributes.themes.count, 2)
        for spec in package.manifest.contributes.themes {
            let data = try XCTUnwrap(package.files[spec.file], spec.file)
            XCTAssertNoThrow(try PluginTheme.parse(data, fallback: .dark), spec.file)
        }
    }

    func testStaysSmall() throws {
        let size = try FileManager.default.subpathsOfDirectory(atPath: folder.path).reduce(0) { total, path in
            total + ((try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(path).path)[.size] as? Int) ?? 0)
        }
        XCTAssertLessThan(size, 150 * 1024, "NoteCode is meant to be a small download: \(size) bytes")
    }

    func testScriptRegistersEveryCommandItDeclares() throws {
        let host = MockHost()
        host.answers["settings.get"] = "4"
        host.answers["workspace.folders"] = [String]()
        let (manifest, runtime) = try start(host)
        XCTAssertEqual(runtime.state, .running)
        XCTAssertGreaterThanOrEqual(manifest.contributes.commands.count, 20)
        for command in manifest.contributes.commands {
            XCTAssertTrue(host.has("commands", "register", [command.id]), "\(command.id) is declared but never registered")
        }
        for binding in manifest.contributes.keybindings {
            XCTAssertTrue(manifest.contributes.commands.contains { $0.id == binding.command }, "\(binding.key) points at an unknown command \(binding.command)")
        }
    }

    func testShowsTheExplorerSearchAndRunPanels() throws {
        let host = MockHost()
        host.answers["workspace.folders"] = [String]()
        _ = try start(host)
        let panels = host.calls.filter { $0.ns == "ui" && $0.method == "panel" }.map { $0.args.joined() }
        XCTAssertEqual(panels.count, 3)
        XCTAssertTrue(panels.contains { $0.contains("activityBar") && $0.contains("Explorer") })
        XCTAssertTrue(panels.contains { $0.contains("Search") })
        XCTAssertTrue(panels.contains { $0.contains("bottom") && $0.contains("Run") })
    }

    func testStartupTurnsOnTheEditorFeatures() throws {
        let host = MockHost()
        host.answers["workspace.folders"] = [String]()
        _ = try start(host)
        for option in ["syntaxHighlighting", "highlightCurrentLine", "matchBrackets", "autoIndent", "autoCloseBrackets"] {
            XCTAssertTrue(host.calls.contains { $0.ns == "editor" && $0.method == "setOption" && $0.args.first == option }, option)
        }
        XCTAssertTrue(host.calls.contains { $0.ns == "ui" && $0.method == "setTheme" })
    }

    func testTheEditingCommandsOnlyEditThroughTheEditorAPI() throws {
        let source = try XCTUnwrap(String(data: Data(contentsOf: folder.appendingPathComponent("main.js")), encoding: .utf8))
        XCTAssertFalse(source.contains("eval("))
        XCTAssertFalse(source.contains("Function("))
        XCTAssertFalse(source.contains("n4m.net"), "NoteCode has no network permission")
    }
}
