# Notepad4Mac skins: design

Status: implemented. The updates at the end (our own `.npsz` format, backdrop art) supersede the earlier sections where they differ: the bundled skins are now `.npsz`, and Winamp `.wsz` pictures are off by default. How to make a skin: [making-skins.md](../making-skins.md). Builds on [notepad4mac.md](notepad4mac.md).

## Intent

The user wants Winamp-style skins for Notepad4Mac, and wants **real Winamp `.wsz` files to work**, with the result looking made for a text editor rather than a recoloured music player. The point is the same as the rest of the app: a small, fast, nostalgic notepad you can dress up.

## Goals

- Drop any classic Winamp 2.x `.wsz` into a skins folder (or install it from View > Skins) and Notepad4Mac is drawn with that skin's artwork and colours.
- Ship 2-3 **original** skins (our own art, never Winamp's) in the same `.wsz` format, which also use optional Notepad-only extras so menu strip and status bar match fully.
- Zero cost when unused: no skin selected means today's Light/Dark look, same launch time, same memory.
- A bad skin never breaks the app or makes the text unreadable.

## Non-goals

- Winamp's player parts: `main.bmp`, `cbuttons.bmp`, `eqmain.bmp`, `text.bmp` bitmap font, `viscolor.txt`, `region.txt` shaped windows, `.cur` cursors, modern `.wal` skins.
- Browsing or downloading skins; per-window skins; shipping any Winamp skin or Winamp branding.

## Anti-goals

- A skin that makes the editor unreadable (see contrast rule).
- A skin loader that can be tricked by a hostile zip (traversal, zip bombs, huge images).
- Any dependency or a noticeable launch/size regression.

## Constraints

- Native AppKit/Swift, no dependencies. `NotepadCore` stays UI-free and testable; zip and ini parsing live there. System frameworks only (`Compression` for inflate; ImageIO/AppKit in the app target for BMP decoding).
- Existing crisp rendering stays: sprites are drawn without smoothing at whole points. One sprite pixel = one point (2 device pixels on Retina, i.e. authentic pixel-doubled look).
- Existing Light/Dark/System appearance keeps working and stays the default.

## How a `.wsz` maps onto Notepad

A `.wsz` is a zip. Names are matched case-insensitively (a real skin here ships `plEdit.txt`). Files are read into memory only; nothing is extracted to disk.

| Notepad part | Taken from the skin | Fallback |
|---|---|---|
| Window frame: title bar corners and tiled top | `pledit.bmp` top-left, top tile, top-right (active row; inactive row when the window is not key) | default flat title bar |
| Window frame: left and right edges | `pledit.bmp` left and right side tiles, tiled vertically | default 1 px border |
| Minimise / maximise / close buttons | `titlebar.bmp` 9x9 sprites (normal and pressed): minimise and close as in Winamp; maximise uses the window-shade button sprite (Winamp has no zoom button); hover shows the normal sprite | default caption glyphs |
| Vertical scroll thumb and track | `pledit.bmp` scroll handle sprite on the right-edge tile (no arrows, as in Winamp) | default flat scroller |
| Page, text, selection, caret | `pledit.txt`: `NormalBG`, `Normal`, `SelectedBG`, `Current` (caret) | default theme colours |
| Menu strip and dropdowns | `pledit.txt` `mbBG` / `mbFG` if present, else derived from `NormalBG` / `Normal`; `notepad.txt` overrides | derived |
| Status bar, menu strip backdrop | drawn by us in skin colours; optional `npmenu.bmp` / `npstatus.bmp` tiles | derived colours |

Deliberately not used: the baked-in playlist title text ("PLAYLIST EDITOR"), and the bottom pieces of `pledit.bmp`, which have Winamp's buttons painted into them. The title bar shows our title (`*name - Notepad4Mac`) in the system font in the skin's `Normal` colour over the tiled top art. The skin's `Font=` is ignored; the user's chosen font stays.

Notepad-only extras (all optional, all in the same zip, ignored by Winamp): `notepad.txt` (ini: `MenuBG`, `MenuFG`, `MenuHover`, `StatusBG`, `StatusFG`, `Border`) plus the two tiles above. This is how our own skins look fully matched while plain Winamp skins still get a sensible result.

## Behaviour

- **View > Skins** submenu (custom strip and real menu bar): `Default` (current Light/Dark/System), then each skin found, with a check on the active one; `Install Skin...` (file picker; copies the `.wsz` into the skins folder, then applies it); `Open Skins Folder`.
- Skins folder: `~/Library/Application Support/Notepad4Mac/Skins/`. The bundled originals are copied there once (a flag in user defaults records it), so users can delete or replace them and they stay gone.
- The choice is app-wide and persisted; applies live to all windows (same notification path as the theme change). If the chosen skin later fails to load, the app silently falls back to Default and shows one alert next time it is chosen.
- When a skin is active, Appearance (Light/Dark) is greyed out.
- Skinned metrics: title bar 20 pt (the art's height), side edges 12 pt left and 20 pt right, status bar unchanged at 22 pt.

## Safety rules

- Reader accepts only stored and deflate entries; reads only the whitelisted names above; ignores everything else.
- Hard limits: 8 MB per entry, 32 MB total inflated, 256 entries, bitmap at most 2048x2048; exceeded means "not a usable skin".
- Entry names are never used as file paths.
- **Contrast rule:** if `Normal` against `NormalBG` is below 3:1, the skin's page/text colours are discarded (default page colours used), artwork still applies.
- A sprite sheet smaller than the spec'd rectangles, a corrupt BMP, or a missing file means that part falls back; it is never a crash and never a half-drawn sprite.

## Approaches considered

1. **Colours only** from `pledit.txt`: works with every skin, tiny, but never uses the artwork, so it does not look like a Winamp skin.
2. **Playlist-window mapping plus our own skins** (chosen by the user): real artwork where Winamp has a text-list equivalent, our drawing in the skin's colours elsewhere, optional Notepad extras for the originals.
3. **Our own sprite format only**: perfect fit, but existing `.wsz` files would need hand conversion. Rejected by the user in favour of real `.wsz`.

## Architecture (builder's call within these lines)

- `NotepadCore` (tested): `ZipArchive` (central-directory reader, in-memory entries, limits), `SkinIni` (case-insensitive ini parse, `#RRGGBB`), `SkinPalette` (colours + fallback + contrast rule), `SkinLayout` (the sprite rectangle table, one place), `SkinPackage` (case-insensitive file lookup, validation result).
- App target: `SkinStore` (folder, listing, install, persistence, notification), `SkinArt` (decoded sprites as `CGImage`s, nearest-neighbour draws through `Crisp`), then `Theme`-consumers (title bar, frame, scroller, caption buttons, menus, status bar) read an optional `SkinArt` next to the existing `Theme`.
- `Scripts/make-skins.swift` generates the original skins (own art) into `Resources/Skins/`; `build-app.sh` runs it if missing, like the icon.

## Decisions I made for the user to check

- One sprite pixel = one point (authentic size), not 2x.
- Skin choice is app-wide, not per window; Appearance is disabled while a skin is on.
- Right-edge tile doubles as the scrollbar track; no scroll arrows in skinned mode.
- Title shown in the system font, not Winamp's bitmap font (possible later).
- Contrast guard threshold 3:1.
- Three original skins; names and art are mine.

## Review focus (inputs the spec does not name but real skins will hit)

1. Skins whose `pledit.bmp` is 186 px tall (Zelda) vs 190 (spider5): rectangles used must exist in both.
2. Mixed-case or nested file names; `plEdit.txt`; a skin zipped with a top folder.
3. Skins with no `pledit.bmp`, no `pledit.txt`, or empty/garbled ini values.
4. Hostile or corrupt zips: traversal names, huge entries, truncated central directory, unsupported compression.
5. Low-contrast colour pairs (e.g. text equal to background).

## Update (after implementation)

Decisions taken while building, each with what it costs if it turns out wrong:

- **Title bar corner.** The title bar tile runs to the right edge and the skin's top-right corner sprite is not drawn. The three real skins tested (spider5, Zelda_Amp_3, pokemon) all have minimise/maximise/close glyphs baked into that corner, which doubled up with our own caption buttons. Cost: no right end-cap art; `TitleRow.right` is decoded but unused.
- **Horizontal scroller thickness.** When a skin has a right-edge tile, both scrollers become 20 pt thick (the scroller thickness is one class-level value). The horizontal scroller has no sprite arrows and uses a flat thumb in skin colours. Cost: a slightly thicker bottom scrollbar under skins.
- **Scroller corner.** `FlatScrollView` paints the square where the two scrollers meet from `theme.scrollTrack`. AppKit paints it in system colours, so a skin looked different in light and dark mode. Cost: one small file; the default look is unchanged.
- **Binary size.** `Scripts/build-app.sh` strips local symbols before signing. The skin code grew the binary from about 540 KB to 730 KB; stripping brings the bundle to about 510 KB. Cost: stack traces in a crash report show fewer function names.

Verified on this machine (macOS arm64, release build, no skin selected):

| Check | Result |
|---|---|
| Tests | 113 in 14 suites pass |
| Skins snapshotted | 3 real Winamp skins and 3 original, each in light and dark: readable text, menus and status bar, no crash; each skin looks the same in light and dark |
| First window | 0.36–0.40 s warm, 0.57 s on the first run after a rebuild (earlier range 0.29–0.51 s) |
| Memory | 91–93 MB (earlier about 90 MB) |
| Bundle | 508 KB including the three original skins (earlier 608 KB) |

Not verified: the open panel behind **Install Skin…** and the "Not a usable skin" alert on screen (the harness cannot see them); the install and rejection logic itself was exercised without the UI. Real Winamp skins are never committed; the tests read them from `~/Library/Application Support/MacAmp/Skins` and skip when that folder is absent.

## Update 2 (skin art and the title)

Requested after trying the first version with real skins:

- **Backdrop art.** `main.bmp` (player window) and the top 275 x 116 of `eqmain.bmp` (equaliser window) are drawn behind the text at 30% strength, one art pixel per point and never stretched: the player picture in the top right of the visible text area, the equaliser picture in the bottom left. They stay put while the text scrolls, hide when the window is too small for them (with an 8 pt margin), and never overlap each other. Both bitmaps are optional; the three original skins have none. Drawn by `ArtTextView` in the text view's own background pass, so text is always on top.
- **Switch.** View > Skins > **Show Skin Art** (checkable, on by default, remembered under the `skinArt` default). It is greyed out when no skin is active or the skin has no art.
- **Title.** A skinned title bar shows only the skin's ornament and buttons, with no title text over it. The file name (with `*` when modified) is at the left of the status bar and, because the status bar is off by default, at the right end of the menu strip whenever a skin is active and the status bar is hidden. The default look keeps its normal title bar.

Not verified live: pressing the Show Skin Art item in the real macOS menu bar, its saved setting, and scrolling with the art showing. A second copy of the app was running, which the control tool latched onto. The check mark and toggle were verified through the app's own action hook, and the art placement, off state and name labels by snapshots of all three real skins.
- **Backdrop clean-up.** The raw pictures carry the skin's own UI (frame lines, labels, black display and slider slots), which looked messy behind text. `BackdropFilter` (core, tested) makes near-black transparent, removes shapes thinner than 5 px and fills gaps smaller than 5 px, leaving colours untouched. On the Pokémon skin only the two characters remain; on the Spider-Man skin the painting remains with transparent cut-outs where the slots were; Zelda's pixel art is mostly unchanged, and its equaliser sliders stay as flat green blocks because they are not black. Cost: thin parts of a figure (Pikachu's ear tips) can be cut off, and a skin whose UI slots are not black keeps them.
- **Backdrop strength and place (revised).** 30% made the art look muddy (yellow on black turns olive), so the default is 60%. The equaliser picture moved to the bottom right, under the player picture, because text starts on the left and ran straight over it. `BackdropFilter` also drops specks under 150 px (Pikachu's cut-off ear tips). Pikachu's head is flat on top because the skin's black title-ticker slot covers it in `main.bmp`; that cannot be recovered. `NOTEPAD_ARTSTRENGTH=0...1` overrides the strength for a snapshot run.

## Update 3 (our own format, `.npsz`)

The user did not like the filtered Winamp pictures, so skins now have a format of their own, with art drawn for this app.

- **`.npsz`** is a `.wsz`-style zip (same limits, same sheets and colour files) plus `art-top-left|top-right|bottom-left|bottom-right` as PNG or BMP, up to 512 x 512, and `Name=`, `Author=`, `ArtStrength=` in `notepad.txt`. Pictures are drawn as made, 1 image pixel per point, with no filter; strength is the skin's `ArtStrength` (default 100). `SkinFormat`, `ImageInfo` (PNG and BMP header sizes, so oversize pictures are rejected before decoding) and `SkinPackage.art/name/author/artStrength` are in NotepadCore; the art files are read only for `.npsz`.
- **Art default.** On for `.npsz`, off for `.wsz`. The choice is saved per skin (UserDefaults `skinArtChoices`, keyed by file name), so switching one skin does not change another. A `.wsz` that is switched on shows the old borrowed, cleaned player/equaliser pictures at 60%.
- **Names.** The skin identity is the file name with its extension (`Phosphor.npsz`), so both formats can coexist. A saved selection from before (no extension) resolves to `.wsz`, then `.npsz`.
- **Install.** `.npsz` stays `.npsz`; `.wsz` and `.zip` are stored as `.wsz`.
- **Bundled skins** are now `Phosphor.npsz`, `Amber.npsz` and `Blueprint.npsz`, each with two small pixel-art pictures (CRT and floppy, mug and books, compass and set square) drawn by `Scripts/make-skins.swift`; seeding flag `skinsSeededV2` copies them once. Earlier seeded `.wsz` copies are left alone.
- **Creator guide:** `docs/making-skins.md`.
- **Verified.** Three bundled skins and a real `.wsz` rendered; art off and on; menu action toggles both ways (snapshot now waits for `NOTEPAD_ACTION`). Not verified live: the real menu-bar press, the saved per-skin choice across a relaunch, and Install Skin… with a real `.npsz`.

