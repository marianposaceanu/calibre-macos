# Folio

A native macOS 27 library browser and manager for an existing Calibre library. Folio uses SwiftUI, AppKit and the Python runtime in the installed copy of Calibre. It keeps book files, covers and metadata in the library you already use.

## Run locally

Install Calibre in Applications, open your library once and quit Calibre. Build with the macOS 27 SDK and Swift Command Line Tools.

```bash
./scripts/build.sh
open .build/Folio.app
```

The build produces a locally signed app for the current Mac architecture. The first launch uses Calibre’s last selected library. macOS may ask for access to the folder that contains it. **File → Open Library** lets you select another existing folder containing `metadata.db`. Folio remembers the six most recently opened libraries.

## Browse

- **⌘F** searches titles, authors, tags, series, publishers, years, ISBNs and formats in memory. All words must match. Search ignores case and diacritics.
- **⌘0** clears filters. **⌘1** and **⌘2** switch between the cover grid and list. The grid button adjusts cover size.
- **⌘I** opens the inspector. Use the arrow keys to navigate the grid and Return or a double click to open a book.
- **⌘O** opens the preferred format with the Mac’s default application. The book chevron opens a specific format. Double-click, Return and **⌘O** prefer PDF, then EPUB, then the remaining formats (AZW3, MOBI, TXT and any others alphabetically). Change a file association in Finder using **Get Info → Open with → Change All**.
- **⌘R** reloads external changes. Filters and sorting use a local snapshot. Covers are downsampled on background workers with a 96 MiB memory cache.

The sidebar shows a flat tag list and Calibre User Categories made from tags. Select a group to see books matching any of its tags. Use its disclosure arrow to see individual tags. The filter menu includes missing covers, file formats and possible duplicates by title or ISBN.

## Manage books

Quit Calibre and its standalone content server before making library changes. Folio requests Calibre’s database lock for each write. Close any external book editor before modifying the same book.

- **⌘N** or drag files into the window to import books. Imports keep the originals and skip possible title duplicates. Review the import report.
- **⌘E** edits title, authors, publisher, series, ISBN, tags, rating and cover. Separate authors with a spaced ampersand and tags with commas. Edits update the Calibre catalog. The pencil icon opens the external Calibre book editor for EPUB or AZW3 contents.
- The conversion menu adds a new format through Calibre’s converter. Existing formats are preserved. **⌘S** exports a copy outside the library.
- **⌘Delete** asks before moving a book and its formats to Calibre’s temporary trash. Use **File → Restore Books** before Calibre expires the entry.

Keep a separate backup of your library. Multi-field changes and bulk imports can partially succeed. Refresh after an error before retrying.

## How it works

```text
SwiftUI window
    +-- search, sorting and filters --> in-memory index
    +-- thumbnails -----------------> ImageIO and NSCache
    +-- open -----------------------> macOS default application
    +-- library operations ---------> calibre-debug subprocess
                                         +-- database API
                                         +-- ebook-convert
```

Folio sends JSON over local pipes. It reads through Calibre’s read-only API and uses Calibre’s operations for writes. There is no separate book database or network listener. Device sync, embedded readers and Calibre GUI plugins are outside this app.

## Test

With Calibre closed, run `python3 Tests/bridge_test.py`. The test uses a temporary configuration folder and sample library. It exercises import, duplicate handling, metadata and covers, conversion, stale IDs, trash and restore.
