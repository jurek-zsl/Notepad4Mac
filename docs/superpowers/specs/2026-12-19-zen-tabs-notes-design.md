# Zen window, tabs, word count, links, list continuation, Windows-1252

Date: 2026-12-19. Size: a small project made of six small changes. Huge files, vertical text, invisible characters and
Unicode normalization are **not** part of this (huge files get their own plan later; the rest is dropped for now).

## Intent

Make the app feel at home on macOS by default while keeping the Windows-style frame one click away, and make quick
note-taking nicer: a word count, links you can open, and bullet or numbered lists that continue themselves.

## Changes

1. **Zen Window** (View > Zen Window, checkable, **on by default**). Built in, no plugin. It is exactly what the
   `chrome-zen` example plugin did: real macOS title bar, menu strip hidden (the macOS menu bar carries every menu and
   shortcut), status bar on top. Off gives the Windows-style frame as today. The choice is saved and applies to every
   window. A plugin's own `chrome` settings still win over Zen's where they set something.
2. **Tabs** (View > Tabs, checkable, saved; **off by default**, so nothing changes for anyone until they ask). Works with
   both frames: the existing flat tab strip sits above the editor. A plugin that turns tabs on still does. File >
   New Tab `⌘T`, `⇧⌘]` / `⇧⌘[` next and previous tab, `⌘W` closes the tab. Turning tabs off sends the extra tabs to
   windows of their own (existing behaviour).
3. **Word count** in the status bar, built in ("1,234 words"; with a selection "12 of 1,234 words"). Counted off the
   typing path (debounced, and on a background queue for big texts) so typing never waits on it.
4. **Clickable links** (View > Clickable Links, checkable, **on by default**). http, https, mailto and ftp addresses
   are underlined and open with ⌘-click. Nothing else is ever opened (no `file:`, no custom schemes).
5. **Continue lists** (View > Continue Lists, checkable, **on by default**). Enter on a line that starts with `- `, `* `
   or `1. ` starts the next line with the same marker (numbers count up, indentation is kept). Enter on an item with no
   text clears the marker instead. Enter in the middle of an item splits it. Not applied while composing text with an
   input method.
6. **Windows-1252** added as one more encoding (Save As menu, status bar). Files that are not valid UTF-8 now open as
   Windows-1252 when every byte is defined there, otherwise as Mac OS Roman as before; either way the bytes are written
   back unchanged.

## Approaches considered

- Zen: **a built-in setting that reuses the chrome code the plugin system already drives** (chosen) versus a second
  window class. The first is a few lines and cannot drift from the plugin behaviour.
- Tabs: **reuse `TabStore` and `TabStripView`** (chosen) versus native `NSWindow` tabbing. The existing strip already
  works with sessions, recovery and the Windows look; native tabbing would only exist in Zen.
- Links: **`NSDataDetector` over the visible text plus a click handler** (chosen) versus `isAutomaticLinkDetectionEnabled`,
  which only acts on typed text and on rich text.

## My calls (not yet confirmed by you)

- Tabs default off; the other three new switches default on.
- A skin is a deliberate choice of the Windows frame, so Zen steps aside while a skin is active (the menu item is greyed,
  the same way Appearance is under a skin).
- **⌘-click** opens a link, not a plain click: a plain click would make it impossible to put the caret in a URL or to
  double-click it to select. Links show an underline, a hand pointer and a tool tip saying so.
- The Windows-1252-before-Mac-Roman guess for old files; it is lossless either way.
- The `chrome-zen` example plugin stays, as the example of `contributes.chrome`; with it on nothing changes.
- `⇧⌘]` and `⇧⌘[` switch tabs (the macOS convention for tab-like views); `⌘T` opens one.

## Tests

Pure logic lives in `NotepadCore` with Swift Testing suites: `WordCount`, `ListContinuation`, `LinkFinder`, the codec,
and the menu model (every action exactly once, no duplicate shortcuts). The window behaviour is checked by running the app
with the existing debug hooks and looking at a snapshot.
