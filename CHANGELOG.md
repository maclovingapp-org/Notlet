# Changelog

All notable changes to Notlet. The newest version is first. `Scripts/release.sh` adds a section
here for each release; the section for the running version is shown once in the app as
“What’s New”.

## [1.3.1] - 2026-12-24

- Fixed cases where a recent edit, a synced note or an image could be lost.
- Typing in very long notes is much smoother.
- Links to programs now show in Finder instead of opening.
- Notlet tells you if a note couldn't be saved.
- Text files over 20 MB are added as links.

## [1.3.0] - 2026-11-07

- iCloud sync: your dots can now stay up to date across your Macs, through your own private iCloud.
- Already using Notlet? Sync stays off until you turn it on in Settings ▸ Sync.
- If two Macs change the same dot, the newer edit wins and both versions are kept in Backups.

## [1.2.1] - 2026-11-06

- A cleaner app icon: the heavy glass border around the rounded square is gone.

## [1.2.0] - 2026-11-06

- A new app icon: a little note with five colored dots, finished with a liquid glass edge.
- A new menu bar icon to match. It still shows the active dot's color, filled when the dot has text.

## [1.1.2] - 2026-11-04

- Now built for Apple silicon Macs.

## [1.1.1] - 2026-11-03

- Notlet now keeps itself up to date: choose Notlet ▸ Check for Updates… anytime.
- About Notlet opens a new About window with links to the website, support and the privacy policy.
- Report a Problem… in the Help menu takes you straight to Macloving support.
- Fixes update checks so future versions arrive automatically.

## [1.1.0] - 2026-11-03

- Notlet now keeps itself up to date: choose Notlet ▸ Check for Updates… anytime.
- About Notlet opens a new About window with links to the website, support and the privacy policy.
- Report a Problem… in the Help menu takes you straight to Macloving support.

## [1.0.5] - 2026-10-07

- Shape the panel window with a masked content view so its shadow is rounded
- Performance pass: off-main image thumbnails, cheaper saves, capture fixes

## [1.0.4] - 2026-10-07

- Save before quitting when terminated with SIGTERM (kill/pkill, reinstall)

## [1.0.3] - 2026-10-07

- Sign with your Apple Development certificate (personal team mode); softer dot colors; fix grey square shadow around the panel

## [1.0.2] - 2026-10-07

- New app icon (dot bar over a note card) and matching menu bar icon; plain Dock icon without the dot badge

## [1.0.1] - 2026-09-28

- Maintenance release.

## [1.0.0] - 2026-09-27

### Notes and dots
- A menu bar scratchpad with seven colored dots, one note each. Hollow when empty, filled when not.
- Add, rename (double-click or ⌘R), recolor, reorder (drag) and delete dots, up to 20.
- ⌘1–⌘9, ⌘[ / ⌘] and ⌃Tab / ⌃⇧Tab switch dots. Undo history survives switching.
- Hover a dot for its word count, last edit and sync state.

### Writing
- Rich text or plain Markdown per dot (⇧⌘T). Pasting Markdown renders it; ⇧⌘C copies Markdown.
- Smart bullets, numbered lists and clickable checklists, with Tab / ⇧Tab nesting.
- Eight divider styles (⇧⌘-), headings, links (⌘K), inline code, strikethrough.
- Live word and character counts, Find & Replace, zoom (⌘+ / ⌘− / ⌘0), any installed font.
- Import and export `.md`, `.rtf` and `.txt`. Print.

### Capture and share
- Screenshot a region, window or display straight into a note (⇧⌘5) — no Screen Recording permission.
- Send a dot, a selection, or all dots to Apple Notes. Optional one-click “Send instantly”.
- “Add to Notlet” in the Services menu; drop text or files on the menu bar icon, the Dock icon or a dot.
- Shortcuts actions: Get, Set, Append, Prepend and Clear Note Text, Show Notlet, Capture Screenshot.
- Desktop widgets for one dot or all dots.

### Your data
- iCloud sync across your Macs (with a developer signing team; see README ▸ Sync setup).
- Automatic backups of every change, with preview and one-click restore.
- No analytics, no tracking, no network access other than iCloud.

### Everywhere
- Liquid Glass design that respects Reduce Transparency, Increase Contrast and Reduce Motion.
- Pin on top, open as a window, four sizes plus free resizing, global shortcut (⌥Space).
- Menu bar, Dock, or both. Launch at login.
- English, Belarusian, Chinese (Simplified), French, German, Italian, Japanese, Korean, Polish,
  Portuguese (Brazil), Russian, Spanish and Ukrainian.
