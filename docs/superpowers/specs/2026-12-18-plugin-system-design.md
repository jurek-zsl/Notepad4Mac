# Plugin system and NoteCode: design

Status: draft for approval, 2026-12-18.

## Intent

Notepad4Mac is a tiny native plain-text editor with a fixed Windows-Notepad frame. The owner wants people to be able to
turn it into something else entirely (a code editor, a distraction-free writer, a retro terminal, a dashboard) without
forking it. The first plugin, **NoteCode**, turns it into a VSCode-style code editor and proves the system is big enough.

The reason it matters: skins already let people change *colours and pictures*. Plugins let them change *what the app is*:
its layout, menus, shortcuts, side panels, editor behaviour and look.

## Goals

- A plugin is a folder or a zip (`.n4mplugin`): a `plugin.json` plus JavaScript, pictures and data files. No Xcode, no
  build step. Edit, save, see the change (hot reload).
- Most customisation needs **no code**: themes, chrome (title bar, menu strip, status bar), layout, menu items, shortcuts,
  settings and status-bar items are declared in `plugin.json`.
- Code plugins run JavaScript on macOS's built-in JavaScriptCore with a documented, versioned API (`apiVersion`).
- Plugins can reshape the window: add left/right sidebars, a bottom panel, an activity bar, tabs, gutters, status items,
  and restyle or hide the built-in chrome, so the result can be unrecognisable.
- NoteCode ships with the app, off until the user turns it on, and is built only on the public plugin API.
- Plugins are safe by default: nothing runs until the user enables it and accepts the permissions it lists.
- The README documents making, installing and sharing plugins; a longer `docs/making-plugins.md` has the full reference.
- With no plugins enabled the app behaves, looks, launches and weighs the same as today.

## Non-goals

- A plugin marketplace, auto-update, or accounts. Install is from a file or folder (a "plugin index" is a later idea).
- Native (Swift/dylib) plugins. JavaScript only.
- Running other people's VSCode extensions or implementing the Language Server Protocol (later idea).
- A real terminal emulator (PTY) in NoteCode v1. NoteCode gets a "Run Command" output panel instead.
- Split editors, a minimap, debugging, git UI, in NoteCode v1 (listed under "NoteCode later").
- Plugins altering other apps, or anything outside what a permission grants.

## Anti-goals

- The app must not become heavier for people who never use plugins: no engine started, no extra files read at launch
  beyond listing the plugins folder, no size growth beyond a few tens of KB of host code plus the bundled NoteCode files.
- No web-view-as-the-app. Native views are the default; a web view panel exists but loads only when a plugin asks.
- Not "VSCode with the Notepad logo": plain Notepad4Mac stays plain. NoteCode is opt-in.
- A plugin must never be able to freeze the app or lose the user's text.

## Constraints

- Swift 6 toolchain, macOS 14+, AppKit, no third-party dependencies (CONTRIBUTING). JavaScriptCore and WebKit are system frameworks.
- Logic that does not need a window goes in `Sources/NotepadCore` with tests; the app target only draws and wires.
- Custom drawing stays crisp (whole points, no anti-aliasing, no rounded corners, no shadows) unless a plugin's theme turns that off for its own views.
- Plugins and their archives are untrusted input: read in memory, limits on size and file count (reuse `ZipArchive` limits), names from a zip never used as paths.
- JavaScriptCore's public API cannot interrupt a running script. See "Safety".
- The window is currently one document per window (`NotepadWindowController.doc` is `tabs.tabs[0]`, one `EditorViewController`). NoteCode needs several documents per window, so the core must grow an opt-in multi-document mode.

## Approaches considered

**How plugins are written and run**

1. **JavaScript in-process on JavaScriptCore (chosen, confirmed by the owner).** Zero dependencies and no size cost (system
   framework), engine starts only when a plugin is enabled, easy to write and share as text. Cost: a runaway script cannot be
   killed from the public API (handled by quarantine, below).
2. **Native Swift bundles loaded as dylibs.** Fastest and unlimited, but needs Xcode to write, can crash or take over the app,
   and needs code signing to share. Rejected.
3. **Plugin as a separate process talking JSON-RPC (any language).** Strongest isolation, but needs a process per plugin,
   more memory, and slower UI hooks. Rejected for v1; the permission and API design leaves room to add it.

**How UI is extended**

1. **Declarative first, code second (chosen).** `plugin.json` declares themes, chrome, layout, menus, keys, settings and
   panels' view trees; JavaScript only fills in behaviour and data. Makes "change the UI very easily" true without code.
2. **Code only.** Everything through JS calls. More flexible, but every theme author becomes a programmer. Rejected.
3. **Web views for all plugin UI.** Easy for authors but breaks the native, light feel. Kept only as an optional panel type.

**Where the host lives.** `NotepadCore` (testable, no AppKit): manifest model and validation, permission model, contribution
merging, package reading, fuzzy matcher, syntax tokenizer, key-binding parsing, and the JS runtime (JavaScriptCore needs no
AppKit). The app target: window layout regions, view renderer, gutter, decorations, Plugins menu and manager.

## Design

### 1. Plugin package

```
my-plugin/
  plugin.json          required
  main.js              optional entry (any name, set in "main")
  themes/*.json        optional, referenced from plugin.json
  grammars/*.json      optional syntax grammars
  icons/*.png|svg      optional pictures (pictures are drawn crisp, like skin art)
```

- Folders in `~/Library/Application Support/Notepad4Mac/Plugins/` are plugins (name = folder name). A `.n4mplugin` is a zip of
  the same; installing unpacks it into a folder there (names validated, never used as paths).
- App-bundled plugins (NoteCode) live in `Contents/Resources/Plugins/` and are copied on first launch like bundled skins, so
  users can inspect and edit them. They are **off** until enabled.
- `Scripts/pack-plugin.sh DIR [--watch]` zips a folder to `.n4mplugin` and reinstalls on save (mirrors `pack-skin.sh`).
  Hot reload: a folder plugin that is enabled reloads when any of its files changes (debounced, uses `FileChangeWatcher`).

### 2. `plugin.json`

```json
{
  "id": "dev.example.zen",
  "name": "Zen Mode",
  "version": "1.0.0",
  "apiVersion": 1,
  "author": "Example",
  "description": "A clean writing room.",
  "main": "main.js",
  "permissions": ["window", "files:read"],
  "activate": "startup",
  "contributes": {
    "commands":    [{ "id": "zen.toggle", "title": "Toggle Zen Mode" }],
    "keybindings": [{ "command": "zen.toggle", "key": "cmd+shift+z" }],
    "menus":       { "View": [{ "command": "zen.toggle" }] },
    "themes":      [{ "id": "zen-paper", "label": "Zen Paper", "file": "themes/paper.json" }],
    "chrome":      { "titleBar": "hidden", "menuStrip": "hidden", "statusBar": "bottom" },
    "layout":      { "left": [], "right": [], "bottom": [] },
    "statusItems": [{ "id": "zen.words", "align": "right" }],
    "settings":    { "zen.width": { "type": "number", "default": 680, "label": "Column width" } },
    "grammars":    [{ "language": "toml", "extensions": ["toml"], "file": "grammars/toml.json" }]
  }
}
```

- `id` is reverse-DNS, unique. `apiVersion` is checked: a plugin needing a newer API than the app is listed but not enabled,
  with a message. Unknown `contributes` keys are ignored and reported in the plugin log (forward compatible).
- `activate`: `"startup"` (default when enabled), `"onCommand"` (load JS the first time one of its commands runs, so unused
  code plugins cost nothing), or `"onLanguage:<id>"`. Declarative-only plugins (no `main`) never start an engine.
- Settings declared in `contributes.settings` get an auto-generated panel in the Plugin Manager and are read in JS with
  `n4m.settings.get(key)`; stored per plugin in UserDefaults.

### 3. Declarative UI

**Themes** extend today's `Theme` (the existing fields, so skins keep working) with optional extra tokens: editor font
name/size, UI font, `lineHighlight`, `gutter`/`gutterText`, `bracketMatch`, `accent`, `activityBar`, `sideBar`, `panel`,
`tabActive`/`tabInactive`, syntax colours (`syntax.keyword`, `.string`, `.comment`, `.number`, `.type`, `.function`,
`.operator`, `.tag`, `.attribute`, …) and metrics (`menuHeight`, `titleBarHeight`, `borderWidth`, `crisp: true|false`).
Missing tokens fall back to Light/Dark values, and the existing 3:1 contrast guard still applies to text. Themes appear in
View > Appearance > Themes. Precedence: an active skin overrides a plugin theme (as it does Light/Dark today).

**Chrome** (`contributes.chrome`): `titleBar`: `default | hidden | native` (native = real macOS traffic lights and title),
`menuStrip`: `default | hidden` (the real main menu bar still exists, so shortcuts keep working), `statusBar`: `default |
hidden | bottom | top`, `windowFrame`: `default | borderless`. If several plugins set the same key, the one enabled last
wins and the manager shows the conflict.

**Layout regions.** The window body becomes a layout of regions around the editor: `activityBar` (thin icon strip, left),
`left` and `right` sidebars, `bottom` panel, `top` bar. Each region holds panels; a panel is a view tree or a web view.
Regions are resizable (drag edges), toggle with commands, and remember size and visibility per plugin.

**View trees** (panel content, rendered natively with the theme): `stack` (vertical/horizontal), `split`, `scroll`, `text`,
`button`, `input`, `list` (rows with title, subtitle, icon, badge), `tree` (expandable nodes, used for file explorers),
`tabs`, `progress`, `image`, `separator`, `html` (web view, needs no permission but is loaded on demand). A panel is
declared as a tree plus bindings, or built from JS: `n4m.ui.panel({id, region, title, icon, view})`, and updated with
`panel.update(patch)`. Events (`onSelect`, `onClick`, `onChange`, `onExpand`, `onContextMenu`) come back to JS.

**Commands, menus, keys.** `AppAction` stays the closed set of built-ins and gains `.plugin(commandID)`; `MenuModel`
merges contributed items into existing menus (File, Edit, …) or adds new ones; a plugin can also hide built-in items by
action name (`"menus": { "hide": ["pageSetup"] }`, permission `window`). A key binding names a command, an optional `when`
(`editorFocus`, `hasSelection`, `language == "swift"`, `panelFocus:<id>`) and wins over built-ins only if the plugin lists
`"keys:override"`. A plugin can open a palette over every registered command with `n4m.ui.quickPick`; the core has no default palette key.

### 4. JavaScript API (v1)

Global `n4m`, plus `console`, `setTimeout/setInterval/clearTimeout`, and `Promise`. No `require`, `fs`, `fetch`, or DOM unless
granted. Functions that touch the app return Promises where they can wait (files, processes, network).

```
n4m.commands.register(id, fn)            n4m.commands.execute(id, ...args)
n4m.window.current()  / all()            n4m.window.on('focus' | 'close', fn)
n4m.window.setChrome({titleBar, ...})    n4m.window.showRegion('left', bool)
n4m.documents.current()                  // {id, path, text, language, dirty, selection, lineCount}
n4m.documents.open(path) / new() / close(id) / save(id) / list()
n4m.documents.on('open' | 'close' | 'save' | 'change' | 'activate', fn)   // 'change' is batched (>= 50 ms)
n4m.editor.getText() / replace(range, text) / insert(text) / selection() / setSelection(range)
n4m.editor.decorate(id, ranges, {color, background, underline, bold, italic})   // cleared by id
n4m.editor.gutter.set(id, {line: {text, color, icon}})  / n4m.editor.lineNumbers(true)
n4m.editor.setLanguage(lang) / tokenize(text, lang)    // native tokenizer, fast
n4m.ui.panel(...) / n4m.ui.statusItem(id, {text, tooltip, onClick}) / n4m.ui.tabs(...) / n4m.ui.toast(text)
n4m.ui.prompt(title, placeholder) / quickPick(items) / confirm(text)        // input prompts, palette-style lists
n4m.settings.get(key) / set(key, v) / on('change', fn)
n4m.storage.get/set                       // small per-plugin JSON store
n4m.files.read/write/list/stat/watch(path)             // permission-scoped
n4m.process.run(cmd, args, {cwd})        // permission "process", streams output
n4m.net.fetch(url, opts)                 // permission "network", host allow-list
n4m.clipboard.read/write                 // permission "clipboard"
n4m.log(...)                             // Plugin Log (Plugins > Show Log)
```

Every document change event carries the changed range and new length so plugins can work incrementally. Errors thrown in
JS are caught, shown in the Plugin Log, and counted; they never reach the user as crashes.

### 5. Permissions and trust

Permissions: `window` (chrome, regions, hide built-in menu items), `files:read`, `files:write` (each can be narrowed to
`workspace` = folders the user opened in NoteCode, or `any`), `process`, `network` (with `hosts` allow-list in the manifest),
`clipboard`, `keys:override`, `ui:html` (web view panels). Declarative-only plugins need none except `window` for chrome.

- Installing a plugin does **not** enable it. The enable dialog lists id, author, version and each permission in plain
  words. Changing permissions on update requires re-consent. The choice is stored with a hash of the manifest.
- API calls without the permission throw `PermissionError` and are logged. File/process access is checked in Swift, not in JS.
- README and manager state plainly: plugins are programs; only enable ones you trust. No code signing or review is claimed.
- A "safe mode" (`NOTEPAD_NOPLUGINS=1`, or hold ⇧ at launch) starts the app with every plugin off.

### 6. Safety and performance

- With no plugin enabled: no `JSVirtualMachine` created, no plugin files read except the folder listing and manifests of
  installed plugins (a few small JSON files). Measure launch before/after with `NOTEPAD_EXIT_AFTER_SHOW`.
- One `JSVirtualMachine` per plugin, each on its own serial background queue. The main thread never waits on a plugin queue;
  plugin calls that need the UI hop to main. Events go to plugins asynchronously.
- A watchdog times each callback. A callback over the limit (default 2 s, 10 s for a plugin's first load) is reported; a
  plugin that exceeds it twice is **quarantined**: no more events are sent, its UI contributions are removed, and the manager
  shows why. Public JavaScriptCore cannot abort a running script, so a true infinite loop keeps its background thread until
  the app quits. The UI stays responsive, which is the guarantee. (Builder: do not use private JSC APIs.)
- Text events are coalesced and carry deltas; decorations and gutters are applied only to the visible range plus a margin.
- The recovery snapshots (`RecoveryStore`) are untouched by plugins, so plugin faults cannot lose unsaved text. Plugin writes
  to documents go through the normal edit path (undoable as one step).
- Syntax tokenizing is native Swift: a rule-based line tokenizer with carried state (block comments, multi-line strings),
  grammars as JSON (regex rules + scope names), incremental by line, visible range first. NoteCode ships grammars for common
  languages; plugins add more via `contributes.grammars`.

### 7. Multi-document windows

Opt-in. By default a window is one document, exactly as today. A plugin calls `n4m.window.enableTabs()` (or declares
`"tabs": true`): the window then holds a `TabStore` with several documents (the store and its tests already exist), one
`EditorViewController` each, with a tab strip region (drawn natively, themeable). `NotepadWindowController.doc` becomes
"the selected document". Opening a file reuses an untouched empty document, selects an existing tab if the file is open,
otherwise adds a tab. Closing a window with several dirty documents asks per document. Session restore saves all of them.
If the plugin is disabled, extra documents are folded into separate windows (never discarded).

### 8. NoteCode (plugin, v1)

Bundled, off until enabled. Built only on the public API. Turns the window into:

```
┌ title bar ───────────────────────────────────────────────┐
│ File Edit Selection View Go Run Help                       │
├──┬─────────────┬─────────────────────────────────────────┤
│▣ │ EXPLORER    │ main.swift ✕ │ utils.swift │ +            │
│⌕ │ ▾ MyProject ├────────────────────────────────────────┤
│⚙ │   ▸ src     │ 1  import Foundation                      │
│  │   README.md │ 2  func main() { … }                      │
│  │             │                                           │
│  ├─────────────┴───────────────────────────────────────────┤
│  │ OUTPUT / SEARCH                                          │
├──┴──────────────────────────────────────────────────────────┤
│ Ln 2, Col 5   Spaces: 4   UTF-8   LF   Swift                │
└─────────────────────────────────────────────────────────────┘
```

v1 feature set: open folder (File > Open Folder…), **explorer** tree with create/rename/delete/reveal, **tabs**, **line
numbers**, **syntax highlighting** (JS/TS, JSON, Swift, Python, Rust, Go, C/C++/ObjC, Java, Ruby, shell, HTML, CSS, SQL, YAML,
TOML, Markdown, diff), current-line highlight, matching-bracket highlight, auto-indent and auto-close brackets/quotes,
comment toggle (⌘/), indent/outdent, duplicate line, move line up/down, **Quick Open** (⌘P, fuzzy), **Command Palette**
(⇧⌘P), **Find in Files** panel (uses built-in `FindEngine`-style matching over `files:read`), **Run Command** output panel
(permission `process`; a command-line plus `tasks.json`-like list in settings), status bar with language/indent/encoding,
and two themes (NoteCode Dark+, Light+) with VSCode-like layout and an activity bar. Settings: tab size, spaces/tabs, font,
font size, exclude globs, theme.

NoteCode later (not in v1): split editors, minimap, integrated terminal (PTY), git gutter and status, symbol outline,
multiple cursors, snippets, LSP.

### 9. Management UI

`Plugins` menu (new, between View and Help): Manage Plugins… (list, enable/disable, permissions, settings, errors, reload,
uninstall), Install Plugin…, Open Plugins Folder, Reload All Plugins, Show Plugin Log, plus each plugin's contributed items.
A "Plugins" section appears only if at least one plugin is installed or enabled (shown by default, so people find it).

### 10. Documentation

- README: a "Plugins" section: what they are, enabling NoteCode, install/uninstall, trust warning, a 5-minute "hello world"
  (declarative theme + one JS command), the manifest in brief, API cheat sheet, packaging with `pack-plugin.sh`, and a
  "Plugin ideas" list. Links to `docs/making-plugins.md`.
- `docs/making-plugins.md`: full manifest, view tree and theme-token reference, every API function, permissions, lifecycle,
  debugging (Plugin Log, hot reload, `NOTEPAD_PLUGINSDIR`), and recipes.
- `docs/design/plugins.md`: this design condensed, for contributors. CONTRIBUTING and CHANGELOG updated.
- Example plugins under `Examples/Plugins/` (hello-command, zen-mode, retro-terminal theme, word-goal status item), each a
  working folder, also used by the tests.

### 11. Testing

- NotepadCore unit tests: manifest parsing/validation (good, missing fields, bad `apiVersion`, unknown keys), permission
  gating, zip install limits and hostile names, contribution merging into `MenuModel`, key-binding parse, `when` clauses,
  fuzzy matcher, tokenizer per grammar (golden tests), theme token fallback and contrast guard, JS runtime (API calls,
  permission errors, exceptions contained, timers, watchdog quarantine using a busy loop on its background queue).
- Launch measurement with and without plugins; memory with NoteCode on a 5 MB file (target: typing stays under one frame).
- App-level checks through the existing debug hooks (`NOTEPAD_SNAPSHOT`) with `NOTEPAD_PLUGINSDIR`/`NOTEPAD_PLUGINS=id,...`:
  screenshots of default, NoteCode Dark+/Light+, and a retro chrome example.

### 12. Order of work (each step builds, tests, and is committed on its own)

1. **Host**: manifest, discovery, permissions, enable dialog, JS runtime with commands, menus, key bindings, status items,
   settings, log, Plugins menu and manager. Docs skeleton and example plugins.
2. **Look**: theme tokens, chrome options, layout regions, view-tree renderer, web view panel.
3. **Editor**: line-number gutter, decorations, native tokenizer and grammars, multi-document tabs.
4. **NoteCode**: explorer, tabs, palette, quick open, find in files, run panel, themes.
5. **Docs and polish**: README, `making-plugins.md`, pack script, CHANGELOG, measurements, screenshots.

## Plugin ideas (for the README and later work)

- **Zen / Focus mode**: hide all chrome, centred column, dim all but the current paragraph, typewriter scrolling.
- **Retro skins that change layout, not just colour**: Notepad95 (Win95 bevels), green-phosphor Terminal, Typewriter, Amber CRT.
- **Markdown Writer**: live preview panel, outline sidebar, word goals, export to HTML/PDF.
- **Journal**: daily notes file, `.LOG` on steroids, calendar sidebar, streaks.
- **Scratch Stack**: many tiny floating always-on-top notes that remember position (uses always on top and opacity).
- **Text Tools**: sort/dedupe lines, case conversions, JSON/XML format, Base64/URL encode, line statistics, regex tester.
- **Calculator Notes**: lines like `12 * 7` evaluate inline (Numi-style) with variables.
- **Snippets and abbreviations**: type a trigger, press Tab.
- **Vim / Emacs keymaps**, multi-cursor.
- **Clipboard history** panel with search.
- **Todo / checklist**: `- [ ]` lines clickable, due-date highlighting, an "all todos" panel.
- **Local history**: every save snapshotted, timeline sidebar, diff and restore.
- **Encrypted notes**: password-protect a document (system crypto), lock on idle.
- **CSV / table view**, hex view, JSON tree view as alternate panels for the same file.
- **Pomodoro and writing-goal status items**.
- **Quick capture**: global hotkey opens a one-line capture field that appends to a file.
- **Dictionary / translate / AI assist** (network permission, user supplies their own key).
- **Theme packs**: pure-JSON, no code.

## Calls I made (not discussed with the owner)

- Plugins are off by default, including bundled NoteCode; installing never enables. Safe mode exists.
- `apiVersion` is an integer, starts at 1; breaking changes bump it and the host keeps old versions working for one release.
- One JS VM and one queue per plugin (isolation over a few MB each); activation on demand to keep unused plugins free.
- Command palette shortcut ⇧⌘P and Quick Open ⌘P come from NoteCode, not the core (the core app only ships the plain
  `quickPick` UI and the plugin menu). Core has no default key for the palette.
- No terminal emulator in v1 (a PTY, escape sequences and a text grid are a project of their own); a Run Command panel is provided.
- A plugin theme sits under skins in precedence; a skin still overrides.
- Plugins add menus to the in-window strip and the real macOS menu from one model, as built-ins do today.
- Hot reload watches folder plugins only (not `.n4mplugin` installs).
- NoteCode's bundled files stay small (target under 150 KB of JS, JSON, and PNG).
- JSON, not YAML or TOML, for manifests and themes (no parser dependency).
- Version: this is a minor release (1.3.0). Releasing, the Homebrew cask and signing are out of scope for this work.

## Open risks

- Multi-document windows touch the core of `NotepadWindowController`, `DocumentIO`, recovery, session restore and title
  logic. They are the riskiest change; they land behind the opt-in with the single-document path unchanged and covered by tests.
- Layout regions and a themeable custom tab strip are large drawing jobs in the crisp style.
- Highlighting speed on large files with TextKit 1 temporary attributes: tokenize and attribute only the visible range.
- A fully "unrecognisable" UI depends on how much of the chrome plugins can swap; v1 covers visibility, position, colours,
  metrics, and added regions, not replacing the built-in controls' drawing code.
- Hostile plugins: permissions are enforced in Swift, but a plugin with `process` is as powerful as the user. Documented.

## Left to the builder

Class and file layout, exact pixel metrics, the view-tree renderer's internals, the tokenizer's rule engine, JSON schema
details for every contribution, the watchdog's mechanics, and wording of dialogs.
