<div align="center">

<img src="docs/images/icon.png" width="128" height="128" alt="Notepad4Mac icon">

# Notepad4Mac

**A tiny, instant plain-text editor for macOS, with the Notepad you grew up with one click away.**

A calm native macOS window by default (*macOS View*), tabs when you want them, a word count, links you can open and
lists that continue themselves. Switch to the hard-edged Windows-style frame, light and dark themes or a Winamp-style skin
whenever you like. Native AppKit; the only third-party code is Sparkle, for updates. About 3 MB for the app and a 1.2 to 1.4 MB download, one for Apple Silicon and one for Intel.

**[Download for macOS](https://github.com/jurek-zsl/Notepad4Mac/releases/latest)** · signed and notarized · separate downloads for Apple Silicon and Intel

[![Release](https://img.shields.io/github/v/release/jurek-zsl/Notepad4Mac)](https://github.com/jurek-zsl/Notepad4Mac/releases/latest)
[![CI](https://github.com/jurek-zsl/Notepad4Mac/actions/workflows/ci.yml/badge.svg)](https://github.com/jurek-zsl/Notepad4Mac/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/images/light.png" width="49%" alt="Notepad4Mac, light theme"> <img src="docs/images/dark.png" width="49%" alt="Notepad4Mac, dark theme">

</div>

## Why

TextEdit and Notes are heavier than a scratchpad should be. Notepad4Mac opens at once and edits plain text and nothing
else. Out of the box it is a quiet macOS window: the real title bar, your menus in the menu bar, the status bar on top.
Untick **View > macOS View** and it becomes the way Notepad looks: flat window, menu strip inside the window, pale square
scroll bars, no rounded anything. It is inspired by [ForLoopCodes/legacy-notepad](https://github.com/ForLoopCodes/legacy-notepad).

| | |
|---|---|
| **Small** | The `.app` (icon, six skins and the updater included) is about 3 MB and the `.dmg` download about 1.2 MB (1.4 MB for Intel), because each download holds the program for one kind of Mac. A universal app (both) is 6 MB; it was 7 MB before 1.5.1. |
| **Native** | Pure AppKit and Swift. No SwiftUI, no web view. Apple frameworks plus [Sparkle](https://sparkle-project.org), the standard macOS updater, as the one third-party package. |
| **Crisp** | In the Windows-style frame, the frame, menus, scroll bars and caption buttons are drawn by the app on whole pixels with anti-aliasing off, so edges stay hard like the original. Text keeps normal macOS rendering. |
| **Private** | The app makes no network connection of its own, and has no telemetry and no accounts. The one exception is the update check (Edit > *Check for Updates…*, or *Automatically Check for Updates*, which is off until you turn it on): it downloads a small feed from GitHub and sends nothing but the app and macOS versions. (A plugin can reach only the hosts it names, and only if you turned it on.) Crash-recovery text stays in a folder only you can read. |

## Features

- **Two window styles:** **macOS View** (View > macOS View, on by default) is a native macOS window: the real title bar,
  every menu in the menu bar, the status bar on top. With it off you get the Windows-style frame: custom title bar with
  minimise, maximise and close buttons, in-window menu strip (File, Edit, Format, View, Plugins, Help), flat dropdown
  menus and flat scroll bars. A skin always uses the Windows-style frame.
- **Tabs:** **View > Tabs** (off by default) lets a window hold several documents in a tab strip, in either window style.
  `⌘T` opens a tab, `⇧⌘]` and `⇧⌘[` move between them, `⌘W` closes one. Turn it off and the extra tabs get windows of
  their own.
- **Editing:** undo and redo, Find, Find Next, Replace, Go To line, Time/Date (F5), word wrap, font picker, zoom
  (10 to 500 %), and an optional status bar with line and column, zoom, line endings and encoding.
- **Word count:** the status bar shows the words in the document, or "12 of 120 words" for a selection. A lone `-`, `*`
  or dash is not a word.
- **Links:** web addresses (`http`, `https`, `ftp`) and e-mail addresses are underlined and open with **⌘-click**
  (the pointer turns into a hand over them). Nothing else is ever opened. Switch it off in View > Clickable Links.
- **Syntax highlighting:** **View > Syntax Highlighting** (off by default) colours the text of files in 20 languages (Swift, Python, JavaScript,
  TypeScript, Rust, Go, C, C++, Java, Ruby, SQL, shell, JSON, YAML, TOML, HTML, CSS, Markdown, diff and Objective-C), chosen by the file's extension. It only
  changes colours: the text is never touched. Light and dark follow the theme, and it is not used in large files.
- **Lists that continue:** press Return on a `- item`, `* item` or `1. item` line and the next line starts with the next
  marker (`2. `), indentation kept. Press Return again on the empty item and the marker disappears. Switch it off in
  View > Continue Lists.
- **Files that behave:** reads and writes UTF-8 (with or without BOM), UTF-16 LE/BE, Windows-1252 and Mac OS Roman, and
  keeps a file's original encoding and line endings (LF or CRLF) when you save. A file that is not valid UTF-8 opens as
  Windows-1252 (or Mac OS Roman if it uses bytes Windows-1252 leaves undefined) and is written back byte for byte. **Save As** has Encoding and Line endings
  menus to convert a file. Saves are atomic, follow symlinks and refuse read-only files instead of replacing them.
- **Large files:** logs and dumps of hundreds of megabytes to a few gigabytes open in about 0.1 s and scroll, search and edit without waiting, in under
  200 MB of memory. A few features are off for files of 16 MB or more; the numbers and the limits are in [Large files](docs/large-files.md).
- **Updates:** **Edit > Check for Updates…** looks for a new version now; **Edit > Automatically Check for Updates** (off
  until you turn it on) does it in the background. Updates are signed with the project's key and Apple-notarized, and
  Sparkle refuses anything that does not verify.
- **Safe:** unsaved text is written to a private recovery folder every couple of seconds while you type. After a crash,
  a force quit or a power cut, the app reopens with your text back, still unsaved. A normal quit or an explicit
  *Don't Save* removes it.
- **Print:** File > Print (`⌘P`) and Page Setup (`⇧⌘P`); long lines wrap to the page, with the file name, date and
  page numbers in the header and footer.
- **Quick to open files:** File > Open Recent, drag files onto the window, drop them on the Dock icon, or run
  `notepad4mac file.txt` from a terminal (see [Command line](#command-line)).
- **A scratchpad you keep around:** View > *Always on Top*, a *Window Opacity…* slider, *Reopen Last Files at
  Startup* (on by default: the files that were open come back, never unsaved text that you discarded), and an
  optional global hotkey, `⌃⌥N`, that opens a new window from any app. The hotkey needs no permission and sees only
  that one key combination; it is off until you tick *New Window Hotkey* in the View menu, and while it is on the app
  keeps running after you close its last window.
- **`.LOG` files:** like Notepad, a file whose first line is `.LOG` gets the time and date added at its end each
  time you open it.
- **Light and dark:** follows macOS, or force either one from View > Appearance.
- **Plugins:** small JavaScript programs that add commands, menu items, shortcuts and status bar items, run programs,
  read files and react to your text, and can reshape the window: sidebars, themes, a different title bar.
  Off until you turn them on, with the permissions each one asks for shown first. **NoteCode** is an example plugin
  that turns the app into a VSCode-style code editor; it is not bundled, install it from the plugin downloads. See [Plugins](#plugins).
- **Skins:** load real Winamp `.wsz` skins, or the app's own `.npsz` format, which adds pictures drawn for this app.
  Six original skins are included, and hovering one in the menu previews it. See [Skins](#skins).

## Install

**Download:** get `Notepad4Mac-<version>-arm64.dmg` (Apple Silicon: M1 and later) or `Notepad4Mac-<version>-x86_64.dmg` (Intel) from the
[latest release](https://github.com/jurek-zsl/Notepad4Mac/releases/latest), open it and drag Notepad4Mac to Applications. If you are not sure
which you have, Apple menu > About This Mac says Chip or Processor. The app is signed with a
Developer ID certificate and notarized by Apple, so it opens without a Gatekeeper warning. It needs macOS 14 or later.

**Homebrew:**

```bash
brew tap jurek-zsl/notepad4mac https://github.com/jurek-zsl/Notepad4Mac
brew install --cask notepad4mac
```

This installs the same signed release for your kind of Mac, and also puts the `notepad4mac` command on your path. The app updates itself
(see Updates above), so `brew upgrade` is not needed. Recent Homebrew versions
ask you to trust a third-party tap first (`brew trust jurek-zsl/notepad4mac`). The cask is in this repository
(`Casks/notepad4mac.rb`), so it is not part of the main Homebrew list.

**Build from source** (about a minute). You need a Swift 6 toolchain (Xcode 16 or newer, or the Command Line Tools):

```bash
git clone https://github.com/jurek-zsl/Notepad4Mac.git
cd Notepad4Mac
Scripts/build-app.sh          # ARCHS=native for a build for this Mac only
open build/Notepad4Mac.app
```

`Scripts/build-app.sh` makes a universal release build (`ARCHS=arm64` or `ARCHS=x86_64` for the smaller one-architecture app
the downloads hold), assembles `build/Notepad4Mac.app`, strips it and signs it ad hoc. A copy you build yourself opens without any Gatekeeper prompt; one sent to another Mac needs right-click > Open
the first time. Intel support is built but has only been tested on Apple Silicon.

### Command line

The app carries a small launcher. Link it onto your `PATH` once:

```bash
ln -s /Applications/Notepad4Mac.app/Contents/Resources/notepad4mac /usr/local/bin/notepad4mac
notepad4mac notes.txt todo.txt     # a file that does not exist yet is created empty
```

## Keyboard shortcuts

| | | | |
|---|---|---|---|
| New window | `⌘N` | Find | `⌘F` |
| New tab (tabs on) | `⌘T` | Find Next | `⌘G` |
| Open | `⌘O` | Replace | `⌥⌘F` |
| Save | `⌘S` | Go To line | `⌘L` |
| Save As | `⇧⌘S` | Time/Date | `F5` |
| Print | `⌘P` | Zoom in / out / reset | `⌘=` / `⌘-` / `⌘0` |
| Page Setup | `⇧⌘P` | Next / previous tab | `⇧⌘]` / `⇧⌘[` |
| Close window or tab | `⌘W` | Quit | `⌘Q` |
| Open a link | `⌘-click` | | |

## Skins

<img src="docs/images/skins.png" alt="The six bundled skins: Phosphor, Amber, Blueprint, Midnight, Paper and Sakura">

Pick a skin from **View > Skins**; resting the pointer on one previews it, and it is only kept when you click. The six that ship with the app, *Phosphor*, *Amber*, *Blueprint*, *Midnight*, *Paper* and *Sakura*, are
original work and are copied to `~/Library/Application Support/Notepad4Mac/Skins` (each once, so a skin you delete
stays deleted). Drop
more files into that folder (**View > Skins > Open Skins Folder**) or use **Install Skin…**.

- **`.npsz`** is the app's own format: a zip laid out like a Winamp skin, plus up to five pictures (one per corner of
  the text area and a watermark for the middle) made to look good behind text. A skin can pin each picture to any of
  nine places, move, scale and scroll it, and name an installed font (even switch smoothing off for a pixel look).
  Pictures are on by default, and **Show Skin Art** switches them off per skin.
- **`.wsz`** is the Winamp 2 format. Notepad4Mac reads the title bar, frame pieces and playlist colours, and derives
  readable page and text colours from them (it enforces a minimum contrast, so a skin can never make text
  unreadable). Winamp skins' pictures are off by default because they were not drawn for this window; turn them on
  with **Show Skin Art**.

Skins are untrusted input: a skin is read in memory only, with limits on file count and size, and nothing in it is
ever written to disk or run.

More skins to download, and a place to share yours, are in [notepad4mac-customization](https://github.com/jurek-zsl/notepad4mac-customization).

### Make your own: Notepad4Mac DevKit

<img src="docs/images/devkit.png" alt="Notepad4Mac DevKit: a skin's preview with the menu strip marked, and the inspector with its colours">

**Notepad4Mac DevKit** is a separate, free app for making skins, themes and plugins (**Help > Open Notepad4Mac DevKit**, or
`Notepad4Mac-DevKit-<version>-<arch>.dmg` from the [latest release](https://github.com/jurek-zsl/Notepad4Mac/releases/latest)). Point at any part of
the window to see its name, change colours, fonts and pictures and see them at once, or edit the files in a small code editor that marks
mistakes. It packs the finished `.npsz` and can install it into your everyday Notepad4Mac, which it otherwise never touches.

**With Claude or Codex:** choose **DevKit > Connect Claude or Codex…**, then ask for what you want, for example “Make a Notepad4Mac theme with the
colours of a rainy evening”. They see the result in the DevKit and improve it until it fits. More in [docs/devkit-assistants.md](docs/devkit-assistants.md).

[docs/making-skins.md](docs/making-skins.md) has the steps, and lists every file, size and setting. Without the DevKit,
`Scripts/pack-skin.sh my-skin --watch` packs a folder and reinstalls it on every save.

## Plugins

Plugins let anyone change what Notepad4Mac does without touching the app. A plugin is a folder (or a single
`.n4mplugin` file) with a `plugin.json` that says what it adds, and optionally a JavaScript file with the behaviour.
They run on JavaScriptCore, which is part of macOS, so the app stays the same size, and no engine is started unless a
plugin that needs one is turned on.

- **NoteCode:** a code editor as a plugin (not bundled: get it from the downloads below, or from [`Examples/Plugins/notecode`](Examples/Plugins/notecode)). Install it,
  turn it on in *Plugins > Manage Plugins…* and the window gets an
  Explorer, Search and Run panel, tabs, line numbers, syntax colours for 20 languages, bracket matching, auto-indent,
  ⌘P, ⇧⌘P, ⇧⌘F, ⌘/ and the Dark+ and Light+ themes. It is made only from the public plugin API and can only touch
  the folders you open for it.

  ![NoteCode, dark](docs/images/notecode-dark.png)
  ![NoteCode, light](docs/images/notecode-light.png)

- **Download and try:** [notepad4mac-customization](https://github.com/jurek-zsl/notepad4mac-customization) is the home of community plugins and skins, with
  ready-to-install `.n4mplugin` and `.npsz` files, previews and what each plugin asks for: NoteCode, themes, a zen
  window, a word-goal counter and more. Pull requests adding yours are welcome there.
- **Install:** *Plugins > Install Plugin…* (a `.n4mplugin` or a folder), or drop a folder into
  *Plugins > Open Plugins Folder*. Then *Plugins > Manage Plugins…* and tick it.
- **Trust:** a plugin is a program. Turning one on shows what it asks for (read files, write files, run programs,
  reach named internet hosts, replace shortcuts…) and it gets nothing else. A plugin that later asks for more is off
  until you accept again. A plugin that hangs or loops is switched off automatically and the editor never waits for
  it. Start with `NOTEPAD_NOPLUGINS=1` to run with none.
- **Your own:**

```js
// ~/Library/Application Support/Notepad4Mac/Plugins/hello/main.js
n4m.commands.register('hello.say', () => n4m.ui.toast('Hello from my plugin'));
```

with a three-line `plugin.json` that declares the command. The [plugin guide](docs/making-plugins.md) has the whole
manifest, every permission and the JavaScript API, and how to share a plugin; [`Examples/Plugins/`](Examples/Plugins)
has working plugins;
`Scripts/pack-plugin.sh my-plugin/ --watch` checks, packs and reinstalls a plugin each time you save.

What the API covers today:

| | |
|---|---|
| Commands and keys | Commands, menu items in any menu (new menus too), shortcuts with `when` conditions |
| Editor | Read and change the text and the selection, with undo, in UTF-16 offsets |
| Interface | Status bar items, toasts, prompts, confirms, a fuzzy quick-pick list |
| Layout | Sidebars, an activity bar and bottom and right panels drawn from a small view tree (text, lists, trees, inputs, buttons, tabs, even a web view), plus a tab strip for several documents per window (also in View > Tabs) |
| Editor | Line numbers and gutter marks, decorations, current-line and bracket highlight, auto-indent and auto-close, syntax colours from JSON grammars (20 included) |
| Looks | Colour themes with fonts and syntax colours, and window chrome: native or hidden title bar, no menu strip, status bar on top, borderless (layered over the built-in macOS View) |
| Settings | A settings form drawn from `plugin.json`, per-plugin storage |
| System (permission needed) | Files (optionally only in folders you open for the plugin), programs, `https` to named hosts, the clipboard |

Ideas that fit the API: a writing mode (wide margins, typewriter font), a Markdown notebook with a
file tree and live outline, a log viewer that colours levels and tails a file, a Git panel (`process`), a JSON or CSV
inspector in the sidebar, a retro-terminal look, a word or reading-time counter, snippets, a Markdown preview command, "open in my other
editor", Git status in the status bar, a pomodoro timer, a translate-selection command (`network`), a notes-to-Notion
sync, a daily-journal file creator, format-on-save by running `prettier` (`process`).

## Development

```bash
swift test                # the unit tests, a few seconds
swift build               # debug build
Scripts/build-app.sh      # release .app bundle in build/ (DEVKIT=1 for Notepad4Mac DevKit)
Scripts/release.sh        # signed, notarized .dmg of both apps per architecture and their update feeds build/*appcast-*.xml (needs a Developer ID certificate
                          # and the Sparkle key, see the script headers)
```

```
Sources/NotepadCore/    UI-free logic: text codec, find engine, file writer, menu model, theme, word count,
                        list continuation, link finder,
                        zip reader, the skin pipeline and crash-recovery storage. Unit tested.
Sources/NotepadCore/Plugins/  Plugin manifest, packages, consent, key bindings and the JavaScript runtime.
Sources/NotepadCore/LargeFile/  Files too big for a text view: piece table, line index, search, saving, recovery.
Sources/Notepad4Mac/    AppKit app: windows, drawn controls, menus, skin rendering.
Sources/Notepad4Mac/LargeFile/  The view for those files.
Sources/Notepad4Mac/Plugins/  The plugin manager, its windows and the bridge from JavaScript to the app.
Sources/DevKitCore/     The DevKit's logic without windows: what a skin consists of, checks, editing one value, packing. Unit tested.
Sources/Notepad4Mac/DevKit/  The DevKit's windows. Only in the app that DEVKIT=1 builds.
Tests/                  The suites for both cores.
Resources/              App icons, the six bundled skins (.npsz), the notepad4mac launcher, Grammars/ (syntax
                        colours).
Scripts/                build-app.sh, release.sh, bench-large.py (times the app on big files), plus make-icon.swift and make-skins.swift, which generate the icon and
                        the original skins from code.
Examples/Plugins/       Small working plugins.
docs/                   Skin-making and plugin-making guides and the design notes.
```

The icon and the skins are generated by the scripts in `Scripts/`, so they can be tweaked and rebuilt without any
image editor.

Developer-only environment hooks (for example `NOTEPAD_SNAPSHOT=out.png` to render a window to a PNG) are
documented at the top of [`DebugHooks.swift`](Sources/Notepad4Mac/DebugHooks.swift). They do nothing unless set.

## Credits and disclaimer

Notepad4Mac is an independent project. It is not affiliated with or endorsed by Microsoft or by Winamp. "Notepad" and
"Winamp" belong to their owners. The app icon, the bundled skins and their pictures are original drawings, and no
Microsoft or Winamp artwork is included.

## License

[MIT](LICENSE)
