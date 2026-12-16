<div align="center">

<img src="docs/images/icon.png" width="128" height="128" alt="Notepad4Mac icon">

# Notepad4Mac

**A tiny, instant plain-text editor for macOS that looks like the Notepad you grew up with.**

Hard-edged Windows-style frame, light and dark themes, and Winamp-style skins.
Native AppKit, no dependencies, about half a megabyte.

[![CI](https://github.com/jurek-zsl/Notepad4Mac/actions/workflows/ci.yml/badge.svg)](https://github.com/jurek-zsl/Notepad4Mac/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/images/light.png" width="49%" alt="Notepad4Mac, light theme"> <img src="docs/images/dark.png" width="49%" alt="Notepad4Mac, dark theme">

</div>

## Why

TextEdit and Notes are heavier than a scratchpad should be. Notepad4Mac opens at once, edits plain text and nothing
else, and looks the way Notepad does: flat window, menu strip inside the window, pale square scroll bars, no rounded
anything. It is inspired by [ForLoopCodes/legacy-notepad](https://github.com/ForLoopCodes/legacy-notepad).

| | |
|---|---|
| **Small** | The executable is about 475 KB. The whole `.app`, with its icon and three skins, is about 544 KB on disk. |
| **Native** | Pure AppKit and Swift. No SwiftUI, no web view, no third-party packages. Only Apple frameworks. |
| **Crisp** | The frame, menus, scroll bars and caption buttons are drawn by the app on whole pixels with anti-aliasing off, so edges stay hard like the original. Text keeps normal macOS rendering. |
| **Private** | No network access, no telemetry, no accounts. |

## Features

- **Windows-style window:** custom title bar with minimise, maximise and close buttons, in-window menu strip
  (File, Edit, Format, View, Help), flat dropdown menus and flat scroll bars. One document per window.
- **Editing:** undo and redo, Find, Find Next, Replace, Go To line, Time/Date (F5), word wrap, font picker, zoom
  (10 to 500 %), and an optional status bar with line and column, zoom, line endings and encoding.
- **Files that behave:** reads and writes UTF-8 (with or without BOM), UTF-16 LE/BE and Mac OS Roman, and keeps a
  file's original encoding and line endings (LF or CRLF) when you save. Saves are atomic, follow symlinks and refuse
  read-only files instead of replacing them. Tested with a 20 MB text file.
- **Light and dark:** follows macOS, or force either one from View > Appearance.
- **Skins:** load real Winamp `.wsz` skins, or the app's own `.npsz` format, which adds pictures drawn for this app.
  Three original skins are included. See [Skins](#skins).

## Install

There are no prebuilt releases yet; build it from source (about a minute).

**Requirements:** macOS 14 or later and a Swift 6 toolchain (Xcode 16 or newer, or the Command Line Tools). Built and
tested on Apple Silicon with Xcode 27.2; Intel Macs should work but have not been tried.

```bash
git clone https://github.com/jurek-zsl/Notepad4Mac.git
cd Notepad4Mac
Scripts/build-app.sh
open build/Notepad4Mac.app
```

`Scripts/build-app.sh` makes a release build, assembles `build/Notepad4Mac.app`, strips it and signs it ad hoc. Drag
the app to `/Applications` if you want to keep it. A copy you build yourself opens without any Gatekeeper prompt. The
app is not notarized, so a copy sent to another Mac needs right-click > Open the first time.

## Keyboard shortcuts

| | | | |
|---|---|---|---|
| New window | `⌘N` | Find | `⌘F` |
| Open | `⌘O` | Find Next | `⌘G` |
| Save | `⌘S` | Replace | `⌥⌘F` |
| Save As | `⇧⌘S` | Go To line | `⌘L` |
| Close window | `⌘W` | Time/Date | `F5` |
| Quit | `⌘Q` | Zoom in / out / reset | `⌘=` / `⌘-` / `⌘0` |

## Skins

<img src="docs/images/skins.png" alt="The three bundled skins: Phosphor, Amber and Blueprint">

Pick a skin from **View > Skins**. The three that ship with the app, *Phosphor*, *Amber* and *Blueprint*, are
original work and are copied to `~/Library/Application Support/Notepad4Mac/Skins` the first time the app runs. Drop
more files into that folder (**View > Skins > Open Skins Folder**) or use **Install Skin…**.

- **`.npsz`** is the app's own format: a zip laid out like a Winamp skin, plus up to four pictures (one per corner of
  the text area) made to look good behind text. Pictures are on by default, and **Show Skin Art** switches them off
  per skin.
- **`.wsz`** is the Winamp 2 format. Notepad4Mac reads the title bar, frame pieces and playlist colours, and derives
  readable page and text colours from them (it enforces a minimum contrast, so a skin can never make text
  unreadable). Winamp skins' pictures are off by default because they were not drawn for this window; turn them on
  with **Show Skin Art**.

Skins are untrusted input: a skin is read in memory only, with limits on file count and size, and nothing in it is
ever written to disk or run.

Want to make one? [docs/making-skins.md](docs/making-skins.md) lists every file, size and setting.

## Development

```bash
swift test                # the unit tests, a few seconds
swift build               # debug build
Scripts/build-app.sh      # release .app bundle in build/
```

```
Sources/NotepadCore/    UI-free logic: text codec, find engine, file writer, menu model, theme,
                        zip reader and the skin pipeline. Unit tested.
Sources/Notepad4Mac/    AppKit app: windows, drawn controls, menus, skin rendering.
Tests/NotepadCoreTests/ Swift Testing suites for the core.
Resources/              App icon and the three bundled skins (.npsz).
Scripts/                build-app.sh, plus make-icon.swift and make-skins.swift, which generate the icon and
                        the original skins from code.
docs/                   Skin-making guide and the design notes.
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
