# Notepad4Mac: design

Status: original design notes, kept for history. The shipped app differs in one big way: tabs were dropped in favour of one document per window. Everything else below (frame, menus, dark mode, find/replace) was built as described; the skin system has its own document, [skins.md](skins.md).

## Intent

A tiny, instant-launch plain-text editor for macOS that looks like Windows Notepad, in the spirit of ForLoopCodes/legacy-notepad. The user finds TextEdit and Notes heavier than a scratchpad should be. They want something that opens at once, does plain text and nothing else, and looks the way Notepad does.

The target look is the Windows 10 Notepad frame (user's screenshot: flat window, in-window menu strip, white page, flat pale scrollbars, wrap off, no status bar by default), plus two things Windows 10's Notepad never had and Windows 11's Notepad added: tabs and a dark theme. Both are drawn in the Win10 flat style (square corners, no Mica or rounded window).

## Goals

- Faithful Windows-style window frame: small notepad icon, the name "Notepad4Mac" in the title bar, flat ─ ☐ ✕ caption buttons on the right, no macOS traffic lights.
- Tabs in the title bar, Windows 11 Notepad style: several documents open in one window, each tab shows its file name, a close ✕ and an unsaved-changes dot, with a + button to open a new tab.
- Dark mode that follows macOS by default and can be forced Light or Dark, themed the way Windows 11 Notepad's dark theme looks.
- In-window menu strip: File, Edit, Format, View, Help, with Windows-style flat dropdowns (grey hover, shortcuts right-aligned) in both themes.
- Fast and small: cold launch to a typeable window near-instant (target under 150 ms), app bundle a few MB, idle memory in the tens of MB.
- Plain text editing that behaves: undo and redo, Find, Replace, Go To, word wrap toggle, zoom, font choice, time/date stamp.

## Non-goals (v1)

Printing and page setup, encodings beyond what is listed below, multiple languages, background images, custom app icon picker, always-on-top, dragging a tab out into its own window or between windows, rich text, spell check and autocorrect, autosave or session restore, any network access or telemetry.

## Anti-goals

- It must not feel like a web view or Electron-style app: no sluggish launch, no large memory use.
- No visible macOS chrome peeking through the custom frame (traffic lights, system title bar, native scrollers, native tab bar).
- No feature creep that makes it "TextEdit but grey".

## Constraints

- macOS 27 on Apple Silicon is the build and test machine (Xcode 27.2, Swift 6.4). Deployment target is chosen by the builder; older is fine if free.
- No Microsoft assets: the notepad icon and any glyph art are original drawings. Segoe UI and Consolas cannot be bundled and are not on macOS, so close substitutes are used (see Calls).
- Single binary, no third-party dependencies.
- No access to a real Windows 11 dark-mode or tabbed Notepad to measure; those colours and tab metrics are from memory and tuned by eye (see Open risks).

## Approaches considered

1. **Native AppKit, drawn Windows-style frame (chosen).** A normal macOS window with the system title bar and traffic lights hidden. The title bar, tabs, caption buttons, menu strip, dropdowns and scrollbars are drawn by us. Text editing uses Apple's `NSTextView`. Smallest and fastest. Resize, snap, full screen and the real text engine (undo, IME, accessibility) all keep working. The cost is the custom drawing.
2. **Native AppKit, standard Mac window with a Notepad-like interior.** Less work, but not the same look. Rejected by the user in favour of the faithful frame.
3. **Tauri or Electron with HTML/CSS.** Easy to copy the look, but adds a web engine: roughly 10 MB or more and 50 MB or more of memory. Contradicts "mega lightweight". Rejected.

The user chose approach 1 with the faithful frame.

## Design

### Window and title bar
- `NSWindow` with transparent, hidden system title bar and full-size content view, so resize, snap, full screen and window shadow still work. Traffic lights hidden.
- One title bar row, about 32 px tall, left to right: notepad icon, the text "Notepad4Mac", the tab strip, then the three caption buttons on the right. The window title never shows the file name; the tab does. (The real `NSWindow.title` is still set to the active file name so Mission Control and the Window menu are useful.)
- Empty title-bar space drags the window; double-click on it zooms (maximizes). Caption buttons: minimize, zoom, close. Close hovers red with a white glyph; the others hover grey.
- Default size about 800 x 500, centred on first run. Window frame is remembered.

### Tabs
- Strip sits in the title bar after the app name. The active tab is the same colour as the menu strip and page so it reads as attached to them; inactive tabs sit on the title-bar colour. Flat, square-cornered, 1 px separators.
- Each tab: file name (or "Untitled"), and on the right a ✕ that appears on hover and on the active tab. A tab with unsaved changes shows a dot in place of the ✕, which turns into ✕ on hover.
- A + button after the last tab opens a new empty tab. Tabs shrink to a minimum width as more are opened, then the strip scrolls.
- Tab actions: click to switch, middle-click or ✕ to close, drag to reorder within the window, Cmd+W close tab, Cmd+T and Cmd+N new tab, Cmd+Shift+N new window, Ctrl+Tab and Ctrl+Shift+Tab (also Cmd+Shift+] and [) switch, Cmd+1 to 9 jump.
- Each tab owns its own text, undo history, scroll position and selection. Switching tabs does not reload anything. Opening a file that is already open selects its tab. Opening a file while the only tab is an untouched empty "Untitled" reuses that tab.
- With a single tab the strip still shows (matches Windows 11).

### Menu strip and dropdowns
- A 20 px strip under the title bar with File, Edit, Format, View, Help. Hover highlights; click opens a custom dropdown panel (borderless, 1 px border, soft shadow). Moving across the strip while one is open switches menus. Arrow keys, Return, Escape work in an open menu.
- One menu model drives everything: the same item definitions feed the custom dropdowns and a real `NSMenu` set as the application's main menu, so Cmd shortcuts work and the macOS menu bar stays valid. Actions are shared.
- Menu contents:
  - File: New Tab (Cmd+T), New Window (Cmd+Shift+N), Open… (Cmd+O), Save (Cmd+S), Save As… (Cmd+Shift+S), Close Tab (Cmd+W), Exit (Cmd+Q).
  - Edit: Undo, Cut, Copy, Paste, Delete, Find… (Cmd+F), Find Next (Cmd+G), Replace… (Cmd+Opt+F, because Cmd+H is macOS Hide), Go To… (Cmd+L), Select All, Time/Date (F5).
  - Format: Word Wrap (checkmark), Font…
  - View: Zoom In, Zoom Out, Restore Default Zoom, Status Bar (checkmark), Appearance submenu (System, Light, Dark).
  - Help: About Notepad4Mac.

### Appearance (light and dark)
- Default is System: follows macOS light and dark live. View > Appearance forces Light or Dark and is remembered.
- Light theme: from the user's Windows 10 screenshot (white title bar, white page, black text).
- Dark theme: modelled on Windows 11 Notepad's dark theme: near-black page with white text, slightly lighter chrome (title bar, menu strip, tabs), a lighter active tab, grey hover states, light-on-dark scrollbars, white caption glyphs, red close hover in both themes. Approximate starting values: page about #1F1F1F, chrome about #2B2B2B, hover about #3A3A3A. Tuned by eye.
- All colours live in one theme table (light and dark), nothing hard-coded elsewhere. System sheets and alerts follow the app's chosen appearance.

### Editor area
- `NSTextView` in a scroll view: plain text only, no rich text, no smart quotes or dashes, no auto-correct or spell check, no link detection, no text substitution.
- Word wrap off by default (matches screenshot: horizontal scrollbar present). Status bar off by default and disabled while wrap is on (Windows behaviour).
- Custom flat scrollbars, about 17 px: track, thumb, small arrow buttons and corner square, drawn by a custom `NSScroller` subclass, themed light or dark.
- Zoom 10% to 500%, status bar shows Ln/Col, zoom %, line ending, encoding when visible. Zoom and word wrap are per window and apply to all its tabs (as in Windows).

### Files and encoding
- Open: UTF-8 (with or without BOM), UTF-16 with BOM (LE or BE); anything else is tried as UTF-8, then falls back to a legacy single-byte encoding (Mac OS Roman) rather than failing.
- Save: UTF-8 without BOM by default; keeps the encoding and BOM the file was opened with. Line endings (LF or CRLF) are preserved on save. New files use LF.
- Standard "Do you want to save changes?" sheet when closing a dirty tab, closing a window with dirty tabs (asked per dirty tab) or quitting, with Save, Don't Save, Cancel, using the system sheet.
- Opening a file by double-click, drag onto the icon, or "Open With" works and opens in a new tab of the frontmost window. Reads the whole file into memory (fine up to tens of MB).

### Build and packaging
- A Swift Package with one executable target plus a build script that assembles an `.app` bundle (Info.plist, icon, ad-hoc code signature). No Xcode project file, no dependencies.
- Original app icon drawn in code and rendered to an `.icns` by the build script.

### Testing
- Unit tests for encoding detection and round-trip, line-ending preservation, tab model (open, close, reorder, reuse of empty tab, dirty state), Find and Go To logic, theme table coverage.
- A launch-and-look check: build the app, open it in light and dark, screenshot it, compare by eye against the reference screenshot.

## Calls I made (not discussed with the user)

- Windows 11-style tab behaviour (dot for unsaved, ✕ on hover, + button) but drawn flat and square to sit with the Win10 frame.
- Title bar layout: icon, "Notepad4Mac", then tabs in the same row. If that feels crowded, the alternative is a second row for the tabs under the title bar.
- The title bar always reads "Notepad4Mac"; file names appear only in tabs.
- Dark mode follows the system by default with a manual override. Windows 11 follows its Settings the same way.
- Custom-drawn Windows-style dropdowns rather than native macOS popups. This and the tab strip are the largest chunks of work. Fallback if it drags: native `NSMenu` popups for v1.
- Cmd replaces Ctrl for all shortcuts. F5 is kept for Time/Date.
- Editor font Menlo 13 pt, UI font the system font at about 12 px, as stand-ins for Consolas and Segoe UI. Sizes tuned by eye.
- App name "Notepad4Mac" (also the title-bar text); notepad icon is an original drawing. Personal-use scope; no store distribution planned.
- No printing in v1; it can be added later with `NSPrintOperation`.

## Open risks

- Tabs inside a custom title bar: dragging the window versus dragging a tab, double-click zoom on empty strip space, and hit-testing near the caption buttons all need care.
- Custom frame plus system full screen: the hidden title bar can leave window controls misbehaving in full screen. Test early; if it fights, disable the full-screen button.
- Custom dropdown keyboard navigation and focus handling are fiddly (menu must not steal editor focus on dismissal).
- Dark colours and tab metrics are from memory of Windows 11 Notepad. Small differences are expected until compared with a real screenshot.

## Left to the builder

Pixel metrics and colours, class layout, the deployment target, how the dropdown panel is implemented (child window versus popover), and the build script details.

---

**Update (2026-12-16, user request): tabs removed.** The title-bar tab strip, tab shortcuts (Ctrl+Tab, Cmd+1…9) and New Tab / Close Tab menu items are gone. One document per window; File > New (Cmd+N) opens a new window, Cmd+W closes the window, and the title bar reads `*name - Notepad4Mac` (`*` = unsaved). Opening a file reuses an empty untitled window, otherwise opens a new window, and an already-open file just comes forward.

**Update (2026-12-16, user request): crisp, edgy rendering.** The look should be hard-edged like native Win10 Notepad, not smooth: all custom drawing is square-cornered, built from whole-point pixel runs with anti-aliasing off (caption glyphs, scroller arrows, menu check/arrow, app icon), 1 pt borders, no shadows on menus, no window animations. Text keeps normal macOS anti-aliasing. The system window frame itself (rounded corners) is macOS-drawn and unchanged.
