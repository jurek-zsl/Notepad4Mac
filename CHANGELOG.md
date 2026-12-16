# Changelog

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
