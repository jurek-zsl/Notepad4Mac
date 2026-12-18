# Plugin System and NoteCode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a JavaScript plugin system to Notepad4Mac that can restyle and restructure the window, and ship NoteCode, a VSCode-style plugin built only on it.

**Architecture:** Testable logic (manifest, permissions, package install, key bindings, menu merging, JS runtime, fuzzy matcher, tokenizer, theme tokens, layout model) lives in `Sources/NotepadCore/Plugins/`. The app target (`Sources/Notepad4Mac/Plugins/`) owns the plugin manager, Plugins menu, consent and manager windows, layout regions, view-tree renderer, gutter, decorations and tab strip. One `JSVirtualMachine` per plugin on its own serial queue; the main thread never waits on a plugin queue.

**Tech Stack:** Swift 6 (app target in Swift 5 mode, as today), AppKit, JavaScriptCore, WebKit (on demand only), XCTest via `swift test`. No dependencies.

**Spec:** `docs/superpowers/specs/2026-12-18-plugin-system-design.md`

## Global Constraints

- macOS 14+, Swift 6 toolchain, Apple frameworks only, no third-party dependencies.
- Logic that needs no window goes in `NotepadCore` with a test in `Tests/NotepadCoreTests`; the app target only draws and wires.
- Custom drawing is crisp: whole points, no anti-aliasing, no rounded corners, no shadows (use `Crisp`).
- Plugins and archives are untrusted: read in memory, `ZipLimits` limits, names from a zip never used as paths.
- `apiVersion` is the integer `1`. Plugin `id` is reverse-DNS, lowercase letters, digits, `.` and `-`.
- Ranges in the JS API are UTF-16 offsets `{start, end}`; line numbers are 1-based.
- Plugins are off until enabled; installing never enables. With no plugin enabled no `JSVirtualMachine` is created.
- No private JavaScriptCore API. Never call a plugin synchronously from the main thread.
- Debug env: `NOTEPAD_PLUGINSDIR=/dir` (plugin folder), `NOTEPAD_PLUGINS=id,id` (enable for this run, consent skipped, nothing saved), `NOTEPAD_NOPLUGINS=1` (safe mode).
- Version stays `1.2.0` in `VERSION`; CHANGELOG gets an "Unreleased" entry.

## Review Focus

- A `plugin.json` that is empty, not an object, 5 MB, or has wrong types: the plugin is listed as "invalid" with a reason; nothing crashes.
- A `.n4mplugin` containing `../x`, `/abs`, or backslash names, or a folder name that collides with an installed plugin: rejected or installed under a safe name, never outside the Plugins folder.
- A plugin whose JS throws at load, in a callback, or loops forever: the app and other plugins keep working; the plugin is logged, then quarantined.
- A plugin updated to request more permissions than the user consented to: it stays off until re-consented.
- A plugin binding a key that a built-in uses (for example ⌘S) without `keys:override`: the binding is ignored and logged; the built-in wins.
- Disabling or quarantining a plugin while its panels, tabs, decorations and status items are on screen: all of its contributions disappear and documents keep their text (extra documents become windows).
- Text with emoji/astral characters and CRLF: decorations and tokenizer ranges stay aligned (UTF-16 offsets).

---

## File Structure

Core (`Sources/NotepadCore/Plugins/`):
- `PluginPermission.swift` — `PluginPermission` enum and parsing.
- `PluginManifest.swift` — `PluginManifest` Codable model, `PluginManifest.parse(Data)` with validation.
- `PluginPackage.swift` — `PluginPackage` (files in memory), `PluginInstaller` (zip/folder to disk, safe names).
- `PluginConsent.swift` — `PluginConsentStore` (what the user allowed, keyed by id plus manifest hash).
- `KeyBinding.swift` — `KeyBinding.parse`, `WhenClause`.
- `PluginMenus.swift` — merging contributions into `MenuModel`.
- `PluginRuntime.swift` — `PluginRuntime`, `PluginHostAPI` protocol, watchdog.
- `FuzzyMatcher.swift` — `FuzzyMatcher.score`.
- `ThemeTokens.swift` — `PluginTheme`, `ChromeSettings` (step 2).
- `LayoutModel.swift` — `Region`, `ViewNode` (step 2).
- `SyntaxGrammar.swift`, `SyntaxTokenizer.swift` — rule-based tokenizer (step 3).

App (`Sources/Notepad4Mac/Plugins/`): `PluginManager.swift`, `PluginsMenu.swift`, `ConsentPanel.swift`, `PluginManagerWindow.swift`, `PluginLogWindow.swift`, `RegionLayoutView.swift`, `ViewTreeRenderer.swift`, `GutterRuler.swift`, `DecorationController.swift`, `TabStripView.swift`, `JSBridge.swift`.

Bundled/other: `Resources/Plugins/notecode/…`, `Examples/Plugins/*`, `Scripts/pack-plugin.sh`, `docs/making-plugins.md`, `docs/design/plugins.md`.

---

# Step 1: Host

### Task 1: Permissions and manifest

**Files:** Create `Sources/NotepadCore/Plugins/PluginPermission.swift`, `PluginManifest.swift`; Test `Tests/NotepadCoreTests/PluginManifestTests.swift`.

**Interfaces:**
- Produces: `public enum PluginPermission: String, CaseIterable, Sendable { case window, filesRead = "files:read", filesWrite = "files:write", process, network, clipboard, keysOverride = "keys:override", uiHTML = "ui:html"; public var summary: String }`
- Produces: `public struct PluginManifest: Sendable, Equatable` with `id, name, version: String`, `apiVersion: Int`, `author, description, main: String?`, `permissions: [PluginPermission]`, `activate: Activation` (`.startup`, `.onCommand`, `.onLanguage(String)`), `contributes: Contributions` (`commands: [CommandSpec{id,title}]`, `keybindings: [KeybindingSpec{command,key,when?}]`, `menus: [String:[MenuItemSpec{command, separatorBefore}]]`, `hideMenuItems: [String]`, `statusItems: [StatusItemSpec{id,align}]`, `settings: [String:SettingSpec]`; later steps add themes, chrome, layout, grammars as raw `JSONValue`s validated in their own tasks), `tabs: Bool`.
- Produces: `public enum ManifestError: Error, Equatable { case notJSON, notObject, tooLarge, missing(String), invalid(String), unsupportedAPI(Int) }`; `public static func PluginManifest.parse(_ data: Data, supportedAPI: Int = 1) throws -> PluginManifest`; `public static let PluginManifest.maxBytes = 256 * 1024`.
- Produces: `public indirect enum JSONValue: Equatable, Sendable, Codable` (null, bool, number, string, array, object) used for pass-through contributions.

- [ ] **Step 1: Write failing tests** in `PluginManifestTests`: `testParsesMinimalManifest` (id `dev.example.zen`, name, version, apiVersion 1 → fields set, permissions empty, activate `.startup`); `testRejectsBadId` (`"../x"`, `"Has Space"`, `""` → `.invalid("id")`); `testRejectsEmptyAndNonObject` (empty data → `.notJSON`, `[]` → `.notObject`); `testRejectsOversize` (300 KB → `.tooLarge`); `testRejectsNewerAPI` (`apiVersion: 2` → `.unsupportedAPI(2)`); `testUnknownPermissionIsInvalid` (`"teleport"` → `.invalid("permissions")`); `testParsesContributions` (the `contributes` block from spec §2 round-trips: commands, keybindings, menus, statusItems, settings); `testUnknownContributeKeysIgnored`.
- [ ] **Step 2: Run** `swift test --filter PluginManifestTests` — expect compile failure (types missing).
- [ ] **Step 3: Implement** the types above. Decode with `JSONSerialization` into `JSONValue` and validate by hand (clear `ManifestError`s), not by auto-Codable, so wrong types give `.invalid(field)`.
- [ ] **Step 4: Run** the filter — expect all pass.
- [ ] **Step 5: Commit** `git add Sources/NotepadCore/Plugins Tests/NotepadCoreTests/PluginManifestTests.swift && git commit -m "Plugins: manifest and permissions"`.

### Task 2: Package install and consent

**Files:** Create `PluginPackage.swift`, `PluginConsent.swift`; Test `PluginPackageTests.swift`, `PluginConsentTests.swift`.

**Interfaces:**
- Consumes: `ZipArchive(data:limits:)`, `contents(of:)`, `entryNames`; `PluginManifest.parse`.
- Produces: `public struct PluginPackage: Sendable { public let manifest: PluginManifest; public let files: [String: Data] }` with `init(zip: Data) throws` and `init(folder: URL) throws`; `public enum PluginInstallError: Error, Equatable { case unsafeName(String), noManifest, manifest(ManifestError), exists(String), tooLarge }`.
- Produces: `public enum PluginInstaller { public static func install(_ zip: Data, into folder: URL) throws -> String }` — writes to `<folder>/<id>`; returns the id; replaces an existing folder with the same id only via `replace: Bool = false` parameter, else throws `.exists`.
- Produces: `public static func PluginPackage.isSafe(name: String) -> Bool` (no leading `/`, no `..` components, no `\`, no NUL, ≤ 200 chars).
- Produces: `public struct PluginConsentStore { public init(load: @escaping () -> [String:String], save: @escaping ([String:String]) -> Void); public func isGranted(_ m: PluginManifest) -> Bool; public mutating func grant(_ m: PluginManifest); public mutating func revoke(id: String) }` where the stored value is `PluginManifest.permissionFingerprint` (SHA-256 hex of sorted permission raw values + `main` + hosts), so any permission change needs fresh consent.

- [ ] **Step 1: Write failing tests**: package: `testReadsZipWithManifestAndMain`, `testRejectsParentTraversalNames` (`../evil.js` → `.unsafeName`), `testRejectsAbsoluteAndBackslashNames`, `testNoManifest`, `testInstallWritesUnderId` (temp dir, files land only under `<dir>/dev.example.zen/`), `testInstallExistingThrowsUnlessReplace`, `testFolderPackageReadsFiles`. Consent: `testGrantThenGranted`, `testMorePermissionsInvalidatesConsent`, `testSamePermissionsNewVersionKeepsConsent`, `testRevoke`.
- [ ] **Step 2: Run** `swift test --filter "PluginPackageTests|PluginConsentTests"` — expect fail.
- [ ] **Step 3: Implement.** Reject any zip entry failing `isSafe` before reading anything; skip directory entries; cap total at `ZipLimits` defaults; hash with CryptoKit `SHA256`.
- [ ] **Step 4: Run** — expect pass.
- [ ] **Step 5: Commit** `Plugins: packages, installer, consent`.

### Task 3: Key bindings, when-clauses, menu merging

**Files:** Create `KeyBinding.swift`, `PluginMenus.swift`; Modify `Sources/NotepadCore/MenuModel.swift`; Test `KeyBindingTests.swift`, `PluginMenusTests.swift`, extend `MenuModelTests.swift`.

**Interfaces:**
- Produces: `public enum KeyBinding { public static func parse(_ text: String) -> Shortcut? }` — `"cmd+shift+p"`, `"ctrl+alt+n"`, `"f5"`, case-insensitive, `opt`=`alt`, requires a key; modifiers-only → nil.
- Produces: `public struct WhenClause: Equatable, Sendable { public init?(_ text: String); public func evaluate(_ context: [String: String]) -> Bool }` supporting a bare key (true if present and not `"false"`), `key == "value"`, `key != "value"`, `!key`, and `&&`.
- Produces: `MenuEntry` gains `case command(id: String, title: String, shortcut: Shortcut?)`; `MenuModel.menus(skinNames:recentPaths:plugins: [PluginMenuContribution])` where `public struct PluginMenuContribution: Sendable { menu: String; entries: [MenuEntry]; hide: [String] }`; contributed entries are appended to an existing menu (after a separator) or form a new menu before Help; `hide` removes built-in items whose `AppAction.rawValue` is listed.
- Produces: `public enum PluginKeyResolver { public static func accepted(_ bindings: [(plugin: String, shortcut: Shortcut)], builtIn: Set<Shortcut>, overridable: Set<String>) -> (accepted: [(String, Shortcut)], rejected: [(String, Shortcut)]) }`.

- [ ] **Step 1: Write failing tests**: `testParseCmdShiftP` (`Shortcut(key:"p",command:true,shift:true)`), `testParseF5`, `testParseModifiersOnlyIsNil`, `testParseAltAliases`; when-clause: `testBareKey`, `testEquals`, `testNotEquals`, `testNegation`, `testAnd`, `testMissingKeyFalse`; menus: `testContributedItemsAppendedToExistingMenu`, `testContributedNewMenuBeforeHelp`, `testHideBuiltInByActionName`, `testDefaultMenusUnchangedWithNoPlugins` (equals old `menus`); resolver: `testBuiltInWinsWithoutOverride`, `testOverrideAllowedWithPermission`.
- [ ] **Step 2: Run** filters — expect fail.
- [ ] **Step 3: Implement.** Keep `MenuModel.menus` and `menus(skinNames:recentPaths:)` as they are (default-argument overload) so existing callers and tests do not change.
- [ ] **Step 4: Run** `swift test` (whole suite) — expect pass.
- [ ] **Step 5: Commit** `Plugins: key bindings and menu merging`.

### Task 4: JavaScript runtime

**Files:** Create `PluginRuntime.swift`; Test `PluginRuntimeTests.swift`.

**Interfaces:**
- Consumes: `PluginManifest`, `PluginPermission`.
- Produces: `public protocol PluginHostAPI: AnyObject, Sendable` with `func hostCall(plugin: String, namespace: String, method: String, args: [Any]) throws -> Any?` (called on the plugin queue; the app implements it by hopping to main as needed; permission checks happen before it is called, in the runtime) and `func pluginEvent(plugin: String, kind: PluginEventKind, message: String)`.
- Produces: `public final class PluginRuntime: @unchecked Sendable { public init(manifest: PluginManifest, source: String, host: PluginHostAPI, callbackLimit: TimeInterval = 2, loadLimit: TimeInterval = 10); public func load(); public func emit(_ event: String, _ payload: [String: Any]); public func runCommand(_ id: String, args: [Any]); public private(set) var state: State (.loading, .running, .quarantined(reason: String), .stopped); public func stop(); public var logLines: [String] }`.
- The runtime defines the globals: `console.log/warn/error` → `n4m.log`; `setTimeout/setInterval/clearTimeout/clearInterval`; `n4m.commands.register(id, fn)`; `n4m.settings.get/set`; and a generic `n4m.<namespace>.<method>(...)` forwarder for namespaces `window, documents, editor, ui, files, process, net, clipboard, storage` that checks the permission table (`files`→`files:read`/`files:write` by method, `process`, `net`→`network`, `clipboard`) and throws `PermissionError` into JS. Events: `n4m.<ns>.on(name, fn)` registers listeners the runtime calls for `emit`.
- Results of host calls that wait (files, process, net) are Promises resolved by `PluginRuntime.resolve(token, value)` / `reject`.

- [ ] **Step 1: Write failing tests** with a `MockHost` recording calls: `testLoadRunsScriptAndRegistersCommand`; `testRunCommandInvokesCallback` (command sets `n4m.storage.set`, mock sees `("storage","set",["k","v"])`); `testConsoleLogCaptured`; `testThrowAtLoadMarksQuarantinedWithMessage`; `testThrowInCallbackLoggedAndStillRunning`; `testPermissionErrorWithoutGrant` (script calls `n4m.process.run` without `process` → the JS sees `PermissionError`, host never called); `testPermissionGrantedCallsHost`; `testSetTimeoutFires` (50 ms, expectation); `testEmitDeliversToListener`; `testInfiniteLoopQuarantinedAndMainStaysResponsive` (callbackLimit 0.3: `while(true){}` in a command; assert `state` becomes `.quarantined` within 2 s while the test thread was never blocked; later `emit` is a no-op); `testNoVirtualMachineUntilLoad` (a static `PluginRuntime.liveCount` is 0 before `load()`, 1 after, 0 after `stop()`).
- [ ] **Step 2: Run** `swift test --filter PluginRuntimeTests` — expect fail.
- [ ] **Step 3: Implement.** Serial `DispatchQueue` per runtime; `JSVirtualMachine` created inside `load()` on that queue. Watchdog: a `DispatchSourceTimer` armed before each callback; on expiry set a strike, on the second strike quarantine (stop sending events, set state, tell the host). Never block the caller of `emit`/`runCommand`.
- [ ] **Step 4: Run** the filter, then `swift test` — expect pass.
- [ ] **Step 5: Commit** `Plugins: JavaScript runtime with permissions and watchdog`.

### Task 5: Fuzzy matcher

**Files:** Create `FuzzyMatcher.swift`; Test `FuzzyMatcherTests.swift`.

**Interfaces:** Produces `public enum FuzzyMatcher { public static func score(query: String, candidate: String) -> Int? ; public static func rank(query: String, candidates: [String]) -> [(index: Int, score: Int, positions: [Int])] }`. nil = no match; higher = better; consecutive characters, word starts and path-separator starts score higher; case-insensitive; empty query matches everything with equal score in original order.

- [ ] **Step 1: Write failing tests**: `testSubsequenceMatches`, `testNonSubsequenceIsNil`, `testConsecutiveBeatsScattered` ("abc" in "abcdef" > "a_b_c"), `testWordStartBeatsMiddle` ("fm" → "FileManager" > "chaffmore"), `testCaseInsensitive`, `testEmptyQueryKeepsOrder`, `testRankReturnsPositionsForHighlight`.
- [ ] **Step 2: Run** — fail. **Step 3: Implement** (greedy scan with bonus table). **Step 4: Run** — pass. **Step 5: Commit** `Plugins: fuzzy matcher`.

### Task 6: App plugin manager, Plugins menu, consent, log, manager window

**Files:** Create `Sources/Notepad4Mac/Plugins/PluginManager.swift`, `JSBridge.swift`, `PluginsMenu.swift`, `ConsentPanel.swift`, `PluginManagerWindow.swift`, `PluginLogWindow.swift`; Modify `ActionRouter.swift`, `AppDelegate.swift`, `MenuStripView.swift`, `StatusBarView.swift`, `NotepadWindowController.swift`, `Sources/NotepadCore/MenuModel.swift` (`AppAction` gains `.plugin*` cases below), `DebugHooks.swift`, `Scripts/build-app.sh` (copy `Resources/Plugins`).

**Interfaces:**
- Produces: `final class PluginManager { static let shared; var pluginsFolder: URL; private(set) var plugins: [InstalledPlugin]; func reload(); func setEnabled(_ id: String, _ on: Bool) -> Bool (shows `ConsentPanel` if consent missing); func install(from: URL) throws; func uninstall(id:); func runCommand(_ id: String); var menuContributions: [PluginMenuContribution]; var keyBindings; func statusItems(for window) -> [StatusItem] }` and `struct InstalledPlugin { manifest, folder, isEnabled, status: .off | .running | .invalid(String) | .quarantined(String) | .needsConsent }`.
- Produces: `AppAction` cases `pluginManager, pluginInstall, pluginOpenFolder, pluginReload, pluginLog`; the `Plugins` menu (File/Edit/…/View/Plugins/Help) is always shown, with those items then each enabled plugin's contributed menu entries.
- `JSBridge` implements `PluginHostAPI` for step 1: `commands`, `settings`, `storage`, `ui.statusItem`, `ui.toast`, `ui.prompt`, `ui.quickPick`, `ui.confirm`, `window.current`, `documents.current`, `editor.getText/insert/replace/selection/setSelection`, `files.*` and `process.run` (scoped by permission; `workspace` scope arrives with NoteCode, step 4) and `net.fetch`.
- `MenuStripView` reads menus from `MenuModel.menus(skinNames:recentPaths:plugins:)` for both open and layout; the real `NSMenu` is rebuilt when plugins change (`.pluginsDidChange` notification).
- Status items: `StatusBarView` gains `var pluginItems: [(id: String, text: String, align: Align)]` drawn left or right of the built-in fields.
- `NOTEPAD_PLUGINSDIR`, `NOTEPAD_PLUGINS`, `NOTEPAD_NOPLUGINS` honoured by `PluginManager`; enabled set and consent persist in `UserDefaults` (`pluginsEnabled`, `pluginConsent`).

- [ ] **Step 1: Failing tests** go in core where possible (done in Tasks 1 to 5). App-level check script `Scripts/check-plugins.sh`: builds, creates a temp plugins dir containing `hello` (declarative: command, menu, keybinding, status item) and `broken` (invalid JSON) and `looper` (infinite loop), launches the app with `NOTEPAD_PLUGINSDIR`, `NOTEPAD_PLUGINS=dev.example.hello,dev.example.looper`, `NOTEPAD_DUMP`/`NOTEPAD_SNAPSHOT`, and asserts (via a new debug hook `NOTEPAD_PLUGINREPORT=/path.txt` that writes one line per plugin: `id | status`) that `hello` is running, `broken` is invalid and `looper` is quarantined, and the app still exited normally.
- [ ] **Step 2: Run** `Scripts/check-plugins.sh` before implementing — expect fail (hook missing).
- [ ] **Step 3: Implement** the files above. Order: `PluginManager` (discovery, manifests, consent, enable, runtime lifecycle, bundled-plugin seeding like `SkinStore.seedBundledSkins`), `JSBridge`, menu/router integration, `ConsentPanel` (plain `NSAlert` listing each permission's `summary`), `PluginManagerWindow` (a simple themed window: list with enable checkbox, status, permissions, settings editor from `contributes.settings`, Reload, Uninstall), `PluginLogWindow` (read-only text view of all plugin logs), status items, `DebugHooks` report.
- [ ] **Step 4: Run** `swift build`, `swift test`, `Scripts/check-plugins.sh` — expect pass; also run `NOTEPAD_EXIT_AFTER_SHOW=1` launch with no plugins and confirm `PluginRuntime.liveCount == 0` via the report hook.
- [ ] **Step 5: Commit** `Plugins: manager, Plugins menu, consent, log`.

### Task 7: Example plugins and a first docs pass

**Files:** Create `Examples/Plugins/hello-command/`, `word-goal/` (status item + setting), `Scripts/pack-plugin.sh` (zip a folder to `.n4mplugin`, `--watch` reinstalls on change, modelled on `Scripts/pack-skin.sh`), `docs/making-plugins.md` (manifest, commands, menus, keys, settings, status items, permissions, JS API so far), README "Plugins" section (what, enable, install, trust warning, hello world, cheat sheet, ideas list from the spec), CHANGELOG "Unreleased"; Test `Tests/NotepadCoreTests/ExamplePluginsTests.swift` parsing every example's manifest and running its `main.js` in a `PluginRuntime` with a mock host.

- [ ] **Step 1: Write failing test** `testEveryExamplePluginManifestIsValid`, `testHelloCommandRuns`. **Step 2: Run** — fail. **Step 3: Create** the examples and docs. **Step 4: Run** `swift test` — pass. **Step 5: Commit** `Plugins: examples and docs`.

---

# Step 2: Look

### Task 8: Theme tokens and chrome

**Files:** Create `ThemeTokens.swift`; Modify `Theme.swift`, `AppearanceManager.swift`, `TitleBarView.swift`, `MenuStripView.swift`, `NotepadWindowController.swift`, `ActionRouter.swift` (View > Appearance > Themes); Test `ThemeTokensTests.swift`.

**Interfaces:**
- Produces: `public struct PluginTheme: Sendable { id, label: String; base: Theme; extras: ThemeExtras }` with `public static func parse(_ data: Data, fallback: Theme) throws -> PluginTheme`. `ThemeExtras`: `editorFont: String?, editorFontSize: Double?, uiFont: String?, lineHighlight, gutter, gutterText, bracketMatch, accent, activityBar, sideBar, panel, tabActive, tabInactive: RGB?`, `syntax: [String: RGB]` (keys `keyword, string, comment, number, type, function, operator, tag, attribute, variable, constant, punctuation`), metrics `menuHeight, titleBarHeight, borderWidth: Int?`, `crisp: Bool`. Theme JSON maps the existing `Theme` field names plus these.
- Produces: `public struct ChromeSettings: Equatable, Sendable { titleBar: TitleBarMode (.default,.hidden,.native); menuStrip: Visibility; statusBar: StatusBarMode (.default,.hidden,.bottom,.top); windowFrame: FrameMode; static func parse(JSONValue) -> ChromeSettings; func merging(_ later: ChromeSettings) -> ChromeSettings }`.
- Text colours below 3:1 contrast against their background fall back to the base theme's (reuse the skin guard in `SkinPalette`).

- [ ] **Step 1: Failing tests**: `testThemeParsesColoursAndExtras`, `testMissingTokensFallBackToBase`, `testLowContrastTextIgnored`, `testBadHexIsError`, `testChromeParseAndMergeLastWins`, `testChromeUnknownValueKeepsDefault`. **Step 2: Run** — fail. **Step 3: Implement** and wire: `AppearanceManager.theme` layers (Light/Dark/System) < plugin theme < skin; `ThemeExtras` exposed as `AppearanceManager.shared.extras`; window controller applies `ChromeSettings` (hide title bar row, native traffic lights and title, menu strip hidden, status bar top/bottom/hidden, borderless frame) on `.pluginsDidChange`. **Step 4: Run** `swift test`, launch with an example theme plugin and compare `NOTEPAD_SNAPSHOT` PNGs by eye. **Step 5: Commit** `Plugins: theme tokens and chrome`.

### Task 9: Layout regions and view trees

**Files:** Create `LayoutModel.swift`, `RegionLayoutView.swift`, `ViewTreeRenderer.swift`; Modify `NotepadWindowController.swift`, `JSBridge.swift`; Test `LayoutModelTests.swift`.

**Interfaces:**
- Produces: `public enum Region: String { activityBar, left, right, bottom, top }`; `public struct PanelSpec { id, pluginID, title: String; region: Region; icon: String?; view: ViewNode }`; `public indirect enum ViewNode: Equatable { stack(axis,[ViewNode],spacing), split(axis,[ViewNode]), scroll(ViewNode), text(String,style), button(id,title), input(id,placeholder,text), list(id,[RowSpec]), tree(id,[TreeNode]), tabs(id,[TabSpec]), progress(Double?), image(String), separator, html(String) }` with `public static func parse(JSONValue) throws -> ViewNode` (depth ≤ 24, nodes ≤ 5000) and `public func diff(_ new: ViewNode) -> [ViewPatch]` kept simple (full replace per panel id is acceptable for v1; define `ViewPatch.replace`).
- Produces: `RegionLayoutView` (app): a split container around the editor with draggable dividers, per-panel visibility, sizes remembered under `pluginRegionSizes`; commands `n4m.window.showRegion(name,bool)`; JS: `n4m.ui.panel({id,region,title,icon,view})` returns a handle with `update(view)`, `show()`, `hide()`, `dispose()`; events `onSelect/onClick/onChange/onExpand/onContextMenu` delivered as `emit("ui.event", {panel, node, kind, value})`.
- Web view panels (`html` nodes) need `ui:html`, create `WKWebView` lazily, `WebKit` linked only through the view that uses it.

- [ ] **Step 1: Failing tests**: `testParseViewTree`, `testRejectsTooDeep`, `testRejectsTooManyNodes`, `testUnknownNodeTypeIsError`, `testPanelsGroupedByRegion`. **Step 2–4:** implement, build, launch the example `sidebar-demo` plugin (list + tree + button) and screenshot. **Step 5: Commit** `Plugins: layout regions and view trees`.

---

# Step 3: Editor

### Task 10: Gutter, decorations, document events

**Files:** Create `GutterRuler.swift`, `DecorationController.swift`; Modify `EditorViewController.swift`, `ArtTextView.swift`, `JSBridge.swift`; Test `DecorationMathTests.swift` (core helper `RangeMapper` for shifting ranges on edits: `public static func shift(_ range: Range<Int>, edit: Range<Int>, newLength: Int) -> Range<Int>?`).

**Interfaces:** `n4m.editor.decorate(id, ranges, style)` applies `NSLayoutManager` temporary attributes to visible range + 2000 chars margin, clearing by `id`; `n4m.editor.lineNumbers(Bool)`, `n4m.editor.gutter.set(id, [line: {text,color}])` drawn by `GutterRuler` (an `NSRulerView` styled with theme `gutter` tokens); `documents.on('change', fn)` payload `{id, start, removed, inserted, version}` coalesced to ≥ 50 ms; current-line highlight and bracket-match are native toggles `n4m.editor.setOption('highlightCurrentLine'|'matchBrackets'|'autoIndent'|'autoCloseBrackets', Bool)`.

- [ ] **Step 1: Failing tests** for `RangeMapper` (insert before, inside, after; delete overlapping; astral characters count as 2 units). **Step 2–4:** implement, then a UI check with emoji text and CRLF that decorations align (snapshot). **Step 5: Commit** `Plugins: gutter, decorations, editor options`.

### Task 11: Syntax tokenizer and grammars

**Files:** Create `SyntaxGrammar.swift`, `SyntaxTokenizer.swift`, `Resources/Grammars/*.json` (bundled by the build script); Test `SyntaxTokenizerTests.swift`, `GrammarFilesTests.swift`.

**Interfaces:** `public struct SyntaxGrammar { language: String; extensions: [String]; rules: [Rule]; static func parse(Data) throws -> SyntaxGrammar }` (rules: `{match: regex, scope}`, `{begin, end, scope}` for multi-line, `{keywords:[...], scope}`); `public struct Token { range: Range<Int> (UTF-16); scope: String }`; `public enum SyntaxTokenizer { static func tokenize(line: String, grammar: SyntaxGrammar, state: LineState) -> (tokens: [Token], next: LineState); static func tokenize(text: String, grammar:) -> [Token] }`; JS: `n4m.editor.setLanguage(lang)`, `n4m.editor.tokenize(text, lang)`. Highlighting runs on visible lines first, line state cached and invalidated from the edited line downward.

- [ ] **Step 1: Failing tests**: per language golden tests (Swift line comment, block comment spanning lines, string with escape, number; JS template string; Python triple quote; JSON key/string; Markdown heading), `testUnclosedBlockCommentCarriesState`, `testEmojiOffsetsUTF16`, `testCatastrophicRegexGuard` (rule regex compile failure is skipped and reported, a 1 MB single-line input tokenizes within a time cap by truncating at 10 000 chars/line), `testEveryBundledGrammarParses`. **Step 2–4:** implement; ship grammars for the languages listed in spec §8. **Step 5: Commit** `Plugins: syntax tokenizer and grammars`.

### Task 12: Multi-document windows

**Files:** Create `TabStripView.swift`; Modify `NotepadWindowController.swift`, `DocumentIO.swift`, `AppDelegate.swift`, `TabStore.swift` (only if needed), `SessionRestore.swift`; Test `TabStoreTests.swift` additions, `SessionRestoreTests.swift` additions.

**Interfaces:** `NotepadWindowController.doc` returns the selected `TabItem`; `editors: [UUID: EditorViewController]`; `func enableTabs(_ on: Bool)`; opening a file with tabs enabled calls `tabs.open(url:format:)` (existing outcomes); `DocumentIO.confirmClose` asks per dirty document; recovery snapshots keyed per document id; `SessionRestore` saves lists of lists (window → paths) and stays backward compatible with the saved flat list; disabling tabs moves extra documents into new windows.

- [ ] **Step 1: Failing tests**: `testOpenSecondFileAddsTabWhenTabsEnabled`, `testSessionRoundTripsMultipleDocuments`, `testOldFlatSessionStillRestores`. **Step 2–4:** implement; confirm the single-document path (tabs off) is untouched by running the full suite and the existing `NOTEPAD_LOAD/OPEN/TYPE` hooks. **Step 5: Commit** `Plugins: opt-in multi-document windows`.

---

# Step 4: NoteCode

### Task 13: NoteCode plugin

**Files:** Create `Resources/Plugins/notecode/{plugin.json,main.js,themes/dark-plus.json,themes/light-plus.json,icons/*.png}`; Modify `PluginManager` workspace scope (`files:*` with `workspace`: folders opened with `n4m.workspace.openFolder()`); Test `NoteCodeTests.swift` (manifest validity, size cap < 150 KB total, `main.js` runs in a mock host and registers every command listed in the manifest).

**Behaviour:** explorer tree (open folder, create, rename, delete to Trash, reveal in Finder, refresh via `files.watch`), tabs, line numbers, highlighting by extension, current-line and bracket match, auto-indent and auto-close, comment toggle ⌘/, indent ⌘] and outdent ⌘[, duplicate line ⇧⌥↓, move line ⌥↑/⌥↓, Quick Open ⌘P (fuzzy over workspace files), Command Palette ⇧⌘P (fuzzy over registered commands), Find in Files ⇧⌘F panel (results list, click to open at line), Run Command panel (permission `process`, commands from setting `notecode.tasks`), status items (language, indent, encoding), activity bar, VSCode-like chrome, settings `tabSize, insertSpaces, fontSize, fontName, theme, excludeGlobs, tasks`. Permissions: `window, files:read, files:write, process, keys:override`.

- [ ] **Step 1: Failing tests** as above. **Step 2: Run** — fail. **Step 3: Implement** the files and the workspace scope; add commands in small groups, launching and checking each group (explorer, tabs, editing commands, palette and quick open, find in files, run panel) with `NOTEPAD_PLUGINS=dev.notepad4mac.notecode`, `NOTEPAD_SNAPSHOT`. **Step 4: Run** `swift test` and the screenshots (dark and light) — compare to spec §8 sketch; measure typing latency and highlight time on a 5 MB file. **Step 5: Commit** `NoteCode: first version`.

---

# Step 5: Docs and polish

### Task 14: Final documentation, measurements, cleanup

**Files:** Modify `README.md`, `docs/making-plugins.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, `.github/workflows/ci.yml` (run example-plugin tests, nothing else); Create `docs/design/plugins.md`, screenshots under `docs/images/`.

- [ ] **Step 1:** Complete the README "Plugins" section: NoteCode screenshots, enabling it, "Making a plugin in 5 minutes", manifest overview, permission table, API cheat sheet, packaging, troubleshooting (Plugin Log, safe mode, hot reload), ideas list, trust warning. **Step 2:** Complete `making-plugins.md` (all manifest keys, theme token table, view-tree node reference, every API function with an example, lifecycle, recipes: theme pack, zen mode, retro chrome, status item, panel). **Step 3:** Run `swift test`, `Scripts/build-app.sh` with `ARCHS=native`, launch with no plugins and with NoteCode; record the launch time (`NOTEPAD_EXIT_AFTER_SHOW`), app size and memory in CHANGELOG. **Step 4:** Update CONTRIBUTING (plugins: tests in core, no private JSC, examples must run in tests). **Step 5: Commit** `Plugins: documentation and measurements`.

---

## Self-review notes

- Spec coverage: package/manifest (1), permissions/consent (2), menus/keys (3), runtime/safety/watchdog (4), palette matcher (5), manager UI/Plugins menu/log/safe mode/debug env (6), examples/pack script/docs (7), themes/chrome (8), layout/view trees/web view (9), gutter/decorations/events (10), tokenizer/grammars (11), multi-document (12), NoteCode (13), README/docs/measurements (14). Hot reload for folder plugins is part of Task 6 (watch the plugin folder with `FileChangeWatcher` stamps on a 1 s timer, debounced).
- Naming checked across tasks: `PluginMenuContribution`, `PluginHostAPI`, `PluginRuntime`, `ChromeSettings`, `PluginTheme`, `ViewNode`, `Region`, `RangeMapper`, `.pluginsDidChange`.
- Known simplification: view-tree updates replace the whole panel tree in v1 (no fine diffing); revisit if NoteCode's explorer is slow.
