<p align="center">
  <img src="App/Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" height="128" alt="MeiMemo icon">
</p>

<h1 align="center">MeiMemo</h1>

<p align="center">A store for temporary notes on macOS, with instant search across all of them at once.
It replaces a Sublime Text window with fifty open tabs.</p>

<p align="center">
  <img src="Design/screenshot-dark.png" width="760" alt="MeiMemo in dark mode, searching for proxy">
</p>

## Requirements

- macOS 14 (Sonoma) or later
- To build: Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Building

```sh
xcodegen generate
xcodebuild -project MeiMemo.xcodeproj -scheme MeiMemo -configuration Debug -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/MeiMemo.app
```

The Xcode project is generated from `project.yml` and is not in git. GRDB.swift is fetched by Swift
Package Manager on the first build. The app is signed ad hoc, like the other Mei apps.

Notes live in `~/Library/Application Support/MeiMemo/MeiMemo.sqlite`. To try the app on another
database, start it with `-databasePath /path/to/file.sqlite`.

### App icon

`Design/make-icon.swift` draws the stack-of-notes glyph onto `Design/icon-base.png`, the tile and
"MEI" text shared with MeiRadio, MeiSound and MeiConnect, and writes every size into the asset
catalog. The glyph fills the same symbol box (x 258…765, y 325…744 on the 1024 px canvas) with the
same 52 px stroke and blue → red gradient as the other apps. `Design/AppIcon.svg` is the vector master.

```sh
swift Design/make-icon.swift                      # icon sizes into the asset catalog
swift Design/make-compare.swift Design/icon-compare.png MeiMemo=a.png MeiRadio=b.png ...
```

## Milestone 1 (this version)

- **Layout:** the note editor on the left, the note list on the right (340 pt, drag the divider to
  resize; the width is remembered). No sidebar.
- **Search:** one field searches every note at once. SQLite FTS5 with the trigram tokenizer finds any
  piece of text of 3 or more characters, ignoring case; shorter words fall back to `LIKE`. Several
  words must all be in the note. Results are ranked, each row shows the line with the match
  highlighted, and the matches are highlighted in the editor too, with "n of m matches" and
  previous/next buttons.
- **List:** All / Pinned / Archive with counts, tag chips (Work, Snippets, Personal) to filter. Pinned
  notes come first, then the most recently edited.
- **Editor:** plain text, Menlo 10 by default (Sublime's setting), line numbers, current-line band,
  undo kept per note, the standard find bar for searching inside a note, autosave 0.6 s after you
  stop typing (and when you switch notes or leave the app). A note left empty is dropped.
- **Status bar:** Line, Column, font and size, "Plain Text".
- **Appearance:** System, Light or Dark (Settings). Dark uses Sublime's Mariana colours.
- **Import:** File > Import Text Files… (⇧⌘I) takes .txt / .md files or whole folders, keeping
  each file's dates.

### Keyboard

| Keys | Action |
|---|---|
| ⌘N | New note |
| ⌘K | Search all notes |
| ⌘F | Find in the note while typing in it; otherwise search all notes |
| ↑ / ↓ in search | Move through the results |
| Return in search | Open the note at its first match |
| Esc in search | Clear the search |
| ⌘G / ⇧⌘G | Next / previous match |
| ⌘P | Pin / unpin |
| ⌘⌫ | Archive (while typing in the editor it keeps its usual meaning: delete to the start of the line) |
| ⌘1 / ⌘2 / ⌘3 | All / Pinned / Archive |
| ⌘= / ⌘- / ⌘0 | Bigger / smaller / default font size |
| ⌘, | Settings |

## Code layout

- `App/Sources/Database/DatabaseManager.swift`: the only code that uses SQLite (GRDB). Schema,
  migrations, FTS5 triggers, queries.
- `App/Sources/Model`: `Note`, `SearchQuery`, `AppModel` (window state, autosave), `Importer`.
- `App/Sources/Editor`: the NSTextView (TextKit 2) wrapper, line-number gutter, match highlights.
- `App/Sources/Views`: SwiftUI views (title bar, editor pane, list pane, search field).

## Next

1. **Lock:** encrypt the database with SQLCipher (GRDB built against SQLCipher; the key goes in the
   Keychain) and unlock with a password or Touch ID. Only `DatabaseManager` has to change to open
   the database with a key.
2. **iCloud sync:** CKSyncEngine with the user's private CloudKit database, one record per note,
   with the lock's encryption applied to note bodies before upload.
