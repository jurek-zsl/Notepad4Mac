# Large files

Date: 2026-12-20. Size: a project. Plan: `docs/superpowers/plans/2026-12-20-large-files.md`.

## Intent

Open, scroll, search and edit text files from tens of megabytes to a few gigabytes without waiting, in the same league as
Sublime Text. Small files keep the editor they have today, with every feature.

## What was measured (1.4.0, M1, 16 GB)

`Scripts/bench-large.py` generates log files and drives the real app through a developer hook. Milliseconds include drawing.

| File | First text | Scroll step (p50) | Jump to middle | Key press (p50) | Find near the end | Go to line | Memory |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2 MB | 135 | 13 | 39 | 20 | 59 | 106 | 89 MB |
| 5 MB | 190 | 29 | 76 | 45 | 193 | 225 | 108 MB |
| 10 MB | 307 | 58 | 365 | 89 | 402 | 491 | 145 MB |
| 50 MB | 1,058 | 261 | 888 | 426 | 2,081 | 2,083 | 296 MB |
| 100 MB | 1,986 | 514 | 1,729 | 858 | 4,094 | 4,018 | 552 MB |
| 500 MB | 9,835 | (111)¹ | 4,955 | 2,966 | 9,230 | 11,355 | 2.4 GB |
| 1 GB | 19,893 | (223)¹ | 10,040 | not reached | 18,551 | 22,193 | 3.8 GB |

¹ Not comparable: each sweep stops after 5 s, so these runs laid out far fewer lines. 500 MB and 1 GB were killed at 90 s.

Where the time goes (from `sample`):

- **Opening** is linear: the file is read whole, decoded to a `String`, copied for line endings, copied into `NSTextStorage`.
- **Scrolling** costs 5 ms per MB. `NSLayoutManager _recalculateUsageForTextContainerAtIndex:` unions the rectangle of every laid-out
  line fragment on every layout change. That is inside TextKit 1; no setting of ours avoids it.
- **Typing** costs 8 ms per MB, nearly all of it ours: `pushStatus()` walks the text from the top for "Ln, Col" at every caret move.

So tuning cannot get there: opening and scrolling are linear by construction. Sublime Text is not installed on the test machine, so
there is no side-by-side number; "same league" here means the targets below.

## Targets

On the same machine, for a 1 GB log file: first text under 200 ms; a scroll step and a key press under 16 ms (p95); jump anywhere
under 50 ms; line numbers known for the whole file within 2 s; a search of the whole file within 2 s; memory under 200 MB.

## Non-goals

- Vertical text, rendering of invisible characters, Unicode normalization.
- In large mode: syntax colours, plugin text APIs and decorations, bracket matching, clickable links, list continuation, auto indent,
  word count, printing, skin backdrop pictures, changing encoding or line endings on save.
- UTF-16 in large mode (see Encodings). Regular expressions. Hex view.

## Approaches

1. **Tune `NSTextView`** (background decoding, non-contiguous layout, a smarter status bar). Least work and every feature stays, but
   opening still costs the whole file and 2 to 4 times its size in memory, and scrolling stays linear. Rejected by the profile.
2. **Slide a window of text through `NSTextView`.** Keeps the caret, IME and selection code. But selection, undo, scrolling and Find
   all have to lie about what is outside the window, and every one of those lies is a bug at a window edge.
3. **A second, read-only viewer that converts to the normal editor to edit.** Cheap, but editing then has the costs measured above,
   which is exactly what was asked to go away.
4. **A piece table over the file on disk, with a view that lays out only what is on screen. (Chosen.)** Costs a new view
   (caret, selection, keyboard, input methods), and buys cost per screen rather than per file for everything except
   indexing, searching and saving, which are one sequential pass each and can run on all cores.

## Design

### When it applies

`LargeFilePolicy`: a regular file of 8 MB or more, or one of 1 MB or more whose first megabyte has a line over 64 KB (TextKit also stalls on
very long lines). Everything else opens exactly as before. 8 MB is where a scroll step takes about 40 ms today; going lower
would take syntax colours and plugins away from files that are still usable. `NOTEPAD_LARGE=<bytes>` overrides it for tests.

### Reading: `pread`, not `mmap`

A mapped file that another program truncates kills the app with SIGBUS. `pread` returns short, which becomes a thrown error. The system's file
cache makes it as cheap as a copy, and that memory is not charged to the app.

### Text: `LargeText`, a value type

- Pieces point into the original file or an append-only array of added bytes. Offsets are **bytes** of the document everywhere, so nothing
  ever needs the whole file decoded. Bytes not edited are written back exactly, including mixed line endings and invalid sequences.
- A copy is a consistent snapshot, so searching and saving run on other threads without locks.
- Undo stores the pieces that were replaced, not text.

### Line numbers: `BlockIndex`

Running count of line breaks at every 64 KB of the original file, built in the background on all cores (about 130 KB of memory for 1 GB). Line to
offset and back is a binary search plus one 64 KB scan. Each piece knows its own count once the index has covered it. Until then line numbers
below the covered part are not shown; nothing else waits for it.

### Rows: the unit of layout

A row is a line, or a part of one: a line longer than 16 KB is also cut at 16 KB multiples of the document offset, when the 16 KB before
the multiple have no line break. That needs no state and bounds every scan and every layout to 32 KB, even in a file with no line breaks.
The cut is moved back so that it never splits a UTF-8 sequence or a CRLF. Only display is affected, never the text or its line numbers.

### View: `LargeTextView`

- The scroll position is (row start, points into that row), not a y coordinate, so there is no document height to compute
  and no precision limit. The scrollbar shows the byte position.
- Core Text lines, cached per row. Word wrap works (line breaks inside a row). Long rows draw only the visible glyphs.
- Keyboard, mouse, drag selection with autoscroll, clipboard, undo, `NSTextInputClient` for input methods.
- Theme colours, font, zoom, line numbers and the current-line option come from the same settings as the normal editor.
- NUL and other control bytes show as control pictures, invalid UTF-8 as U+FFFD. Neither is changed on disk.

`EditorViewController` keeps its text view and gains `large: LargeEditor?`. When it is set, that is what is shown, and every caller that reads
or changes text asks it first.

### Long operations

Find, Replace All, Go To (while indexing) and Save call one helper, `ModalProgress.run`: work runs on a background queue; if it takes over a
quarter of a second a small panel with a progress bar and Cancel appears. Callers stay synchronous, as the save and close flows need.

- **Find** matches bytes. Case-insensitive search folds single characters (é and É), not ß and SS. A `\n` in the query means the file's
  own line break. Searched in parallel chunks, the nearest match wins.
- **Replace All** is one undo step and adds pieces, not text. Above 2,000,000 matches it refuses and says so.
- **Save** streams to a temporary file beside the target and renames it, as atomically as today, after checking free space. Permissions and
  extended attributes are kept. Symbolic links are followed and read-only files refused, as today. Cancel or an error leaves the file untouched.

### The file changing while it is open

- Not edited: when the file settles after a change, it is reloaded in place with the scroll position kept.
- First edit: the app takes an APFS clone of the file (instant, no extra space) next to the crash-recovery data and reads from that, so
  nothing another program does can alter what the pieces point to. If the file had changed since it was opened, it is reloaded first.
- No clone possible (another volume, another file system): the original stays the source. If it is then changed **in place**, saving is
  refused with an explanation, because pieces would copy the wrong bytes. (Replacing the file is harmless: the old one stays open.)
- Saving over a file that changed since it was opened asks first.

### Crash recovery

An edited large file with a clone keeps a journal: the piece list, the added bytes (appended, never rewritten) and the clone. It is written at
most every two seconds, off the main thread, and restored at launch like other unsaved documents. Without a clone there is no journal.

### Encodings

| File | Large mode |
| --- | --- |
| UTF-8, with or without BOM | Yes. Invalid bytes are shown as U+FFFD and kept. |
| Windows-1252, Mac OS Roman | Yes. Decided from the first megabyte, corrected when the index has seen the whole file. Typing a character the encoding lacks is refused with a message. |
| UTF-16 | No. Opens in the normal editor, slowly, as today. |

Line endings: LF, CRLF and (when a file has no LF at all) CR. Return types what the file uses. A lone CR in an LF file is shown as a control picture.

### Limits

There is no size above which a large file becomes read-only: the cost of an edit depends on the number of edits, not on the file. Saving needs
free space for a second copy. Copying is limited to 256 MB at a time.

## Audit

(Filled in after the review.)
