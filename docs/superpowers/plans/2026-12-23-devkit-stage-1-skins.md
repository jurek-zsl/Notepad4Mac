# Notepad4Mac DevKit, Stage 1 (App and Skins) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A second app, Notepad4Mac DevKit, in which someone can make, inspect, edit, check, pack and install a skin without Terminal.

**Architecture:** The DevKit is the existing app target compiled with a `DEVKIT` flag. Window-free logic is a new `DevKitCore` library with tests; the
tools windows are in `Sources/Notepad4Mac/DevKit/` behind `#if DEVKIT`. The app's own colour, picture-placement and skin-reading functions are extended to
also return their reasons, so the DevKit never has a second copy of a rule.

**Tech Stack:** Swift 6, AppKit, Swift Testing, Compression, ImageIO. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-23-devkit-design.md` (this plan is its stage 1; themes and plugins get their own plans, and with them the
gutter and plugin panels in the inspector, which a skin cannot change)

## Global Constraints

- macOS 14+. `NotepadCore` and `DevKitCore` stay free of AppKit. The app target is `swiftLanguageMode(.v5)`.
- No new dependencies.
- The normal app's program grows by at most 50 KB (arm64 baseline before this work: 1,920,448 bytes) and does no new work at launch.
- The normal app does not link `DevKitCore` and contains no DevKit class.
- The DevKit writes to the everyday app's folder only in "Install in Notepad4Mac".
- A value edit changes only that value's characters. Comments, order, spacing, line endings, byte order mark and encoding stay.
- Limits come from `ZipLimits`, `SkinPackage.maxArtDimension` and `SkinPackage.maxBitmapDimension`, never from new numbers.
- Tools windows use standard macOS controls, and never the project's colours or fonts.
- `NOTEPAD_*` hooks keep working. Checks never drive `/Applications/Notepad4Mac.app` and never write to the real
  `~/Library/Application Support/Notepad4Mac`; they set `DEVKIT_EVERYDAYSUPPORT` to a scratch folder.
- Work on branch `devkit-skins` in its own worktree. The main checkout has unfinished event-horizon work that must not be committed: always
  `git add` by path.
- Keep checks quick: `swift test --filter <Suite>` within a task. At the end of a task run the full `swift test` and the two native builds side by side
  (they have separate caches): `ARCHS=native Scripts/build-app.sh & DEVKIT=1 ARCHS=native Scripts/build-app.sh & wait`.

## Review Focus

1. The page colour is changed in a skin that has no text colour. The app ignores `NormalBG` without `Normal`, so the missing partner is written too. (Task 4)
2. `notepad.txt` has CRLF line endings, a byte order mark or an `é` in Latin-1. Editing one colour leaves every other byte alone. (Tasks 4, 5)
3. The file is saved in another editor while it has unsaved edits here, or the project folder is moved or deleted. Nothing is lost and the DevKit asks. (Task 5)
4. The skin's name has `/` or `:`, or a skin of that name is already installed. It is refused with a reason, or asks before replacing. (Task 6)
5. Inspect is on and the user clicks the preview's close button, or clicks the tools window while a preview menu is open. The preview stays open, and so
   does the menu. (Task 9)

## Files

| File | Holds |
|---|---|
| `Sources/NotepadCore/SkinIni.swift`, `SkinPalette.swift`, `ArtPlacement.swift`, `SkinPackage.swift` | the app's rules, now with reasons (Tasks 2, 3) |
| `Sources/DevKitCore/SkinCatalog.swift` | every key, part and file of a skin, and how they relate |
| `Sources/DevKitCore/SkinValueEditor.swift` | changing one value in a text file |
| `Sources/DevKitCore/SkinProject.swift` | the open folder in memory: files, unsaved text, outside changes |
| `Sources/DevKitCore/SkinChecks.swift` | the problems list |
| `Sources/DevKitCore/ZipWriter.swift`, `SkinPacker.swift`, `SkinTemplates.swift` | packing, unpacking, new skins |
| `Sources/Notepad4Mac/AppPaths.swift` | where each app keeps its files |
| `Sources/Notepad4Mac/DevKit/DevKitController.swift` | the open project, live preview, menu, actions |
| `Sources/Notepad4Mac/DevKit/WelcomeWindow.swift`, `ToolsWindow.swift`, `InspectorPane.swift`, `CodePane.swift`, `ProblemsPane.swift` | the windows |
| `Sources/Notepad4Mac/DevKit/Inspect.swift` | outline, label, clicks in the preview |

---

### Task 1: A second app from the same code

**Files:** Modify `Package.swift`, `Scripts/build-app.sh`, `Scripts/make-icon.swift`, `.github/workflows/ci.yml`, `SkinStore.swift`, `NotepadWindowController.swift`, `Plugins/PluginManager.swift`, `ActionRouter.swift`, `AppDelegate.swift`, `Updater.swift`; Create `Sources/Notepad4Mac/AppPaths.swift`, `Sources/Notepad4Mac/DevKit/DevKitController.swift`, `Sources/DevKitCore/SkinCatalog.swift` (empty enum for now), `Resources/DevKitIcon.icns`, `Scripts/check-separation.sh`

**Interfaces — Produces:**
- `enum AppPaths { static let support: URL; static let everydaySupport: URL }`. `support` is `~/Library/Application Support/Notepad4Mac` or, with `DEVKIT`,
  `…/Notepad4Mac DevKit`. `everydaySupport` is always the first one, unless `DEVKIT_EVERYDAYSUPPORT` names another folder.
- `final class DevKitController: NSObject { static let shared; func start() }`
- `DEVKIT=1 Scripts/build-app.sh` makes `build/Notepad4Mac DevKit.app`

- [ ] In `Package.swift`, `let devkit = Context.environment["DEVKIT"] == "1"`. Add target `DevKitCore` (depends on `NotepadCore`) and test target `DevKitCoreTests`. Only when `devkit`: the app target depends on `DevKitCore` and gets `.define("DEVKIT")`. (Tried in a throwaway package: tools absent from the normal build, both caches stay warm.)
- [ ] `build-app.sh` with `DEVKIT=1`: `--scratch-path .build/devkit` on both `swift build` calls and in the Sparkle `find`; app `Notepad4Mac DevKit.app`; program, name and display name `Notepad4Mac DevKit`; id `com.local.Notepad4Mac.DevKit`; icon `DevKitIcon`; `SUFeedURL` ending `devkit-appcast.xml`; no `CFBundleDocumentTypes`; no `notepad4mac` launcher. Everything else is shared, not a copied script.
- [ ] `make-icon.swift --devkit` draws the same icon with an amber 7 x 7 bracket mark `{}` in the lower right of the screen area and writes `Resources/DevKitIcon.icns`. Without the option the output is unchanged (`git diff --stat Resources/AppIcon.icns` is empty).
- [ ] Replace the three `Notepad4Mac/…` support paths (skins, plugins, recovery) with `AppPaths.support`.
- [ ] `FeedChooser.feedURL` uses `devkit-appcast-<arch>.xml` with `DEVKIT`. The About panel and the Hide item take the name from `CFBundleName`. `TitleBarView.appName` stays `Notepad4Mac`, because the preview must look like the app.
- [ ] `AppDelegate` with `DEVKIT`: no skin seeding, no saved skin, no session restore, no global hotkey; calls `DevKitController.shared.start()`, which for now does nothing.
- [ ] `check-separation.sh <normal.app> <devkit.app>`: fails if `strings` finds `DevKitController` in the normal program, and also if it does **not** find it in the DevKit (so the check cannot pass by accident). Prints both program sizes.
- [ ] CI: build both apps, run the script, report both sizes.
- [ ] Verify: both builds run side by side. Start the DevKit with `NOTEPAD_SNAPSHOT=<scratch>/a.png`; it quits by itself, `~/Library/Application Support/Notepad4Mac DevKit` is the only folder it created, and a listing with dates of the everyday folder is the same before and after.
- [ ] `swift test` passes. Commit `DevKit: a second app from the same code`.

### Task 2: Colours that explain themselves

**Files:** Modify `Sources/NotepadCore/SkinIni.swift`, `SkinPalette.swift`, `Theme.swift`; Test `Tests/NotepadCoreTests/SkinExplainTests.swift`

**Interfaces — Produces:**
- `SkinIni.Entry { key: String; value: String; keyRange: Range<Int>; valueRange: Range<Int> }` and `static func entries(in text: String) -> [Entry]`. Ranges are UTF-16 offsets in the text as given; an empty value has an empty range after `=`. `SkinIni.init(text:)` is built on it.
- `enum ThemeColor: String, CaseIterable` with the 20 names of `PluginTheme.themeColorKeys`, which becomes `ThemeColor.allCases.map(\.rawValue)`; `Theme.subscript(ThemeColor) -> RGB`
- `enum SkinTextFile: String, CaseIterable { case pledit = "pledit.txt", notepad = "notepad.txt" }`; `struct SkinKeyRef: Hashable { file: SkinTextFile; name: String }`
- `enum ColorOrigin: Equatable { case key(SkinKeyRef), derived(from: [ThemeColor]), base }`
- `enum SkinColorNote: Equatable { case tooFaint(text: ThemeColor, background: ThemeColor, keys: [SkinKeyRef]); case needsPartner(SkinKeyRef, missing: SkinKeyRef) }`
- `struct ExplainedTheme { theme: Theme; origins: [ThemeColor: ColorOrigin]; notes: [SkinColorNote]; func colors(from: SkinKeyRef) -> [ThemeColor] }` (also those derived from it)
- `SkinPalette.explain(pledit:notepad:fallback:) -> ExplainedTheme`; `SkinPalette.theme(…)` returns `explain(…).theme`

- [ ] Tests first, then see them fail:

```swift
@Test func entriesPointAtTheValue() {
    let text = "\u{FEFF}[Notepad]\r\n; note\r\n  MenuBG = #0B140B  \r\nName=\r\n"
    let e = SkinIni.entries(in: text)
    #expect(e.map(\.key) == ["MenuBG", "Name"])
    #expect((text as NSString).substring(with: NSRange(e[0].valueRange)) == "#0B140B")
    #expect(e[1].valueRange.isEmpty)
}
@Test func saysWhereEachColourCameFrom() {
    let x = explain(pledit: "Normal=#FFFFFF\nNormalBG=#000000\nSelectedBG=#004080", notepad: "MenuBG=#202020\nMenuFG=#FFFFFF")
    #expect(x.origins[.menuStrip] == .key(.init(file: .notepad, name: "MenuBG")))
    #expect(x.origins[.titleBar] == .key(.init(file: .notepad, name: "MenuBG")))
    #expect(x.origins[.hover] == .key(.init(file: .pledit, name: "SelectedBG")))
    #expect(x.origins[.scrollThumb] == .derived(from: [.page, .pageText]))
    #expect(x.origins[.closeHover] == .base)
    #expect(x.colors(from: .init(file: .notepad, name: "MenuBG")).contains(.statusBar))
}
@Test func saysWhyAColourWasReplaced() {
    let faint = explain(pledit: "Normal=#111111\nNormalBG=#000000")
    #expect(faint.theme.page == Theme.light.page)
    #expect(faint.notes == [.tooFaint(text: .pageText, background: .page, keys: [normal, normalBG])])
    #expect(explain(pledit: "NormalBG=#000000").notes == [.needsPartner(normalBG, missing: normal)])
}
@Test func everyColourHasAnOrigin()        // origins.count == ThemeColor.allCases.count for all six bundled skins and an empty one
@Test func explainingNeverChangesTheTheme() // 500 seeded random ini pairs (valid, garbled and missing values): equals a copy of today's theme() kept in the test
```

- [ ] Implement. `swift test --filter Skin` passes, including the untouched `SkinIniTests` and `SkinPaletteTests`.
- [ ] Commit `Skins: colours say where they come from`.

### Task 3: Pictures that explain themselves, and skins from memory

**Files:** Modify `Sources/NotepadCore/ArtPlacement.swift`, `SkinPackage.swift`, `Sources/Notepad4Mac/ArtTextView.swift`; Test `ArtPlacementTests.swift`, `SkinPackageTests.swift`

**Interfaces — Produces:**
- `struct ArtPicture { width: Int; height: Int; placement: ArtPlacement }`
- `enum ArtResult: Equatable { case shown(CGRect), tooSmall, overlaps(ArtCorner) }`
- `enum ArtLayout { static let order: [ArtCorner]; static func place(_: [ArtCorner: ArtPicture], visible: CGRect, document: CGRect) -> [ArtCorner: ArtResult] }`
- `SkinPackage.init(files: [String: Data], format: SkinFormat = .npsz) throws`; `static let knownFileNames: Set<String>` (lowercase: the 11 names in `docs/making-skins.md`, the `.bmp` form of each picture, `main.bmp`, `eqmain.bmp`)
- `struct SkinFileIndex { init(names: [String]); subscript(lowercasedName: String) -> String? }`, the "last path part, shallowest wins" rule, used by the zip loader and later by unpacking

- [ ] Tests: `overlapNamesTheOther` (two 100 x 100 pictures at `center-right`: the first in `order` is `.shown`, the second `.overlaps(first)`); `smallAreaSaysTooSmall` (100 x 100 in 110 x 300 gives `.tooSmall`, in 116 x 116 `.shown`); `scrollingPicturesUseTheDocument`; `aSkinFromFilesEqualsTheZip` (for all six bundled skins: same names, art, placements, fonts and theme); `filesMatchWithoutCase` (`Notepad.TXT`).
- [ ] Implement. The zip loader keeps reading only the files it wants. `ArtTextView.drawArt` draws from `ArtLayout.place` and `drawOrder` is gone from it.
- [ ] Verify the look did not change: `NOTEPAD_SKIN=<each bundled skin> NOTEPAD_SNAPSHOT` from a build before and after this task gives identical PNG files.
- [ ] Commit `Skins: picture layout and reading from memory in the core`.

### Task 4: The catalogue and editing one value

**Files:** `Sources/DevKitCore/SkinCatalog.swift`, `SkinValueEditor.swift`; Test `Tests/DevKitCoreTests/SkinCatalogTests.swift`, `SkinValueEditorTests.swift`

**Interfaces — Consumes:** Task 2, `ArtCorner`. **Produces:**
- `struct SkinKey { ref: SkinKeyRef; kind: Kind; summary: String }`, `Kind { case color, number(ClosedRange<Int>), choice([String]), font, text }`
- `enum PartID: Hashable { case titleBar, titleText, minimizeButton, zoomButton, closeButton, menuStrip, menuItem, dropdown, tabStrip, leftEdge, textArea, selection, caret, art(ArtCorner), scrollTrack, scrollThumb, scrollArrows, statusBar, statusItem }`
- `struct PartInfo { id: PartID; name: String; colors: [(label: String, color: ThemeColor)]; settings: [SkinKeyRef]; pictures: [String]; note: String? }`
- `enum SkinCatalog { static let keys: [SkinKey]; static let ignoredKeys: Set<SkinKeyRef>; static func key(_: SkinKeyRef) -> SkinKey?; static let parts: [PartInfo]; static func part(_: PartID) -> PartInfo; static let details: [SkinKeyRef]; static func ownKeys(for: ThemeColor) -> [SkinKeyRef] }`
- `struct TextEdit: Equatable { range: Range<Int>; replacement: String }`
- `enum SkinValueEditor { static func set(_ name: String, to value: String, in text: String) -> TextEdit; static func edits(setting: ThemeColor, to: RGB, texts: [SkinTextFile: String], explained: ExplainedTheme) -> [SkinTextFile: [TextEdit]] }`

Fixed values:
- 39 keys in `notepad.txt` (the 14 single ones and 5 for each of 5 pictures), 6 in `pledit.txt` (`Normal`, `NormalBG`, `Current`, `SelectedBG`, `mbBG`, `mbFG`). Ranges come from `SkinFonts`, `ArtPlacement` and 0...100 for `ArtStrength`. `pledit.txt`'s `Font` is Winamp's and is in `ignoredKeys`.
- `ownKeys`, first is where a missing one is added: page → pledit NormalBG; pageText → pledit Normal; titleBar, inactiveTab, activeTab, menuStrip → notepad MenuBG, pledit mbBG; menuText, captionGlyph → notepad MenuFG, pledit mbFG; hover → notepad MenuHover; border → notepad Border; statusBar → notepad StatusBG; statusText → notepad StatusFG; selection → pledit SelectedBG; caret → pledit Current; the other six → none.
- `details`: Name, Author, ArtStrength, Font, FontSize, EditorFont, EditorFontSize, FontSmooth.

- [ ] Tests:

```swift
@Test func changesOnlyTheValue() {
    let text = "\u{FEFF}[Notepad]\r\n; my menu\r\nMenuBG = #0B140B   \r\nName=Caf\u{E9}\r\n"
    #expect(apply(SkinValueEditor.set("menubg", to: "#112233", in: text), to: text) == text.replacingOccurrences(of: "#0B140B", with: "#112233"))
}
@Test func theFirstOfARepeatedKeyIsChanged()   // "A=1\nA=2" → "A=9\nA=2"
@Test func aMissingKeyIsAddedAtTheEnd() {
    #expect(applied("Border", "#010203", "Name=X") == "Name=X\nBorder=#010203\n")
    #expect(applied("Border", "#010203", "Name=X\r\n") == "Name=X\r\nBorder=#010203\r\n")
    #expect(applied("Border", "#010203", "") == "Border=#010203\n")
}
@Test func aSharedColourIsNotChangedByAccident()  // hover comes from SelectedBG: setting hover adds MenuHover, SelectedBG stays
@Test func thePageColourBringsItsPartner()        // no Normal: NormalBG and Normal are both written, Normal with today's pageText
@Test func settingAColourReallyShows()            // for each colour with ownKeys and each bundled skin: apply a readable colour, explain again, the theme has it
@Test func everyDocumentedKeyIsInTheCatalogue()   // every `Key` in the tables and samples of docs/making-skins.md is in keys or ignoredKeys
@Test func everyKeyIsReachable()                  // every key is in some part's settings, some colour's ownKeys, or details
@Test func colourValuesAreWrittenAsUppercaseHex() // RGB(1, 171, 255) → "#01ABFF"
```

- [ ] Implement; `swift test --filter DevKitCoreTests`. Commit `DevKit: skin catalogue and value editing`.

### Task 5: The open project

**Files:** `Sources/DevKitCore/SkinProject.swift`; Test `SkinProjectTests.swift`

**Interfaces — Produces:**
- `struct ProjectText: Equatable { string: String; encoding: Encoding; init(data: Data); var data: Data }`, `Encoding { utf8, latin1 }`. Decoding is the app's rule: UTF-8, otherwise Latin-1. The string keeps its byte order mark and line endings.
- `final class SkinProject { init(folder: URL) throws; let folder: URL; var name: String; private(set) var files: [String: Data]; private(set) var oversized: [String: Int]; private(set) var skipped: [String]; private(set) var unsaved: Set<String>; func text(of: String) -> ProjectText?; func setText(_: String, of: String); func save(_: String) throws; func saveAll() throws; func refresh() -> [ExternalChange]; func resolve(_: String, keepMine: Bool); func fileName(for: SkinTextFile) -> String }`
- `enum ExternalChange: Equatable { case reloaded(String), removed(String), conflict(String), folderMissing }`

Rules: only regular files directly in the folder are read. Links and folders go to `skipped`. A file over `ZipLimits().maxEntryBytes` is not read and goes to `oversized`. `files` is always what the preview shows, unsaved text included. `refresh` is called every 0.6 s, uses `FileChangeWatcher` per file and compares contents, so the project's own saves are not reported. Text that Latin-1 cannot hold is saved as UTF-8. Saving is atomic.

- [ ] Tests, each in its own temporary folder: `bytesSurviveARoundTrip` (BOM + CRLF, Latin-1 `é`, no final line break); `unsavedTextIsInFiles`; `anOutsideSaveIsReloaded`; `anOutsideSaveNeverReplacesUnsavedText` (gives `.conflict`; `keepMine: true` keeps the text unsaved, `false` takes the disk's); `ownSavesAreNotOutsideChanges`; `aNewPictureAppears`; `aDeletedFileIsRemovedUnlessUnsaved`; `aMissingFolderKeepsEverythingInMemory` (gives `.folderMissing` once, `files` unchanged); `linksAreSkipped`; `writingAMissingFileCreatesIt`; `latin1TextWithAnEmojiIsSavedAsUTF8`; `keepsTheNameOnDisk` (`Notepad.TXT` is what `fileName(for: .notepad)` returns).
- [ ] Implement, test, commit `DevKit: project folder`.

### Task 6: Problems, packing, templates

**Files:** `Sources/DevKitCore/SkinChecks.swift`, `ZipWriter.swift`, `SkinPacker.swift`, `SkinTemplates.swift`; Test `SkinChecksTests.swift`, `ZipWriterTests.swift`, `SkinPackerTests.swift`

**Interfaces — Consumes:** Tasks 2 to 5. **Produces:**
- `struct Problem: Equatable { code: ProblemCode; severity: Severity; file: String?; line: Int?; range: Range<Int>?; message: String }`. Lines come from `LineIndex`, so they match the code editor.
- `struct SkinCheckContext { base: Theme; art: [ArtCorner: ArtResult]; isFontInstalled: (String) -> Bool }`
- `SkinChecks.check(files:oversized:skipped:context:) -> [Problem]`, errors first, then by file and line
- `ZipWriter.archive(_ files: [(name: String, data: Data)]) throws -> Data`
- `struct PackedSkin { data: Data; included: [String]; leftOut: [String] }`; `enum PackError: Error, Equatable { case problems([Problem]), badName(String), unreadable }`
- `SkinPacker.pack(files:oversized:skipped:) throws -> PackedSkin`; `SkinPacker.unpack(_: Data) throws -> [String: Data]`; `SkinPacker.fileName(for: String) throws -> String`
- `SkinInstaller.install(_: PackedSkin, name: String, into folder: URL, replace: Bool) throws -> URL` (throws `CocoaError(.fileWriteFileExists)`)
- `SkinTemplates.blank(name:author:) -> [String: Data]`; `SkinTemplates.create(_ files: [String: Data], in folder: URL) throws` (refuses a folder that has anything in it)

| Code | Severity | Message (values filled in) |
|---|---|---|
| `noSkinFiles` | error | The folder has no files a skin uses. Add notepad.txt to start. |
| `unreadablePicture` | error | art-center.png is not a readable PNG or BMP picture. |
| `pictureTooLarge` | error | art-center.png is 600 x 512. The limit is 512 x 512. |
| `fileTooLarge`, `totalTooLarge`, `tooManyFiles` | error | …is 9 MB. The limit is 8 MB per file. / The files are 40 MB together. The limit is 32 MB. / There are 300 files. The limit is 256. |
| `badColor` | warning | “#58FF5” is not a colour, so MenuFG is ignored. Use #RRGGBB. |
| `badNumber`, `outOfRange` | warning | FontSize must be a whole number. / FontSize is 40, so 16 is used. It can be 9 to 16. |
| `badChoice` | warning | “centre” is ignored. ArtCenter.Anchor can be top-left, top-center, … |
| `unknownKey`, `repeatedKey` | warning | Notepad4Mac does not know “MenuColor”. / MenuBG is already set on line 6. Only the first one counts. |
| `fontNotInstalled` | warning | “Silkscreen” is not installed on this Mac, so the normal font is used. |
| `tooFaint` | warning | MenuFG is too faint on MenuBG, so both are replaced by the page colours. |
| `hardToRead` | warning | StatusFG is hard to read on StatusBG. The app shows it anyway. |
| `needsPartner` | warning | NormalBG is ignored until Normal is set too. |
| `bitmapTooSmall` | warning | titlebar.bmp is 200 x 87, too small for the close button. The normal drawing is used. |
| `pictureHidden` | warning | Hidden: it overlaps art-top-right.png. / Hidden: the preview window is too small for it. |
| `unusedFile`, `notRegular` | warning | notes.md is not used by a skin and is left out of the package. / backup is a folder or link and is left out. |

`hardToRead` covers `statusText` on `statusBar`, `menuText` on `hover` and `pageText` on `selection`, under 3:1, which the app does not correct.

- [ ] Checks tests: `everyProblemHasASample` (a table with one smallest folder per code; the switch over `ProblemCode.allCases` has no default); `bundledSkinsHaveNoErrors` and `theBlankSkinHasNoProblems`; `linesMatchTheEditor` (CRLF file, problem on line 3); `commentsAreNotKeys`; `winampsOwnFontKeyIsFine`.
- [ ] Implement the checks. Pictures are decoded with ImageIO only after `ImageInfo` has accepted their size.
- [ ] Zip tests: `crcOfTheStandardSample` (`"123456789"` → `0xCBF43926`); `readsBackWithZipArchive` (empty, 1 byte, random and repetitive 1 MB files); `systemUnzipAccepts` (`/usr/bin/unzip -t` exits 0); `sameInputSameBytes` (fixed date 1980-01-01).
- [ ] Implement `ZipWriter`: raw deflate from Compression, stored when that is not smaller.
- [ ] Packer tests: `packThenLoadGivesTheSameSkin` (six bundled skins); `errorsStopPackingWarningsDoNot`; `leftOutFilesAreListed`; `unpackKeepsOnlyKnownNames` (an archive with `../notepad.txt`, `sub/pledit.txt` and `evil.sh` gives `notepad.txt` and `pledit.txt`, as plain names); `aDamagedArchiveIsRefused`; `badNamesAreRefused` (empty, `a/b`, `a:b`, `.hidden`); `installAsksBeforeReplacing` (the old file is untouched after the throw); `createRefusesAFullFolder`.
- [ ] Implement. `pack` reads its own result with `SkinPackage(archiveData:)` before returning. The blank skin is dark blue-grey, fully commented, and sets every colour a skin can set:

```
notepad.txt: Name, Author, ArtStrength=60, MenuBG=#1C2330, MenuFG=#E6EAF2, MenuHover=#2E3A50, StatusBG=#1C2330, StatusFG=#E6EAF2, Border=#3B4860
pledit.txt:  Normal=#E6EAF2, NormalBG=#141A24, Current=#FFFFFF, SelectedBG=#35507A
```

- [ ] Commit `DevKit: problems, packing and templates`.

### Task 7: Projects and live preview

**Files:** `DevKit/DevKitController.swift`, `DevKit/WelcomeWindow.swift`; Modify `SkinStore.swift`, `ActionRouter.swift`, `AppDelegate.swift`, `DocumentIO.swift`, `NotepadWindowController.swift`, `DebugHooks.swift`

**Interfaces — Consumes:** Tasks 3, 5, 6. **Produces:**
- `SkinStore.showProject(_ package: SkinPackage)` and `endProject()` (`#if DEVKIT`; no name, nothing saved)
- `DevKitController`: `var project: SkinProject?`, `var problems: [Problem]`, `func open(_ url: URL)`, `func newSkin()`, `func projectChanged()`, `func pack()`, `func install()`, `func handles(_ action: AppAction) -> Bool`, `static let didChange: Notification.Name`

- [ ] Welcome window: New Skin…, Open…, and up to 8 recent projects (missing ones are dropped). New Theme and New Plugin are not shown.
- [ ] New Skin: name, author, a start choice (Blank or one of the six bundled skins, read from the app's `Skins` resources) and a place. It creates `<place>/<name>/`. A copied skin gets the new name and author through `SkinValueEditor`.
- [ ] Open takes a folder or an `.npsz`. For a package it asks for a new folder and unpacks there. A folder with no skin files opens and shows `noSkinFiles`.
- [ ] `projectChanged` waits 0.3 s after the last call, builds `SkinPackage(files:)`, shows it and recomputes the problems. If that throws, the last good skin stays. The picture results for the problems come from the preview's real text area, and are recomputed when it is resized.
- [ ] Outside changes: `refresh` every 0.6 s. A conflict asks `<file> was changed by another program.` with **Keep My Version** and **Use the Other Version**. A missing folder shows `The project folder was moved or deleted. Your work is still open here.` with **Save As…** and **Close Project**.
- [ ] The preview opens with ten lines of sample text and never asks to save its untitled text or writes a recovery copy of it. While a project is open, Skins > Default, Install Skin… and Open Skins Folder are disabled; Show Skin Art works.
- [ ] A DevKit menu before Help: New Skin…, Open…, Show Tools, Show Preview, Inspect (⌥⌘I), Reload (⌥⌘R), Pack… (⌥⌘P), Install in Notepad4Mac….
- [ ] Closing or quitting with unsaved project files asks Save, Don't Save or Cancel. Unsaved project text is written every 2 s to a `RecoveryStore` in `AppPaths.support/ProjectRecovery`; at the next start the DevKit offers to reopen that project with the text.
- [ ] Hooks: `DEVKIT_OPEN=/folder` opens a project without the welcome window; `NOTEPAD_SNAPSHOT` works with it.
- [ ] Verify with a copy of Phosphor: a snapshot equals the normal app's with `NOTEPAD_SKIN` and the same `NOTEPAD_LOAD` text; changing `MenuBG` on disk shows within 2 s; writing half a PNG keeps the old look and lists `unreadablePicture`; `kill -9` with unsaved text, then a new start, offers it back.
- [ ] Commit `DevKit: projects and live preview`.

### Task 8: Tools window, problems, pack and install

**Files:** `DevKit/ToolsWindow.swift`, `DevKit/ProblemsPane.swift`; Modify `DevKitController.swift`, `DebugHooks.swift`

**Interfaces — Consumes:** Task 7. **Produces:** `ToolsWindowController { static let shared; func show(); func select(part: PartID?); func reveal(file: String, range: Range<Int>?) }`

- [ ] Layout as in the spec: toolbar (Inspect, Reload, Light/Dark, Install, Pack…), files on the left with a dot for unsaved ones, Inspector and Code tabs, Problems below. Default size 760 x 560; the position is remembered. The Style menu is shown disabled with the tool tip `A skin always uses the Windows-style frame.`
- [ ] The window sets its own `appearance` from the system setting and follows changes to it, so Light/Dark for the preview does not touch it.
- [ ] Selecting a text file opens the Code tab. Selecting a picture shows it at whole-number zoom on a checkerboard with its size and limit. A double-click opens it in the default program.
- [ ] Problems: icon, `file:line` and message; the tab says `Problems (2)`; clicking calls `reveal`. With none: `No problems found.`
- [ ] Pack… is disabled while there are errors, with the tool tip `Fix the errors first.` It saves unsaved files after asking, proposes `<name>.npsz` beside the folder, then says what was left out and offers Show in Finder.
- [ ] Install packs, asks before replacing (`Replace the skin “X” in Notepad4Mac?`), writes to `AppPaths.everydaySupport/Skins` and ends with `Choose it in Notepad4Mac under View > Skins.`
- [ ] Hook `DEVKIT_TOOLSNAP=/a.png` writes the tools window's content and quits.
- [ ] Verify by looking at snapshots in light and dark, with a very faint skin and one with 20 problems. Pack, then open the result in the normal build with `NOTEPAD_SKIN`. Install into a scratch `DEVKIT_EVERYDAYSUPPORT` twice: the second time asks.
- [ ] Commit `DevKit: tools window, problems, pack and install`.

### Task 9: Inspect

**Files:** `DevKit/Inspect.swift`; Modify `TitleBarView.swift`, `CaptionButton.swift`, `MenuStripView.swift`, `StatusBarView.swift`, `TabStripView.swift`, `SkinEdgeView.swift`, `FlatScroller.swift`, `ArtTextView.swift`, `DropdownPanel.swift`, `NotepadWindowController.swift`

**Interfaces — Consumes:** `PartID` (Task 4), `ToolsWindowController.select` (Task 8), `ArtLayout` (Task 3). **Produces:**
- `struct PreviewPart { id: PartID; rect: NSRect; label: String }`; `protocol PartReporting: NSView { var previewParts: [PreviewPart] }` (rectangles in the view's coordinates, smallest last)
- `final class Inspect { static let shared; var isOn: Bool; func handles(_ event: NSEvent, in window: NSWindow) -> Bool; func outline(_ id: PartID?) }`

- [ ] Each listed view reports its parts in an extension at the end of its own file, inside `#if DEVKIT`, from the same private geometry it draws with. The text view reports the text area and each shown picture.
- [ ] `NotepadWindow` and `DropdownPanel` override `sendEvent` with `DEVKIT` and stop there when `Inspect.handles` returns true. With Inspect on: moving outlines the smallest part under the pointer; a click pins it; a click with ⌥ goes through; ⌘ shortcuts and typing work as usual.
- [ ] The outline and its label (`Menu strip · 640 × 20`) are drawn in a borderless child window that ignores the mouse and is above menus.
- [ ] While Inspect is on, the menu strip's click monitor and its "window is no longer key" and "app is not active" observers leave an open menu alone. Esc and turning Inspect off close it.
- [ ] In the same place, fix a bug found while planning: `MenuStripView.closeMenu` also removes the `.pluginsDidChange` observer added in `init`, so after a menu has been used once, the strip no longer shows menus that plugins add. Keep that observer in its own property. Check in the normal app: open and close a menu, turn on `hello-command`, and its command is in the Plugins menu.
- [ ] Hook `DEVKIT_INSPECT=x,y` moves and clicks at a point, then writes the pinned part's name and rectangle to `DEVKIT_INSPECTREPORT`.
- [ ] Verify through the hook for one point in every part; the close button does not close the preview; a menu opened with ⌥ stays open after a click in the tools window; outlines are right after resizing, in full screen and on a second display with another scale.
- [ ] Commit `DevKit: inspect parts of the window`.

### Task 10: The inspector pane

**Files:** `DevKit/InspectorPane.swift`; Modify `DevKitController.swift`

**Interfaces — Consumes:** Tasks 4, 7, 9. **Produces:** `DevKitController.setColor(_: ThemeColor, to: RGB)`, `setValue(_: SkinKeyRef, to: String)`

- [ ] A Parts menu lists every part, for those that cannot be pointed at (selection, caret, hidden pictures). With nothing selected the pane shows `SkinCatalog.details`.
- [ ] A colour row: label, colour well, hex field, `notepad.txt, MenuBG` (a click reveals it in Code) and `also colours: title bar, tabs`. A colour with no `ownKeys` has no controls and says `Calculated from the page and text colours. A skin cannot set this one.` or, for a base colour, `Always the app's own colour. A skin cannot set this one.`
- [ ] Settings: number field with stepper and its range, pop-up menu, installed fonts, text field. A bad hex value or number turns the field red and changes nothing.
- [ ] A picture slot shows the file, its size, whether it is shown and why not, and its five settings. An empty slot has **Add Picture…**, which copies a PNG or BMP in under the slot's name after checking its size.
- [ ] Parts drawn from `titlebar.bmp` and `pledit.bmp` show an enlarged cut-out of each state the file holds (normal and pressed, active and inactive) with its rectangle from `SkinLayout`, for example `titlebar.bmp, 9 × 9 at 18, 0`.
- [ ] With Inspect on, a pinned picture can be dragged in the preview; releasing writes `OffsetX` and `OffsetY`, clamped to what the app uses.
- [ ] Changes go through one place per text file, so ⌘Z undoes them in order together with code edits. Changes to one key less than 1 s apart, such as dragging in the colour panel, are one undo step. The file is saved when it had no unsaved code edits, otherwise it stays unsaved.
- [ ] Verify by hand: change each kind of value in a copy of Sakura and look at `git diff --no-index` against the original after each: only that value differs. Undo back to the start: the files are identical to the original.
- [ ] Commit `DevKit: change values in the inspector`.

### Task 11: The code editor

**Files:** `DevKit/CodePane.swift`, `Resources/DevKit/skin.json` (grammar); Modify `Plugins/SyntaxHighlighter.swift`, `Plugins/GutterRuler.swift`, `EditorViewController.swift`, `Scripts/build-app.sh`; Test `Tests/DevKitCoreTests/SkinGrammarTests.swift`

**Interfaces — Consumes:** Tasks 5, 6, 8. **Produces:** `struct EditorPalette { page, pageText, border: RGB; extras: ThemeExtras; static var app: EditorPalette }`

- [ ] `SyntaxHighlighter` and `GutterRuler` take `palette: () -> EditorPalette`, by default `.app` (today's colours). The code pane passes a fixed light or dark palette. Snapshots of the normal app with line numbers and syntax colours on are identical before and after.
- [ ] Grammar for the skin text files: `^\s*[;#].*$` comment, `^\s*\[.*$` heading, `^\s*[^=]+(?==)` attribute, `#[0-9A-Fa-f]{6}\b` constant, numbers. Test: in `MenuBG=#0B140B` the value is a constant and not a comment; `# note` is a comment.
- [ ] One text view per text file, kept while the project is open, with line numbers, bracket matching, the Find bar (⌘F, ⌘G) and undo. Files over 1 MB are not opened and say so.
- [ ] Typing calls `setText` and `projectChanged`. Problems with a range get a red (error) or amber (warning) underline and a mark in the gutter; the message is the tool tip.
- [ ] `reveal` selects the range and scrolls to it. ⌘S saves the file in front; ⌘W closes the tools window, not the preview's document. `DevKitController.handles` decides by the key window.
- [ ] Verify: type a bad colour and see the underline within half a second; undo it; edit in another program at the same time; a preview skin with white on white leaves the code readable.
- [ ] Commit `DevKit: code editor`.

### Task 12: Help item, release, documentation

**Files:** Modify `MenuModel.swift`, `ActionRouter.swift`, `Scripts/release.sh`, `Scripts/make-appcast.sh`, `docs/making-skins.md`, `README.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, `VERSION`; Test `MenuModelTests.swift`

- [ ] Test: Help holds `Open Notepad4Mac DevKit` (action `.openDevKit`), a separator and `About Notepad4Mac`. The DevKit leaves its own item out.
- [ ] `.openDevKit` opens the app with id `com.local.Notepad4Mac.DevKit` through `NSWorkspace`. If there is none: `Notepad4Mac DevKit is not installed. It is a separate app for making skins.` with **Open Download Page** (`https://github.com/jurek-zsl/Notepad4Mac/releases/latest`) and **Cancel**. Nothing is fetched by the app itself.
- [ ] `release.sh` builds both products for arm64 and x86_64: `Notepad4Mac-DevKit-<version>-<arch>.dmg`, its `.sha256` and `devkit-appcast-<arch>.xml`. It runs `check-separation.sh`, and at the end stops with an error if any file of the release is missing. `make-appcast.sh` takes the product name for its titles. The universal legacy download stays normal-app only.
- [ ] `docs/making-skins.md` starts with making a skin in the DevKit; the file reference and the Terminal scripts follow. README gets a short DevKit section with a screenshot; CONTRIBUTING the `DEVKIT=1` build and the separation rule. CHANGELOG and `VERSION` say 1.7.0.
- [ ] Final checks: full tests and both builds; `check-separation.sh`; the normal program is at most 50 KB over the baseline; the normal app's launch time (the measurement hook in `AppDelegate`, median of 5) is within 10 ms of the baseline build.
- [ ] By hand, in a scratch `DEVKIT_EVERYDAYSUPPORT`: make a skin from Blank and one from Sakura, change a colour, a font and a picture, break and fix a value, pack, install, and load both in the normal build. The real everyday folder's listing is unchanged.
- [ ] Commit `DevKit: Help item, release and docs`. Publishing the release, pushing and opening a pull request are the owner's decisions.
