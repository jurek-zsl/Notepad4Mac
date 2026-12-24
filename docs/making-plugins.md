# Making plugins

A plugin changes what Notepad4Mac does: it can add commands, menu items, keyboard shortcuts and status bar items, react
to what you type, run programs, read files, and (with a theme or chrome setting) change how the whole window looks. A
plugin is a folder with a `plugin.json` and, if it does anything beyond declaring things, a JavaScript file. The app
runs that JavaScript on the JavaScriptCore engine that ships with macOS, so there is nothing to install and nothing
extra in the app. No engine is started until a plugin that needs one is turned on.

> **This page covers plugin API version 1 as it stands in this build.**

Want to try plugins before writing one? [notepad4mac-customization](https://github.com/jurek-zsl/notepad4mac-customization) has ready-to-install downloads, including
NoteCode, with previews and what each one asks for. Every one of them is also source you can read: [`Examples/Plugins`](../Examples/Plugins) holds the small ones
and [`Examples/Plugins/notecode`](../Examples/Plugins/notecode) holds NoteCode.

## Your first plugin in two minutes

```bash
mkdir -p ~/Library/Application\ Support/Notepad4Mac/Plugins/hello
cd ~/Library/Application\ Support/Notepad4Mac/Plugins/hello
```

`plugin.json`:

```json
{
  "id": "com.you.hello",
  "name": "Hello",
  "version": "1.0.0",
  "apiVersion": 1,
  "main": "main.js",
  "contributes": {
    "commands": [{ "id": "hello.say", "title": "Say Hello" }],
    "keybindings": [{ "command": "hello.say", "key": "cmd+shift+h" }],
    "menus": { "Plugins": [{ "command": "hello.say" }] }
  }
}
```

`main.js`:

```js
n4m.commands.register('hello.say', function () {
  n4m.ui.toast('Hello from my plugin');
});
```

Choose **Plugins > Reload All Plugins**, then **Plugins > Manage Plugins…**, tick *Hello*, and accept the dialog. The
command is in the Plugins menu and on `⇧⌘H`. Saving `main.js` or `plugin.json` reloads a running plugin by itself.

More complete examples are in [`Examples/Plugins/`](../Examples/Plugins): `hello-command` (the above plus a word count),
`word-goal` (a status bar item, a setting, a prompt), `theme-midnight` (two themes, no code) and `chrome-zen` (window chrome).

## Where plugins live, and how people get them

- **Folder:** `~/Library/Application Support/Notepad4Mac/Plugins/<id>/`. *Plugins > Open Plugins Folder* shows it.
- **Package:** a `.n4mplugin` file is a zip of the plugin folder. *Plugins > Install Plugin…* takes a package or a
  folder, checks it (below), and copies it into the plugins folder. Double-checking is the app's job; it never runs
  anything while installing.
- **`Scripts/pack-plugin.sh my-plugin/`** checks a folder against the limits and writes `my-plugin.n4mplugin`.
  `--install` also copies it into the plugins folder, and `--watch` does that again on every save.

Limits: `plugin.json` at most 256 KB; at most 256 files and 32 MB in all; `main.js` at most 4 MB; no symbolic links;
paths inside the package never leave the folder. A package that breaks a rule is refused whole.

## plugin.json

| Key | Meaning |
|---|---|
| `id` | Required. 1–100 characters of lowercase letters, digits, `.` and `-` (for example `com.you.hello`). It is also the folder name. |
| `name`, `version` | Required. Shown in Manage Plugins. |
| `apiVersion` | Required. `1`. A plugin that needs a newer API is listed but cannot be turned on, with the reason. |
| `author`, `description` | Optional, shown in the consent dialog. |
| `main` | The JavaScript file, inside the folder. Leave it out for a plugin that only declares things. |
| `activate` | `"startup"` (default) runs `main` when Notepad4Mac starts; `"onCommand"` waits until one of the plugin's commands is first used; `"onLanguage:swift"` waits until a file of that language is in front (a language id from a grammar, or a file extension). |
| `tabs` | `true` lets a window hold several documents as tabs (needs the `window` permission); see [Tabs](#tabs). |
| `permissions` | What the plugin may do; see [Permissions](#permissions). |
| `fileScope` | `"any"` (default) lets `files:read` / `files:write` reach any file you can; `"workspace"` limits them to the folders the user opens for the plugin with `n4m.workspace.openFolder()`. See [Workspace folders](#workspace-folders). |
| `hosts` | Internet hosts a plugin with the `network` permission may reach, such as `["api.github.com", "*.example.com"]`. |
| `contributes` | What the plugin adds; see below. |

A `plugin.json` with a mistake does not crash anything: the plugin shows up in Manage Plugins as unusable with a
one-line reason, and the same text is in *Plugins > Show Plugin Log*.

### contributes

```json
"contributes": {
  "commands":    [{ "id": "hello.say", "title": "Say Hello" }],
  "keybindings": [{ "command": "hello.say", "key": "cmd+shift+h", "when": "editorFocus" }],
  "menus": {
    "Plugins": [{ "command": "hello.say", "separatorBefore": true }],
    "Tools":   [{ "command": "hello.say" }],
    "hide":    ["newWindow"]
  },
  "statusItems": [{ "id": "hello.status", "align": "right" }],
  "settings":    { "greeting": { "type": "string", "default": "Hello", "label": "Greeting" } }
}
```

- **commands:** an `id` (anything unique; prefix it with your plugin's name) and the `title` shown in menus. A command
  does nothing until `main.js` registers a function for it with `n4m.commands.register`.
- **keybindings:** `key` is modifiers and a key joined with `+`: `cmd`, `ctrl`, `alt`, `shift`, then a letter, digit,
  `f1`–`f12` or a named key (`enter`, `tab`, `space`, `escape`, `up`, `down`, `left`, `right`, `delete`). A plain letter
  needs `cmd` or `ctrl`. `when` is optional (below). A shortcut a built-in command already uses is ignored unless the
  plugin has the `keys:override` permission (and only the first plugin that has it gets a given built-in shortcut). When
  several bindings share a shortcut and their `when` clauses allow it, the first one wins (plugins are ordered by folder
  name). Every refusal is in the log.
- **menus:** keys are menu names. `File`, `Edit`, `Format`, `View`, `Plugins` and `Help` are the built-in menus; any
  other name creates a new menu, placed just before *Plugins*. `separatorBefore` draws a line above the item. `hide` takes
  built-in action names (`newWindow`, `print`, `timeDate`, …) and needs the `window` permission; the Plugins menu itself can never be hidden.
- **statusItems:** reserves a slot (`"left"` or `"right"`) in the status bar. The plugin sets its text with
  `n4m.ui.statusItem`.
- **settings:** `type` is `string`, `number`, `boolean` or `choice`. Manage Plugins draws a settings form from this list;
  the plugin reads values with `n4m.settings.get`. Values are kept per plugin and survive updates.

**`when` clauses** combine names with `&&`, `!`, `==` and `!=`: `editorFocus`, `hasSelection`, `documentDirty`,
`language == md`, `!hasSelection && editorFocus`. `language` is the file's extension in lowercase. An unknown name is false.

## Themes

A plugin with only a `themes` entry needs no JavaScript and no permission. Each theme is one JSON file in the plugin folder:

```json
"contributes": { "themes": [{ "id": "midnight", "label": "Midnight Blue", "file": "themes/midnight.json" }] }
```

```json
{ "id": "midnight", "label": "Midnight Blue", "base": "dark",
  "page": "#0f1626", "pageText": "#d6e2ff", "selection": "#2b4a8a", "caret": "#ffcc66",
  "editorFont": "Menlo", "editorFontSize": 13, "lineHighlight": "#16203a", "gutter": "#0c1322",
  "syntax": { "keyword": "#c792ea", "string": "#c3e88d", "comment": "#546a9a" },
  "menuHeight": 24, "crisp": true }
```

- **Colours** are `#rrggbb` or `#rgb`. Any colour the app already has can be set by its name: `page`, `pageText`, `titleBar`,
  `inactiveTab`, `activeTab`, `menuStrip`, `menuText`, `hover`, `border`, `scrollTrack`, `scrollThumb`, `scrollThumbHover`,
  `arrow`, `captionGlyph`, `closeHover`, `closeHoverGlyph`, `selection`, `caret`, `statusBar`, `statusText`.
  Extra colours for plugins that draw their own parts: `lineHighlight`, `gutter`, `gutterText`, `bracketMatch`, `accent`,
  `activityBar`, `sideBar`, `panel`, `tabActive`, `tabInactive`, and `syntax` with `keyword`, `string`, `comment`, `number`,
  `type`, `function`, `operator`, `tag`, `attribute`, `variable`, `constant`, `punctuation`.
- **`base`** (`"light"` or `"dark"`) names the theme that fills in whatever you leave out. Without it, the theme the user
  has picked in View > Appearance does.
- **Fonts and sizes:** `editorFont`, `editorFontSize` (6 to 96), `uiFont` (a font that is not installed is ignored),
  `menuHeight` (16 to 64), `titleBarHeight` (16 to 64), `borderWidth` (0 to 4), and `crisp` (hard edges, as in the default look).
- **Text stays readable:** a text colour with less than 3:1 contrast against its background is replaced by the base
  theme's, or by black or white. Unknown keys are ignored, so a theme written for a newer app still loads. A malformed
  colour makes that theme unusable, with the reason in the log.
- Themes appear under **View > Themes** (the submenu exists only when a plugin has one). A skin, if one is chosen,
  overrides the theme's colours, as it does Light and Dark.

## Window chrome

`contributes.chrome` changes the frame of the window. It needs the `window` permission.

```json
"permissions": ["window"],
"contributes": { "chrome": { "titleBar": "native", "menuStrip": "hidden", "statusBar": "top", "windowFrame": "default" } }
```

| Key | Values |
|---|---|
| `titleBar` | `default` (the drawn Notepad bar), `hidden`, `native` (the real macOS close/minimise/zoom buttons and title) |
| `menuStrip` | `default`, `hidden` (the menu bar at the top of the screen still has every menu, so shortcuts keep working) |
| `statusBar` | `default`, `hidden`, `bottom`, `top` |
| `windowFrame` | `default`, `borderless` (no title bar or window buttons, a thin border instead; no full-screen mode) |

A word that is not in the list is ignored. If several plugins set the same key, the one turned on last wins and the
log says so.

Your settings are layered over the built-in **macOS View** (View > macOS View, on by default), which is a native title bar,
no menu strip and the status bar on top: a key you leave out, or leave at `default`, is the macOS View value while it is on, and
the app's Windows-style value once the user turned macOS View off. To get the drawn Notepad title bar while it is on, a plugin
cannot ask for it; set `hidden` and draw your own, or leave the choice to the user.

## The editor

Offsets are UTF-16 units (the same as JavaScript string indexes: an emoji is 2) and lines count from 1. A line break is `\n`,
`\r\n` or `\r`, one break each.

```js
n4m.editor.lineNumbers(true);                              // a gutter with line numbers
n4m.editor.setOption('highlightCurrentLine', true);        // also: matchBrackets, autoIndent, autoCloseBrackets
n4m.editor.decorate('errors', [[10, 14], { start: 30, end: 36 }],
                    { background: '#5a1d1d', foreground: '#ffffff', underline: '#f14c4c', strikethrough: false });
n4m.editor.gutter.set('errors', { 3: { text: '●', color: '#f14c4c' }, 12: { text: '!' } });   // text: up to 4 characters
n4m.editor.clearDecorations('errors');
```

Decorations are drawn over the text without changing it, only for the part on screen plus a margin, and they move with the
text while the user types. Send a new list whenever you re-check the text. Colours are `#rrggbb` or `#rgb`. At most 20,000 ranges
per `decorate` call. Two plugins asking for different values of an option: the plugin turned on last wins. A plugin's
decorations, marks and options go away when it is turned off.

`autoIndent` keeps the indent of the line you press Return on (one level deeper after `{`, `(` or `[`, and between a pair it opens
a block). `autoCloseBrackets` adds the closing `) ] } " ' \`` when you type the opening one, types over a closer that is
already there, and removes a pair on Backspace between them.

### Syntax colours

Colouring is off until a plugin asks for it: `n4m.editor.setOption('syntaxHighlighting', true)` colours every window by its file
extension, and `n4m.editor.setLanguage('python')` picks a language for the window in front (`'auto'` goes back to the extension,
`null` turns colours off for it). The app knows JavaScript, TypeScript, JSON, Swift, Python, Rust, Go, C, C++, Objective-C, Java, Ruby,
shell, HTML, CSS, SQL, YAML, TOML, Markdown and diff. `n4m.editor.languages()` lists what is loaded, and
`n4m.editor.tokenize(text, language)` returns `[{ start, end, scope }]` for up to 1 MB of text.

Colours come from the theme's `syntax` table (`keyword`, `string`, `comment`, `number`, `type`, `function`, `operator`, `tag`,
`attribute`, `variable`, `constant`, `punctuation`); without one the app uses a dark or a light default. A colour that would be hard
to read on the page (under 3:1) is replaced by the text colour.

Add a language with `contributes.grammars` (a plugin that only does this needs no JavaScript, but something has to turn colouring on):

```json
"grammars": [{ "language": "nim", "extensions": ["nim", "nims"], "file": "grammars/nim.json" }]
```

A grammar file is a list of rules tried at every position: the one that starts first wins, and when two start at the same place the one listed first, so list `#[` before `#`.

```json
{ "language": "nim", "extensions": ["nim"], "ignoreCase": false, "rules": [
  { "begin": "#\\[", "end": "\\]#", "scope": "comment" },
  { "match": "#.*$", "scope": "comment" },
  { "match": "\"(?:\\\\.|[^\"\\\\])*\"", "scope": "string" },
  { "keywords": ["proc", "let", "var", "if", "else"], "scope": "keyword" } ] }
```

`match` is a regular expression, `keywords` matches whole words, and `begin`/`end` spans lines (block comments, long strings).
Scopes can have a suffix (`string.quoted`); only the first word picks the colour. A rule whose regex does not compile, or
that repeats a group that itself repeats (like `(a+)+`, which can freeze a matcher), is skipped and reported in the plugin log. Lines are
coloured up to 10,000 characters.

Events (all through `n4m.documents.on(name, fn)`):

| Event | Payload |
| --- | --- |
| `change` | `{ id, start, removed, inserted, version }`: one span that covers every edit since the last event, at most every 50 ms. `start` and `removed` are in the old text, `inserted` in the new. |
| `open`, `close`, `save`, `activate` | `{ id, path, title, language }` |

At start-up call `n4m.documents.current()` for what is already open; events only report what happens after your plugin runs.

## Tabs

A window holds one document until tabs are on: either the user ticks View > Tabs (no plugin needed), or a plugin with the
`window` permission turns them on, either with `"tabs": true` in `plugin.json` or by calling `n4m.window.enableTabs()`. Every window then shows a tab strip above the
editor: click a tab to select it, click its × (or middle-click) to close it, click + for a new one. Opening a file, from File >
Open, a drag or `n4m.documents.open`, adds a tab to the window in front (a file that is already open is just selected, even in another
window). ⌘W closes the selected tab and the window with its last one; closing a window asks about each unsaved document.

If View > Tabs is off and no running plugin wants tabs any more (it was turned off, quarantined or called `n4m.window.enableTabs(false)`), each document that is
not selected moves into a window of its own, unsaved changes and all, and windows go back to one document.

```js
n4m.documents.list()          // every document of the window in front: { id, path, title, language, dirty, current }
n4m.documents.activate(id)    // select a tab; true if there is one with that id
n4m.documents.close(id)       // asks about unsaved changes; true if it closed
n4m.documents.next() / previous()
n4m.window.newTab()           // an empty document; returns its id, or null when tabs are off
```

Only the selected document in the list has `text`, `selection` and `lineCount`; make another one current to read it. Unsaved text of
every tab is kept for crash recovery, and the saved session brings back each window with its tabs.

## Panels

A panel is a piece of the window that your plugin draws: a sidebar, a strip under the editor, an icon in the activity bar.
You describe what it shows as plain data and the app draws it with the current theme, so it looks right in every skin.

```js
var panel = n4m.ui.panel({
  id: 'files', region: 'left', title: 'Files', icon: 'folder',
  view: { type: 'list', id: 'l', rows: [{ id: 'a', title: 'First' }, { id: 'b', title: 'Second' }] },
  onSelect: function (node, value) { /* a row was chosen: node is its id */ },
  onClick:  function (node) { /* a button, or a double-clicked row */ }
});
panel.update(newView);   // send the whole new description; what the user did in it (selection, open folders, typing, scroll) is kept
panel.hide(); panel.show(); panel.dispose();
n4m.window.showRegion('bottom', false);   // needs the "window" permission
n4m.window.setRegionSize('right', 0.5);   // so does this: a share of the window (1 hides the editor), points above 1, null for the usual size
```

`region` is `activityBar` (an icon strip; choosing one fills the left sidebar), `left`, `right`, `bottom` or `top`. Several panels in
one region get tabs in its header. The lines between a region and the editor can be dragged, and the sizes are remembered.

| `type` | Fields |
| --- | --- |
| `stack` | `axis` (`vertical`, `horizontal`), `spacing`, `children` |
| `split` | `axis`, `children`: parts with a draggable line between them |
| `scroll` | `child` |
| `text` | `text`, `style` (`body`, `title`, `dim`, `mono`, `bold`) |
| `button` | `id`, `title` |
| `input` | `id`, `placeholder`, `text` |
| `list` | `id`, `rows`: `{id, title, subtitle?, icon?, badge?}` |
| `tree` | `id`, `nodes`: `{id, title, icon?, expanded?, expandable?, children?}` |
| `tabs` | `id`, `selected?`, `tabs`: `{id, title, view}` |
| `progress` | `value` from 0 to 1, or leave it out for a moving bar |
| `image` | `src`: a path inside your plugin folder |
| `separator` | |
| `html` | `html`: a web view (needs `ui:html`; no scripts, no network), `id`, `place`: the id of an element to keep in sight, `base`: a folder. See below. |

Handlers you can pass to `n4m.ui.panel`: `onSelect`, `onClick`, `onChange` and `onSubmit` (an `input`: the text is the second
argument), `onExpand` (a `tree` node was opened, so you can fill in `expandable` nodes) and `onContextMenu`. Each gets
`(nodeId, value)`. Icons are a name (`folder`, `file`, or any SF Symbol) or a picture path inside your plugin folder.

**Web views.** An update that changes only `html` or `place` changes the parts of the page that differ, so the reader's place in it is kept. The page follows the
window through `prefers-color-scheme`. A link to `#id` scrolls
there, a web or mail address opens in the user's browser, and any other address is given to `onClick(id, address)`. With `base`, pictures and
links are relative to that folder: the page shows pictures the plugin may read (`files:read`, within its `fileScope`), and a link to a file gives
`onClick` its path. Without it pictures have to be in the page as `data:` addresses. Pictures on the web are never loaded.

A view may be nested 24 levels and have 5000 parts; a bigger one is refused with an error in the log. When your plugin is switched
off or stopped, its panels go away with it.

See `Examples/Plugins/sidebar-demo`.

## Permissions

A plugin gets nothing it did not ask for, and the user sees the list before turning it on. Turning it on is a decision
about a program: a plugin with `process` or `files:write` can do what you can do in a terminal. **If a plugin asks for
more later, it is off until you accept again.**

| Permission | What it allows |
|---|---|
| *(none)* | Commands, menus, shortcuts, status items, settings, themes, reading and editing the current document, `n4m.storage`, toasts and dialogs |
| `window` | Window chrome (title bar, menu strip, status bar, borderless), tabs, showing and hiding regions, `n4m.ui.setTheme`, `n4m.editor.setFont` |
| `files:read` | `n4m.files.read`, `list`, `stat`, `exists` |
| `files:write` | `n4m.files.write`, `mkdir`, `rename`, `remove` (moves to the Trash) |
| `process` | `n4m.process.run`. A program a plugin starts is not limited by `fileScope`: it can do what you can do in a terminal. |
| `network` | `n4m.net.fetch` to the hosts in `hosts` only, over `https` |
| `clipboard` | `n4m.clipboard.read` and `write` |
| `keys:override` | Shortcuts that replace built-in ones |
| `ui:html` | Web pages in panels |

Calling something without the permission throws an `Error` in your script and writes a line to the log; it never
silently succeeds.

## Workspace folders

A plugin that edits projects asks the user for a folder instead of for your whole disk. Set `"fileScope": "workspace"`
and call `n4m.workspace.openFolder()`: the user picks a folder in the normal Open panel, and from then on `n4m.files.*`
works inside that folder (and the others they added) and **nowhere else**. A path outside, a `..` that climbs out, or
a symbolic link that leads out is refused with an error. The consent dialog says so in plain words
(“Read files in the folders you open for it”). The folders are remembered for the plugin; `removeFolder` forgets one.

## NoteCode

NoteCode (`Examples/Plugins/notecode`) is a full code editor built only from what this page describes. It is not bundled
with the app: install it (*Plugins > Install Plugin…*) and turn it on in *Plugins > Manage Plugins*. It is worth reading as a larger example:

- an **Explorer** in the activity bar (open a folder; new file, new folder, rename, move to Trash, reveal in Finder),
  **Search** across the folder, and a **Run** panel for build and test commands with your own tasks list;
- tabs, line numbers, syntax colours, current-line highlight, bracket matching, auto-indent and auto-close;
- ⌘P go to file, ⇧⌘P command palette, ⇧⌘F find in files, ⌘/ toggle comment, ⌘] and ⌘[ indent and outdent,
  ⇧⌥↓ duplicate line, ⌥↑ and ⌥↓ move line, ⌃G go to line, ⌘B and ⌘J show and hide the side and bottom panels;
- the Dark+ and Light+ themes, a code font, and the title bar kept native with the menu strip hidden.

It uses `fileScope: "workspace"`, so it can only read and write inside folders you opened for it. Its `process`
permission is what lets the Run panel start your build tools. Every setting (tab size, spaces or tabs, font, theme,
excluded folders, tasks) is in the plugin's settings, and everything above is plain JavaScript in `main.js` that you
can copy and change.

## The JavaScript API

Plugins get one global, `n4m`. It is ordinary modern JavaScript (`let`, `const`, arrow functions, `Promise`,
`setTimeout`, `setInterval`, `JSON`, `console.log`) with no `require`, no DOM and no Node. `console.log` goes to the
plugin log.

Offsets into a document are **UTF-16 units** (what `String.length` and `slice` use), so they line up with your
strings, emoji included. Line numbers start at 1.

Files of 16 MB or more are never loaded as a string, so for those the calls that read or change the text (`getText`, `selection`, `setSelection`,
`insert`, `replace`) throw an error, and decorations, gutter marks and syntax colours do nothing. Look at `n4m.documents.current().large` first.

Calls that finish at once return their value. Calls that wait for the disk, a program, the network or the user return a
`Promise`: `n4m.files.*`, `n4m.process.run`, `n4m.net.fetch`, `n4m.ui.prompt`, `n4m.ui.confirm`, `n4m.ui.quickPick`.

```js
// commands
n4m.commands.register(id, fn)             // fn(...args)
n4m.commands.execute(id, ...args)         // run any plugin command
n4m.commands.list()                       // [{ id, title }] of every command from every running plugin, for command palettes

// documents and the editor (the window in front)
n4m.documents.current()                   // { id, path, title, text, language, dirty, selection:{start,end}, lineCount }
                                          // a file of 16 MB or more has large: true and no text, selection or lineCount
n4m.documents.list()                      // the window's documents; see Tabs (one entry unless tabs are on)
n4m.documents.open(path)                  // opens a file the way File > Open does
n4m.documents.save()                      // true if saved
n4m.editor.getText()
n4m.editor.selection()                    // { start, end }
n4m.editor.setSelection(start, end)
n4m.editor.goToLine(line)                 // true, or false if there is no such line; also works in a large file
n4m.editor.insert(text)                   // at the cursor, replacing the selection; one undo step
n4m.editor.replace(start, end, text)      // one undo step
n4m.editor.decorate(id, ranges, style)    // see "The editor" below
n4m.editor.clearDecorations(id?)
n4m.editor.lineNumbers(on)
n4m.editor.setOption(name, on)
n4m.editor.gutter.set(id, marks) / clear(id?)
n4m.documents.on('change' | 'open' | 'close' | 'save' | 'activate', fn)

n4m.editor.setFont(name, size)            // the editor font (needs `window`); the user's own choice still wins
n4m.editor.setLanguage(id | 'auto') / languages() / tokenize(line, id)    // see "Syntax colours"

// workspace folders (see "Workspace folders")
n4m.workspace.openFolder()                // Promise: the folder the user picked, or null
n4m.workspace.folders() / removeFolder(path)
n4m.workspace.reveal(path)                // show in Finder

// interface
n4m.ui.toast(text)                        // a short message in the status bar
n4m.ui.statusItem(id, { text, tooltip, onClick })
n4m.ui.prompt(message, placeholder?, initial?)   // Promise: the text, or null
n4m.ui.confirm(message)                          // Promise: true or false
n4m.ui.quickPick(items, { placeholder })         // items: strings or {label, detail}; Promise: index or null
n4m.ui.setTheme(id | null)                // switch to one of your themes (a bare id means yours) or back to the app's own; needs `window`
n4m.window.current()                      // { id, title }

// settings and storage
n4m.settings.get(name) / set(name, value) / all()      // declared in plugin.json
n4m.settings.on('change', fn)                           // fn({key, value})
n4m.storage.get(key) / set(key, value) / remove(key)    // any JSON value, 1 MB per plugin

// permissioned
n4m.files.read(path) / write(path, text) / list(path) / stat(path) / exists(path) / mkdir(path) / rename(from, to) / remove(path)
n4m.process.run(command, args?, { cwd, timeout, stdin })    // Promise: { code, stdout, stderr, timedOut }
n4m.net.fetch(url, { method, headers, body })               // Promise: { status, body }
n4m.clipboard.read() / write(text)
```

Paths must be absolute or start with `~`. `process.run` finds programs on `PATH` plus Homebrew's folders, has a 60 s
default `timeout` and keeps at most 8 MB of output. `net.fetch` refuses anything that is not `https`, any host outside
`hosts`, and any redirect that leaves `hosts`.

Errors from a rejected Promise or a thrown exception are caught, logged, and shown in the log window with the plugin's
name; one plugin's mistake never stops another plugin or the editor.

### Safety you can rely on

- A plugin runs in its own engine on its own thread. The editor never waits for it.
- A callback that runs longer than 2 seconds gets a warning; a second long one, or one past 4 seconds, **switches the
  plugin off for the rest of the session** and says so in Manage Plugins. (JavaScriptCore cannot interrupt a script, so
  the stuck thread is simply left alone until you quit.) *Plugins > Reload All Plugins* tries again.
- **Safe mode:** start the app with `NOTEPAD_NOPLUGINS=1` and no plugin is loaded or shown as on.
- A plugin never writes anywhere you did not give it `files:write` for, and consent is stored by what a plugin asks
  for, so an update that only changes code does not ask again but an update that asks for more does.

## Sharing your plugin

1. Check and pack it: `Scripts/pack-plugin.sh my-plugin/` makes `my-plugin.n4mplugin` and refuses a plugin that breaks
   a limit, with the reason.
2. Send that file to people. They use *Plugins > Install Plugin…*, then tick it in *Manage Plugins*, where they see what
   it asks for before it runs. Keep the permission list as short as you can: people read it.
3. To list it for everyone, open a pull request to [notepad4mac-customization](https://github.com/jurek-zsl/notepad4mac-customization): add your folder under `plugins/`,
   run its `scripts/validate.sh`, and CI checks it against the app's limits. Its
   [CONTRIBUTING.md](https://github.com/jurek-zsl/notepad4mac-customization/blob/main/CONTRIBUTING.md) says what reviewers look for.
4. Raise `version` in `plugin.json` when you publish a change. If the update asks for more permissions than before, the
   app asks the user again.

## Developing

- **Notepad4Mac DevKit** (**Help > Open Notepad4Mac DevKit**) shows a plugin or theme live: choose **DevKit > Open…** and its folder. It runs right from there after you
  allow it, starts again when a file changes, lists mistakes in the plugin log, and **DevKit > Pack…** makes the `.n4mplugin`. Claude and Codex can also
  [make one there for you](devkit-assistants.md).
- Edit in the plugins folder, or use `Scripts/pack-plugin.sh my-plugin/ --watch`. A running plugin reloads one second
  after you save.
- *Plugins > Show Plugin Log* shows `console.log` output and errors.
- Debug switches (environment variables): `NOTEPAD_PLUGINSDIR=/folder` reads plugins from another folder (and skips
  seeding bundled ones); `NOTEPAD_PLUGINS=id,id` turns those plugins on for this run without the dialog and remembers
  nothing; `NOTEPAD_PLUGINLIMIT=0.5` shortens the time limit (seconds) for testing a runaway loop;
  `NOTEPAD_PLUGINREPORT=/file.txt` writes each plugin's status and the number of running engines after two seconds
  (`NOTEPAD_EXIT_AFTER_REPORT=1` then quits). `Scripts/check-plugins.sh` uses all of these.
