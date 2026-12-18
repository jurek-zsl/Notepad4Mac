import XCTest
@testable import NotepadCore

/// Records what a plugin asks of the host, and answers a few calls.
final class MockHost: PluginHostAPI, @unchecked Sendable {
    struct Call: Equatable { var ns: String; var method: String; var args: [String] }
    private let lock = NSLock()
    private var _calls: [Call] = []
    private var _events: [(PluginEventKind, String)] = []
    var answers: [String: Any] = [:]
    var asyncAnswers: [String: Any] = [:]

    var calls: [Call] { lock.lock(); defer { lock.unlock() }; return _calls }
    var events: [(PluginEventKind, String)] { lock.lock(); defer { lock.unlock() }; return _events }

    func hostCall(plugin: String, namespace: String, method: String, args: [Any]) throws -> Any? {
        lock.lock(); _calls.append(Call(ns: namespace, method: method, args: args.map { "\($0)" })); lock.unlock()
        return answers["\(namespace).\(method)"]
    }

    func hostCallAsync(plugin: String, namespace: String, method: String, args: [Any], completion: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        lock.lock(); _calls.append(Call(ns: namespace, method: method, args: args.map { "\($0)" })); lock.unlock()
        completion(.success(asyncAnswers["\(namespace).\(method)"]))
    }

    func pluginEvent(plugin: String, kind: PluginEventKind, message: String) {
        lock.lock(); _events.append((kind, message)); lock.unlock()
    }

    func has(_ ns: String, _ method: String, _ args: [String]) -> Bool { calls.contains(Call(ns: ns, method: method, args: args)) }
}

final class PluginRuntimeTests: XCTestCase {
    private var runtimes: [PluginRuntime] = []

    override func tearDown() {
        runtimes.forEach { $0.stop() }
        runtimes = []
        super.tearDown()
    }

    private func manifest(_ permissions: [String] = []) throws -> PluginManifest {
        let list = permissions.map { "\"\($0)\"" }.joined(separator: ",")
        return try PluginManifest.parse(Data(#"{"id":"dev.test.p","name":"P","version":"1","apiVersion":1,"permissions":[\#(list)]}"#.utf8))
    }

    private func make(_ source: String, permissions: [String] = [], host: MockHost, limit: TimeInterval = 2) throws -> PluginRuntime {
        let runtime = PluginRuntime(manifest: try manifest(permissions), source: source, host: host, callbackLimit: limit, loadLimit: limit * 5)
        runtimes.append(runtime)
        return runtime
    }

    private func waitUntil(_ timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if condition() { return true }; Thread.sleep(forTimeInterval: 0.01) }
        return condition()
    }

    func testLoadRunsScriptAndRegistersCommand() throws {
        let host = MockHost()
        let rt = try make("n4m.commands.register('x.hello', function () { n4m.storage.set('k', 'v'); });", host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertEqual(rt.state, .running)
        XCTAssertTrue(host.has("commands", "register", ["x.hello"]))
        rt.runCommand("x.hello", args: []); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["k", "v"]))
    }

    func testCommandReceivesArguments() throws {
        let host = MockHost()
        let rt = try make("n4m.commands.register('c', function (a, b) { n4m.storage.set(a, b); });", host: host)
        rt.load(); rt.runCommand("c", args: ["x", 5]); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["x", "5"]))
    }

    func testConsoleLogCaptured() throws {
        let host = MockHost()
        let rt = try make("console.log('hello', {a: 1}); n4m.log('second'); console.warn('careful');", host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertTrue(rt.logLines.contains { $0.contains("hello") && $0.contains("{\"a\":1}") })
        XCTAssertTrue(rt.logLines.contains { $0.contains("second") })
        XCTAssertTrue(host.events.contains { $0.0 == .warn && $0.1.contains("careful") })
    }

    func testThrowAtLoadMarksQuarantinedWithMessage() throws {
        let host = MockHost()
        let rt = try make("throw new Error('boom');", host: host)
        rt.load(); rt.waitForIdle()
        guard case let .quarantined(reason) = rt.state else { return XCTFail("state \(rt.state)") }
        XCTAssertTrue(reason.contains("boom"), reason)
    }

    func testSyntaxErrorAtLoadMarksQuarantined() throws {
        let rt = try make("function (", host: MockHost())
        rt.load(); rt.waitForIdle()
        if case .quarantined = rt.state {} else { XCTFail("state \(rt.state)") }
    }

    func testThrowInCallbackLoggedAndStillRunning() throws {
        let host = MockHost()
        let rt = try make("n4m.commands.register('bad', function () { throw new Error('oops'); }); n4m.commands.register('ok', function () { n4m.storage.set('a', 'b'); });", host: host)
        rt.load(); rt.runCommand("bad", args: []); rt.runCommand("ok", args: []); rt.waitForIdle()
        XCTAssertEqual(rt.state, .running)
        XCTAssertTrue(rt.logLines.contains { $0.contains("oops") })
        XCTAssertTrue(host.has("storage", "set", ["a", "b"]))
    }

    func testUnknownCommandIsLoggedNotFatal() throws {
        let rt = try make("", host: MockHost())
        rt.load(); rt.runCommand("nope", args: []); rt.waitForIdle()
        XCTAssertEqual(rt.state, .running)
        XCTAssertTrue(rt.logLines.contains { $0.contains("nope") })
    }

    func testPermissionErrorWithoutGrantSync() throws {
        let host = MockHost()
        host.answers["clipboard.read"] = "secret"
        let rt = try make("try { n4m.clipboard.read(); n4m.storage.set('leak', '1'); } catch (e) { n4m.storage.set('err', e.name); }", host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["err", "PermissionError"]))
        XCTAssertFalse(host.calls.contains { $0.ns == "clipboard" })
        XCTAssertFalse(host.has("storage", "set", ["leak", "1"]))
    }

    func testPermissionErrorWithoutGrantAsyncRejects() throws {
        let host = MockHost()
        let rt = try make("n4m.process.run('ls', []).catch(function (e) { n4m.storage.set('err', e.name); });", host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["err", "PermissionError"]))
        XCTAssertFalse(host.calls.contains { $0.ns == "process" })
    }

    func testFilesWriteNeedsWriteNotJustRead() throws {
        let host = MockHost()
        let rt = try make("n4m.files.write('/x', 'y').catch(function (e) { n4m.storage.set('err', e.name); });", permissions: ["files:read"], host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["err", "PermissionError"]))
        XCTAssertFalse(host.calls.contains { $0.ns == "files" })
    }

    func testPermissionGrantedCallsHost() throws {
        let host = MockHost()
        host.answers["clipboard.read"] = "clip"
        let rt = try make("n4m.storage.set('v', n4m.clipboard.read());", permissions: ["clipboard"], host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["v", "clip"]))
    }

    func testAsyncCallResolvesPromise() throws {
        let host = MockHost()
        host.asyncAnswers["files.read"] = "file text"
        let rt = try make("n4m.files.read('/x').then(function (t) { n4m.storage.set('r', t); });", permissions: ["files:read"], host: host)
        rt.load()
        XCTAssertTrue(waitUntil { host.has("storage", "set", ["r", "file text"]) })
    }

    func testNestedNamespacesForward() throws {
        let host = MockHost()
        let rt = try make("n4m.editor.gutter.set('git', {1: 'x'});", host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertTrue(host.calls.contains { $0.ns == "editor.gutter" && $0.method == "set" && $0.args.first == "git" })
    }

    func testStatusItemOnClickStaysInJavaScript() throws {
        let host = MockHost()
        let rt = try make("n4m.ui.statusItem('w', { text: '0 words', onClick: function () { n4m.storage.set('clicked', 'yes'); } });", host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertTrue(host.calls.contains { $0.ns == "ui" && $0.method == "statusItem" && $0.args.first == "w" })
        rt.emit("ui.statusItemClick", ["id": "w"]); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["clicked", "yes"]))
    }

    func testPanelHandlersStayInJavaScriptAndReceiveEvents() throws {
        let host = MockHost()
        let rt = try make("""
        var p = n4m.ui.panel({ id: 'files', region: 'left', title: 'Files', view: { type: 'text', text: 'x' },
          onSelect: function (node, value) { n4m.storage.set('selected', node + ':' + value); },
          onClick: function (node) { n4m.storage.set('clicked', node); } });
        p.update({ type: 'text', text: 'y' }); p.hide(); p.show(); p.dispose();
        n4m.ui.panel({ id: 'again', region: 'left', title: 'Again', view: { type: 'separator' },
          onClick: function (node) { n4m.storage.set('clicked', node); } });
        """, host: host)
        rt.load(); rt.waitForIdle()
        XCTAssertEqual(rt.state, .running)
        let ui = host.calls.filter { $0.ns == "ui" }.map(\.method)
        XCTAssertEqual(ui, ["panel", "panelUpdate", "panelHide", "panelShow", "panelDispose", "panel"])
        XCTAssertFalse(host.calls.first { $0.method == "panel" }?.args.joined().contains("function") ?? true, "functions never cross to the app")
        rt.emit("ui.event", ["panel": "again", "node": "go", "kind": "click", "value": NSNull()]); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["clicked", "go"]))
        // A disposed panel no longer gets events.
        rt.emit("ui.event", ["panel": "files", "node": "n", "kind": "select", "value": "v"]); rt.waitForIdle()
        XCTAssertFalse(host.calls.contains { $0.method == "set" && $0.args.first == "selected" })
    }

    func testSetTimeoutFiresAndClearTimeoutCancels() throws {
        let host = MockHost()
        let rt = try make("setTimeout(function () { n4m.storage.set('t', 'fired'); }, 30); var id = setTimeout(function () { n4m.storage.set('t', 'cancelled'); }, 30); clearTimeout(id);", host: host)
        rt.load()
        XCTAssertTrue(waitUntil { host.has("storage", "set", ["t", "fired"]) })
        Thread.sleep(forTimeInterval: 0.15)
        XCTAssertFalse(host.has("storage", "set", ["t", "cancelled"]))
    }

    func testSetIntervalRepeatsUntilCleared() throws {
        let host = MockHost()
        let rt = try make("var n = 0; var id = setInterval(function () { n++; n4m.storage.set('n', n); if (n === 3) clearInterval(id); }, 20);", host: host)
        rt.load()
        XCTAssertTrue(waitUntil { host.has("storage", "set", ["n", "3"]) })
        Thread.sleep(forTimeInterval: 0.15)
        XCTAssertFalse(host.has("storage", "set", ["n", "4"]))
    }

    func testEmitDeliversToListener() throws {
        let host = MockHost()
        let rt = try make("n4m.documents.on('change', function (p) { n4m.storage.set('start', p.start); });", host: host)
        rt.load(); rt.emit("documents.change", ["start": 7]); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["start", "7"]))
    }

    func testOffRemovesListener() throws {
        let host = MockHost()
        let rt = try make("function f() { n4m.storage.set('hit', '1'); } n4m.window.on('focus', f); n4m.window.off('focus', f);", host: host)
        rt.load(); rt.emit("window.focus", [:]); rt.waitForIdle()
        XCTAssertFalse(host.has("storage", "set", ["hit", "1"]))
    }

    func testThrowingListenerDoesNotStopOthers() throws {
        let host = MockHost()
        let rt = try make("n4m.window.on('focus', function () { throw new Error('bad listener'); }); n4m.window.on('focus', function () { n4m.storage.set('second', 'ran'); });", host: host)
        rt.load(); rt.emit("window.focus", [:]); rt.waitForIdle()
        XCTAssertTrue(host.has("storage", "set", ["second", "ran"]))
        XCTAssertTrue(rt.logLines.contains { $0.contains("bad listener") })
    }

    func testInfiniteLoopQuarantinedAndCallerNeverBlocked() throws {
        let host = MockHost()
        let rt = try make("n4m.commands.register('spin', function () { while (true) {} });", host: host, limit: 0.3)
        rt.load(); rt.waitForIdle()
        let started = Date()
        rt.runCommand("spin", args: [])   // must return at once
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.2)
        XCTAssertTrue(waitUntil(3) { if case .quarantined = rt.state { return true } else { return false } })
        let count = host.calls.count
        rt.emit("window.focus", [:])      // no-ops on a quarantined plugin
        rt.runCommand("spin", args: [])
        Thread.sleep(forTimeInterval: 0.1)
        XCTAssertEqual(host.calls.count, count)
    }

    func testNoVirtualMachineUntilLoad() throws {
        // liveCount is global: let engines that earlier tests are still shutting down finish before counting.
        var settled = PluginRuntime.liveCount, stableSince = Date()
        while Date().timeIntervalSince(stableSince) < 0.4 {
            Thread.sleep(forTimeInterval: 0.02)
            if PluginRuntime.liveCount != settled { settled = PluginRuntime.liveCount; stableSince = Date() }
        }
        let rt = try make("", host: MockHost())
        let before = PluginRuntime.liveCount
        rt.waitForIdle()
        XCTAssertEqual(PluginRuntime.liveCount, before)
        rt.load(); rt.waitForIdle()
        XCTAssertEqual(PluginRuntime.liveCount, before + 1)
        rt.stop(); rt.waitForIdle()
        XCTAssertEqual(PluginRuntime.liveCount, before)
        XCTAssertEqual(rt.state, .stopped)
    }

    func testStoppedRuntimeIgnoresEvents() throws {
        let host = MockHost()
        let rt = try make("n4m.window.on('focus', function () { n4m.storage.set('x', 'y'); });", host: host)
        rt.load(); rt.stop(); rt.emit("window.focus", [:]); rt.waitForIdle()
        XCTAssertFalse(host.has("storage", "set", ["x", "y"]))
    }

    func testChangingTheLookNeedsTheWindowPermission() {
        XCTAssertEqual(PluginRuntime.requiredPermission(namespace: "ui", method: "setTheme"), .window)
        XCTAssertEqual(PluginRuntime.requiredPermission(namespace: "editor", method: "setFont"), .window)
        XCTAssertNil(PluginRuntime.requiredPermission(namespace: "ui", method: "toast"))
        XCTAssertNil(PluginRuntime.requiredPermission(namespace: "editor", method: "insert"))
    }
}
