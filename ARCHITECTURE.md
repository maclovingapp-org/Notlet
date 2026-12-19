# Notlet architecture

Notlet is a macOS 26+ menu bar scratchpad: Swift 6 (strict concurrency), SwiftUI for UI, AppKit
where SwiftUI can't deliver (status item, non-activating panel, TextKit 2 editor). No third-party
packages.

```
Notlet/
├─ App/            main.swift, AppDelegate (status item, panel, hotkeys, services, URL scheme),
│                  AppModel (the one @Observable state), AppCommands (menu/toolbar/Services target),
│                  MainMenu, WindowManager, StatusItemController, LaunchMetrics, DebugAutomation (DEBUG)
├─ Core/Model      Dot / Note / Attachment (SwiftData), AppSettings, DotState, Toast…
├─ Core/Persistence PersistenceController (container, CloudKit switch, corrupt-store recovery),
│                  NoteStore (CRUD, merge/normalize), AttachmentStore (thumbnails), BackupStore
├─ Core/Sync       SyncMonitor (status UI), ConflictPolicy (pure, tested)
├─ Core/Text       Markdown parser/serializer, AttributedMarkdown bridge, RichTextCodec (storage RTF),
│                  SmartBullets (pure state machine), TextStyler, Typography, Attachments, TextCounter
├─ Core/Capture    ScreenshotService (picker + one-frame stream + region overlay), ImageEncoder
├─ Core/Export     AppleNotesExporter (share service / opt-in Apple Events + HTML), FileTransfer
├─ Core/System     Hotkey + HotkeyManager (Carbon), LoginItem, Permissions
├─ UI/Panel        NotletPanel, PanelController, PanelRootView
├─ UI/Editor       NotletTextView (TextKit 2), EditorPage, EditorController (save pipeline)
├─ UI/Dots, UI/Chrome (TopBar, Footer, Overlays, Motion, AdaptiveGlass), UI/Settings,
│  UI/Onboarding, UI/Backups, UI/WhatsNew
├─ Intents/        App Intents + AppShortcutsProvider
└─ Resources/      AppIcon.icon, Assets.xcassets, String Catalogs, entitlements
Shared/            Palette, NotletURL, WidgetSnapshot (compiled into app and widget)
NotletWidget/      WidgetKit extension (small: one dot, medium: all dots)
NotletTests/ NotletUITests/ Scripts/ Localization/ Config/
```

The Xcode project is generated from `project.yml` (XcodeGen) with folder-synchronized groups;
adding files needs no regeneration. The generated `Notlet.xcodeproj` is committed.

## Key decisions

**Editor = `NSTextView` on TextKit 2.** Built on an explicit `NSTextContentStorage` +
`NSTextLayoutManager` stack; nothing touches `layoutManager`, so it never falls back to TextKit 1.
Each dot gets its own lazily created page (scroll view, text view, `UndoManager`), kept alive so
switching is instant and undo survives switching. Checkboxes, dividers and images are
`NSTextAttachment` subclasses rendered through `NSTextAttachmentViewProvider` views — TextKit 2 did
not draw the image-based path. Smart bullets (`SmartBullets`) are pure functions the text view
applies as undoable edits; they never run while an input method has marked text.

**Storage format.** `Note.rtfData` is real RTF (TextEdit opens it) written with stable proxy fonts
(Helvetica / Menlo at 12 pt), so heading, bold, italic and code semantics survive any font the user
picks later. Attachments and dividers are link-tagged placeholder text (RTF drops U+FFFC);
checkboxes are ☐/☑. `Note.plainText` is always the Markdown rendering (the source of truth for
plain-text dots) and feeds widgets, Shortcuts and backups. Every conversion goes through one
semantic model (`MDBlock`/`MDSpan`) so formatting has a single definition; round trips are tested.

**Saving.** Local-first. Edits mark the page dirty; 300 ms after the last keystroke the text is
snapshotted and encoded (RTF + Markdown) on a background task, then written on the main context.
Also flushed synchronously on dot switch, panel hide, app deactivate, sleep and quit. Backups are
debounced 2 s per dot. Counts are computed off the main thread, throttled to 10 Hz.

**Menu bar UI = `NSStatusItem` + custom `NSPanel`**, not `MenuBarExtra`, which can't pin, stay
non-activating, resize freely or detach. The panel is borderless + non-activating with its own
edge/corner resize handles (`NSCursor.frameResize` cursors), a single `NSGlassEffectView` sheet
(corner radius 22) hosting one `NSHostingView` that is created once and moved — never rebuilt —
between the popover and the detached window. Level is just below menus when unpinned and
`.floating` when pinned; `collectionBehavior` includes `.canJoinAllSpaces` + `.fullScreenAuxiliary`.
Key equivalents work while another app is active because the panel forwards unhandled key
equivalents to the main menu.

**Glass hierarchy.** Content (the editor) sits on a 92 % opaque text-background surface
(97 % pinned, 100 % under Reduce Transparency). The dot bar, the action group, the ⋯ button, the
footer, toasts and overlay cards float above it as glass, all in one `GlassEffectContainer` for the
top bar. Buttons inside a glass group have no glass of their own (no glass on glass).
`AdaptiveGlass` swaps glass for a solid material with the same shapes under Reduce Transparency and
adds borders under Increase Contrast. All animation goes through `Motion`, which Reduce Motion and
Settings ▸ Animate the popover switch off in one place.

**Detached window.** A normal titled window. On macOS 26 the title bar's edge effect draws over
content placed under it, so the glass top bar sits just below a standard, transparent title bar.

**Global hotkeys = Carbon `RegisterEventHotKey`** — no Accessibility or Input Monitoring. Never
`NSEvent.addGlobalMonitorForEvents` or `CGEventTap`. The recorder unregisters the hotkeys while
recording, rejects modifier-only and modifier-less chords and refuses system-reserved chords.
Carbon lets several apps register the same chord and delivers it to only one of them, so a
conflict can't be detected by registering; instead Notlet warns (onboarding and Settings) when an
app that claims ⌥Space by default — ChatGPT, Alfred, Raycast — is running.

**State.** One `@Observable` `AppModel` in the SwiftUI environment. App Intents receive it through
`AppDependencyManager`. System services (status item, panel, hotkeys, windows) are owned by
`AppDelegate`. URLs that arrive before launch finishes (e.g. a widget click that launched the app)
are queued.

## Screenshots without Screen Recording (verified empirically, macOS 27.0)

| Route | Result |
|---|---|
| `/usr/sbin/screencapture -i` via `Process` from the sandboxed app | **Triggers the Screen Recording prompt.** Not used. |
| `SCContentSharingPicker` → `SCScreenshotManager.captureImage` | No prompt, but fails with −3801 “user declined TCCs”. |
| `SCContentSharingPicker` → `SCStream` with the picked filter, first complete frame, stop | **Works, no prompt**, `CGPreflightScreenCaptureAccess()` stays `false`. Used. |

Window and display capture use the picker directly. Region capture picks a display, freezes one
frame and shows Notlet's own full-screen overlay (dimmed backdrop, crosshair, live pixel size,
Esc cancels, Return takes the whole display), then crops. The panel hides before capture and comes
back after. Images are stored as PNG, or HEIC when the PNG would exceed 2 MB, capped at 8 MB, in
`Attachment.cloudAssetData` (external storage, synced as a CloudKit asset); the text view only holds
downsampled thumbnails (ImageIO, 2× display width). Thumbnails load off the main thread: a
`@ModelActor` (`ThumbnailLoader`) reads the data through its own context, at most two decodes run at
once (unbounded parallelism doubled peak memory), and the text opens immediately with placeholders
sized to the image, swapped for the thumbnail by a plain attribute change (no undo entry, no save).
Quick Look / Save use a copy in `Caches/Attachments/<attachment-id>/`, pruned after a day.

## iCloud sync

SwiftData with `ModelConfiguration(cloudKitDatabase: .private("iCloud.<bundle-id>"))`, enabled only
when the build carries the iCloud entitlement (`Info.plist ▸ NotletCloudKitEnabled`, derived from
the signing mode: always on in Release, chosen in `Config/Local.xcconfig` for Debug — see README ▸
Signing and sync setup) and the user
leaves sync on. Models
follow CloudKit rules (all optional/defaulted, optional inverse relationships, no unique
constraints). `NoteStore.normalize()` merges dots that share an id and renumbers `order`.

On `NSPersistentStoreRemoteChange`, each open page is reconciled with `ConflictPolicy`: remote
changes from another Mac are applied when there are no local edits; if both sides changed, the
newer edit wins **and both versions are written to Backups** with a “Conflict resolved — view other
version” toast. Text is never discarded. Each install seeds its own default dots, so
`NoteStore.removeDuplicateDefaultDots()` removes untouched ones when an older dot has the same color.
If a dot is deleted elsewhere while its text is open here, that text goes to Backups. Installs from
before sync stay off until the person turns it on (`AppSettings`, `syncChoiceMade`). `SyncMonitor` shows idle / syncing / offline / not signed
in / error from CloudKit events, account-change notifications and `NWPathMonitor` — no polling.

On macOS there is no “Background Modes” capability; CloudKit change pushes only need the
`aps-environment` entitlement, which the team build includes.

**Not verified:** the CloudKit path has never run against the real container, between two Macs or
with the production schema. Everything above sync (local store, conflict policy, backups) is
tested.

## Widget

WidgetKit extension reading `widget-snapshot.json` from the App Group container, written by the
app 1 s after changes from the saved note text (then `WidgetCenter.reloadAllTimelines()`;
timelines use `.never`). Snapshots that would render the same as the last one (only timestamps
changed) are not written, so most saves don't wake the widget. Builds without an App Group skip it. Small:
one dot (configurable via an App Intent); medium: all dots. Clicks open `notlet://dot/<id>`.
The App Group is team-prefixed (`<TeamID>.<bundle-id>`), which macOS allows without provisioning,
so any build signed with a certificate (including a free Personal Team) has a working widget. Xcode
refuses App Groups for ad hoc builds, so those show a setup message instead of notes.

## Apple Notes

Default: `NSSharingService(named: "com.apple.Notes.SharingExtension")` with the note as an
attributed string (images inline, checkboxes as ☐/☑, dividers as a line) — no permission. Opt-in
“Send instantly” uses Apple Events with an HTML body (bold/italic/underline/strike, links, code,
headings, lists, `<hr>`, images as data URLs). Notes’ HTML import cannot create native checklist
items, so checklists arrive as ☐/☑ lines.

## Versioning

`VERSION` is the single source of truth. The `Versioning` aggregate target runs
`Scripts/compute_version.sh` once per build (marketing version from `VERSION`; build number
`YYYYMMDDHHMM` UTC for Release, `YYYYMMDDHHMM.<commit count>` for Debug; `SOURCE_DATE_EPOCH` makes it
reproducible) and extracts this version's `CHANGELOG.md` section. Every product target then runs
`Scripts/stamp_version.sh`, which writes both values into its built `Info.plist` with PlistBuddy
before signing, so the app and widget always match. The app bundles the changelog section as
`WhatsNew.md` and shows it once per new marketing version. `Scripts/release.sh` bumps, writes the
changelog, commits, tags, archives and exports — locally only.

## Localization

All user-facing strings are `String(localized:)` / SwiftUI literals collected into String Catalogs
(`Localizable`, `InfoPlist`, `AppShortcuts`, `ServicesMenu`, plus the widget's). Translations for
12 languages live in `Localization/<lang>.json` (English source → translation) and
`Scripts/build_string_catalogs.py` regenerates the catalogs from an Xcode export. Translations are
machine-generated and have not been reviewed by native speakers; plural rules are not yet used
(counts use neutral “Words: N” style phrasing where the language needs it).

## Testing and verification

- `NotletTests` (Swift Testing, 42 tests): Markdown ⇄ rich text round trips (bold, italic,
  strike, underline, links, nested lists, checkboxes, dividers, code, headings, images, escapes,
  CJK, emoji), canonical RTF round trip, foreign rich-text sanitizing, smart bullets, counters,
  backup retention and dedupe, conflict policy, store seeding/merging/cap, hotkey validation,
  widget preview, URL routing.
- `Scripts/tests/test_versioning.sh`: version computation, monotonic build numbers, Debug
  numbering, invalid `VERSION`, Info.plist stamping, What's New extraction, bump logic.
- `NotletUITests`: launch → skip onboarding → open panel from the status item → type → ⌘2/⌘1 →
  relaunch → text persisted. It needs a quiet desktop (no other apps' windows over Notlet, no
  other UI-test runs); on the shared build machine XCUITest kept handling other apps' windows as
  interruptions and timed out, so the same flow was verified with the DEBUG automation hooks.
- `DebugAutomation` (DEBUG builds only, compiled out of Release): `notlet://debug/…` URLs that
  type, switch dots, open overlays, change appearance or size, capture, and dump the note, used to
  script `Verification/` screenshots without injecting system-wide keystrokes.
- `Scripts/verify.sh`: Release build, tests, and performance numbers (see README).

## Deviations from the brief (and why)

- **Region capture** needs one extra click (pick the display) because the permission-free route is
  the system picker; `screencapture -i` triggers the Screen Recording prompt from a sandboxed app.
- **Widget and iCloud** need a signing team (App Group and iCloud entitlements need a provisioning
  profile). Without one they degrade with an explanation instead of failing.
- **Checklists to Apple Notes** arrive as ☐/☑ text (Notes cannot import native checklists).
- **⇧⌘5** is also macOS’s own screenshot shortcut; if it is enabled in System Settings ▸ Keyboard ▸
  Keyboard Shortcuts ▸ Screenshots, macOS handles it first. Notlet's menu item, toolbar button,
  menu bar menu, App Intent and optional global hotkey always work.
- **No Dock badge.** The Dock icon is the plain app icon (no active-dot color badge), by request.
  The menu bar glyph — a note card with three dots, the first showing the active dot's color — carries that state.
- **Launch time** is measured in-process (kernel process start time → status item created) and
  emitted as an `os_signpost` interval; `xctrace` recording is optional in `verify.sh` because
  `xctrace --launch` resolves the app by name and fails when several Notlet builds are registered.
- **Reduce Transparency / Increase Contrast / Reduce Motion** were exercised with DEBUG-only
  in-app overrides rather than by changing the build machine's system settings.
