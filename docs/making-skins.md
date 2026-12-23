# Making a Notepad4Mac skin (`.npsz`)

## With Notepad4Mac DevKit

Notepad4Mac DevKit is a separate app for making skins: Notepad4Mac with a window of tools beside it. Choose
**Help > Open Notepad4Mac DevKit** in Notepad4Mac; if you do not have it yet, that takes you to the download page.

![A skin in the DevKit: the preview with the menu strip marked, and the tools](images/devkit.png)

1. **Start.** Choose **New Skin…** and start from an empty skin or from one of the six bundled ones, or **Open…** a folder or an
   `.npsz`. A project is an ordinary folder with the files described below; nothing is added to it.
2. **Find out what is what.** Switch on **Inspect** (`⌥⌘I`) and move the pointer over the preview: every part shows its name and size. Click one to pin it.
   Menus you open stay open, and a click does nothing else, not even on the close button; hold `⌥` to click as usual.
3. **Change it.** The **Inspector** shows the part's colours, fonts and pictures, where each value is written, and what else uses it.
   Changes show in the preview straight away and are saved at once. Only that value changes in the file: your comments and spacing stay. A
   pinned picture can be dragged to its place in the preview.
4. **Or write it.** Click a file to edit its text, with colours, line numbers and find (`⌘F`). `⌘S` saves. `⌘Z` takes back changes of both kinds in order.
   You can also use another editor at the same time: the DevKit notices when a file is saved, and asks if you changed it in both.
5. **Fix the problems.** The list at the bottom says what the app would refuse (red) or ignore or correct (orange), and why. A click shows the place.
6. **Share it.** **Pack…** (`⌥⌘P`) makes the `.npsz` and leaves out files a skin does not use. **Install** puts it into your everyday
   Notepad4Mac, where View > Skins lists it.

The DevKit keeps its own settings, skins and plugins. The only thing it ever writes to your everyday Notepad4Mac is a skin you
**Install**. Unsaved changes survive a crash: the DevKit offers to reopen them.

**Claude or Codex can do it too:** see [Making things with Claude or Codex](devkit-assistants.md).

The rest of this page describes the files, for the code editor or for making a skin by hand.

## What a skin is

A `.npsz` is a zip file, laid out like a Winamp `.wsz`, plus pictures that are drawn for this app. Rename a finished
zip to `.npsz`, then **View > Skins > Install Skin…** (or drop it into **Open Skins Folder**).

Every file name is matched without regard to case, and may sit inside a folder in the zip.

## The files

| File | Size | What it does |
|---|---|---|
| `notepad.txt` | text | Name, author, colours, picture strength, picture placement, fonts (below) |
| `pledit.txt` | text | Winamp's playlist colours; the page and text colours come from here (optional if `notepad.txt` is enough) |
| `pledit.bmp` | 280 x 186 | Frame pieces for the window edges and scroll bar (the Winamp playlist sheet) |
| `titlebar.bmp` | 344 x 87 | Title bar corners and tile, and the three caption buttons |
| `npmenu.bmp` | tile, e.g. 8 x 20 | Repeated behind the menu strip |
| `npstatus.bmp` | tile, e.g. 8 x 22 | Repeated behind the status bar |
| `art-top-left.png` | up to 512 x 512 | Picture in the top left corner of the text area |
| `art-top-right.png` | up to 512 x 512 | Top right corner |
| `art-bottom-left.png` | up to 512 x 512 | Bottom left corner |
| `art-bottom-right.png` | up to 512 x 512 | Bottom right corner |
| `art-center.png` | up to 512 x 512 | A watermark in the middle of the text area |

Pictures can be PNG (preferred, with transparency) or BMP. Every file is optional, but a skin needs at least one of
the above. Anything missing falls back to the normal look.

## `notepad.txt`

```
[Notepad]
Name=Phosphor
Author=Your name
ArtStrength=55
MenuBG=#0B140B
MenuFG=#58FF58
MenuHover=#1E3A1E
StatusBG=#0B140B
StatusFG=#58FF58
Border=#2C5A2C
```

* Colours are `#RRGGBB`. Lines starting with `;` or `#` are comments.
* `ArtStrength` is 0 to 100, how strongly the pictures show behind the text (default 100 in an `.npsz`).
* Text that would be unreadable on its background (contrast under 3:1) is ignored, and the page colours are used.

## `pledit.txt`

`Normal` (text), `NormalBG` (page), `Current` (caret), `SelectedBG` (selection), as in Winamp. `mbBG` and `mbFG` set
the menu strip if `notepad.txt` does not.

## Pictures

* Drawn exactly as you made them, one image pixel per point (so 2x on a Retina screen, hard-edged, never smoothed).
  There is no filter and no dimming other than `ArtStrength`, so draw them to look right on your page colour.
* They stay fixed while the text scrolls (unless you ask otherwise, see "Placing pictures"), and are painted *under* the text.
* A picture is hidden when the window is too small for it (it needs its size plus 8 points on every side), and a
  picture that would overlap one already shown is skipped.
* Keep the left side calm: text starts there. Right-hand corners are the natural place for art.

## Placing pictures

Each picture has a default place (its corner, or the middle for `art-center.png`), and `notepad.txt` can change it per
picture. Every key is optional; use the picture's name: `ArtTopLeft`, `ArtTopRight`, `ArtBottomLeft`, `ArtBottomRight`
or `ArtCenter`.

```
ArtTopRight.Anchor=center-right
ArtTopRight.OffsetX=-24
ArtTopRight.OffsetY=40
ArtTopRight.Scale=2
ArtTopRight.Scroll=scroll
```

| Key | Values | Default |
|---|---|---|
| `.Anchor` | `top-left`, `top-center`, `top-right`, `center-left`, `center`, `center-right`, `bottom-left`, `bottom-center`, `bottom-right` | the picture's own corner (`center` for `ArtCenter`) |
| `.OffsetX` / `.OffsetY` | whole points; positive moves right / down | `0` |
| `.Scale` | `1` to `4`, whole numbers only, so pixel art stays sharp | `1` |
| `.Scroll` | `fixed` stays put while the text scrolls; `scroll` moves with the text | `fixed` |

Anchored pictures keep the 8 point margin to the edge (centred ones are centred). The offset is added after that, and
the picture is always kept inside the text area. With `scroll` the picture is placed in the whole document, so
`bottom-right` means the end of the text. Bad values are ignored. Pictures are placed corners first, then the middle one;
whichever would overlap one already placed is left out.

## Fonts

A skin can ask for fonts by name, with these optional keys in `notepad.txt`:

```
Font=Monaco
FontSize=11
EditorFont=Monaco
EditorFontSize=12
FontSmooth=off
```

| Key | What it does |
|---|---|
| `Font` | The interface text: menus, status bar, title and the Find / Replace box |
| `FontSize` | Its size in points, 9 to 16 (default 12) |
| `EditorFont` | The text area. Only a default: once someone picks a font in Format > Font, theirs wins |
| `EditorFontSize` | Its size in points, 8 to 36 (default 13) |
| `FontSmooth` | `off` draws text without smoothing, for a hard-edged bitmap look. Anything else leaves it on |

A skin cannot carry a font file (font files are complicated to read and a skin is untrusted), so it can only name one
that is already installed. If the name is not installed it is ignored and the normal font is used, so the skin never
breaks. Every Mac has Monaco, Menlo and Courier; a pixel font such as Silkscreen only works for people who installed it.
`Phosphor` uses Monaco with smoothing off as an example. Smoothing applies to text the app draws itself; the system's
own dialogs (for example Go To Line) keep theirs.

## Art on and off

**View > Skins > Show Skin Art** switches the pictures on or off, remembered per skin. `.npsz` skins start with art
on. A Winamp `.wsz` has no art files of its own; its player and equaliser pictures can be borrowed (cleaned of the
skin's own buttons and labels), but that is off until the user turns it on.

## Limits

A skin file is read in memory and never unpacked to disk: at most 8 MB per file inside, 32 MB in all, 256 entries.
Bitmaps may be up to 2048 x 2048 and pictures up to 512 x 512; anything bigger, or a damaged picture, makes the whole
skin fail to install with a message.

## Starting point

`Resources/Skins/*.npsz` in this repository are six complete examples, made by `Scripts/make-skins.swift`.
Unzip one into a folder to start from it:

```
unzip Resources/Skins/Phosphor.npsz -d my-skin
```

## Without the DevKit

`Scripts/pack-skin.sh` in this repository turns the folder into an `.npsz`, after checking it against the limits above (picture sizes,
file sizes, number of files) and telling you what is wrong in plain words:

```
Scripts/pack-skin.sh my-skin              # makes my-skin.npsz next to the folder
Scripts/pack-skin.sh my-skin --install    # also puts it in the skins folder, so View > Skins lists it
Scripts/pack-skin.sh my-skin --watch      # installs it, then again every time you save a file in the folder
```

Files in the folder that a skin does not use (`.DS_Store`, notes, sub-folders) are left out.

**Live reload:** the app notices when the skin it is showing is saved again, and updates open windows a moment later,
with no need to choose it again. So the quickest way to line up pictures is to pick the skin once in
View > Skins, run `--watch`, and edit `notepad.txt` or the images: every save shows up in the window. If a save is
not a readable skin (for example a half-written file), the previous version stays on screen.
