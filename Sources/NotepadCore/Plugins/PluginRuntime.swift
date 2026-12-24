import Foundation
@preconcurrency import JavaScriptCore

public enum PluginEventKind: Sendable { case log, warn, error, state }

/// What the app gives a running plugin. `hostCall` and `hostCallAsync` are called on the plugin's own queue, never the main
/// thread, after the runtime has checked the permission; the app does its work (hopping to the main thread when it must).
/// The main thread must never wait on a plugin's queue.
public protocol PluginHostAPI: AnyObject, Sendable {
    /// Arguments and the result are JSON-like: String, NSNumber, NSNull, arrays and dictionaries of those.
    func hostCall(plugin: String, namespace: String, method: String, args: [Any]) throws -> Any?
    func hostCallAsync(plugin: String, namespace: String, method: String, args: [Any],
                       completion: @escaping @Sendable (Result<Any?, Error>) -> Void)
    func pluginEvent(plugin: String, kind: PluginEventKind, message: String)
}

public enum PluginRuntimeState: Equatable, Sendable {
    case idle, loading, running, stopped
    /// Switched off for the rest of the session: it failed to load, or kept a callback running too long.
    case quarantined(String)
}

private struct Unchecked<T>: @unchecked Sendable { let value: T }

/// One plugin's JavaScript engine: its own `JSVirtualMachine` on its own serial queue. Nothing is created until `load()`.
/// Calls into the plugin never block the caller; a watchdog quarantines a plugin whose callback runs too long. (JavaScriptCore's
/// public API cannot abort a running script, so the stuck thread lives until the app quits, but nothing waits for it.)
public final class PluginRuntime: @unchecked Sendable {
    private static let liveLock = NSLock()
    nonisolated(unsafe) private static var live = 0
    /// How many engines exist right now (tests and the debug report use it to prove nothing starts without a plugin).
    public static var liveCount: Int { liveLock.lock(); defer { liveLock.unlock() }; return live }
    private static func adjustLive(_ delta: Int) { liveLock.lock(); live += delta; liveLock.unlock() }

    public let manifest: PluginManifest
    private let source: String
    private weak var host: PluginHostAPI?
    private let callbackLimit, loadLimit: TimeInterval
    private let queue: DispatchQueue

    // Shared between the plugin queue, the watchdog and callers; guarded by `lock`.
    private let lock = NSLock()
    private var _state = PluginRuntimeState.idle
    private var _logLines: [String] = []
    private var runningSince: Date?
    private var currentLimit: TimeInterval = 0
    private var struckThisCall = false
    private var strikes = 0
    private var watchdog: DispatchSourceTimer?

    // Touched only on `queue`.
    private var vm: JSVirtualMachine?
    private var context: JSContext?
    private var timers: [Int: JSValue] = [:]
    private var cancelledTimers: Set<Int> = []
    private var nextTimer = 1
    private var pending: [Int: (resolve: JSValue, reject: JSValue)] = [:]
    private var nextToken = 1
    private var loadError: String?

    public static let maxLogLines = 500

    public var state: PluginRuntimeState { lock.lock(); defer { lock.unlock() }; return _state }
    public var logLines: [String] { lock.lock(); defer { lock.unlock() }; return _logLines }

    public init(manifest: PluginManifest, source: String, host: PluginHostAPI, callbackLimit: TimeInterval = 2, loadLimit: TimeInterval = 10) {
        self.manifest = manifest
        self.source = source
        self.host = host
        self.callbackLimit = callbackLimit
        self.loadLimit = loadLimit
        queue = DispatchQueue(label: "Notepad4Mac.plugin.\(manifest.id)", qos: .userInitiated)
    }

    // MARK: lifecycle

    /// Starts the engine and runs the plugin's script, on its own queue. Returns at once.
    public func load() {
        lock.lock()
        guard _state == .idle else { lock.unlock(); return }
        _state = .loading
        lock.unlock()
        startWatchdog()
        queue.async { [self] in
            guard state == .loading else { return }
            let vm = JSVirtualMachine()!
            let context = JSContext(virtualMachine: vm)!
            self.vm = vm
            self.context = context
            Self.adjustLive(1)
            install(in: context)
            guarded(limit: loadLimit) { context.evaluateScript(source, withSourceURL: URL(string: "plugin:///\(manifest.id)/\(manifest.main ?? "main.js")")) }
            lock.lock()
            let failed = loadError
            if _state == .loading { _state = failed == nil ? .running : .stopped }   // the quarantine below replaces `.stopped` for a failure
            lock.unlock()
            if let failed { quarantine("Failed to load: \(failed)") }
        }
    }

    /// Stops the engine. Pending timers and promises are dropped.
    public func stop() {
        lock.lock()
        if case .quarantined = _state {} else { _state = .stopped }
        let timer = watchdog
        watchdog = nil
        lock.unlock()
        timer?.cancel()
        queue.async { [self] in
            timers = [:]
            pending = [:]
            context = nil
            if vm != nil { vm = nil; Self.adjustLive(-1) }
        }
    }

    /// Blocks until work already queued has run. For tests; never call it from the main thread in the app, and never on a quarantined plugin.
    public func waitForIdle() { queue.sync {} }

    // MARK: calls into the plugin

    public func runCommand(_ id: String, args: [Any]) {
        let box = Unchecked(value: args)
        queue.async { [self] in
            guard isLive, let context else { return }
            guarded(limit: callbackLimit) {
                _ = context.objectForKeyedSubscript("__n4m_runCommand").call(withArguments: [id, box.value])
            }
        }
    }

    /// Delivers an event to the plugin's listeners (`"documents.change"`, `"window.focus"`, …).
    public func emit(_ event: String, _ payload: [String: Any]) {
        let box = Unchecked(value: payload)
        queue.async { [self] in
            guard isLive, let context else { return }
            guarded(limit: callbackLimit) {
                _ = context.objectForKeyedSubscript("__n4m_dispatch").call(withArguments: [event, box.value])
            }
        }
    }

    private var isLive: Bool {
        lock.lock(); defer { lock.unlock() }
        return _state == .running || _state == .loading
    }

    // MARK: permissions

    public static func requiredPermission(namespace: String, method: String) -> PluginPermission? {
        switch namespace {
        case "files": return ["write", "remove", "mkdir", "rename", "trash", "copy"].contains(method) ? .filesWrite : .filesRead
        case "process": return .process
        case "net": return .network
        case "clipboard": return .clipboard
        case "window": return ["setChrome", "showRegion", "setRegionSize", "enableTabs"].contains(method) ? .window : nil
        case "ui": return method == "setTheme" ? .window : nil
        case "editor": return method == "setFont" ? .window : nil
        default: return nil
        }
    }

    /// Calls that wait for something (disk, a program, the network, the user) return a Promise.
    public static func isAsync(namespace: String, method: String) -> Bool {
        switch namespace {
        case "files": return method != "watch" && method != "unwatch"
        case "process", "net": return true
        case "ui": return ["prompt", "quickPick", "confirm"].contains(method)
        case "workspace": return method == "openFolder"
        default: return false
        }
    }

    // MARK: guarding callbacks

    /// Runs one callback with the watchdog watching it. A callback that finishes late still counts as a strike.
    private func guarded(limit: TimeInterval, _ body: () -> Void) {
        lock.lock()
        runningSince = Date()
        currentLimit = limit
        struckThisCall = false
        lock.unlock()
        body()
        lock.lock()
        let elapsed = runningSince.map { Date().timeIntervalSince($0) } ?? 0
        runningSince = nil
        var tooSlow = false
        if elapsed > limit, !struckThisCall { strikes += 1; tooSlow = true }
        let out = strikes >= 2
        lock.unlock()
        if tooSlow { record(.warn, "A callback took \(String(format: "%.1f", elapsed)) s (limit \(String(format: "%.1f", limit)) s)") }
        if out { quarantine("Callbacks ran longer than \(String(format: "%.1f", limit)) s more than once") }
    }

    private func startWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        let interval = max(0.01, min(0.05, callbackLimit / 4))
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in self?.watchdogTick() }
        lock.lock()
        watchdog = timer
        lock.unlock()
        timer.resume()
    }

    private func watchdogTick() {
        lock.lock()
        guard let since = runningSince else { lock.unlock(); return }
        let elapsed = Date().timeIntervalSince(since)
        var warn = false
        if elapsed > currentLimit, !struckThisCall { struckThisCall = true; strikes += 1; warn = true }
        let out = strikes >= 2 || elapsed > currentLimit * 2
        let limit = currentLimit
        lock.unlock()
        if warn { record(.warn, "A callback has been running for over \(String(format: "%.1f", limit)) s") }
        if out { quarantine("A callback ran longer than \(String(format: "%.1f", limit)) s") }
    }

    private func quarantine(_ reason: String) {
        lock.lock()
        if case .quarantined = _state { lock.unlock(); return }
        if _state == .stopped, loadError == nil { lock.unlock(); return }
        _state = .quarantined(reason)
        let timer = watchdog
        watchdog = nil
        lock.unlock()
        timer?.cancel()
        record(.error, "Plugin switched off: \(reason)")
        host?.pluginEvent(plugin: manifest.id, kind: .state, message: "quarantined: \(reason)")
    }

    private func record(_ kind: PluginEventKind, _ text: String) {
        let label: String
        switch kind { case .log: label = "log"; case .warn: label = "warn"; case .error: label = "error"; case .state: label = "state" }
        lock.lock()
        _logLines.append("\(label): \(text)")
        if _logLines.count > Self.maxLogLines { _logLines.removeFirst(_logLines.count - Self.maxLogLines) }
        lock.unlock()
        host?.pluginEvent(plugin: manifest.id, kind: kind, message: text)
    }

    // MARK: the JavaScript side

    private func makeError(_ name: String, _ message: String, in context: JSContext) -> JSValue {
        context.objectForKeyedSubscript("__n4m_makeError").call(withArguments: [name, message])
    }

    private func install(in context: JSContext) {
        context.exceptionHandler = { [weak self] _, exception in
            guard let self else { return }
            let text = Self.describe(exception)
            if self.state == .loading { self.loadError = self.loadError ?? text }
            self.record(.error, text)
        }

        let log: @convention(block) (String, String) -> Void = { [weak self] level, text in
            self?.record(level == "warn" ? .warn : level == "error" ? .error : .log, text)
        }
        context.setObject(log, forKeyedSubscript: "__n4m_log" as NSString)

        let isAsync: @convention(block) (String, String) -> Bool = { ns, method in Self.isAsync(namespace: ns, method: method) }
        context.setObject(isAsync, forKeyedSubscript: "__n4m_isAsync" as NSString)

        let call: @convention(block) (String, String, JSValue) -> JSValue? = { [weak self] ns, method, args in
            guard let self, let context = self.context else { return nil }
            if let denied = self.denial(ns, method) { context.exception = self.makeError("PermissionError", denied, in: context); return nil }
            guard let host = self.host else { return nil }
            do {
                let result = try host.hostCall(plugin: self.manifest.id, namespace: ns, method: method, args: args.toArray() ?? [])
                return result.map { JSValue(object: $0, in: context) }
            } catch {
                context.exception = self.makeError("Error", "\(error.localizedDescription)", in: context)
                return nil
            }
        }
        context.setObject(call, forKeyedSubscript: "__n4m_call" as NSString)

        let callAsync: @convention(block) (String, String, JSValue, JSValue, JSValue) -> Void = { [weak self] ns, method, args, resolve, reject in
            guard let self, let context = self.context else { return }
            if let denied = self.denial(ns, method) {
                _ = reject.call(withArguments: [self.makeError("PermissionError", denied, in: context)])
                return
            }
            guard let host = self.host else { return }
            let token = self.nextToken
            self.nextToken += 1
            self.pending[token] = (resolve, reject)
            host.hostCallAsync(plugin: self.manifest.id, namespace: ns, method: method, args: args.toArray() ?? []) { [weak self] result in
                guard let runtime = self else { return }
                let box = Unchecked(value: result)
                runtime.queue.async { runtime.settle(token, box.value) }
            }
        }
        context.setObject(callAsync, forKeyedSubscript: "__n4m_callAsync" as NSString)

        let setTimer: @convention(block) (JSValue, Double, Bool) -> Int = { [weak self] fn, ms, repeating in
            guard let self else { return 0 }
            let id = self.nextTimer
            self.nextTimer += 1
            self.timers[id] = fn
            self.arm(id, after: max(0, ms) / 1000, repeating: repeating)
            return id
        }
        context.setObject(setTimer, forKeyedSubscript: "__n4m_setTimer" as NSString)

        let clearTimer: @convention(block) (Int) -> Void = { [weak self] id in
            self?.timers[id] = nil
        }
        context.setObject(clearTimer, forKeyedSubscript: "__n4m_clearTimer" as NSString)

        context.evaluateScript(Self.shim, withSourceURL: URL(string: "plugin:///n4m/shim.js"))
    }

    private func denial(_ ns: String, _ method: String) -> String? {
        guard let needed = Self.requiredPermission(namespace: ns, method: method), !manifest.permissions.contains(needed) else { return nil }
        return "n4m.\(ns).\(method) needs the \"\(needed.rawValue)\" permission"
    }

    private func arm(_ id: Int, after seconds: TimeInterval, repeating: Bool) {
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.isLive, let fn = self.timers[id] else { return }
            if !repeating { self.timers[id] = nil }
            self.guarded(limit: self.callbackLimit) { _ = fn.call(withArguments: []) }
            if repeating, self.timers[id] != nil { self.arm(id, after: max(seconds, 0.001), repeating: true) }
        }
    }

    private func settle(_ token: Int, _ result: Result<Any?, Error>) {
        guard isLive, let context, let pair = pending.removeValue(forKey: token) else { return }
        guarded(limit: callbackLimit) {
            switch result {
            case let .success(value): _ = pair.resolve.call(withArguments: [value.map { JSValue(object: $0, in: context) as Any } ?? NSNull()])
            case let .failure(error): _ = pair.reject.call(withArguments: [makeError("Error", error.localizedDescription, in: context)])
            }
        }
    }

    private static func describe(_ exception: JSValue?) -> String {
        guard let exception else { return "Unknown error" }
        let message = exception.objectForKeyedSubscript("message")?.toString() ?? exception.toString() ?? "Unknown error"
        let line = exception.objectForKeyedSubscript("line")
        if let line, line.isNumber { return "\(message) (line \(line.toInt32()))" }
        return message
    }

    private static let shim = """
    (function (global) {
      'use strict';
      var rawCall = global.__n4m_call, rawCallAsync = global.__n4m_callAsync, isAsync = global.__n4m_isAsync, rawLog = global.__n4m_log;
      var commands = {}, listeners = {};
      global.__n4m_makeError = function (name, message) { var e = new Error(message); e.name = name; return e; };
      function format(args) {
        return Array.prototype.map.call(args, function (x) {
          if (typeof x === 'string') return x;
          try { var s = JSON.stringify(x); return s === undefined ? String(x) : s; } catch (e) { return String(x); }
        }).join(' ');
      }
      global.console = {
        log: function () { rawLog('log', format(arguments)); }, info: function () { rawLog('log', format(arguments)); },
        debug: function () { rawLog('log', format(arguments)); },
        warn: function () { rawLog('warn', format(arguments)); }, error: function () { rawLog('error', format(arguments)); }
      };
      global.setTimeout = function (fn, ms) { return global.__n4m_setTimer(fn, ms || 0, false); };
      global.setInterval = function (fn, ms) { return global.__n4m_setTimer(fn, ms || 0, true); };
      global.clearTimeout = global.clearInterval = function (id) { global.__n4m_clearTimer(id); };

      function namespace(path) {
        return new Proxy(function () {}, {
          get: function (_, prop) {
            if (typeof prop !== 'string') return undefined;
            var ns = path.join('.');
            if (prop === 'on') return function (name, fn) { (listeners[ns + '.' + name] = listeners[ns + '.' + name] || []).push(fn); };
            if (prop === 'off') return function (name, fn) {
              var l = listeners[ns + '.' + name]; if (!l) return; var i = l.indexOf(fn); if (i >= 0) l.splice(i, 1);
            };
            return namespace(path.concat(prop));
          },
          apply: function (_, __, args) {
            if (path.length < 2) throw new TypeError('n4m.' + path.join('.') + ' is not a function');
            var method = path[path.length - 1], ns = path.slice(0, -1).join('.');
            var list = Array.prototype.slice.call(args);
            if (isAsync(ns, method)) return new Promise(function (resolve, reject) { rawCallAsync(ns, method, list, resolve, reject); });
            return rawCall(ns, method, list);
          }
        });
      }
      var n4m = {
        log: function () { rawLog('log', format(arguments)); },
        commands: {
          register: function (id, fn) {
            if (typeof id !== 'string' || typeof fn !== 'function') throw new TypeError('n4m.commands.register(id, fn)');
            commands[id] = fn; rawCall('commands', 'register', [id]);
          },
          execute: function (id) { return rawCall('commands', 'execute', Array.prototype.slice.call(arguments)); }
        }
      };
      ['window', 'documents', 'editor', 'files', 'process', 'net', 'clipboard', 'storage', 'settings', 'workspace'].forEach(function (ns) { n4m[ns] = namespace([ns]); });
      // n4m.ui is the generic namespace plus statusItem, whose onClick function stays here (functions cannot cross to the app).
      var clickHandlers = {}, panelHandlers = {}, ui = namespace(['ui']);
      var panelEvents = { select: 'onSelect', click: 'onClick', change: 'onChange', submit: 'onSubmit', expand: 'onExpand', contextMenu: 'onContextMenu' };
      n4m.ui = new Proxy(ui, {
        get: function (target, prop) {
          if (prop === 'panel') {
            // Like status items, a panel's handlers (onSelect, onClick, onChange, onSubmit, onExpand, onContextMenu) stay in JavaScript.
            return function (options) {
              var plain = {}, handlers = {}; options = options || {};
              Object.keys(options).forEach(function (k) { if (typeof options[k] === 'function') handlers[k] = options[k]; else plain[k] = options[k]; });
              var id = plain.id;
              panelHandlers[id] = handlers;
              rawCall('ui', 'panel', [plain]);
              return {
                id: id,
                update: function (view) { return rawCall('ui', 'panelUpdate', [id, view]); },
                show: function () { return rawCall('ui', 'panelShow', [id]); },
                hide: function () { return rawCall('ui', 'panelHide', [id]); },
                dispose: function () { delete panelHandlers[id]; return rawCall('ui', 'panelDispose', [id]); }
              };
            };
          }
          if (prop !== 'statusItem') return target[prop];
          return function (id, options) {
            var plain = {}; options = options || {};
            Object.keys(options).forEach(function (k) { if (typeof options[k] !== 'function') plain[k] = options[k]; });
            if (typeof options.onClick === 'function') clickHandlers[id] = options.onClick;
            return rawCall('ui', 'statusItem', [id, plain]);
          };
        }
      });
      global.n4m = n4m;
      global.__n4m_runCommand = function (id, args) {
        var fn = commands[id];
        if (!fn) throw new Error('No command "' + id + '" is registered');
        return fn.apply(null, args || []);
      };
      global.__n4m_dispatch = function (event, payload) {
        if (event === 'ui.statusItemClick' && payload && clickHandlers[payload.id]) {
          try { clickHandlers[payload.id](); } catch (e) { rawLog('error', String(e && e.message || e)); }
        }
        if (event === 'ui.event' && payload && panelHandlers[payload.panel]) {
          var handler = panelHandlers[payload.panel][panelEvents[payload.kind]];
          if (typeof handler === 'function') { try { handler(payload.node, payload.value); } catch (e) { rawLog('error', String(e && e.message || e)); } }
        }
        var l = listeners[event]; if (!l) return;
        l.slice().forEach(function (fn) { try { fn(payload); } catch (e) { rawLog('error', String(e && e.message || e)); } });
      };
    })(this);
    """
}
