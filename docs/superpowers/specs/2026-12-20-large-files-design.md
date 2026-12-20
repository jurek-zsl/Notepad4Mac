# Large files

Date: 2026-12-20. Size: a project. Plan: `docs/superpowers/plans/2026-12-20-large-files.md`.

## Intent

Open, scroll, search and edit text files from tens of megabytes to a few gigabytes without waiting, in the same league as
Sublime Text. Small files keep the editor they have today, with every feature.

## What was measured (1.4.0, M1, 16 GB)

`Scripts/bench-large.py` generates log files and drives the real app through a developer hook. Milliseconds include drawing.

| File | First text | Scroll step (p50) | Jump to middle | Key press (p50) | Find near the end | Go to line | Memory |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 10 MB | 290 | 6 | 103 | 63 | 193 | 236 | 140 MB |
| 20 MB | 470 | 8 | 205 | 123 | 384 | 463 | 206 MB |
| 50 MB | 1,085 | 13 | 490 | 301 | 937 | 1,136 | 302 MB |
| 100 MB | 1,981 | 24 | 958 | 596 | 1,850 | 2,237 | 541 MB |
| 500 MB | 9,759 | 113 | 5,089 | 2,948 | 9,244 | 11,445 | over 2.4 GB |
| 1 GB | 19,893 | 223 | 10,040 | not reached in 90 s | 18,551 | 22,193 | over 3.8 GB |
| 2 MB, one line | **45,915** | not reached in 60 s | | | | | |

A first series gave scroll steps 5 to 20 times slower for 2 to 100 MB (514 ms at 100 MB). It did not repeat and its cause is unknown, so the repeatable,
faster series is what counts here.

Where the time goes (from `sample`):

- **Opening** is linear: the file is read whole, decoded to a `String`, copied for line endings, copied into `NSTextStorage`.
- **Scrolling and jumping** make `NSLayoutManager _recalculateUsageForTextContainerAtIndex:` union the rectangle of every laid-out line fragment.
  That is inside TextKit 1; no setting of ours avoids it.
- **Typing** costs 6 ms per MB, nearly all of it ours: `pushStatus()` walks the text from the top for "Ln, Col" at every caret move.
- **One very long line** is far worse than size: TextKit lays it out in quadratic time.

So typing can be fixed, but opening, jumping and memory are linear by construction. Sublime Text is not installed on the test machine, so there is
no side-by-side number; "same league" here means the targets below.

## Targets

On the same machine, for a 1 GB log file: first text under 200 ms; a scroll step and a key press under 16 ms (p95); jump anywhere
under 50 ms; line numbers known for the whole file within 2 s; a search of the whole file within 2 s; memory under 200 MB.

## Non-goals

- Vertical text, rendering of invisible characters, Unicode normalization.
- In large mode: syntax colours, plugin text APIs and decorations, bracket matching, list continuation, auto indent,
  word count, printing, changing encoding or line endings on save.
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

`LargeFilePolicy`: a regular file of 16 MB or more, or one of any size whose first megabyte has a line over 200,000 bytes. Everything else opens
exactly as before. At 16 MB the normal editor still opens in 0.4 s, and once the status bar is fixed it types quickly, so going lower would take syntax
colours and plugins away for little. `NOTEPAD_LARGE=<bytes>` overrides it for tests.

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

A row is a line, or a part of one. A long line is also cut at a multiple of 8 KB of the document offset when the 8 KB before the multiple have no line
break and the line goes on after it. That needs no state and bounds every scan and layout to 16 KB, even in a file with no line breaks. A cut moves back by
up to 3 bytes to the start of a UTF-8 sequence. Lines up to 8 KB are never cut. Only display is affected, never the text or its line numbers.

### View: `LargeTextView`

- The scroll position is (row start, points into that row), not a y coordinate, so there is no document height to compute
  and no precision limit. The scrollbar shows the byte position.
- Core Text lines, cached per row. Word wrap works: Core Text says where the width is reached and our own scan steps back to a space
  (`CTTypesetterSuggestLineBreak` took up to 74 ms for such a row). Long rows draw only the visible glyphs.
- Keyboard, mouse, drag selection with autoscroll, clipboard, undo.
- `NSTextInputClient` for input methods sees the row with the caret as its whole text, in UTF-16 units; byte offsets never leave the app.
- Basic accessibility: a text area whose value is the visible text.
- Theme colours, font, zoom, line numbers and the current-line option come from the same settings as the normal editor.
- NUL and other control bytes show as control pictures, invalid UTF-8 as U+FFFD. Neither is changed on disk.

`EditorViewController` keeps its text view and gains `large: LargeEditor?`. When it is set, that is what is shown, and every caller that reads
or changes text asks it first. Reading `text` of a large document is a programming error (an assertion), and the classic save path refuses one. Moving a document
to another window moves the `LargeDocument` object.

### Long operations

Find, Replace All, Go To (while indexing) and Save call one helper, `ModalProgress.run`: work runs on a background queue; if it takes over a
quarter of a second a small panel with a progress bar and Cancel appears. Callers stay synchronous, as the save and close flows need.
The result is polled by a timer in the common run loop modes, not sent to the main queue: menu actions run inside a main queue block, where a nested
modal loop never gets main queue work.

- **Find** matches bytes. Case-insensitive search folds single characters (é and É), not ß and SS. A `\n` in the query means the file's
  own line break. Searched in parallel chunks, the nearest match wins; overlapping candidates are resolved in one serial pass.
- **Replace All** is one undo step and adds pieces, not text. Above 500,000 matches it refuses and says so
  (a million pieces is where an edit starts to cost milliseconds).
- **Save** streams to a temporary file beside the target and renames it, as atomically as today, after checking free space. Permissions and
  extended attributes are kept. Symbolic links are followed and read-only files refused, as today. Cancel or an error leaves the file untouched.

### The file changing while it is open

- **Not edited:** reloaded in place with the scroll position kept, once the file has settled. A file that only grew (a log being written) is picked up at once, and
  only the new part is indexed.
- **First edit:** the app takes an APFS clone of the open file (instant, no extra space) into the crash-recovery folder and reads from that, so nothing
  another program does can alter what the pieces point to. Where a clone is impossible (another volume or file system) it makes a full copy, with progress.
  If there is no room for one, the edit is refused and says why. The file's stamp is checked before and after; if it changed since it was opened, the file is
  reloaded and that edit is dropped.
- **Saving** never touches the clone, so undo works across saves; the document takes the saved file's new stamp, so its own save is not seen as an outside change.
  Saving over a file that something else changed asks first.

### Crash recovery

An edited large file keeps a journal beside its clone: the added bytes (only ever appended) and the piece list. The added bytes are written and synced first, then the
piece list replaces the old one atomically, so a crash between the two leaves the older journal valid; a list that points past the added bytes is rejected.
Written at most every two seconds (ten when there are many pieces), off the main thread. Saving deletes the journal; the clone lives until the document is closed. Clones left
without a journal are deleted at launch unless another running copy of the app has them locked.

### Encodings

| File | Large mode |
| --- | --- |
| UTF-8, with or without BOM | Yes. Invalid bytes are shown as U+FFFD and kept. |
| Windows-1252, Mac OS Roman | Yes. Typing a character the encoding lacks is refused with a message. |
| UTF-16 | No. Opens in the normal editor, slowly, as today. |

UTF-8 or not is decided from the first megabyte and again when the index has seen the whole file: not UTF-8 when it has more invalid sequences than valid multi-byte ones.
The first non-ASCII character typed waits for the index; after that the encoding no longer changes.

Line endings: LF, CRLF and (when a file has no LF at all) CR. Return types what the file uses. A lone CR in an LF file is shown as a control picture.

### Limits

The old contents of a saved file stay on disk until the document is closed. There is no size above which a large file becomes read-only: the cost of an edit depends on the number of edits, not on the file. Saving needs
free space for a second copy. Copying is limited to 256 MB at a time.

## Audit

A fresh reviewer attacked the first version of this design and its plan before any product code was written, with small experiments. What it found and what changed:

| # | Finding | Change |
| --- | --- | --- |
| 1 | Blocker: a progress panel fed through the main queue hangs when started from the in-window menu, which already runs inside a main queue block | Polled by a timer in the common modes; tested from inside such a block |
| 2 | Blocker: saving deleted the clone, so edits after the first save had no crash recovery | Saving deletes only the journal |
| 3 | Blocker: turning tabs off moved documents as `editor.text`, empty for a large file, and the next save would have written an empty file | The document object moves; `text` asserts; the classic save path refuses |
| 4 | Blocker: changing the encoding after indexing garbled characters already typed, and the rule was undefined | Rule defined; the first non-ASCII edit waits for the index and freezes it |
| 5 | Replace All at 2,000,000 matches: about 105 s of line counting, over 160 MB, slow keys | One sequential pass, smaller pieces, limit 500,000, binary journal |
| 6 | Line numbers could stay unknown for good after an undo or Replace All around the end of indexing | Unknown counts are filled whenever pieces are put back |
| 7 | Byte offsets given to input methods as UTF-16 ranges | The caret's row is exposed in UTF-16 |
| 8 | `CTTypesetterSuggestLineBreak` takes 16 to 74 ms for one long row | Cluster break plus our own scan for a space |
| 9 | The row rule gave phantom empty rows and wrong rows near a cut that moved back | Rule restated and tested at those places |
| 10 | The app's own save looked like an outside change; the first edit after a reload used an old offset; growing logs never reloaded | Own stamp, edit dropped, appended part indexed alone |
| 11 | Without a clone, an in-place change left edits that could not be saved anywhere | A full copy instead; "save refused" is gone |
| 12 | Locked files left clones that cannot be deleted; orphans after a crash; write order unstated | Flags cleared, clean-up at launch with a lock check, order stated |
| 13 | Chunked Replace All miscounted queries that overlap themselves (`aa`) | Serial pass over all candidates |
| 14 | CR or LF was decided from the first megabyte | Reopened with LF if one turns up and nothing was edited |
| 15 | One byte undefined in Windows-1252 blanked its row | Own byte table |
| 16 | The large view must be mounted as a subview, and first-responder callers were missing from the plan | Added to the plan |
| 17 | 50 rows of 16 KB of emoji take 930 ms | Grid halved to 8 KB; still slow for such files, listed as a limit |
| 18 | No accessibility | Basic support |

It also named seven planned tests that a broken implementation would pass; those are strengthened in the plan.

## Result and deviations

Every target above is met for a 1 GB log; the numbers are in `docs/large-files.md`. What differs from the plan:

- Clickable links and skin pictures were non-goals but cost little once rows were cached, so large files have them.
- Plugins got one call that works on large files, `n4m.editor.goToLine`, because NoteCode's Go to Line depended on the whole text.
- A row's width is measured with `CTLineGetTypographicBounds`. Asking for the place of its last character walks all carets, 10 ms for an 8 KB row, which made typing in a
  giant line take 212 ms per key. The row cache is limited by bytes as well as by count.
- Progress of the index reaches the main thread ten times a second, not once per batch: that had delayed the first idle moment of a 1 GB file by half a second.
- The caret and selection rules were checked by running the same random keys in both editors (`NOTEPAD_DO`). In the last runs 10 of 16 sequences of about 950 steps were
  identical to the end. The others first differ in a selection or caret place, never in the text, mostly where the ordinary text view itself is odd, for example Shift-Down making a selection smaller right after Shift-End.
