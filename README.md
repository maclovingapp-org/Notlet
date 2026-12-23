<p align="center">
  <a href="https://macloving.app/apps/notlet"><img src="docs/icon.png" width="128" height="128" alt="Notlet app icon"></a>
</p>

<h1 align="center">Notlet for Mac</h1>

<p align="center"><strong>A tiny scratchpad in your menu bar, one quick note per colored dot.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/notlet"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/notlet">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

Catch a thought the moment you have it, from any app, and find it exactly where you left it.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

Notlet lives in your menu bar as a row of colored dots, and each dot holds one note. Press Option-Space in any app, type, and press it again to get back to what you were doing.

It suits people who keep a running to-do list, a number they just heard or a half-written reply, and don't want a full notes app open for any of it.

Use it to:

- Get an idea down without leaving the app you're in
- Keep today's short lists one click away
- Get back text you cleared or overwrote by accident

## Features

- **Rich text or Markdown:** Switch any dot between formatted text and plain Markdown with Shift-Command-T.
- **Smart lists:** Type a dash, a number or brackets to start bullets, numbered lists or checklists.
- **Screenshots in notes:** Capture a region, a window or a whole display into the open note.
- **Send to Apple Notes:** Move a finished note into the Notes app with Shift-Command-N.
- **Automatic backups:** Keeps the last 50 versions of each dot plus a daily copy for 30 days, by default.
- **iCloud sync:** Optionally keep your dots in your own private iCloud.
- **Shortcuts actions:** Read, set, add to or clear a note, or capture a screenshot, from the Shortcuts app.
- **Desktop widgets:** Show one dot or all of them on your desktop, and click through to open it.
- **Pin or pop out:** Keep the panel above other windows, or open a dot as its own window.

## Install

1. [Download Notlet](https://macloving.app/download/notlet) from macloving.app.
2. Open the disk image and drag Notlet to Applications.
3. Open it. Notlet checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free and needs no account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon

### Permissions

| Permission | Why |
| --- | --- |
| Automation (Apple Notes), optional | Only if you turn on "Send instantly", so a new note goes to Notes without the share sheet. It never reads or changes your existing notes. |

## Privacy

- **Network:** Checks macloving.app for updates, and uses your own private iCloud if you turn on sync. There's no Macloving server.
- **Your data:** Your notes, screenshots and backups are stored on your Mac, in Notlet's own sandboxed folder, and in your private iCloud if you turn on sync. No analytics or tracking.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### Do my notes sync between Macs?

They can, through your own private iCloud, with no Macloving server. Sync is optional and needs iCloud signed in on each Mac. New installs choose during setup, where it's on by default; if you're updating, turn it on in Settings, under Sync.

### Do screenshots need the Screen Recording permission?

No. You choose what to capture in Apple's own screen picker, so macOS doesn't ask for it.

### Can I change the Option-Space shortcut?

Yes, in Settings, where you can also set a separate shortcut for screenshots.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/Notlet.git
cd Notlet
open Notlet.xcodeproj
```

Pick the **Notlet** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/Notlet/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [Capture Trio](https://macloving.app/apps/capture): Screenshots, annotations and screen recordings that stay on your Mac.
- [ChatBase](https://macloving.app/apps/chatbase): Messenger and Instagram messages in one Mac window.
- [ClipboardPop](https://github.com/maclovingapp-org/ClipboardPop): A fast, private clipboard history in your menu bar.
- [Laterly](https://github.com/maclovingapp-org/Laterly): Save links to read later, and keep a clean copy of every article on your Mac.

See [all apps](https://macloving.app/apps).

## License

Notlet is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and Notlet names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
