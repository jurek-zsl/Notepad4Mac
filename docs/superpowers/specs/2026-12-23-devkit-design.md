# Notepad4Mac DevKit: design

Status: approved by the owner, 2026-12-23.

Items marked **(call)** were not decided by the owner. They are proposals with a reason, open to correction.

## Intent

Notepad4Mac can be reshaped with skins, themes and plugins, but making one means cloning the repository, reading the docs next to
the app and running scripts in Terminal. The app also ignores many mistakes without saying so.

**Notepad4Mac DevKit** is a second app for creators. It is a working Notepad4Mac plus tools that name every part of the window,
show which setting and file control it, change simple values on the spot, edit the code, explain what is wrong, and pack the result.

The owner asked for: a separate app reached from Help; elements that highlight and show their names; making, debugging and packing
plugins, themes and skins; editing of simple values; and a small advanced code editor with syntax colours and error highlighting.

## Goals

- Someone who has never opened Terminal can go from "New Skin" to a working `.npsz`.
- Every visible part a skin or theme can change says what it is called and which key and file change it.
- Nothing is ignored silently: if the app drops or replaces a value, the DevKit says what and why.
- A change is visible in the preview within half a second.
- What looks right in the DevKit looks the same in Notepad4Mac, because it is the same code.

## Non-goals

- A picture editor. Pictures are made elsewhere; the DevKit reloads them on save.
- A step-through JavaScript debugger, autocomplete, git or publishing to the community repository.
- New skin, theme or plugin features. The file formats and plugin API 1 stay as they are.
- Editing Winamp `.wsz` skins.

## Anti-goals

- The normal app must not grow for people who never make anything: at most 50 KB larger **(call)**, no new work at launch.
- The DevKit must never touch the user's everyday settings, skins, plugins or unsaved text, except through "Install in Notepad4Mac".
- The tools must stay readable however broken the project is.
- The DevKit must never rewrite more of a file than the value that was changed.

## Approaches

**Where the tools live**

1. **A separate app, opened from Help (chosen by the owner).** The everyday app stays small, and a broken plugin cannot reach the
   real setup. Cost: a second download to sign, notarize and release.
2. A developer mode inside the app. One download, but everyone carries the tools and experiments run in the everyday editor.

**How the second app is built (call)**

1. **One code base, tools compiled only into the DevKit (chosen).** `DEVKIT=1 Scripts/build-app.sh` builds the same app target with a
   `DEVKIT` flag. The apps cannot drift apart. Cost: CI must build both.
2. Split the app into a library and two small programs. Cleaner on paper, but nearly every class would need its visibility changed.
3. A copied repository. It would be out of date after the first release.

**Changing values**

1. **Simple controls plus a code editor (chosen by the owner).**
2. Simple controls only, with an outside editor for the rest. 3. Show only. Both leave creators switching between programs.

## What people see

Two windows. The preview is a real Notepad4Mac window with sample text. The tools have their own window, drawn with standard macOS
controls and never affected by the project's colours or fonts.

```
┌ DevKit: my-skin ────────────────────────────────────────────────┐
│ [Inspect] [Reload]        Style ▾  Light/Dark ▾     [Install] [Pack…] │
├──────────────┬──────────────────────────────────────────────────┤
│ notepad.txt •│ Inspector | Code                                 │
│ pledit.txt   │                                                  │
│ npmenu.bmp   │ Menu strip                          640 × 20     │
│ art-center   │ Background  [■ #0B140B]   notepad.txt, MenuBG     │
│              │   also colours: title bar, tabs                  │
│              │ Text        [■ #58FF58]   notepad.txt, MenuFG     │
│              │ Picture     npmenu.bmp, 8 × 20                    │
├──────────────┴──────────────────────────────────────────────────┤
│ Problems (2)  | Log                                              │
│ ✕ notepad.txt:7   “#58FF5” is not a colour (use #RRGGBB)         │
│ ⚠ art-center.png  hidden: it overlaps art-top-right.png          │
└─────────────────────────────────────────────────────────────────┘
```

### Getting there

- Normal app: **Help > Open Notepad4Mac DevKit**. If it is not installed, a dialog offers to open the download page in the browser.
  The app itself makes no network connection.
- The DevKit starts with a welcome window: New Skin, New Theme, New Plugin, Open…, and recent projects.

### Projects

- A project is an ordinary folder, the same folder the docs describe. No project file is added to it.
- **New** asks for a name and place and starts from a template: a blank skin or any of the six bundled skins; a theme plugin; or a
  "hello" command plugin.
- **Open** takes a folder, an `.npsz` or an `.n4mplugin`. A package is unpacked into a new folder the user picks. Archive names are
  checked as today: a skin writes only file names it knows, a plugin only safe relative paths.
- One project is open at a time **(call)**; it keeps "which file am I changing" obvious.

### Inspector

- **Inspect** (⌥⌘I) turns it on. Hovering outlines a part of the preview and labels it with its name and size. A click pins it in the
  tools window and does not press the control. Holding ⌥ lets a click through, so a menu can be opened; it then stays open while
  Inspect is on.
- Parts: title bar, title text, each caption button (normal, hover, pressed), menu strip, menu item, dropdown menu, tab strip and
  tabs, left edge, text area, selection, caret, each picture slot (also when empty or hidden), scroll track, thumb and arrows,
  status bar and its items, gutter, and plugin panels, status items and commands with the ids their plugin gave them.
- Each value shows its current look, the key and file it came from, and the other parts the same key changes.
- Values nobody set say so: "Calculated from the page and text colours; a skin cannot set this one."
- With nothing selected, the inspector shows the project's own details: name, author, version, picture strength, fonts.
- Inspecting never changes the document or the project.

### Simple values

- Colours get a colour well and a hex field; sizes and strengths a number field with the allowed range; anchor, scale and scroll a
  menu; fonts a list of installed fonts. Skin pictures can also be dragged in the preview while Inspect is on, which
  changes their offsets **(call)**.
- A change replaces only that value on its line. Comments, order, spacing, line endings and encoding stay. A missing key is added at
  the end of the file the docs name for it. JSON keeps its formatting too.
- Every change can be undone with ⌘Z.

### Code editor

- Opens any text file of the project (up to 1 MB **(call)**) with syntax colours for JavaScript, JSON and the skin text files, line
  numbers, matching brackets, Find and undo.
- Errors are underlined, marked beside the line number and listed in Problems. Clicking a problem goes to its line; clicking a key
  name in the inspector goes to that key.
- ⌘S saves. Unsaved files show a dot. Closing or quitting with unsaved files asks, and a crash loses nothing (the app's existing
  recovery is used).

### Live preview

- The project is held in memory. Skins and themes update 0.3 seconds after the last key, before saving. A plugin restarts when it is
  saved, because running half-typed code would only produce noise.
- A simple-value change saves its file at once, unless that file has unsaved code edits; then it joins them and waits for ⌘S.
- If another program changes a file, it is reloaded. If it also has unsaved edits here, the DevKit asks which version to keep.
- If the project cannot be read, the last good version stays on screen and Problems says why.
- Style switches between macOS View and the Windows-style frame, and Light/Dark forces either. A skin always uses the Windows-style
  frame, as in the app, so Style is disabled for skins with that reason.

### Problems

Errors block packing. Warnings do not.

| Kind | Errors | Warnings |
|---|---|---|
| Skin | unreadable or too large picture or bitmap, file or total size over the limit, nothing in the folder a skin uses | unknown key, repeated key (the first counts), bad colour, number or choice outside its range, font not installed, text too faint and replaced, bitmap too small for its sprites, picture hidden by another or by a small window, unused file |
| Theme | invalid JSON, missing `id` or `label`, bad colour, theme file missing | unknown key, text too faint and replaced, font not installed, number outside its range |
| Plugin | invalid JSON or manifest, `main` missing, JavaScript syntax error, unsafe path or link, limits | runtime error, denied permission, slow callback, unknown `contributes` key |

Messages reuse the words of the docs and always say what to do. JavaScript syntax is checked without running the code. macOS reports
one syntax error at a time and sometimes names the line after the mistake, so the message says "near line 12".

### Plugins

- Only the open project runs, from its own folder. It gets the same permission dialog as in the app, because it may be somebody
  else's code, and the same time limits.
- The Log tab shows `console.log` and errors, filtered to this plugin; an error with a line number is clickable.
- The inspector lists what the plugin adds (commands with a Run button, shortcuts, menus, panels, settings) and its permissions.

### Pack and install

- **Pack…** writes `.npsz` or `.n4mplugin`. The finished file is read back with the app's own loader before the DevKit reports
  success. Hidden files and files a skin does not use are left out and listed. Themes are packed as plugins, as they are now.
- **Install in Notepad4Mac** packs and puts the result in the everyday app's folder. It asks before replacing something. A plugin is
  still off until it is turned on there and its permissions are accepted. The message says where to find it (View > Skins, or
  Plugins > Reload All Plugins and Manage Plugins).

## How it is built

These are all **(call)**.

- **Identity:** `Notepad4Mac DevKit.app`, bundle id `com.local.Notepad4Mac.DevKit`, its own icon (the same one with a mark), its own
  preferences, and `~/Library/Application Support/Notepad4Mac DevKit/` for skins, plugins and recovery. The app folder name is written
  in three places today; they move to one shared helper. The DevKit does not register as an editor for text files.
- **Code:** window-free logic goes in a new `DevKitCore` target with tests: the part catalogue, value editing, checks, zip writing,
  templates. The windows go in `Sources/Notepad4Mac/DevKit/` behind `#if DEVKIT`. The normal app does not link `DevKitCore`.
- **One source of truth:** the DevKit must not contain a second copy of the app's rules.
  - Skin colours, theme colours and picture placement each get one function that returns the result and the reasons (which key won,
    what was replaced, what was hidden). The app uses the result, the DevKit also shows the reasons.
  - `SkinPackage` gains an initializer that takes files in memory, used by both the zip loader and the live preview.
  - Limits come from the constants the loaders already use.
- **Drawn parts:** much of the window is drawn rather than made of views, so each view reports its parts and their rectangles from the
  same layout values it draws with. The outline is a transparent window above the preview, so it cannot disturb the layout.
- **Code editor:** reuses `SyntaxHighlighter`, `GutterRuler`, `DecorationController` and `LineIndex`. The highlighter and gutter read
  the app's current theme today, which would be the project under test, so they take their colours as a parameter instead. A small
  grammar for the skin text files is added to the DevKit only.
- **Checks:** `JSCheckScriptSyntax` for JavaScript, and the error index from `JSONSerialization` for JSON. Both were tried on macOS
  27.3 and report positions. A small position-aware JSON reader finds the line of a wrong value and the range to replace.
- **Dependencies:** none added. Zip writing uses the Compression framework, as reading does.
- **Release:** same version number and GitHub release as the app: `Notepad4Mac-DevKit-<version>-<arch>.dmg` and
  `devkit-appcast-<arch>.xml`. Feeds are read from the latest release, so from the first DevKit on, every release must include them.
  `Scripts/release.sh` builds both and stops if one is missing.
- **CI:** builds both apps, reports both sizes and fails if DevKit classes are found in the normal app.
- **Existing scripts** (`pack-skin.sh`, `pack-plugin.sh`) stay, for people who prefer Terminal.

## Testing

- `DevKitCore` tests come first: editing a value keeps every other byte; packing then loading gives the same files; each problem in the
  table has a sample that triggers it; all bundled skins and example plugins produce no errors.
- The explained result equals what the app draws, for all bundled skins and for randomly damaged ones.
- Every key in the skin and theme docs belongs to a part or to the project's details, so a new key cannot be forgotten.
- The window is checked with snapshots, using the existing debug hooks.
- By hand before each stage ships: make, edit, pack and install one of each kind, with the everyday app's folders compared before and
  after.

## Order of work

Each stage can be released on its own and gets its own plan.

1. **DevKit app and skins:** the second app, Help item, projects, preview, inspector, simple values, code editor (skin text files),
   problems, pack, install, release changes, and a rewrite of `docs/making-skins.md` around it.
2. **Themes:** theme template, JSON in the code editor and value editing, theme parts and problems.
3. **Plugins:** plugin template, JavaScript in the code editor, log, contributed items, permissions, panels in the inspector, and
   `docs/making-plugins.md`.

Until its stage ships, New Theme and New Plugin are not shown.

## Left to the builder

- Exact layout, wording and spacing of the tools window, and the DevKit icon.
- How parts are reported by each view, and how the build keeps the two apps' caches apart.
- Which sample text the preview shows. A theme's sample must be code with syntax colours on, or those colours cannot be seen.
