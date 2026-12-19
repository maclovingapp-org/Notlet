# Permissions audit

Notlet is fully usable with **zero** permission prompts. Every API that touches a protected
resource is listed here; keep this table current when adding features.

| Need | Approach | System permission | Status |
|---|---|---|---|
| Global hotkey (⌥Space, optional screenshot hotkey) | Carbon `RegisterEventHotKey` (`HotkeyManager`) | none | required |
| Menu bar item, floating panel | `NSStatusItem`, non-activating `NSPanel` | none | required |
| Launch at login | `SMAppService.mainApp` | none (macOS may ask the user to approve it once in Login Items) | optional |
| Screenshots | `SCContentSharingPicker` (system-mediated) + one `SCStream` frame; own region overlay | none | optional |
| Send to Apple Notes | `NSSharingService` `com.apple.Notes.SharingExtension` (fallback: share picker) | none | optional |
| Send instantly to Notes | Apple Events (`NSAppleScript`) to `com.apple.Notes` | **Automation (Notes) — opt-in only** | optional |
| iCloud sync | SwiftData + private CloudKit database | none (uses the signed-in iCloud account) | optional, needs a team |
| Import / export / save image / print | `NSOpenPanel`, `NSSavePanel`, `NSPrintOperation` | none (user-selected files) | optional |
| Drops on dots, menu bar and Dock icons; Services | Drag and drop, `NSServices` | none | optional |
| Sync conflicts | In-app toast only | **no** notification permission | — |
| Widget | WidgetKit, reads a JSON snapshot in the App Group container | none | optional, needs a team |
| Shortcuts | App Intents running in the app process | none | optional |
| Updates | Sparkle via MaclovingKit (feed and downloads from macloving.app) | none | required |

**Forbidden and not used:** Accessibility, Input Monitoring, Screen Recording, Full Disk Access,
Location, Contacts, Calendar, Camera, Microphone, Bluetooth, Local Network, Notifications.
Notlet never installs event taps or global event monitors, and never reads the pasteboard except
when you paste or drop.

## Entitlements

Three entitlement files match the three signing modes (see README ▸ Signing and sync setup):
`Notlet-Local.entitlements` (ad hoc), `Notlet-Personal.entitlements` (your certificate, no
iCloud) and `Notlet.entitlements` (paid team).

| Entitlement | Why | Ad hoc | Personal | Team |
|---|---|---|---|---|
| `com.apple.security.app-sandbox` | Sandbox | ✓ | ✓ | ✓ |
| `com.apple.security.files.user-selected.read-write` | Import, export, save image | ✓ | ✓ | ✓ |
| `com.apple.security.network.client` | Update checks (Sparkle, macloving.app), CloudKit | ✓ | ✓ | ✓ |
| `com.apple.security.temporary-exception.mach-lookup.global-name` = `<bundle-id>-spks`, `-spki` | Sparkle's installer in the sandbox | ✓ | ✓ | ✓ |
| `com.apple.security.automation.apple-events` + temporary exception for `com.apple.Notes` | Opt-in “Send instantly” | ✓ | ✓ | ✓ |
| `com.apple.security.application-groups` = `<TeamID>.<bundle-id>` | Widget snapshot | — (needs a certificate) | ✓ | ✓ |
| `com.apple.developer.icloud-*`, `aps-environment` | CloudKit sync and change pushes | — | — | ✓ |

The App Group is team-prefixed: macOS allows it without a provisioning profile and never shows the
“access data from other apps” prompt for apps signed by that team.

**Signature stability.** Ad hoc builds get a new code signature every build, so macOS treats each
update as a different app: it re-asks for Automation (Notes) and shows “Notlet differs from
previously opened versions” before giving the new build its data. Personal and team builds share a
stable designated requirement (bundle ID + team), so approvals persist across updates.

Hardened Runtime is on. The widget extension has only the sandbox and App Group entitlements.

## How the “no prompts” claim was checked (2026-09-27, macOS 27.0, local build)

1. `screencapture -i` spawned from the sandboxed app **does** show the Screen Recording prompt —
   so it is not used. `SCContentSharingPicker` + a one-frame `SCStream` captured a full 3840×2160
   display with **no prompt** and `CGPreflightScreenCaptureAccess()` still `false`.
2. The Notes share extension reports `canPerform == true` without any prompt.
3. The Automation check (`AEDeterminePermissionToAutomateTarget(…, askUserIfNeeded: false)`) never
   prompts; only the “Allow…” button in the Notes permission card calls it with `true`.
4. Fresh-install run on the installed Release build (`/Applications/Notlet.app`, 1.0.0):
   `tccutil reset All com.macloving.Notlet`, then launch with a fresh store → onboarding with every
   default (Continue ×5, Open Notlet) → typing → global hotkey (show and hide) → Send to Apple Notes
   (share sheet opened, then cancelled). **No system permission dialog appeared** (checked with
   screenshots after each step), and `tccd`'s log for the whole run contains **no access request from
   Notlet**. The screenshot flow was verified the same way on the Debug build (identical code and
   entitlements) after `tccutil reset ScreenCapture`: picker → capture → image in the note, no prompt.

## If a permission was denied

Only “Send instantly” can be denied. Notlet then falls back to the share sheet and explains the fix
in Settings ▸ Privacy / Apple Notes: System Settings ▸ Privacy & Security ▸ Automation ▸ Notlet ▸
turn on Notes (deep link: `x-apple.systempreferences:com.apple.preference.security?Privacy_Automation`).
