# Notepad4Mac Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A tiny native macOS plain-text editor with a faithful Windows-style frame, title-bar tabs and a Windows 11-style dark theme.

**Architecture:** A Swift package with two targets. `NotepadCore` holds all logic that can be unit-tested (text encoding, tab model, find/go-to, theme table, menu model) and imports only Foundation. `Notepad4Mac` is a plain-AppKit executable (no SwiftUI) that draws the custom frame, tabs, menus and scrollbars around Apple's `NSTextView`. A shell script assembles the `.app`.

**Tech Stack:** Swift 6.4, AppKit, Swift Testing (`import Testing`), SwiftPM, no third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-16-notepad4mac-design.md`

## Global Constraints

- Build and test machine: macOS 27, Apple Silicon, Xcode 27.2, Swift 6.4. Package deployment target `.macOS(.v14)`.
- Single binary, no third-party dependencies, no SwiftUI, no web views.
- No Microsoft assets: the app icon and glyphs are original drawings.
- Plain text only: no rich text, smart quotes/dashes, autocorrect, spell check, link detection, text substitution.
- Window: transparent hidden system title bar, traffic lights hidden, `fullSizeContentView`; default size 800 x 500, centred first run, frame remembered.
- Title bar row about 32 px: icon, text "Notepad4Mac", tab strip, then ─ ☐ ✕ on the right. Menu strip 20 px. Scrollbars about 17 px. Window title text never shows a file name (tab does); `NSWindow.title` is still set to the active file name.
- Word wrap off by default; status bar off by default and disabled while wrap is on. Zoom 10% to 500%; zoom and wrap are per window.
- Fonts: editor Menlo 13 pt, UI system font about 12 px.
- Shortcuts use Cmd. Replace is Cmd+Opt+F (Cmd+H is macOS Hide). Time/Date is F5. Close hover is red `#E81123` with white glyph in both themes.
- Dark theme values: page about `#1F1F1F`, chrome about `#2B2B2B`, hover about `#3A3A3A`.
- Open: UTF-8 (± BOM), UTF-16 with BOM, else UTF-8 then Mac OS Roman fallback. Save: UTF-8 without BOM by default, keep opened encoding and BOM, preserve LF/CRLF, new files LF.
- Performance targets: first window under 150 ms from launch, bundle a few MB, idle memory in the tens of MB.
- Out of scope for v1: printing, encodings beyond the above, languages, background images, always-on-top, dragging tabs between windows, autosave/session restore.

## Review Focus

Inputs the spec implies but no feature task would otherwise exercise, most likely first:

1. Zero-byte file: opens as an empty, clean (not dirty) tab and saves back as zero bytes unless edited. (Task 2 test, Task 10 check.)
2. File with bytes that are not valid UTF-8 (binary or old Mac text): opens instead of failing and saving unchanged text reproduces the original bytes. (Task 2 tests.)
3. A 20 MB file: opens in about 2 seconds or less and scrolls without hanging. (Task 2 timing test, Task 10 check.)
4. Save failure (read-only file or folder) and Cancel in the unsaved-changes sheet: an error is shown, the tab stays dirty and open, nothing quits or closes. (Task 10 checks.)
5. Text with emoji, empty search query, Go To past the last line: offsets stay correct (UTF-16 units), empty query finds nothing, Go To reports an error instead of moving. (Task 4 tests.)

---

## File Structure

```
Package.swift
Scripts/build-app.sh            assemble Notepad4Mac.app (Info.plist, icon, ad-hoc codesign)
Scripts/make-icon.swift         draws the original icon and writes AppIcon.icns
docs/reference/win10-notepad.png   copy of the user's reference screenshot
Sources/NotepadCore/
  TextCodec.swift               decode/encode, TextFormat, line endings
  TabStore.swift                TabItem, TabStore (tab model)
  FindEngine.swift              find, replace-all, line/column, go-to
  Theme.swift                   RGB, Theme.light/dark, AppearancePreference
  MenuModel.swift               AppAction, Shortcut, MenuSpec, MenuModel.menus
Sources/Notepad4Mac/
  main.swift, AppDelegate.swift       bootstrap, main NSMenu, open-file events, quit flow
  AppearanceManager.swift             preference, system following, theme notifications
  NotepadWindowController.swift       window, layout, per-window state, owns TabStore
  TitleBarView.swift                  icon, name, drag/zoom, hosts tabs and caption buttons
  CaptionButton.swift                 minimize / zoom / close buttons
  TabStripView.swift                  tabs drawing, hit-testing, reorder, + button, scrolling
  EditorViewController.swift          one per tab: NSScrollView + NSTextView
  FlatScroller.swift                  themed Windows-style NSScroller
  StatusBarView.swift
  MenuStripView.swift, DropdownPanel.swift   in-window menus
  ActionRouter.swift                  AppAction -> behaviour; builds main NSMenu from MenuModel
  DocumentIO.swift                    open/save/save-as, dirty prompts
  FindReplacePanel.swift, GoToPanel.swift
Tests/NotepadCoreTests/             one test file per core file
```

---

### Task 1: Scaffold, repo and a launching empty window

**Files:**
- Create: `Package.swift`, `.gitignore`, `Scripts/build-app.sh`, `Sources/NotepadCore/TextCodec.swift` (placeholder `public enum NotepadCore {}` is enough), `Sources/Notepad4Mac/main.swift`, `Tests/NotepadCoreTests/SmokeTests.swift`, `docs/reference/win10-notepad.png`

**Interfaces:**
- Produces: package targets `NotepadCore` (library, Swift 6 mode), `Notepad4Mac` (executable, depends on NotepadCore, `.swiftLanguageMode(.v5)`), `NotepadCoreTests`; `Scripts/build-app.sh` writes `build/Notepad4Mac.app`.

- [ ] **Step 1:** `git init` in the project folder; `.gitignore` ignores `.build/`, `build/`, `.DS_Store`. Copy the reference screenshot from `/private/tmp/claude-501/-Users-jurekzsl-Documents-code-legacy-notepad/09c4e0e2-9686-4308-96db-67207f512e17/images/1.png` to `docs/reference/win10-notepad.png` (if missing, skip and note it).
- [ ] **Step 2:** Write `Package.swift` (tools 6.0, `.macOS(.v14)`) with the three targets, and a smoke test `@Test func packageBuilds() { #expect(true) }`. Run `swift test` — expect PASS.
- [ ] **Step 3:** `main.swift` starts `NSApplication` with `.regular` policy and shows one plain `NSWindow` titled "Notepad4Mac".
- [ ] **Step 4:** `Scripts/build-app.sh`: `swift build -c release`, create `build/Notepad4Mac.app/Contents/{MacOS,Resources}`, copy the binary, write `Info.plist` (bundle id `com.local.Notepad4Mac`, `LSMinimumSystemVersion` 14.0, `NSPrincipalClass` NSApplication, `CFBundleDocumentTypes` for `public.plain-text` and `public.text` as Editor so "Open With" works, `NSHighResolutionCapable`), copy `Resources/AppIcon.icns` if present, then `codesign --force --sign - build/Notepad4Mac.app`.
- [ ] **Step 5:** Run `Scripts/build-app.sh && open build/Notepad4Mac.app`. Expected: a window appears; `codesign -v build/Notepad4Mac.app` exits 0.
- [ ] **Step 6:** Commit `"scaffold package, build script and empty window"`.

### Task 2: TextCodec (encodings and line endings)

**Files:**
- Create: `Sources/NotepadCore/TextCodec.swift`
- Test: `Tests/NotepadCoreTests/TextCodecTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum TextEncoding: Equatable, Sendable { case utf8, utf8BOM, utf16LE, utf16BE, macRoman }
  public enum LineEnding: Equatable, Sendable { case lf, crlf }
  public struct TextFormat: Equatable, Sendable {
      public var encoding: TextEncoding; public var lineEnding: LineEnding
      public static let newFile: TextFormat   // .utf8, .lf
  }
  public struct DecodedText: Equatable, Sendable { public var text: String; public var format: TextFormat }
  public struct EncodedText: Equatable, Sendable { public var data: Data; public var format: TextFormat }
  public enum TextCodec {
      public static func decode(_ data: Data) -> DecodedText      // text always uses "\n"
      public static func encode(_ text: String, format: TextFormat) -> EncodedText
  }
  ```

- [ ] **Step 1: Write failing tests** (Swift Testing) with these names and assertions:
  - `emptyFileIsEmptyUTF8LF`: `decode(Data()) == DecodedText(text: "", format: .newFile)`; `encode("", format: .newFile).data.isEmpty`.
  - `decodesPlainUTF8`: `"héllo"` → text `"héllo"`, encoding `.utf8`.
  - `detectsBOMs`: `EF BB BF 61` → `.utf8BOM`, "a"; `FF FE 61 00` → `.utf16LE`, "a"; `FE FF 00 61` → `.utf16BE`, "a".
  - `invalidUTF8FallsBackToMacRoman`: `[0x80, 0x41]` → encoding `.macRoman`, text `"ÄA"`.
  - `crlfIsDetectedAndNormalized`: `"a\r\nb"` → text `"a\nb"`, lineEnding `.crlf`; `"a\rb"` → text `"a\nb"`; `"a\nb"` → `.lf`.
  - `roundTripReproducesBytes`: for inputs `"a\r\nb"` (UTF-8), BOM-prefixed UTF-8, UTF-16LE with BOM, UTF-16BE with BOM, `[0x80,0x41,0x0A]` (Mac Roman): `encode(decode(d).text, format: decode(d).format).data == d`.
  - `unrepresentableMacRomanFallsBackToUTF8`: `encode("日本", format: TextFormat(encoding: .macRoman, lineEnding: .lf)).format.encoding == .utf8`.
  - `twentyMegabyteFileDecodesInUnderTwoSeconds`: 20 MB of `"line\n"` repeated, measured with `ContinuousClock`, `< .seconds(2)`.
- [ ] **Step 2:** Run `swift test --filter TextCodecTests` — expect FAIL (types undefined).
- [ ] **Step 3:** Implement `TextCodec`. Detect BOM first, else try strict UTF-8 (`String(data:encoding:)` returning nil on invalid), else `.macRoman` (never fails). Line ending is `.crlf` if the first line break in the file is `\r\n`; all `\r\n` and lone `\r` become `\n` in `text`. `encode` converts `\n` to `\r\n` for `.crlf`, writes the BOM for `.utf8BOM`/`.utf16*`, and falls back to UTF-8 (returned in `EncodedText.format`) when Mac Roman cannot represent the text.
- [ ] **Step 4:** Run the tests — expect PASS.
- [ ] **Step 5:** Commit `"add TextCodec"`.

### Task 3: TabStore (tab model)

**Files:**
- Create: `Sources/NotepadCore/TabStore.swift`
- Test: `Tests/NotepadCoreTests/TabStoreTests.swift`

**Interfaces:**
- Consumes: `TextFormat` from Task 2.
- Produces:
  ```swift
  public struct TabItem: Identifiable, Equatable, Sendable {
      public let id: UUID; public var url: URL?; public var isDirty: Bool; public var format: TextFormat
      public var title: String          // url?.lastPathComponent ?? "Untitled"
  }
  public enum OpenOutcome: Equatable { case selectedExisting(UUID), reusedEmpty(UUID), created(UUID) }
  public enum CloseOutcome: Equatable { case closed(newSelection: UUID), lastTabClosed }
  public final class TabStore {
      public private(set) var tabs: [TabItem]; public private(set) var selectedID: UUID
      public init()                                   // one Untitled tab, selected
      @discardableResult public func newTab() -> UUID // appended and selected
      public func open(url: URL, format: TextFormat) -> OpenOutcome
      public func close(_ id: UUID) -> CloseOutcome
      public func move(_ id: UUID, toIndex: Int)
      public func select(_ id: UUID)
      public func selectNext(); public func selectPrevious()   // wrap around
      public func select(number: Int)                 // 1...8 by position, 9 = last tab
      public func update(_ id: UUID, _ change: (inout TabItem) -> Void)
  }
  ```

- [ ] **Step 1: Write failing tests:** `startsWithOneUntitledSelectedTab`; `newTabIsAppendedAndSelected`; `openReusesUntouchedUntitledOnlyTab` (→ `.reusedEmpty`, still one tab, `url` set); `openDoesNotReuseDirtyOrNonOnlyTab` (→ `.created`); `openingSameURLSelectsExisting` (→ `.selectedExisting`, tab count unchanged); `closingSelectedSelectsRightNeighbourElseLeft`; `closingLastTabReturnsLastTabClosed`; `moveReorders`; `selectNextWrapsAndSelectNumberNineIsLast`; `titleIsFileNameOrUntitled`.
- [ ] **Step 2:** Run `swift test --filter TabStoreTests` — expect FAIL.
- [ ] **Step 3:** Implement `TabStore` per the signatures. Closing the last tab does not create a replacement; the window controller closes the window (Windows 11 behaviour — my call, spec was silent).
- [ ] **Step 4:** Run the tests — expect PASS.
- [ ] **Step 5:** Commit `"add TabStore"`.

### Task 4: FindEngine (find, replace all, line/column, go to)

**Files:**
- Create: `Sources/NotepadCore/FindEngine.swift`
- Test: `Tests/NotepadCoreTests/FindEngineTests.swift`

**Interfaces:**
- Produces (all offsets are UTF-16 code-unit offsets, matching `NSRange` and `NSTextView`; lines and columns are 1-based):
  ```swift
  public struct FindOptions: Equatable, Sendable {
      public var matchCase: Bool; public var wrapAround: Bool; public var backwards: Bool
      public init(matchCase: Bool = false, wrapAround: Bool = false, backwards: Bool = false)
  }
  public enum FindEngine {
      public static func find(_ query: String, in text: String, from offset: Int, options: FindOptions) -> NSRange?
      public static func replaceAll(_ query: String, with replacement: String, in text: String, matchCase: Bool) -> (text: String, count: Int)
      public static func lineColumn(in text: String, utf16Offset: Int) -> (line: Int, column: Int)
      public static func utf16Offset(ofLine line: Int, in text: String) -> Int?   // nil when line > number of lines
  }
  ```
  Forward search starts at `offset`; backwards search finds the last match that ends at or before `offset`.

- [ ] **Step 1: Write failing tests:** `emptyQueryFindsNothing` (nil); `forwardIsCaseInsensitiveByDefault` ("Abc abc", "abc", from 1 → location 4); `matchCaseRespected`; `wrapAroundFindsEarlierMatch` (with and without `wrapAround`); `backwardsFindsPrevious`; `emojiOffsetsAreUTF16` (`"😀 a"`, "a" → location 3, length 1); `replaceAllCountsAndReplaces` (`"a b a"`, "a"→"x" → `("x b x", 2)`); `replaceAllWithEmptyQueryChangesNothing`; `lineColumnAtStartMiddleEnd` (`"ab\ncd"`: offset 0 → (1,1), 4 → (2,2), 5 → (2,3)); `goToLine` (`"ab\ncd"`: line 2 → 3, line 3 → nil; `"a\n"`: line 2 → 2).
- [ ] **Step 2:** Run `swift test --filter FindEngineTests` — expect FAIL.
- [ ] **Step 3:** Implement with `NSString.range(of:options:range:)` for find (`.caseInsensitive`, `.backwards`) and `replacingOccurrences` plus a count loop for replace-all; line scanning on `\n`.
- [ ] **Step 4:** Run the tests — expect PASS.
- [ ] **Step 5:** Commit `"add FindEngine"`.

### Task 5: Theme table and AppearancePreference

**Files:**
- Create: `Sources/NotepadCore/Theme.swift`
- Test: `Tests/NotepadCoreTests/ThemeTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct RGB: Equatable, Sendable { public let r, g, b: UInt8; public init(hex: UInt32) }
  public enum AppearancePreference: String, CaseIterable, Sendable { case system, light, dark }
  public struct Theme: Equatable, Sendable {
      public let page, pageText, titleBar, inactiveTab, activeTab, menuStrip, menuText,
                 hover, border, scrollTrack, scrollThumb, scrollThumbHover, arrow,
                 captionGlyph, closeHover, closeHoverGlyph, selection: RGB
      public static let light: Theme; public static let dark: Theme
      public static func resolve(_ preference: AppearancePreference, systemIsDark: Bool) -> Theme
  }
  ```
  Light: page, menu strip and active tab `#FFFFFF`, title bar `#F3F3F3` (my call: the Win10 screenshot has a white bar, but tabs need contrast), text `#000000`, hover `#E5E5E5`. Dark: page, menu strip and active tab `#1F1F1F`, text `#FFFFFF`, title bar and inactive tabs `#2B2B2B`, hover `#3A3A3A`. In both themes the active tab, menu strip and page share one colour so the tab reads as attached to them (spec); values are tuned by eye in Task 12. `closeHover` is `#E81123` and `closeHoverGlyph` `#FFFFFF` in both.

- [ ] **Step 1: Write failing tests:** `darkMatchesSpecValues` (page `#1F1F1F`, hover `#3A3A3A`, titleBar `#2B2B2B`, inactiveTab `#2B2B2B`); `lightPageIsWhite`; `activeTabMenuStripAndPageShareOneColourInBothThemes`; `closeHoverRedInBothThemes`; `resolveFollowsSystemOnlyForSystemPreference` (all six combinations of preference × `systemIsDark`); `lightAndDarkDifferOnEveryBackgroundToken`.
- [ ] **Step 2:** Run `swift test --filter ThemeTests` — expect FAIL.
- [ ] **Step 3:** Implement `RGB(hex:)`, `Theme.light`, `Theme.dark`, `resolve`.
- [ ] **Step 4:** Run the tests — expect PASS.
- [ ] **Step 5:** Commit `"add Theme table"`.

### Task 6: MenuModel

**Files:**
- Create: `Sources/NotepadCore/MenuModel.swift`
- Test: `Tests/NotepadCoreTests/MenuModelTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum AppAction: String, CaseIterable, Sendable {
      case newTab, newWindow, open, save, saveAs, closeTab, exit,
           undo, redo, cut, copy, paste, delete, find, findNext, replace, goTo, selectAll, timeDate,
           wordWrap, font, zoomIn, zoomOut, zoomReset, statusBar,
           appearanceSystem, appearanceLight, appearanceDark, about
  }
  public struct Shortcut: Hashable, Sendable {
      public var key: String            // lowercase character, or "f5"
      public var command, option, shift, control: Bool
  }
  public enum MenuEntry: Sendable {
      case item(title: String, action: AppAction, shortcut: Shortcut?, checkable: Bool)
      case separator
      case submenu(title: String, entries: [MenuEntry])
  }
  public struct MenuSpec: Sendable { public let title: String; public let entries: [MenuEntry] }
  public enum MenuModel { public static let menus: [MenuSpec] }   // File, Edit, Format, View, Help
  ```
  Contents exactly as in the spec's Menu contents list, plus Redo (Cmd+Shift+Z) after Undo (my call: spec goals say undo and redo). Shortcuts: New Tab Cmd+T, New Window Cmd+Shift+N, Open Cmd+O, Save Cmd+S, Save As Cmd+Shift+S, Close Tab Cmd+W, Exit Cmd+Q, Find Cmd+F, Find Next Cmd+G, Replace Cmd+Opt+F, Go To Cmd+L, Time/Date F5, Zoom In Cmd+=, Zoom Out Cmd+-, Zoom Reset Cmd+0, standard Cmd+Z/X/C/V/A.

- [ ] **Step 1: Write failing tests:** `topLevelMenusAreFileEditFormatViewHelp`; `everyActionAppearsExactlyOnce`; `noDuplicateShortcuts`; `replaceIsCommandOptionF`; `timeDateIsF5WithNoModifiers`; `wordWrapStatusBarAndAppearanceItemsAreCheckable`.
- [ ] **Step 2:** Run `swift test --filter MenuModelTests` — expect FAIL.
- [ ] **Step 3:** Implement `MenuModel.menus` as static data.
- [ ] **Step 4:** Run the tests — expect PASS.
- [ ] **Step 5:** Commit `"add MenuModel"`.

### Task 7: Window frame, title bar, caption buttons and appearance manager

**Files:**
- Create: `AppearanceManager.swift`, `NotepadWindowController.swift`, `TitleBarView.swift`, `CaptionButton.swift`, `AppDelegate.swift`
- Modify: `main.swift` (use `AppDelegate`)

**Interfaces:**
- Consumes: `Theme`, `AppearancePreference` (Task 5).
- Produces:
  ```swift
  extension Notification.Name { static let themeDidChange: Notification.Name }
  final class AppearanceManager {
      static let shared: AppearanceManager
      var preference: AppearancePreference { get set }   // persisted in UserDefaults key "appearance"; setting posts .themeDidChange and sets NSApp.appearance (nil / .aqua / .darkAqua)
      var theme: Theme { get }                           // Theme.resolve(preference, systemIsDark:)
  }
  final class NotepadWindowController: NSWindowController {
      let tabs: TabStore
      var contentArea: NSView { get }                    // container below the menu strip for editors/status bar
  }
  final class TitleBarView: NSView { var tabStripHost: NSView { get } }   // empty region between app name and caption buttons
  ```
  Every custom view reads `AppearanceManager.shared.theme` in `draw(_:)` and calls `needsDisplay = true` on `.themeDidChange`. `AppearanceManager` also observes `NSApp.effectiveAppearance` (KVO) so System mode updates live.

- [ ] **Step 1:** Build `NotepadWindowController`: titled/closable/miniaturizable/resizable window with `fullSizeContentView`, transparent hidden title bar, all three standard window buttons hidden, `collectionBehavior = .fullScreenPrimary`, default 800 x 500, `setFrameAutosaveName("Main")`. Stack from top: `TitleBarView` (32 px), 20 px placeholder for the menu strip, `contentArea`.
- [ ] **Step 2:** `TitleBarView` draws background, original notepad icon (small vector drawing), "Notepad4Mac" in the system font at about 12 px; `mouseDownCanMoveWindow` is true only where nothing interactive is hit (use `hitTest`); double-click on empty space calls `window.zoom(nil)`. `CaptionButton` (kinds `.minimize`, `.zoom`, `.close`) draws thin Windows-style glyphs, tracks hover (grey, or `closeHover` red with white glyph), acts on mouse-up inside the button.
- [ ] **Step 3:** `AppDelegate` creates the first window controller at launch; `applicationShouldTerminateAfterLastWindowClosed` returns true.
- [ ] **Step 4:** Verify by running the app: no traffic lights visible; title bar matches `docs/reference/win10-notepad.png` in layout; drag moves the window, double-click zooms, buttons work with correct hovers; resize from edges works; switch macOS between light and dark and confirm the chrome recolours live.
- [ ] **Step 5:** Verify **full screen early** (spec risk): press Ctrl+Cmd+F; the title bar and caption buttons must still be clickable and nothing from the system title bar appears. If they fight, set the window's `.fullScreenNone` and note that in the final report.
- [ ] **Step 6:** Commit `"custom window frame, caption buttons, appearance manager"`.

### Task 8: Editor, flat scrollbars and status bar

**Files:**
- Create: `EditorViewController.swift`, `FlatScroller.swift`, `StatusBarView.swift`
- Modify: `NotepadWindowController.swift` (show one editor in `contentArea`, per-window `wordWrap`, `zoomPercent`, `showStatusBar`)

**Interfaces:**
- Consumes: `FindEngine.lineColumn`, `TextFormat`.
- Produces:
  ```swift
  final class EditorViewController: NSViewController {
      let tabID: UUID
      var textView: NSTextView { get }
      var onTextChange: (() -> Void)?
      var onSelectionChange: (() -> Void)?
      func load(_ text: String)                        // replaces content, clears undo history, no dirty callback
      var text: String { get }
      func apply(wordWrap: Bool, zoomPercent: Int, font: NSFont)
  }
  final class FlatScroller: NSScroller {}
  final class StatusBarView: NSView { func update(line: Int, column: Int, zoomPercent: Int, lineEnding: LineEnding, encoding: TextEncoding) }
  ```

- [ ] **Step 1:** `EditorViewController` builds a TextKit 1 `NSTextView` (`NSTextView(usingTextLayoutManager: false)`, chosen for predictable large-file speed) inside an `NSScrollView`: plain text, all substitutions/spell/grammar/link detection off, `allowsUndo = true`, Menlo 13, theme colours for page, text, caret and selection. Each tab gets its own instance, so text, undo history, scroll position and selection are per tab.
- [ ] **Step 2:** `apply(wordWrap:zoomPercent:font:)`: wrap on sets `widthTracksTextView = true` and hides the horizontal scroller; wrap off allows horizontal scrolling. Zoom (clamped 10...500) scales the font size.
- [ ] **Step 3:** `FlatScroller`: legacy-style, about 17 px, themed track/thumb/hover thumb, small arrow glyphs at both ends (clicking an arrow scrolls one line), grey corner square. The scroll view's scrollers are replaced with `FlatScroller` instances.
- [ ] **Step 4:** `StatusBarView` shows `Ln x, Col y`, zoom `%`, line ending (`Windows (CRLF)` / `Unix (LF)`), encoding (`UTF-8`, `UTF-8 with BOM`, `UTF-16 LE`, `UTF-16 BE`, `Mac OS Roman`); hidden by default, forced hidden while wrap is on.
- [ ] **Step 5:** Verify: typing works, caret and selection use theme colours, long lines scroll horizontally with wrap off and wrap with it on, scrollbars match the reference's flat look in light and dark. Run the app, paste a 20 MB text block, confirm scrolling stays responsive.
- [ ] **Step 6:** Commit `"editor view, flat scrollbars, status bar"`.

### Task 9: Tab strip wired to TabStore

**Files:**
- Create: `TabStripView.swift`
- Modify: `NotepadWindowController.swift`, `TitleBarView.swift` (host the strip in `tabStripHost`)

**Interfaces:**
- Consumes: `TabStore`, `TabItem` (Task 3), `EditorViewController` (Task 8).
- Produces:
  ```swift
  protocol TabStripDelegate: AnyObject {
      func tabStrip(_ strip: TabStripView, didSelect id: UUID)
      func tabStrip(_ strip: TabStripView, didRequestClose id: UUID)
      func tabStripDidRequestNewTab(_ strip: TabStripView)
      func tabStrip(_ strip: TabStripView, didMove id: UUID, toIndex: Int)
  }
  final class TabStripView: NSView {
      weak var delegate: TabStripDelegate?
      func reload(tabs: [TabItem], selectedID: UUID)
  }
  ```
  `NotepadWindowController` keeps `[UUID: EditorViewController]` and swaps the visible editor on selection.

- [ ] **Step 1:** Draw flat square tabs: active tab uses `activeTab`, inactive `inactiveTab`, 1 px separators; width up to 200 px shrinking to a 72 px minimum, then the strip scrolls horizontally (trackpad/wheel) and keeps the selected tab visible. A + button follows the last tab.
- [ ] **Step 2:** Per tab: title, a dirty dot that turns into ✕ on hover, ✕ on hover and on the active tab; middle-click closes; drag within the strip reorders (calls `didMove`); empty strip space still drags the window.
- [ ] **Step 3:** Wire `NotepadWindowController` as delegate: new tab creates an `EditorViewController`; select swaps editors, updates the status bar and `NSWindow.title`; `onTextChange` marks the tab dirty via `TabStore.update`; closing the last tab (`.lastTabClosed`) closes the window. Unsaved-changes confirmation is added in Task 10; for now closing a dirty tab just closes it.
- [ ] **Step 4:** Add key handling in the window (`performKeyEquivalent`): Ctrl+Tab and Ctrl+Shift+Tab, Cmd+Shift+] and Cmd+Shift+[, Cmd+1 to Cmd+9 (`TabStore.select(number:)`).
- [ ] **Step 5:** Verify by hand: open six tabs, type in two, switch and confirm each keeps its text, undo history and caret; reorder by dragging; the dirty dot appears and clears; overflow scrolling works; looks right in light and dark.
- [ ] **Step 6:** Commit `"title-bar tab strip"`.

### Task 10: Menus (in-window and main), file I/O and unsaved-changes flow

**Files:**
- Create: `MenuStripView.swift`, `DropdownPanel.swift`, `ActionRouter.swift`, `DocumentIO.swift`
- Modify: `NotepadWindowController.swift`, `AppDelegate.swift`

**Interfaces:**
- Consumes: `MenuModel`, `AppAction`, `Shortcut` (Task 6), `TextCodec` (Task 2), `TabStore` (Task 3), `AppearanceManager` (Task 7).
- Produces:
  ```swift
  final class ActionRouter {
      static let shared: ActionRouter
      func perform(_ action: AppAction, in controller: NotepadWindowController)
      func isChecked(_ action: AppAction, in controller: NotepadWindowController) -> Bool
      func isEnabled(_ action: AppAction, in controller: NotepadWindowController) -> Bool
      func buildMainMenu() -> NSMenu          // from MenuModel; key equivalents from Shortcut (F5 = NSF5FunctionKey)
  }
  final class DocumentIO {
      init(controller: NotepadWindowController)
      func open(urls: [URL])                  // new tab per file, via TabStore.open and TextCodec.decode
      func openPanel()
      @discardableResult func save(tab id: UUID) -> Bool      // false on failure or cancel
      @discardableResult func saveAs(tab id: UUID) -> Bool
      func confirmClose(tab id: UUID) -> Bool // sheet: Save / Don't Save / Cancel; true = ok to close
  }
  ```

- [ ] **Step 1:** `MenuStripView` (20 px): File Edit Format View Help, hover highlight, click opens a `DropdownPanel` (borderless non-activating `NSPanel` child window under the item, themed, 1 px border, soft shadow, rows with hover, check marks, right-aligned shortcut text, separators, one level of submenu for Appearance). While open, moving across the strip switches menus; Up/Down/Return/Escape/Left/Right work (local event monitor); a click outside or Escape dismisses it and **focus stays in the editor**.
- [ ] **Step 2:** `ActionRouter.buildMainMenu()` installs the same model as the macOS main menu so every shortcut works and the system menu bar is valid. Both UIs call `perform`. Items disable themselves with `isEnabled` (Status Bar disabled while wrap is on; Save disabled never).
- [ ] **Step 3:** Implement File actions and zoom/wrap/font/status-bar/appearance View-Format actions through `ActionRouter` (Edit and Find actions arrive in Task 11). Font uses `NSFontPanel`. Appearance items set `AppearanceManager.shared.preference` and show a check on the current one.
- [ ] **Step 4:** `DocumentIO`: open decodes with `TextCodec` and stores `format` on the tab (opening a file that is already open selects its tab); save encodes with the tab's `format` (UTF-8 for new files), shows an `NSAlert` on write failure and keeps the tab dirty; Save As uses `NSSavePanel`. Title shown by the tab and `NSWindow.title` is the file name; `NSWindow.isDocumentEdited` mirrors the dirty state.
- [ ] **Step 5:** Unsaved-changes flow: `confirmClose` on tab ✕/Cmd+W when dirty; `windowShouldClose` asks per dirty tab and cancels the whole close if any answer is Cancel; `applicationShouldTerminate` walks every window the same way. `application(_:open:)` and `application(_:openFile:)` open files in new tabs of the frontmost window. Sheets follow the app appearance (`NSApp.appearance`).
- [ ] **Step 6:** Verify by hand: every menu item opens, checks and shortcuts match the spec; open a zero-byte file (tab stays clean, saving without edits leaves 0 bytes); open a CRLF UTF-16 file and a Mac Roman file and save without edits (bytes identical: `cmp` original and saved); open a 20 MB file (about 2 seconds or less); save to a read-only file (`chmod 444`) and see the error with the tab still dirty; choose Cancel in the close sheet and confirm nothing closes or quits; "Open With" and double-click on a `.txt` work.
- [ ] **Step 7:** Commit `"menus, file I/O and unsaved-changes flow"`.

### Task 11: Edit actions, Find, Replace and Go To

**Files:**
- Create: `FindReplacePanel.swift`, `GoToPanel.swift`
- Modify: `ActionRouter.swift`

**Interfaces:**
- Consumes: `FindEngine`, `FindOptions` (Task 4), `EditorViewController`.
- Produces: `FindReplacePanel` (`NSPanel`, utility style, themed): fields Find what / Replace with, Match case, Wrap around, Up/Down direction, buttons Find Next, Replace, Replace All, Cancel; `GoToPanel` with a line-number field. Last query and options are kept for the session and used by Find Next (Cmd+G).

- [ ] **Step 1:** Route Undo, Redo, Cut, Copy, Paste, Select All to the first responder (`NSText` selectors); Delete removes the selection; Time/Date inserts `DateFormatter` output (`timeStyle .short`, `dateStyle .short`, joined by a space, user locale) at the caret.
- [ ] **Step 2:** Find Next uses `FindEngine.find` from the selection end (or start when searching up), selects and scrolls to the match; when nothing is found show an alert `Cannot find "<query>"`. Replace replaces the current selection if it matches, then finds the next; Replace All uses `FindEngine.replaceAll` as one undoable edit (through the text view's `shouldChangeText`/`replaceCharacters`) and reports the count.
- [ ] **Step 3:** Go To: parse the line number, `FindEngine.utf16Offset(ofLine:in:)`; `nil` or non-numeric shows an alert "The line number is beyond the total number of lines" and does not move the caret.
- [ ] **Step 4:** Verify by hand: text with emoji (find after the emoji selects the correct range), empty Find field does nothing, Go To past the last line alerts, Replace All then Cmd+Z restores everything in one step, status bar Ln/Col updates after Go To.
- [ ] **Step 5:** Commit `"edit actions, find, replace, go to"`.

### Task 12: Icon, packaging and final checks

**Files:**
- Create: `Scripts/make-icon.swift`, `Resources/AppIcon.icns`
- Modify: `Scripts/build-app.sh` (run icon script if the `.icns` is missing), `Sources/Notepad4Mac/main.swift` (timing hook)

- [ ] **Step 1:** `make-icon.swift` draws an original notepad (paper, spiral header, ruled lines) with Core Graphics at all `iconset` sizes and runs `iconutil -c icns`; commit the generated `Resources/AppIcon.icns`. About window shows the icon, name and version.
- [ ] **Step 2:** Timing hook: when env `NOTEPAD_EXIT_AFTER_SHOW=1` is set, quit right after the first window is shown. Measure with `time NOTEPAD_EXIT_AFTER_SHOW=1 build/Notepad4Mac.app/Contents/MacOS/Notepad4Mac` (run 5 times). Expected: each under 0.15 s of wall time after the first warm run; if not, profile launch and remove the slowest work.
- [ ] **Step 3:** Size and memory: `du -sh build/Notepad4Mac.app` is a few MB; open the app with one empty tab, `ps -o rss= -p <pid>` is under 60 MB.
- [ ] **Step 4:** Final visual pass in light and dark, with one and several tabs and with the menu open: compare to `docs/reference/win10-notepad.png`, adjust metrics and colours in `Theme.swift` and the views, keeping `ThemeTests` green. Re-run full screen and the 20 MB checks.
- [ ] **Step 5:** Run the whole suite: `swift test` — expect all PASS; run `Scripts/build-app.sh` — expect exit 0 and `codesign -v` exit 0.
- [ ] **Step 6:** Commit `"icon, packaging and final checks"`.

---

## Self-review notes

- Spec coverage: frame, title text, tabs, menus (custom and main), dropdown behaviour, appearance (system/light/dark, sheets follow), editor config, scrollbars, status bar, encoding and line endings, dirty sheets, Open With, build script, icon, tests, timing and full-screen checks each map to a task above. Printing and other non-goals are intentionally absent.
- Plan calls beyond the spec: Redo added to Edit; closing the last tab closes the window; light title bar is `#F3F3F3`; macOS keeps its own rounded window corners (a titled window cannot be made square without losing resize and snap); Swift 5 language mode for the AppKit target.
