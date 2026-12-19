# Working on Notlet

## Using Notlet

| | |
|---|---|
| Open / hide | ⌥Space (change it in Settings), click the menu bar dots, or the Dock icon |
| Switch dots | ⌘1–⌘9, ⌘[ ⌘], ⌃Tab ⌃⇧Tab, or click a dot |
| New / rename / delete a dot | ⌘N / ⌘R or double-click / ⌘⌫ — drag dots to reorder, right-click for more |
| Lists | Type `- `, `1. ` or `[ ] ` at the start of a line; Tab / ⇧Tab to nest |
| Rich ⇄ plain Markdown | ⇧⌘T |
| Screenshot into the note | ⇧⌘5 or the camera button |
| Send to Apple Notes | ⇧⌘N |
| Pin on top / open as window | ⇧⌘P / ⌥⌘D |
| Every shortcut | ⌘/ |

## Building

Requirements: Xcode 26 or later (built and tested with Xcode 27, Swift 6.4, macOS 27 SDK).

```bash
open Notlet.xcodeproj            # or:
xcodebuild -project Notlet.xcodeproj -scheme Notlet -configuration Release build
```

The project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen)
and uses folder-synchronized groups, so adding files needs no regeneration. After editing
`project.yml`, run `xcodegen`.

Without a developer team the build signs to run locally and everything works except iCloud sync
and the widget's note preview. With your Apple Development certificate (even a free Personal Team)
the widget works too; iCloud needs the paid program. See [Signing and sync setup](#signing-and-sync-setup).

Tests:

```bash
xcodebuild -project Notlet.xcodeproj -scheme Notlet -only-testing:NotletTests test
Scripts/tests/test_versioning.sh
```

## Signing and sync setup

Notlet has three signing modes, chosen in `Config/Local.xcconfig` (git-ignored; start from
`Config/Local.xcconfig.example`):

| Mode | `Local.xcconfig` | Signed with | Widget | iCloud sync |
|---|---|---|---|---|
| Ad hoc | *(no file)* | “Sign to Run Locally” | setup message | off |
| Personal | `DEVELOPMENT_TEAM` | your Apple Development certificate (a free Personal Team works) | ✓ | off |
| Team | `DEVELOPMENT_TEAM` + `NOTLET_ICLOUD_SETTING = YES` | Apple Development, Xcode-managed profile | ✓ | ✓ (paid program) |

Use Personal or Team for any build you keep: with a stable certificate, macOS remembers what you
allowed (Notes automation, the app's own data) across updates. Ad hoc builds get a new signature
every time, so macOS asks “Notlet differs from previously opened versions” after each update.

Your Team ID is in Xcode ▸ Settings ▸ Accounts. Switching an existing install from ad hoc to a
certificate shows that question **once**; choose Open Anyway.

### iCloud sync (paid Apple Developer Program)

1. In `Config/Local.xcconfig`, set `DEVELOPMENT_TEAM` and `NOTLET_ICLOUD_SETTING = YES`. If
   `com.macloving.Notlet` is taken, also set `NOTLET_BUNDLE_PREFIX = com.yourname`.
2. In Xcode, select the **Notlet** target ▸ **Signing & Capabilities**. In team mode the build uses
   `Notlet.entitlements`, which declares iCloud (CloudKit) with the container `iCloud.<bundle-id>`,
   push (`aps-environment`), and the App Group `<TeamID>.<bundle-id>`. Let Xcode register them
   (“Automatically manage signing”), or create the iCloud container at developer.apple.com ▸
   Certificates, Identifiers & Profiles ▸ Identifiers.
3. Open the project in Xcode once so it creates the provisioning profile, then build with
   `Scripts/release.sh --install`.
4. Settings ▸ Sync should say “Synced”. The development CloudKit schema is created on first launch;
   deploy it to production in the CloudKit Console before giving the app to others.

On each Mac: System Settings ▸ Apple Account ▸ iCloud must be signed in, and iCloud Drive ▸ Apps
syncing to iCloud Drive ▸ Notlet should be on.

## Measuring

```bash
Scripts/verify.sh            # Release build, tests, launch/panel/typing/memory/idle numbers
Scripts/verify.sh --trace    # also records an Instruments Logging trace (os_signpost)
```

Launch time is measured from the kernel's process start time to the status item being created
(signpost interval “Launch”, subsystem `com.macloving.Notlet`). `NOTLET_MEASURE=1` makes the app
report panel open times, memory and main-thread stalls; `NOTLET_BENCH=1` runs the text-engine
benchmark on a 20,000-word note.

## Documentation

- [ARCHITECTURE.md](../ARCHITECTURE.md) — design, storage format, sync, and deviations from the brief.
- [PERFORMANCE.md](../PERFORMANCE.md) — built-in benchmarks, how to run them, and measured results.
- [PERMISSIONS.md](../PERMISSIONS.md) — every permission-relevant API and the audit.
- [CHANGELOG.md](../CHANGELOG.md) — release notes (also shown in the app).

## Project layout

```
Notlet/            app target (App, Core, UI, Intents, Resources)
Shared/            code shared with the widget
NotletWidget/      WidgetKit extension
NotletTests/       unit tests          NotletUITests/  UI smoke test
Scripts/           version, release, verify, localization tooling
Localization/      translation tables (source → translation) for the String Catalogs
Config/            xcconfigs (Local.xcconfig is yours and git-ignored)
```
