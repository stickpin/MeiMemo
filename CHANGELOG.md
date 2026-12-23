# Changelog

## Unreleased

- **The app icon follows macOS's Icon & widget style** (System Settings → Appearance: Default, Dark, Clear or Tinted), in the Dock, Finder, the app switcher and MeiMemo's own About, update and lock windows. The App icon setting and the Dock plug-in from 1.0.6 are gone; macOS before 26 shows the light icon. The icon is now built like MeiRadio's, so Clear shows a white symbol on glass and Tinted a white symbol on the tint colour, as in the other Mei apps.

## 1.0.6

- **App icon setting also while MeiMemo is closed:** if MeiMemo is kept in the Dock, the Dock shows the chosen icon (Automatic, Light or Dark) also when MeiMemo isn't running. Finder still shows the icon macOS chooses.

## 1.0.5

- **New app icon, in light and dark:** the stack of notes is bigger and the MEI text is gone, as in MeiSound. macOS shows the light or dark icon to match Light or Dark Mode, in the Dock, Finder and Launchpad.
- **App icon setting** (Settings → General): Automatic follows macOS; Light or Dark keeps the Dock and About icon in that version while MeiMemo runs.
- **Updates itself:** MeiMemo looks for a new version once a day and installs it when you agree (Install and Reopen). Check right away with MeiMemo > Check for Updates…; the daily check can be turned off there or in Settings → General. Install this version by hand once; later versions can then be installed from the app.

## 1.0.4

- **New find and replace bar** in MeiMemo's own look: both fields lined up under the note title, every match highlighted with a count ("2 of 4"), and switches for upper and lower case (Aa), whole words (W) and regular expressions (.*). Return and ⇧Return go through the matches, Esc closes the bar, and Replace All is a single step for ⌘Z.
- **Find the selected text:** select text in a note and press ⌘F, and the find bar looks for it right away. The new **Find and Replace…** (⌥⌘F) does the same with the replace field open.
- **⌘G and ⇧⌘G** go through the find bar's matches while it is open, also with the cursor in the find field.
- **⌘⌫ in the find bar** clears the field, as in any text field. Everywhere else it still deletes the note, after asking.
- **Fixed:** search highlights in the open note could stay after clearing the search, or not appear at all, until you switched notes.
- **Fixed:** text changed back with ⌘Z was not always saved, so the undone version could return later.

## 1.0.3

- **Fixed:** the Tags and Password tabs in Settings lost their icon and name while MeiMemo was locked.

## 1.0.2

- **Fixed: Touch ID didn't unlock** after an update. The key for Touch ID is now kept by the Mac's Secure Enclave instead of the keychain, so updates no longer break it and macOS no longer asks for keychain access. After updating, unlock once with the password; Touch ID works again from then on.

## 1.0.1

- **⌘⌫ deletes the note** (it asks first), also while you type in the editor. Archive moved to **⌃⌘A**, like in Mail.
- **The window comes back where you left it:** same screen, position and size. If that screen is gone, it opens centred on the main screen.
- **Deletion markers are cleaned up:** a deleted note leaves a tiny marker in iCloud so your other Macs delete it too. Markers are now removed after 30 days; choose 7, 14, 30, 60, 90 or 180 days or Never in Settings › Sync.
- **Settings:** every tab fits its content, with no scrolling.
- **Slim scroll bars** in the editor and the note list.
- **Fixed:** when an older version of a note arrived from another Mac while this Mac had a newer one, the newer one could stay unsynced until the next edit.

## 1.0

The first version.

- **Instant search across all notes:** one field searches every note at once (SQLite FTS5, trigram), ranked, with the matching line highlighted in the list and every match highlighted in the editor ("n of m matches", ⌘G / ⇧⌘G).
- **Sublime-like editor:** plain text in Menlo 10, Mariana colours in dark mode, line numbers, current-line band, find inside a note (⌘F), undo per note, autosave.
- **Organise:** pin (⌘P), archive (⌘⌫), delete (⌥⌘⌫), and your own tags with colours (Settings › Tags).
- **Password:** the notes database is encrypted (SQLCipher, AES-256); unlock with the password or Touch ID; locks when idle, on sleep, or with ⌃⌘L.
- **iCloud sync:** through iCloud Drive between your Macs, encrypted when the notes have a password.
- **Import:** File › Import Text Files… for .txt and .md files or whole folders.
- Light, dark or system appearance.
