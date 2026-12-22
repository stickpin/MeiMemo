<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Design/icon-dark.png">
    <img src="Design/icon-light.png" width="128" height="128" alt="MeiMemo icon">
  </picture>
</p>

<h1 align="center">MeiMemo</h1>

<div align="center">
  
![Version](https://img.shields.io/github/v/release/stickpin/MeiMemo)
![Downloads](https://img.shields.io/github/downloads/stickpin/MeiMemo/total)

</div>

<p align="center">A store for temporary notes on macOS, with instant search across all of them at once.</p>

<p align="center">
  <img src="Design/screenshot-dark.png" width="760" alt="MeiMemo in dark mode, searching for proxy">
</p>

## Requirements

- macOS 14 (Sonoma) or later
- To build: Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Install

Download `MeiMemo-<version>.zip` from [Releases](https://github.com/stickpin/MeiMemo/releases), unzip
it and move `MeiMemo.app` to the Applications folder. The app is not notarized by Apple; if macOS
refuses to open a downloaded copy, remove the download mark once:

```sh
xattr -dr com.apple.quarantine /Applications/MeiMemo.app
```

**Updates:** from 1.0.5 on, MeiMemo looks for a new version once a day and installs it when you
agree (Install and Reopen; the open note is saved first). MeiMemo > Check for Updates… looks right
away. The daily check can be turned off in that menu or in Settings → General. Updates come over
HTTPS from the Mei apps' own update server, not from GitHub, and are only used when the download
matches the size and SHA-256 in `latest.json` and is a validly signed MeiMemo of that version.

## Making a release

Set `CFBundleShortVersionString` in `project.yml`, add a section for the version to `CHANGELOG.md`,
and run `scripts/release.sh`. It builds for Apple silicon and Intel and writes
`build/release/<version>/MeiMemo-<version>.zip`, the release notes and `latest.json`. Then tag
`v<version>` and create the GitHub release "MeiMemo <version>" with the zip and those notes. For
the update server, upload the zip to `https://meiapps.s3.eu-central-1.amazonaws.com/meimemo/` first,
then `latest.json`: installed copies see the new version as soon as `latest.json` is there.

## Building and installing

```sh
scripts/install.sh
```

This builds the Release version, puts it in /Applications/MeiMemo.app (quitting a running copy
first) and starts it. For a Debug build:

```sh
xcodegen generate
xcodebuild -project MeiMemo.xcodeproj -scheme MeiMemo -configuration Debug -derivedDataPath build/DerivedData build
```

The Xcode project is generated from `project.yml` and is not in git. `xcodegen generate` first runs
`scripts/fetch-grdb.sh`, which downloads GRDB.swift into `build/deps` and switches it to SQLCipher
(an encrypted SQLite), as GRDB's own Package.swift describes. The app is signed ad hoc, like the
other Mei apps; because SQLCipher is an embedded framework, library validation is turned off in
the entitlements.

Notes live in `~/Library/Application Support/MeiMemo/MeiMemo.sqlite` (and `vault.json` there when
they have a password).

### Debug-only options

- `-databasePath file.sqlite` and `-syncFolder folder`: use another database or sync folder.
- `-selfTest YES`: checks encryption, search and the sync file format on temporary files, then quits.
- `-snapshotPath out.png [-demoSearch text] [-snapshotQuit YES]`: renders the window into a PNG.
- `-testUnlock`, `-testSetPassword`, `-testChangePassword old:new`, `-testJoin`: scripted password
  steps for testing sync between two databases.
- `-updateServer http://127.0.0.1:port/`: look for updates on a local server. With `-snapshotPath`,
  `-testUpdate YES [-testUpdateInstall YES]` checks, saves a picture of the update window and
  installs. A Debug copy reopens after an update with the same arguments, so it stays on its test
  database.

### App icon

`swift Design/make-icon.swift` (from the repo root) draws the icon the same way as MeiSound's: an
Icon Composer document, `App/Resources/AppIcon.icon`, with a light and a dark background and the
stack-of-notes symbol on top, in the blue → red gradient of the other Mei apps. macOS shows the
light or dark icon to match Light or Dark Mode; Xcode compiles it (with an `.icns` for older macOS).
The script also writes the finished light and dark icons (`App/Resources/AppIconLight.png`,
`AppIconDark.png`) for the **App icon** setting, and the README pictures in `Design/`. While MeiMemo
is closed, a Dock tile plug-in (`DockTile/`, in `Contents/PlugIns`) draws the chosen icon for a
MeiMemo kept in the Dock; it reads the setting from MeiMemo's preferences, and MeiMemo tells it when
the setting changes. Nothing in the app bundle is changed, so its signature stays valid.

## Features

- **Layout:** the note editor on the left, the note list on the right (drag the divider to resize;
  the width is remembered). No sidebar.
- **Search:** one field searches every note at once. SQLite FTS5 with the trigram tokenizer finds any
  piece of text of 3 or more characters, ignoring case; shorter words fall back to `LIKE`. Several
  words must all be in the note. Results are ranked, each row shows the line with the match
  highlighted, and the matches are highlighted in the editor too, with "n of m matches" and
  previous/next buttons.
- **List:** All / Pinned / Archive with counts, and chips for your tags to filter. Pinned notes come
  first, then the most recently edited. Right-click a note to pin, tag, archive or delete it.
- **Tags:** your own names and colours in Settings › Tags (add, rename, recolour, reorder, delete).
- **Editor:** plain text, Menlo 10 by default (Sublime's setting), line numbers, current-line band,
  undo kept per note, the standard find bar for searching inside a note, autosave 0.6 s after you
  stop typing (and when you switch notes or leave the app). A note left empty is dropped.
- **Password:** Settings › Password. The database is encrypted with SQLCipher (AES-256) using a
  random key; the password (PBKDF2-SHA256, 600,000 rounds) only unwraps that key, so changing it is
  instant. Unlock with Touch ID, lock after 1/5/15/60 idle minutes, when the Mac sleeps or the
  screen locks, or with ⌃⌘L. If the password is forgotten, the notes cannot be recovered.
- **iCloud sync:** Settings › Sync. Notes go to iCloud Drive › MeiMemo, one small file per note
  (deletions too), and each Mac merges note by note: the most recent change wins. With a password
  the files are AES-GCM encrypted with the same key, and `vault.json` there lets another Mac join
  with the password; a password change on one Mac reaches the others. (CloudKit would need an Apple
  developer signature; MeiMemo is signed ad hoc.) Deletion markers are removed after 30 days by
  default (7–180 days or Never, Settings › Sync); a Mac that has not synced for longer could bring
  such a note back.
- **Appearance:** System, Light or Dark (Settings). Dark uses Sublime's Mariana colours.
- **Import:** File › Import Text Files… (⇧⌘I) takes .txt / .md files or whole folders, keeping
  each file's dates.

### Keyboard

| Keys | Action |
|---|---|
| ⌘N | New note |
| ⌘K | Search all notes |
| ⌘F | Find in the note while typing in it, starting with the selected text; otherwise search all notes |
| ⌥⌘F | Find and replace in the note, starting with the selected text |
| ↑ / ↓ in search | Move through the results |
| Return in search | Open the note at its first match |
| Esc in search | Clear the search |
| ⌘G / ⇧⌘G | Next / previous match (in the find bar also Return / ⇧Return) |
| ⌘P | Pin / unpin |
| ⌘⌫ | Delete the note, after asking |
| ⌃⌘A | Archive / move out of the archive |
| ⌘1 / ⌘2 / ⌘3 | All / Pinned / Archive |
| ⌘= / ⌘- / ⌘0 | Bigger / smaller / default font size |
| ⌃⌘L | Lock |
| ⌘, | Settings |

## Code layout

- `App/Sources/Database/DatabaseManager.swift`: the only code that uses SQLite (GRDB + SQLCipher).
  Schema, migrations, FTS5 triggers, queries, encrypting and decrypting the file.
- `App/Sources/Security`: the password vault, the keychain copy for Touch ID, locking.
- `App/Sources/Sync/SyncEngine.swift`: iCloud Drive sync.
- `App/Sources/Model`: `Note`, `Tag`, `SearchQuery`, `AppModel` (window state, autosave), `Importer`.
- `App/Sources/Editor`: the NSTextView (TextKit 2) wrapper, line-number gutter, match highlights.
- `App/Sources/Views`: SwiftUI views (title bar, lock screen, editor pane, list pane, search field).
- `App/Sources/App/Updater.swift` and `Model/UpdateInfo.swift`: updates, as in MeiRadio.
