# Large files

Files of 16 MB or more, and smaller ones with a line over 200,000 bytes, open in a second editor made for them. It never loads the file as a whole: it
reads what is on screen, and keeps your edits as a list of changes on top of the file. Below that size nothing is different.
How it works and why: [design](superpowers/specs/2026-12-20-large-files-design.md).

## Numbers

M1, 16 GB, macOS 27, generated log files, milliseconds. Now: medians of 3 runs (1 run for 2 GB and the one-line files).
"Before" is 1.4.0.

| | 10 MB (normal editor) | 100 MB | 1 GB | 2 GB |
| --- | --- | --- | --- | --- |
| First text, before → now | 290 → 191 | 1,981 → **103** | 19,894 → **108** | not tried → 195 |
| Line numbers for the whole file | at once | 183 | 737 | 1,435 |
| Scroll step, median | 6.4 → 6.5 | 24 → **2** | 227 → **2** | 2 |
| Jump to the middle | 103 → 101 | 958 → **15** | 10,341 → **2** | 15 |
| Key press, median | 63 → **9** | 596 → **11** | not reached in 90 s → **14** | 12 |
| Find something near the end | 193 → 101 | 1,850 → **38** | 18,642 → **350** | 839 |
| Find something that is not there | 58 → 60 | 581 → **38** | not reached → **381** | 761 |
| Go to a line near the end | 236 → 76 | 2,237 → **12** | 22,346 → **2** | 9 |
| Replace All (1 match per 10 MB) | 429 → 320 | 6,316 → **97** | not reached → **959** | 1,771 |
| Save | – → 32 | 329 → **64** | not reached → **548** | 2,340 |
| Peak memory | 140 → 151 MB | 541 → **134 MB** | over 3.3 GB → **141 MB** | 135 MB |

Other shapes: 50 MB with CRLF or in Windows-1252 measure the same as 50 MB of plain UTF-8.

| One line without any break | 2 MB before | 2 MB now | 100 MB now |
| --- | --- | --- | --- |
| First text | 45,915 | 114 | 142 |
| Scroll step, median | not reached in 60 s | 6 | 9 |
| Key press, median | not reached | **46** | **28** |

How to read them:

- Scroll steps have a 95th percentile of 16 ms, because the benchmark scrolls faster than the display shows frames and then waits for it.
  The work itself is under 2 ms per step. The same goes for a key press: 2 ms of work, the rest is waiting for the display.
- The files had been read before, so they were in the system's file cache. From a cold disk, finding, counting lines and saving take as long as reading the file does.
- Sublime Text was not installed on the machine, so there is no side-by-side comparison.

Run it yourself (it uses a copy of the build with its own bundle id, so your installed app and settings are not touched):

```bash
ARCHS=native Scripts/build-app.sh
Scripts/bench-large.py /some/scratch/folder 10 100 1000
Scripts/bench-large.py /some/scratch/folder 100 --kinds oneline
```

## Still slow

- **Typing in one giant line** (a minified file, a JSON dump): 28 to 46 ms per key, because every key moves the text of all rows below it on screen.
- **Screens full of very long lines of emoji** or other text that needs complex shaping (measured with lines of 6 KB): 0.4 to 0.9 s to draw a screen
  for the first time, 50 ms per scroll step, 60 ms per key.
- **UTF-16 files** are not handled by this editor. They open in the normal one, as slowly as before.
- **Anything that reads the whole file** grows with it: find, Replace All, save and counting lines. They run on all cores, with a progress panel and Cancel.

## What a large file does not have

- Printing, the word count (the status bar shows the size instead), syntax colours, bracket matching, auto indent, continued lists, `.LOG` stamps, dragging text.
- Changing the encoding or line endings in Save As. A character that the file's encoding lacks is refused with a message.
- Plugins cannot read or change the text (`n4m.documents.current().large` is true). `n4m.editor.goToLine` works, and so does NoteCode's window with line numbers.

Links, skins, tabs, zoom, word wrap, crash recovery and undo all work.

## Limits

- Lines longer than 8 KB are shown in rows of 8 KB. Only the display is cut, never the file or its line numbers.
- Replace All handles up to 500,000 matches at once, copying up to 256 MB.
- Saving needs free disk space for a second copy of the file.
- The first edit makes a private copy of the file for undo and crash recovery. On an APFS disk that is instant and takes no extra space; on other disks it is a real copy.
- If another program changes the file, an unedited document is read again (a growing log is followed); an edited one asks before it saves over the change.
