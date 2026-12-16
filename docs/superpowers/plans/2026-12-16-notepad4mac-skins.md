# Notepad4Mac Skins Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let Notepad4Mac wear real Winamp `.wsz` skins (artwork from the playlist window and title bar, colours from `pledit.txt`) plus three original skins that also carry Notepad-only extras.

**Architecture:** Parsing lives in `NotepadCore` (zip reader, ini, BMP header, palette, package; all unit-tested). The app target decodes BMPs with ImageIO, slices sprites, and draws them through `Crisp` without smoothing. `SkinStore` owns the folder, selection and persistence; `AppearanceManager.theme` returns the skin's `Theme` when one is active, so menus, status bar and editor recolour with no further change, and only title bar, frame edges, caption buttons and scroller consult `SkinStore.shared.art`.

**Tech Stack:** Swift 6 / AppKit, Swift Testing, `Compression` (raw deflate), ImageIO. No dependencies.

**Spec:** `docs/superpowers/specs/2026-12-16-notepad4mac-skins-design.md` (parent: `2026-12-16-notepad4mac-design.md`).

## Global Constraints

- Native AppKit/Swift, no dependencies; `NotepadCore` has no AppKit (system `Compression` allowed there).
- Crisp rendering: no anti-aliasing, whole-point snapping, nearest-neighbour sprites. One sprite pixel = one point.
- No skin selected means today's Light/Dark/System look, same launch time and memory; nothing skin-related loads at launch unless a skin was selected.
- Zip reader: stored (0) and deflate (8) only; reads only whitelisted names; limits 8 MB per entry, 32 MB total inflated, 256 entries; bitmap at most 2048x2048; entry names are never used as file paths.
- Contrast rule: `Normal` vs `NormalBG` below 3:1 discards the skin's page/text colours (artwork still applies).
- Skinned metrics: title bar 20 pt, left edge 12 pt, right edge/scrollbar 20 pt, menu strip 20 pt, status bar 22 pt.
- Skins folder `~/Library/Application Support/Notepad4Mac/Skins/`; bundled originals copied there once (flag in user defaults).
- Tests: `swift test` (Swift Testing). Commits end with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. Branch `notepad4mac-plan`; never merge or push without asking.
- Never ship or commit a Winamp skin. Tests that use real skins read `~/Library/Application Support/MacAmp/Skins/*.wsz` and are skipped when absent.

## Review Focus

1. Hostile or corrupt zips: huge declared sizes, truncated central directory, unsupported compression, traversal-looking names, zip64 markers. Expected: `SkinError`, never a crash or a file written. (Task 1)
2. Installing a file that is not a skin: nothing is copied into the skins folder, an alert says why, the current skin stays. (Task 8)
3. The selected skin file was deleted or is now corrupt at launch: silent fall back to Default, app launches normally. (Task 5)
4. Low-contrast colour pairs (text equal to background) and garbled/empty ini values. Expected: default page colours, artwork still drawn. (Task 2)
5. Skins missing `pledit.bmp`, `titlebar.bmp` or both, and sheets smaller than the sprite rectangles (Zelda's `pledit.bmp` is 186 px tall, spider5's 190). Expected: that part falls back to the default drawing. (Tasks 3, 4, 6, 7)

---

### Task 1: ZipArchive (core)

**Files:**
- Create: `Sources/NotepadCore/ZipArchive.swift`
- Test: `Tests/NotepadCoreTests/ZipArchiveTests.swift` (contains a private `ZipFixture` builder: stored and deflate entries, optional lying sizes)

**Interfaces:**
- Produces:
  - `public enum ZipError: Error, Equatable { case notAZip, truncated, unsupportedCompression, tooLarge, tooManyEntries, corruptEntry }`
  - `public struct ZipLimits: Sendable { public var maxEntryBytes = 8*1024*1024; public var maxTotalBytes = 32*1024*1024; public var maxEntries = 256 }`
  - `public struct ZipArchive: Sendable { public init(data: Data, limits: ZipLimits = .init()) throws; public var entryNames: [String]; public func contents(of name: String) throws -> Data }` (`name` exactly as stored; central directory is read once in `init`, bodies inflated on demand).

- [ ] **Step 1: Write failing tests** in `ZipArchiveTests`: `readsStoredEntry`, `readsDeflatedEntry` (fixture deflates with `compression_encode_buffer(COMPRESSION_ZLIB)`), `readsArchiveMadeBySystemZip` (writes a temp dir, runs `/usr/bin/zip`, reads it back), `rejectsNonZip` (`.notAZip`), `rejectsTruncatedCentralDirectory` (`.truncated`), `rejectsUnsupportedCompression` (method 12, `.unsupportedCompression`), `rejectsEntryOverLimit` (declared 9 MB, `.tooLarge`), `rejectsTotalOverLimit`, `rejectsMoreThanLimitEntries` (257, `.tooManyEntries`), `rejectsZip64Marker` (0xFFFFFFFF sizes, `.unsupportedCompression` or `.corruptEntry`, either is fine but not a crash), `lyingUncompressedSizeIsCorrupt` (header says 10 bytes, stream inflates to 20 → `.corruptEntry`), `traversalNameIsJustAName` (`../../x.txt` is listed and readable and nothing touches disk).
- [ ] **Step 2: Run** `swift test --filter ZipArchiveTests`. Expected: FAIL, `ZipArchive` not defined.
- [ ] **Step 3: Implement `ZipArchive`** in the file above: find the end-of-central-directory record by scanning back at most 64 KB + 22 bytes, read the central directory, check limits against declared sizes before inflating, inflate with `compression_decode_buffer(…, COMPRESSION_ZLIB)` (raw deflate) into a buffer of exactly the declared size and require the produced length to equal it.
- [ ] **Step 4: Run** `swift test --filter ZipArchiveTests`. Expected: all pass.
- [ ] **Step 5: Commit**
```bash
git add Sources/NotepadCore/ZipArchive.swift Tests/NotepadCoreTests/ZipArchiveTests.swift
git commit -m "Add in-memory zip reader with limits"
```

### Task 2: SkinIni, contrast, SkinPalette, Theme fields (core)

**Files:**
- Create: `Sources/NotepadCore/SkinIni.swift`, `Sources/NotepadCore/SkinPalette.swift`
- Modify: `Sources/NotepadCore/Theme.swift`, `Sources/Notepad4Mac/EditorViewController.swift` (use `caret`), `Sources/Notepad4Mac/StatusBarView.swift` (use `statusBar`/`statusText`)
- Test: `Tests/NotepadCoreTests/SkinIniTests.swift`, `Tests/NotepadCoreTests/SkinPaletteTests.swift`

**Interfaces:**
- Consumes: `RGB(hex:)`, `Theme` (existing).
- Produces:
  - `Theme` gains `public let caret, statusBar, statusText: RGB`; `Theme.light`/`.dark` set `caret = pageText`, `statusBar = menuStrip`, `statusText = menuText`.
  - `public struct SkinIni: Sendable { public init(text: String); public func value(_ key: String) -> String?; public func color(_ key: String) -> RGB? }` (section headers ignored, keys case-insensitive, first occurrence wins, `#RRGGBB` or `RRGGBB` only; anything else is `nil`).
  - `public extension RGB { func contrastRatio(with other: RGB) -> Double; func mixed(with other: RGB, _ t: Double) -> RGB }` (WCAG relative luminance; `mixed` rounds each channel).
  - `public enum SkinPalette { public static func theme(pledit: SkinIni?, notepad: SkinIni?, fallback: Theme) -> Theme }`.

Derivation rules (the tests pin these): `bg = NormalBG`, `fg = Normal`; if either is missing or `fg.contrastRatio(with: bg) < 3`, use `fallback.page`/`fallback.pageText` for both. `menuStrip = notepad.MenuBG ?? pledit.mbBG ?? bg`, `menuText = notepad.MenuFG ?? pledit.mbFG ?? fg`, and the same 3:1 rule on that pair (failing falls back to `bg`/`fg`). `titleBar = menuStrip`, `hover = notepad.MenuHover ?? SelectedBG ?? fallback.hover`, `border = notepad.Border ?? bg.mixed(with: fg, 0.35)`, `statusBar = notepad.StatusBG ?? menuStrip`, `statusText = notepad.StatusFG ?? menuText`, `caret = Current ?? fg`, `selection = SelectedBG ?? fallback.selection`, `scrollTrack = bg.mixed(fg, 0.10)`, `scrollThumb = …0.40`, `scrollThumbHover = …0.60`, `arrow = fg`, `captionGlyph = menuText`, `closeHover`/`closeHoverGlyph` from fallback, `page = bg`, `pageText = fg`, `activeTab = menuStrip`, `inactiveTab = titleBar`.

- [ ] **Step 1: Write failing tests.** `SkinIniTests`: `parsesColoursCaseInsensitively` (`normalbg=#000080` and `NormalBG` both found), `acceptsColourWithoutHash`, `rejectsGarbledColours` (`#12`, `#GGGGGG`, empty, `#1234567` all nil), `firstOccurrenceWins`, `ignoresSectionHeadersAndComments`. `SkinPaletteTests`: `blackOnWhiteContrastIs21` and `identicalColoursContrastIs1`; `usesPleditColours` (spider5's values `Normal=#FFFFFF NormalBG=#000080 SelectedBG=#004080` give page `0x000080`, selection `0x004080`); `mbColoursDriveTheMenuStrip` (Zelda's `mbBG=#000000 mbFG=#FFFFFF`); `notepadTxtOverridesMenuAndStatus`; `lowContrastFallsBackToDefaultPageColours` (`Normal == NormalBG` gives `Theme.light.page`/`pageText`); `lowContrastMenuPairFallsBackToPageColours`; `missingEverythingReturnsFallbackColours`; `garbledValuesAreIgnored`. Update existing `ThemeTests` only if a field is unpinned there.
- [ ] **Step 2: Run** `swift test --filter "SkinIniTests|SkinPaletteTests"`. Expected: FAIL (types and fields missing).
- [ ] **Step 3: Implement** the types above; add the three `Theme` fields and make `EditorViewController.applyTheme` set `insertionPointColor = t.caret.nsColor` and `StatusBarView` use `statusBar`/`statusText` instead of `menuStrip`/`menuText`.
- [ ] **Step 4: Run** `swift test` and `swift build`. Expected: full suite passes (48 existing plus new), build succeeds.
- [ ] **Step 5: Commit**
```bash
git add Sources Tests
git commit -m "Add skin ini parsing, contrast rule and palette derivation"
```

### Task 3: BMPInfo, SkinLayout, SkinPackage (core)

**Files:**
- Create: `Sources/NotepadCore/BMPInfo.swift`, `Sources/NotepadCore/SkinLayout.swift`, `Sources/NotepadCore/SkinPackage.swift`
- Test: `Tests/NotepadCoreTests/SkinPackageTests.swift`, `Tests/NotepadCoreTests/RealSkinTests.swift`

**Interfaces:**
- Consumes: `ZipArchive`, `SkinIni`, `SkinPalette`.
- Produces:
  - `public struct PixelSize: Equatable, Sendable { public var width, height: Int }`; `public enum BMPInfo { public static func size(of data: Data) -> PixelSize? }` (header only: `BM` magic; 12-byte core header = UInt16 dims; 40+ byte header = Int32 width and Int32 height with `abs`; nil otherwise).
  - `public struct SpriteRect: Equatable, Sendable { public var x, y, width, height: Int; public func fits(in size: PixelSize) -> Bool }`.
  - `public enum SkinLayout` (the one place for rectangles, from the published Winamp format): `pledit` sheet: `topLeft(active) 0,0 25x20`, `topTile(active) 127,0 25x20`, `topRight(active) 153,0 25x20`, same three at `y = 21` for inactive, `leftTile 0,42 12x29`, `rightTile 31,42 20x29`, `scrollHandle 52,53 8x18`, `scrollHandlePressed 61,53 8x18`; `titlebar` sheet: `minimize 9,0 9x9`, `minimizePressed 9,9`, `close 18,0 9x9`, `closePressed 18,9`, `shade 0,18 9x9` (used for maximise), `shadePressed 9,18`. Expose as `static let` rectangles plus `static let pleditRects: [SpriteRect]`, `titlebarRects`.
  - `public enum SkinError: Error, Equatable { case notASkin, badBitmap, zip(ZipError) }`
  - `public struct SkinPackage: Sendable { public init(archiveData: Data) throws; public let pleditBMP, titlebarBMP, npMenuBMP, npStatusBMP: Data?; public let pleditIni, notepadIni: SkinIni?; public func theme(fallback: Theme) -> Theme }`.
- Lookup rule: for each wanted name (`pledit.bmp`, `pledit.txt`, `titlebar.bmp`, `notepad.txt`, `npmenu.bmp`, `npstatus.bmp`) match case-insensitively on the last path component of every entry; the shallowest match wins, ties go to the first. Text files decode as UTF-8, else Latin-1. A package with none of the six names throws `.notASkin`; a recognised bitmap larger than 2048x2048 or with unreadable header throws `.badBitmap`; a `ZipError` is wrapped as `.zip`.

- [ ] **Step 1: Write failing tests.** `BMPInfoTests` (in `SkinPackageTests.swift`): 40-byte header 280x186, negative height (top-down) gives 186, 12-byte core header, truncated data nil, wrong magic nil. `SkinLayoutTests`: every rect in `pleditRects` fits `PixelSize(280, 186)` and every `titlebarRects` rect fits `(344, 87)`; no rect has zero size. `SkinPackageTests`: `findsFilesCaseInsensitively` (`plEdit.txt`), `findsFilesInsideATopFolder`, `shallowestMatchWins`, `colourOnlySkinIsValid` (only `pledit.txt`), `notepadTxtAloneIsValid`, `zipWithoutAnySkinFilesIsNotASkin`, `oversizedBitmapIsBad` (3000x10), `zipErrorIsWrapped`, `themeUsesPaletteRules`. `RealSkinTests` (`.enabled(if:)` the MacAmp skins folder exists): every `.wsz` there opens, has `pleditBMP` with width 280 and height >= 186, and `pleditIni?.color("NormalBG")` is non-nil for the three known files.
- [ ] **Step 2: Run** `swift test --filter "BMPInfo|SkinLayout|SkinPackage|RealSkin"`. Expected: FAIL (types missing).
- [ ] **Step 3: Implement** the three files.
- [ ] **Step 4: Run** `swift test`. Expected: all pass; `RealSkinTests` runs on this machine.
- [ ] **Step 5: Commit**
```bash
git add Sources Tests
git commit -m "Add skin package loader, sprite layout table and BMP header reader"
```

### Task 4: SkinArt and sprite drawing (app)

**Files:**
- Create: `Sources/Notepad4Mac/SkinArt.swift`
- Modify: `Sources/Notepad4Mac/ThemedView.swift` (add `Crisp.sprite`, `Crisp.tile`)

**Interfaces:**
- Consumes: `SkinPackage`, `SkinLayout`, `SpriteRect.fits(in:)`, `BMPInfo`.
- Produces:
  - `struct Sprite { let image: CGImage; var size: NSSize }`
  - `struct TitleRow { var left, tile, right: Sprite }`
  - `final class SkinArt { let titleActive, titleInactive: TitleRow?; let leftTile, rightTile: Sprite?; let scrollHandle, scrollHandlePressed: Sprite?; let minimize, minimizePressed, maximize, maximizePressed, close, closePressed: Sprite?; let menuTile, statusTile: Sprite?; init(package: SkinPackage) }`. Every property is `nil` when its source bitmap is missing, undecodable, or smaller than the rectangle (`fits` fails); a `TitleRow` is nil unless all three pieces exist. `maximize` slices the shade-button rectangles.
  - `extension Crisp { static func sprite(_ s: Sprite, at origin: NSPoint); static func tile(_ s: Sprite, in rect: NSRect, axis: Axis) }` where `enum Axis { case horizontal, vertical }`; both draw with interpolation `.none`, whole-point origins, respect flipped views, and clip tiling to `rect`.
- Decode with `CGImageSourceCreateWithData` and crop with `CGImage.cropping(to:)`; a nil image means that piece is absent (never throw).

- [ ] **Step 1: Implement** `SkinArt` and the two `Crisp` helpers.
- [ ] **Step 2: Build.** Run `swift build`. Expected: succeeds. (No unit test: the app target is AppKit-only; correctness is shown in Tasks 6-7 by snapshot.)
- [ ] **Step 3: Probe with the real skins.** Add a temporary `NOTEPAD_SKINPROBE=<wsz>` branch in `DebugHooks` that prints which `SkinArt` properties are non-nil, run it for the three real skins, then delete the branch. Expected: for all three, `titleActive`, `titleInactive`, `leftTile`, `rightTile`, `scrollHandle`, `minimize`, `maximize`, `close` are non-nil.
- [ ] **Step 4: Commit**
```bash
git add Sources
git commit -m "Decode skin sprites and draw them without smoothing"
```

### Task 5: SkinStore and Theme integration (app)

**Files:**
- Create: `Sources/Notepad4Mac/SkinStore.swift`
- Modify: `Sources/Notepad4Mac/AppearanceManager.swift`, `Sources/Notepad4Mac/AppDelegate.swift`, `Sources/Notepad4Mac/DebugHooks.swift`

**Interfaces:**
- Consumes: `SkinPackage`, `SkinArt`, `Theme.resolve`.
- Produces:
  - `final class SkinStore { static let shared; static var folderURL: URL; var persists = true; var installedNames: [String]` (file names without `.wsz`, case-insensitive sort); `var selectedName: String?`; `var art: SkinArt?`; `var isActive: Bool`; `func select(name: String) throws`; `func selectFile(at url: URL) throws` (debug, does not persist); `func deselect()`; `func install(from url: URL) throws -> String` (validates with `SkinPackage` first, copies to the folder only on success, returns the name, replaces a same-named file); `func seedBundledSkins()` (copies `Resources/Skins/*.wsz` from the bundle once, guarded by defaults key `skinsSeeded`) }`.
  - `AppearanceManager.theme` returns the active skin's `package.theme(fallback: systemResolved)`; computed once and cached; `SkinStore` calls a new `AppearanceManager.shared.themeInputsChanged()` (drops the cache, posts `.themeDidChange`) after every select/deselect.
  - `DebugHooks`: `NOTEPAD_SKIN=<absolute .wsz>` selects that file for this run (not persisted).
- Launch behaviour: at `applicationDidFinishLaunching`, if a persisted `selectedName` exists load it; any failure (missing file, corrupt) clears the selection silently and continues with Default. Nothing is read when no skin is selected.

- [ ] **Step 1: Implement** `SkinStore`, the `AppearanceManager` change, launch restore, seeding call (a no-op until Task 10 adds bundled skins), and the debug hook.
- [ ] **Step 2: Verify colour skinning end to end.** `Scripts/build-app.sh`, then
```bash
NOTEPAD_SKIN="$HOME/Library/Application Support/MacAmp/Skins/spider5.wsz" NOTEPAD_SNAPSHOT=/private/tmp/claude-501/s/034485086538/scratchpad/skin-colours.png build/Notepad4Mac.app/Contents/MacOS/Notepad4Mac
```
Expected: the PNG shows a navy (`#000080`) page with white text, menu strip and status colours derived from it; frame art is still the default (that is Tasks 6-7).
- [ ] **Step 3: Verify the Review Focus fallback.** Set defaults key `skin` to a missing name, launch with `NOTEPAD_EXIT_AFTER_SHOW=1`. Expected: exits 0, window showed with default look. Reset the key afterwards.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit**
```bash
git add Sources
git commit -m "Add SkinStore and route the skin palette through AppearanceManager"
```

### Task 6: Skinned title bar and caption buttons (app)

**Files:**
- Modify: `Sources/Notepad4Mac/TitleBarView.swift`, `Sources/Notepad4Mac/CaptionButton.swift`, `Sources/Notepad4Mac/NotepadWindowController.swift`

**Interfaces:**
- Consumes: `SkinStore.shared.art` (`titleActive`, `titleInactive`, `minimize*`, `maximize*`, `close*`).
- Produces: `TitleBarView.height` becomes an instance value: 32 normally, 20 when `art?.titleActive != nil`; the controller re-applies it (constraint constant) on `.themeDidChange`.

Behaviour: when the skin has a title row, the bar is drawn as `left` sprite at x 0, `tile` repeated, `right` sprite flush right (inactive row when the window is not key; redraw on key changes). The Notepad icon is not drawn. The title (`*name - Notepad4Mac`, system font 11) sits on a solid plate of `theme.titleBar` with 4 pt padding, left-aligned 29 pt in, so it stays readable over busy art. Caption buttons use the skin's 9x9 sprites (pressed while held, normal on hover), right-aligned 4 pt from the edge with 3 pt gaps, vertically centred, no hover fill. A skin without a title row keeps the default bar; a skin with a title row but missing button sprites draws default glyphs for those buttons only. Clicking, dragging and double-click zoom are unchanged.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Verify with three real skins.** Build, then snapshot each of spider5, Zelda_Amp_3, pokemonwithpicachu with `NOTEPAD_SKIN` and read the PNGs. Expected: 20 pt title bar built from the skin's art with readable title text on a plate, three 9x9 sprite buttons at the right; if the baked glyph in the top-right corner art clashes with the buttons, ledger a ruling and draw the tile instead of the corner under the buttons.
- [ ] **Step 3: Verify the default look is untouched.** Snapshot with no `NOTEPAD_SKIN` in light and dark. Expected: identical to the previous build (32 pt bar, icon, 46x32 caption buttons).
- [ ] **Step 4: Run** `swift test`. Expected: pass.
- [ ] **Step 5: Commit**
```bash
git add Sources
git commit -m "Draw title bar and caption buttons from skin artwork"
```

### Task 7: Skinned edges, scrollbar and metrics (app)

**Files:**
- Modify: `Sources/Notepad4Mac/NotepadWindowController.swift`, `Sources/Notepad4Mac/FlatScroller.swift`, `Sources/Notepad4Mac/EditorViewController.swift`

**Interfaces:**
- Consumes: `SkinStore.shared.art` (`leftTile`, `rightTile`, `scrollHandle`, `scrollHandlePressed`).
- Produces: `FlatScroller.thickness` becomes `static var thickness: CGFloat { 20 if skinned vertical right tile exists else 17 }` and the scroll view re-tiles on `.themeDidChange`; a small `SkinEdgeView` (ThemedView) drawing a vertical tiled sprite.

Behaviour: with a left tile, a 12 pt `SkinEdgeView` sits left of the editor and status bar area (content leading inset 12). The vertical scroller, when the skin has a right tile, is 20 pt wide, its track is the right tile tiled vertically, the thumb is the 8x18 handle sprite (pressed variant while dragging), centred horizontally and moved along the track; the handle keeps its size (no stretching) and the thumb hit area is the sprite's rectangle grown by 2 pt. Skinned scrollers draw no arrows (both axes); the horizontal scroller keeps the flat style using skin colours. Page and line scrolling by track and drag behave exactly as before. Without the relevant tiles the existing 17 pt flat scroller and no edge are used.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Verify visually** with the three real skins on a long file (`NOTEPAD_LOAD=…/big.txt`): left edge art 12 pt, right edge art with handle sprite at the top; then scroll with `NOTEPAD_ACTION`-free manual drag in the app via computer-use if available. Expected: handle moves, text scrolls, no arrows, no stretched sprite.
- [ ] **Step 3: Verify the default look** snapshot unchanged (17 pt scroller with arrows).
- [ ] **Step 4: Run** `swift test`. Expected: pass.
- [ ] **Step 5: Commit**
```bash
git add Sources
git commit -m "Draw window edges and scrollbar handle from skin artwork"
```

### Task 8: View > Skins menu, install, open folder (core + app)

**Files:**
- Modify: `Sources/NotepadCore/MenuModel.swift`, `Sources/Notepad4Mac/MenuStripView.swift`, `Sources/Notepad4Mac/DropdownPanel.swift`, `Sources/Notepad4Mac/ActionRouter.swift`
- Test: `Tests/NotepadCoreTests/MenuModelTests.swift`

**Interfaces:**
- Produces:
  - `AppAction` gains `skinDefault, skinInstall, skinOpenFolder`.
  - `MenuEntry` gains `case skin(name: String)`.
  - `MenuModel.menus(skinNames: [String]) -> [MenuSpec]`; `MenuModel.menus` stays as `menus(skinNames: [])`. View menu gets, after the Appearance submenu, a `Skins` submenu: `Default` (checkable), one `.skin(name:)` per installed skin, separator, `Install Skin…`, `Open Skins Folder`.
  - `MenuContext` gains `isSkinSelected: (String) -> Bool` and `selectSkin: (String) -> Void`.
- Behaviour: the strip rebuilds its spec from `SkinStore.shared.installedNames` each time a menu opens; the real main menu's Skins submenu is an `NSMenu` with delegate `menuNeedsUpdate(_:)` repopulating skin items. `Install Skin…` runs `NSOpenPanel.runModal()` (app-modal like the other dialogs) for `.wsz`, calls `SkinStore.install`, selects the result; on `SkinError` shows an `NSAlert` ("Not a usable skin" plus reason) and copies nothing. Selecting a skin that fails to load shows the same alert and keeps the current look. While a skin is active the three Appearance items are disabled and unchecked-state is unchanged.

- [ ] **Step 1: Write failing tests** in `MenuModelTests`: `viewMenuHasSkinsSubmenuWithDefaultInstallAndOpenFolder`, `skinNamesBecomeSkinEntriesInOrder` (`["A","B"]`), `everyActionStillAppearsExactlyOnce` (existing test keeps passing with the new actions), `defaultSkinItemIsCheckable`, `noDuplicateShortcuts` unchanged. Update the private `flatten` helper in the test file for the new `.skin` case (returns no `Flat`).
- [ ] **Step 2: Run** `swift test --filter MenuModelTests`. Expected: FAIL (new API missing).
- [ ] **Step 3: Implement** the core changes, then the UI changes (fix every exhaustive-switch compile error in `DropdownPanel`, `ActionRouter.makeMenu`).
- [ ] **Step 4: Run** `swift test` and `Scripts/build-app.sh`. Expected: pass; build succeeds.
- [ ] **Step 5: Verify live.** Copy spider5 into the skins folder; open View > Skins in the app (computer-use, app frontmost) and choose it; then `Install Skin…` with a plain text file renamed `.wsz`. Expected: skin applies to all windows; the bad file produces an alert and the folder gains no file; `Default` restores the old look; Appearance items are greyed while skinned.
- [ ] **Step 6: Commit**
```bash
git add Sources Tests
git commit -m "Add View > Skins menu with install and open-folder actions"
```

### Task 9: Notepad extras: menu strip and status bar tiles (app)

**Files:**
- Modify: `Sources/Notepad4Mac/MenuStripView.swift`, `Sources/Notepad4Mac/StatusBarView.swift`

**Interfaces:**
- Consumes: `SkinStore.shared.art?.menuTile`, `.statusTile`.
- Behaviour: when present, `menuTile` is tiled horizontally across the menu strip background and `statusTile` across the status bar background (tile height is ignored; sprite drawn at the bar's top-left and clipped); text, hover fills and separators draw on top as today. Absent tiles keep the solid colour.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Verify** with a temporary skin zip: take spider5, add two 8-px-wide tile BMPs as `npmenu.bmp` / `npstatus.bmp` (made with `sips` from a solid PNG), snapshot with status bar on (`NOTEPAD_STATUSBAR=1`). Expected: both bars show the tile pattern with readable text; with the extras removed, solid colours return. Delete the temp zip.
- [ ] **Step 3: Run** `swift test`. Expected: pass.
- [ ] **Step 4: Commit**
```bash
git add Sources
git commit -m "Support optional menu strip and status bar tiles in skins"
```

### Task 10: Three original skins, bundling and seeding

**Files:**
- Create: `Scripts/make-skins.swift`, `Resources/Skins/Phosphor.wsz`, `Resources/Skins/Amber.wsz`, `Resources/Skins/Blueprint.wsz` (generated, committed)
- Modify: `Scripts/build-app.sh` (run the generator if `Resources/Skins` is empty; copy `Resources/Skins` into the bundle)

**Interfaces:**
- Consumes: `SkinLayout` rectangles (the generator hard-codes the same numbers; a core test pins them in Step 1).
- Test: `Tests/NotepadCoreTests/OriginalSkinsTests.swift`

Each original skin is a `.wsz` (built with `/usr/bin/zip -9`) containing: `pledit.bmp` 280x186 and `titlebar.bmp` 344x87 (24-bit, hard-edged pixel art of our own: bevelled title row with a darker inactive variant, side tiles with a 1 px inner rule, scroll handle 8x18 with grip lines, 9x9 minimise/maximise/close glyphs with pressed variants), `pledit.txt` (`Normal`, `Current`, `NormalBG`, `SelectedBG`, `Font=Courier New`, `mbBG`, `mbFG`), `notepad.txt` (`MenuBG`, `MenuFG`, `MenuHover`, `StatusBG`, `StatusFG`, `Border`), `npmenu.bmp` 8x20, `npstatus.bmp` 8x22. Palettes: **Phosphor** green on near-black, **Amber** amber on dark brown, **Blueprint** white on blue with cyan accents. None may reuse Winamp artwork.

- [ ] **Step 1: Write failing tests** `OriginalSkinsTests` (locate `Resources/Skins` relative to `#filePath`): each `Resources/Skins/*.wsz` opens with `SkinPackage`, has all six optional files, `pleditBMP` is 280x186, `titlebarBMP` 344x87, every rect in `SkinLayout.pleditRects`/`titlebarRects` fits, and the derived theme passes the 3:1 contrast rule for page and menu pairs. Exactly three skins exist.
- [ ] **Step 2: Run** `swift test --filter OriginalSkinsTests`. Expected: FAIL (no skins yet).
- [ ] **Step 3: Implement `Scripts/make-skins.swift`**, run it (`swift Scripts/make-skins.swift`), update `build-app.sh`.
- [ ] **Step 4: Run** `swift test`. Expected: pass.
- [ ] **Step 5: Verify live.** `Scripts/build-app.sh`; with a fresh defaults domain run the app: `~/Library/Application Support/Notepad4Mac/Skins/` gets the three files once; choose each skin, snapshot light and dark. Expected: each skin looks complete and matched (title bar, edges, handle, menu strip and status tiles); deleting a seeded skin and relaunching does not bring it back. Reset any defaults changed.
- [ ] **Step 6: Commit**
```bash
git add Scripts Resources Tests
git commit -m "Add three original skins and bundle them"
```

### Task 11: Whole-feature checks and docs

**Files:**
- Modify: `docs/superpowers/specs/2026-12-16-notepad4mac-skins-design.md` (record any rulings as a short "Update" note), `docs/superpowers/specs/2026-12-16-notepad4mac-design.md` if the parent spec lists features

- [ ] **Step 1: Full suite.** `swift test`. Expected: all pass, none skipped except `RealSkinTests` when the MacAmp folder is absent.
- [ ] **Step 2: Real-skin sweep.** Select each of the three real skins and each original, light and dark system appearance, snapshot with `NOTEPAD_STATUSBAR=1` and `NOTEPAD_WRAP=0`. Expected: every skin shows readable text and menus; no skin crashes the app.
- [ ] **Step 3: Cost check.** With no skin selected, rerun the launch/memory benchmark used earlier (`scratchpad/bench`). Expected: first window within the earlier 0.29-0.51 s range and about 90 MB; bundle size under 700 KB plus the three skins.
- [ ] **Step 4: Update the spec** with an "Update" note for every ruling made during the plan.
- [ ] **Step 5: Commit**
```bash
git add docs
git commit -m "Record skin verification results"
```
