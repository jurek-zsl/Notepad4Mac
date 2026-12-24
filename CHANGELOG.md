# Changelog

## 1.7.1

- **Fixed: web views in plugin panels were blank.** WebKit refused the rule that keeps them off the network, and without that rule nothing is shown. They are still kept off the network.
- **For plugins:** a web view is updated in place and keeps its scroll position, `place` keeps an element in sight, `base` lets it show pictures from a folder the plugin may
  read, and links work (see [docs/making-plugins.md](https://github.com/jurek-zsl/Notepad4Mac/blob/main/docs/making-plugins.md#panels)). `n4m.window.setRegionSize(region, size)` sets how large a panel is, up to the whole window.

## 1.7.0

- **Notepad4Mac DevKit:** a second, separate app for making skins, themes and plugins, opened from **Help > Open Notepad4Mac DevKit** (or its own download). Point at any part of
  the window to see its name; change its colours, fonts and pictures and see them at once, or edit the files in a code editor that marks mistakes;
  then pack the skin or install it into Notepad4Mac. It keeps its own settings and folders.
- **Claude and Codex can work in the DevKit:** choose **DevKit > Connect Claude or Codex…** and ask for a skin, a theme or a plugin. They read the guide, write the
  files, check them, look at the result in the DevKit's window and pack it. The connection is a local MCP server inside the app (`--mcp`); nothing listens on the
  network. A plugin runs only after you allow it, and nothing is installed into your everyday Notepad4Mac.
- **Themes and plugins in the DevKit:** open their folder to see them live. Mistakes are listed in the plugin log, and **Pack…** makes the `.n4mplugin`.
- **Fixed:** in the Windows-style frame, menus that a plugin adds or removes no longer go missing from the menu strip once a menu has been opened.

## 1.6.0

- **View > Syntax Highlighting:** a new setting, off by default, that colours the text of a file in one of 20 languages, chosen by its extension. It only
  changes colours. It needs no plugin, follows the light and dark theme and is not used in large files.
- **NoteCode is no longer bundled.** The app is smaller and starts with no plugin copied into your Plugins folder. NoteCode is still available as an example plugin
  (`Examples/Plugins/notecode`) and from the plugin downloads; a copy you already have keeps working.
- **Zen Window is now called macOS View** (View > macOS View). It does the same and keeps your setting.

## 1.5.2

- **Half the size, again:** there are now two downloads, one for Apple Silicon (`-arm64.dmg`, the app is 3.1 MB and the download 1.2 MB) and one for Intel
  (`-x86_64.dmg`, 3.2 MB and 1.4 MB), instead of one universal download. Nothing else changes. The app picks the update feed for its own kind
  of Mac, so each update is the smaller download. This release also carries a universal download, which the apps installed before the split
  update to (they then follow their own feed). The Homebrew cask picks the right one for your Mac. `Scripts/release.sh` builds both.

## 1.5.1

- **Smaller:** the universal app is 6.0 MB instead of 7.1 MB and the download 2.2 MB instead of 3.3 MB. The program is built with the compiler's size
  mode (`-Osize`, 4.7 MB to 3.9 MB), the disk image uses LZMA compression, and Sparkle's 35 translations of its update dialogs are left out
  (the app itself is English only). Speed is unchanged within measurement noise (`Scripts/bench-large.py`, 10 MB, 100 MB and 1 GB, median of 3,
  twice per build); an in-app update was checked end to end against a local signed feed. `OPT=speed Scripts/build-app.sh` builds with `-O`;
  `KEEP_LOCALES=1` keeps the translations.

## 1.5.0

- **Large files:** files of 16 MB or more, or with a line over 200,000 bytes, open in an editor of their own that reads only what is on screen. A 1 GB log shows
  its text in 0.1 s instead of 20 s, scrolls, jumps and types without delay, is searched in 0.4 s, and takes 141 MB of memory instead of over 3 GB.
  Undo, crash recovery, word wrap, tabs, skins, links, Find, Replace All and Go To work; printing, word count, syntax colours and plugin access to
  the text do not. Numbers, limits and what is still slow: [docs/large-files.md](https://github.com/jurek-zsl/Notepad4Mac/blob/main/docs/large-files.md).
- **Faster typing in files of a few megabytes:** the status bar no longer walks the text unit by unit at each key (10 MB: 63 ms to 9 ms).
- A file that only grows, such as a log, is followed while it is open as a large file.
- Plugins: `n4m.editor.goToLine(line)`, and `n4m.documents.current().large` for files whose text is not available to plugins.
- `Scripts/bench-large.py` times opening, scrolling, searching, editing and saving in the real app.

## 1.4.0

- **Updates through Sparkle:** Edit > **Check for Updates…** and Edit > **Automatically Check for Updates** (off until you
  turn it on, so the app still makes no network connection by itself). Updates are verified against the project's EdDSA key
  and are notarized. The feed is `appcast.xml`, attached to each GitHub release (`Scripts/make-appcast.sh`). Sparkle is now the
  app's only third-party code, and the app is about 6 MB instead of 1.5 MB. Versions before 1.4.0 have no updater: install this
  one by hand once.

- **Zen Window** is now built in and **on by default** (View > Zen Window): the real macOS title bar, every menu in the
  menu bar, the status bar on top. Untick it for the Windows-style frame. A skin brings its own frame, so Zen steps aside
  while one is active. A plugin's own window chrome is still layered on top. (The `chrome-zen` example plugin showed
  this; it stays as an example of `contributes.chrome`.)
- **Tabs** (View > Tabs, off by default) work in both window styles without a plugin: `⌘T` new tab, `⇧⌘]` / `⇧⌘[` next
  and previous, `⌘W` closes a tab. Plugins that turn tabs on still do.
- **Word count** in the status bar ("1,234 words", "12 of 1,234 words" for a selection), counted off the typing path.
- **Clickable links** (View > Clickable Links, on by default): web and e-mail addresses are underlined and open with
  ⌘-click. Only `http`, `https`, `ftp` and `mailto` are ever opened.
- **Continue Lists** (View > Continue Lists, on by default): Return on a `- `, `* ` or `1. ` line starts the next item;
  Return on an empty item clears the marker.
- **Windows-1252** encoding (Save As, status bar). Files that are not valid UTF-8 now open as Windows-1252 when every
  byte is defined there, otherwise as Mac OS Roman as before; the bytes are written back unchanged.
- The macOS menu bar now shows check marks for Always on Top, Reopen Last Files and New Window Hotkey.
- `Scripts/build-app.sh` works with `ARCHS=native` on the macOS system bash.
- Community plugins and skins now live in [notepad4mac-customization](https://github.com/jurek-zsl/notepad4mac-customization),
  with downloads, previews and contribution rules. The `Plugins/` downloads folder and
  `Scripts/build-plugin-downloads.sh` are removed from this repository.

## 1.3.0

- **Plugins:** a plugin system. A plugin is a folder or `.n4mplugin` file with a `plugin.json` and optional
  JavaScript (JavaScriptCore, no new dependency; an engine only exists while a plugin is on). Plugins can add
  commands, menu items and menus, shortcuts with `when` conditions, status bar items and settings, edit the
  document, and with a permission read and write files, run programs, use the clipboard and reach named `https`
  hosts. Turning a plugin on shows what it asks for; asking for more later asks again; a plugin that loops or hangs
  is switched off and never blocks the editor. New **Plugins** menu (Manage, Install, Open Folder, Reload, Log),
  `Scripts/pack-plugin.sh`, `Examples/Plugins/` and [`docs/making-plugins.md`](docs/making-plugins.md).
  `NOTEPAD_NOPLUGINS=1` starts with every plugin off.
- **Plugins can change the whole look:** colour themes (View > Themes), window chrome (native or hidden title bar,
  no menu strip, status bar on top, borderless), sidebars, activity bar and bottom/right panels built from a view
  tree, an editor model (line numbers, gutter marks, decorations, current-line and bracket highlight, auto-indent,
  auto-close), syntax colours from JSON grammars (20 languages included, in `Resources/Grammars`), and tabs: a
  plugin may let a window hold several documents. Tabs are off unless a plugin turns them on, and the open
  windows and tabs are restored at the next start.
- **NoteCode:** a bundled plugin (off until you turn it on) that makes the app a VSCode-style code editor: Explorer,
  Search and Run panels, tabs, quick open, a command palette, comment/indent/line commands and the Dark+/Light+
  themes. It uses the new `fileScope: "workspace"`, so it reaches only the folders you open for it.
- **Plugin downloads:** [`Plugins/`](Plugins) holds ready-to-install `.n4mplugin` files (NoteCode and the examples),
  rebuilt by `Scripts/build-plugin-downloads.sh`; the plugin guide gained a "Sharing your plugin" section.

## 1.2.0

- **Find and Replace** now use the app's own flat controls and follow light, dark and every skin (also with a skin's
  title bar and font).
- **Status bar** is on by default and the choice is remembered.
- **Skin pictures:** each picture can be anchored to one of nine places, moved, scaled (1x to 4x) and made to scroll
  with the text, with optional `notepad.txt` keys, and there is a fifth, centred watermark slot (`art-center.png`).
  Skins without the keys look exactly as before.
- **Skin fonts:** a skin can name an installed font for the interface and for the text area, set sizes, and switch text
  smoothing off. Phosphor uses Monaco that way (new installs; an existing copy of Phosphor keeps its old look until
  you delete it from the skins folder and install the new one).
- **Live skin reload:** save the skin that is showing and open windows update. `Scripts/pack-skin.sh` checks a skin
  folder against the limits, builds the `.npsz`, and with `--watch` reinstalls it on every save.
- **Reopen Last Files at Startup** (on by default), **`.LOG` files**, **Always on Top**, **Window Opacity…**, and an
  optional global **New Window Hotkey** (`⌃⌥N`, needs no permission).
- **Homebrew:** `Casks/notepad4mac.rb`, so `brew tap jurek-zsl/notepad4mac https://github.com/jurek-zsl/Notepad4Mac`
  and `brew install --cask notepad4mac` work. `Scripts/update-cask.sh` points it at a new release.

## 1.1.0

- **Prebuilt download:** a universal (Apple Silicon and Intel) `.dmg`, signed with a Developer ID certificate and
  notarized by Apple. `Scripts/release.sh` builds it.
- **Crash recovery:** unsaved text is saved to a private recovery folder while you type and comes back after a crash or
  force quit.
- **Save As** lets you choose the encoding (UTF-8, UTF-8 with BOM, UTF-16 LE/BE, Mac OS Roman) and the line endings.
  If Mac OS Roman cannot represent the text, the file is saved as UTF-8 and the app says so.
- **Print** (`⌘P`) and **Page Setup** (`⇧⌘P`), with wrapped lines and a header and footer. The page setup is remembered.
- **File > Open Recent**, drag-and-drop of files onto the window, any file droppable on the Dock icon, and a
  `notepad4mac` command-line launcher inside the app bundle.
- **Skins:** three new original skins (Midnight, Paper, Sakura), and a live preview while the pointer rests on a skin
  in the menu. Skins added in later versions are copied to existing installs once; skins you deleted stay deleted.

## 1.0.0

First public version.

- Windows-style custom window frame (title bar, caption buttons, menu strip, flat dropdowns and scroll bars), drawn
  crisp with anti-aliasing off. One document per window.
- Plain-text editing with undo and redo, Find, Replace, Go To, Time/Date, word wrap, font, zoom and a status bar.
- UTF-8, UTF-8 with BOM, UTF-16 and Mac OS Roman, with the file's encoding and line endings kept on save.
- Atomic saves that follow symlinks and refuse read-only files.
- Light and dark themes, following macOS or forced.
- Skins: Winamp `.wsz` files and the app's own `.npsz` format with corner pictures, a per-skin art switch, and three
  bundled original skins (Phosphor, Amber, Blueprint).
- The Skins menu shows skin names without file extensions (the extension stays only where two formats share a name).
- Pixel-art app icon.
