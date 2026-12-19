import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(SettingsRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $router.pane) { pane in
                Label(pane.title, systemImage: pane.symbol).tag(pane)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(router.pane.title).font(.title2.weight(.semibold)).padding(.bottom, 2)
                    pane(router.pane)
                }
                .padding(24)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 620, minHeight: 420)
    }

    @ViewBuilder private func pane(_ pane: SettingsPane) -> some View {
        switch pane {
        case .general: GeneralPane()
        case .editor: EditorPane()
        case .dots: DotsPane()
        case .sync: SyncPane()
        case .backups: BackupsPane()
        case .appleNotes: AppleNotesPane()
        case .screenshots: ScreenshotsPane()
        case .privacy: PrivacyPane()
        }
    }
}

/// A titled group of settings rows on a glass card.
struct SettingsSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.headline) }
            VStack(alignment: .leading, spacing: 12) { content }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
            if let footer {
                Text(footer).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content
    var body: some View {
        HStack(alignment: .center) {
            Text(label)
            Spacer(minLength: 16)
            content
        }
    }
}

// MARK: - General

private struct GeneralPane: View {
    @Environment(AppModel.self) private var model
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginNeedsApproval = LoginItem.needsApproval

    var body: some View {
        @Bindable var s = model.settings
        SettingsSection(title: String(localized: "Startup")) {
            Toggle(String(localized: "Launch Notlet at login"), isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    LoginItem.set(on)
                    launchAtLogin = LoginItem.isEnabled || LoginItem.needsApproval
                    loginNeedsApproval = LoginItem.needsApproval
                }
            if loginNeedsApproval {
                Text(String(localized: "macOS needs you to allow Notlet in System Settings ▸ General ▸ Login Items."))
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        SettingsSection(title: String(localized: "Where Notlet lives"),
                        footer: String(localized: "At least one stays on, so you can always reach Notlet.")) {
            Toggle(String(localized: "Show in menu bar"), isOn: Binding(get: { s.showInMenuBar }, set: { v in
                s.showInMenuBar = v
                if !v && !s.showInDock { s.showInDock = true }
            }))
            Toggle(String(localized: "Show in Dock"), isOn: Binding(get: { s.showInDock }, set: { v in
                s.showInDock = v
                if !v && !s.showInMenuBar { s.showInMenuBar = true }
            }))
            Toggle(String(localized: "Color the menu bar icon with the active dot"), isOn: $s.tintMenuBarIcon)
        }
        SettingsSection(title: String(localized: "Keyboard shortcuts"),
                        footer: String(localized: "Global shortcuts use the standard macOS hotkey service — no Accessibility or Input Monitoring access.")) {
            SettingsRow(label: String(localized: "Show / hide Notlet")) { HotkeyRecorder(hotkey: $s.toggleHotkey, slot: .toggle) }
            SettingsRow(label: String(localized: "Capture screenshot into note")) { HotkeyRecorder(hotkey: $s.screenshotHotkey, slot: .screenshot) }
        }
        SettingsSection(title: String(localized: "Appearance")) {
            Picker(String(localized: "Appearance"), selection: $s.appearance) {
                Text(String(localized: "System")).tag(AppSettings.Appearance.system)
                Text(String(localized: "Light")).tag(AppSettings.Appearance.light)
                Text(String(localized: "Dark")).tag(AppSettings.Appearance.dark)
            }
            .pickerStyle(.segmented)
            Toggle(String(localized: "Animate the popover"), isOn: $s.animatePopover)
            Text(String(localized: "Animations are always off when Reduce Motion is on."))
                .font(.caption).foregroundStyle(.secondary)
            Toggle(String(localized: "Show word count footer"), isOn: $s.showFooter)
            Toggle(String(localized: "Hide the footer while typing"), isOn: $s.footerAutoHide).disabled(!s.showFooter)
            Toggle(String(localized: "Show dot names under the dots"), isOn: $s.showDotNames)
        }
        SettingsSection {
            HStack {
                Button(String(localized: "Show Welcome Again")) { model.commands?.showWelcome(nil) }
                Button(String(localized: "Keyboard Shortcuts")) { model.commands?.showCheatSheet(nil) }
            }
        }
    }
}

// MARK: - Editor

private struct EditorPane: View {
    @Environment(AppModel.self) private var model
    @State private var fontNames: [String] = []

    var body: some View {
        @Bindable var s = model.settings
        SettingsSection(title: String(localized: "Font")) {
            Picker(String(localized: "Font"), selection: $s.fontChoice) {
                Text(String(localized: "System")).tag(AppSettings.FontChoice.system)
                Text(String(localized: "Rounded")).tag(AppSettings.FontChoice.rounded)
                Text(String(localized: "Serif (New York)")).tag(AppSettings.FontChoice.serif)
                Text(String(localized: "Monospaced (SF Mono)")).tag(AppSettings.FontChoice.mono)
                Text(String(localized: "Other…")).tag(AppSettings.FontChoice.custom)
            }
            if s.fontChoice == .custom {
                Picker(String(localized: "Installed font"), selection: $s.customFontName) {
                    ForEach(fontNames, id: \.self) { name in
                        Text(name).font(.custom(name, size: 13)).tag(name)
                    }
                }
                .onAppear { if fontNames.isEmpty { fontNames = NSFontManager.shared.availableFontFamilies } }
            }
            SettingsRow(label: String(localized: "Size")) {
                Stepper(value: $s.fontSize, in: 9...36, step: 1) { Text("\(Int(s.fontSize)) pt").monospacedDigit() }
            }
            SettingsRow(label: String(localized: "Line height")) {
                Slider(value: $s.lineHeight, in: 1.0...2.2, step: 0.05).frame(width: 180)
                Text(s.lineHeight.formatted(.number.precision(.fractionLength(2)))).monospacedDigit().frame(width: 36)
            }
            Text(String(localized: "The quick brown fox jumps over the lazy dog. 敏捷的棕色狐狸。"))
                .font(Font(s.editorFont))
                .lineSpacing(s.editorFont.pointSize * (s.lineHeight - 1))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            Text(String(localized: "⌘+, ⌘− and ⌘0 change the size from the editor."))
                .font(.caption).foregroundStyle(.secondary)
        }
        SettingsSection(title: String(localized: "Text"),
                        footer: String(localized: "Plain-text dots show and store Markdown source. ⇧⌘T switches the current dot.")) {
            Toggle(String(localized: "New dots use rich text"), isOn: $s.defaultRichText)
            HStack {
                Button(String(localized: "Make All Dots Rich Text")) { model.setAllDots(richText: true) }
                Button(String(localized: "Make All Dots Plain Text")) { model.setAllDots(richText: false) }
            }
            Toggle(String(localized: "Detect links automatically"), isOn: $s.autoDetectLinks)
            Text(String(localized: "Spelling, smart quotes and text replacement follow System Settings ▸ Keyboard ▸ Text Input."))
                .font(.caption).foregroundStyle(.secondary)
        }
        SettingsSection(title: String(localized: "Smart bullets"),
                        footer: String(localized: "Type - , * , 1.  or [ ]  at the start of a line. Return continues the list, Return on an empty item ends it, Tab and ⇧Tab indent.")) {
            Toggle(String(localized: "Smart bullets and checklists"), isOn: $s.smartBullets)
            Picker(String(localized: "Bullet"), selection: $s.bulletGlyph) {
                ForEach(SmartBullets.glyphChoices, id: \.self) { g in Text(g).tag(g) }
            }
            .pickerStyle(.segmented)
            .disabled(!s.smartBullets)
        }
        SettingsSection(title: String(localized: "Dividers"), footer: String(localized: "⇧⌘- inserts the default style.")) {
            Picker(String(localized: "Default divider"), selection: $s.dividerStyle) {
                ForEach(DividerStyle.allCases) { style in
                    HStack {
                        Image(nsImage: DividerMenu.preview(style))
                        Text(style.title)
                    }
                    .tag(style)
                }
            }
        }
    }
}

// MARK: - Dots

private struct DotsPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsSection(title: String(localized: "Your dots"),
                        footer: String(localized: "Drag to reorder. Notlet is meant to stay tiny: up to 12 dots is comfortable, 20 is the limit.")) {
            List {
                ForEach(model.dots) { dot in
                    DotSettingsRow(dot: dot)
                }
                .onMove { source, destination in
                    guard let from = source.first else { return }
                    model.moveDot(from: from, to: destination > from ? destination - 1 : destination)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(height: CGFloat(min(model.dots.count, 9)) * 34 + 8)
            HStack {
                Button(String(localized: "Add Dot")) { model.addDot() }.disabled(model.dots.count >= NoteStore.hardCap)
                Button(String(localized: "Reset Dot Colors")) { model.resetDotColors() }
                Spacer()
                Text(String(localized: "\(model.dots.count) of \(NoteStore.hardCap)")).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

private struct DotSettingsRow: View {
    @Environment(AppModel.self) private var model
    let dot: DotState
    @State private var name = ""

    var body: some View {
        HStack(spacing: 10) {
            ColorPicker("", selection: Binding(get: { dot.color }, set: { color in
                model.setColor(dot.id, colorID: nil, customHex: NSColor(color).hexString)
            }), supportsOpacity: false)
            .labelsHidden()
            .frame(width: 44)
            .accessibilityLabel(String(localized: "Color for \(dot.displayName)"))
            TextField(String(localized: "Dot \(dot.index + 1)"), text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.renameDot(dot.id, to: name) }
                .onAppear { name = dot.name ?? "" }
                .onChange(of: dot.name) { _, new in name = new ?? "" }
            Text(dot.isEmpty ? String(localized: "Empty") : String(localized: "\(dot.wordCount) words"))
                .font(.caption).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
            Text(dot.isRichText ? String(localized: "Rich") : String(localized: "Plain"))
                .font(.caption).foregroundStyle(.secondary).frame(width: 36)
            Button {
                model.requestDelete(dot.id)
                model.showPanel()
            } label: { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless)
            .disabled(model.dots.count <= 1)
            .help(String(localized: "Delete dot"))
            .accessibilityLabel(String(localized: "Delete \(dot.displayName)"))
        }
    }
}

// MARK: - Sync

private struct SyncPane: View {
    @Environment(AppModel.self) private var model
    @State private var needsRelaunch = false

    var body: some View {
        @Bindable var s = model.settings
        let sync = model.sync
        SettingsSection(title: String(localized: "iCloud")) {
            Toggle(String(localized: "Sync with iCloud"), isOn: Binding(get: { s.syncEnabled }, set: { v in
                s.syncEnabled = v
                needsRelaunch = true
            }))
            .disabled(!PersistenceController.buildSupportsCloudKit)
            if needsRelaunch {
                HStack {
                    Text(String(localized: "Takes effect after Notlet restarts. Your notes stay on this Mac either way."))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Restart Now")) { Relauncher.relaunch() }
                }
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: sync.symbol).font(.title3).foregroundStyle(sync.dotColor).frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text(sync.title).font(.headline)
                    Text(sync.explanation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if sync.isMirroring {
                        Text(String(localized: "Last sync: \(sync.lastSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? String(localized: "not yet")) · Pending changes: \(sync.pendingLocalChanges)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if sync.isMirroring {
                Button(String(localized: "Sync Now")) {
                    model.editor.flushAll()
                    model.sync.refreshAccountStatus()
                    model.handleRemoteChange()
                }
            }
        }
        SettingsSection(title: String(localized: "Conflicts"),
                        footer: String(localized: "If two Macs change the same dot before syncing, the newer edit wins and both versions are saved to Backups. Text is never thrown away.")) {
            if model.conflicts.isEmpty {
                Text(String(localized: "No conflicts so far.")).foregroundStyle(.secondary)
            } else {
                ForEach(model.conflicts) { c in
                    HStack {
                        Text("\(c.dotName) — \(c.date.formatted(date: .abbreviated, time: .shortened))")
                        Spacer()
                        if let other = c.otherVersion {
                            Button(String(localized: "Restore Other Version")) { Task { await model.restore(other) } }
                        }
                    }
                }
            }
            if !model.sync.log.isEmpty {
                DisclosureGroup(String(localized: "Sync log")) {
                    Text(model.sync.log.joined(separator: "\n")).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }
    }
}

enum Relauncher {
    @MainActor
    static func relaunch() {
        let url = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        Task {
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
            NSApp.terminate(nil)
        }
    }
}

// MARK: - Apple Notes

private struct AppleNotesPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var s = model.settings
        SettingsSection(title: String(localized: "Sending"),
                        footer: String(localized: "By default Notlet uses the system share sheet for Notes, which needs no permission. The title is the note’s first line.")) {
            Toggle(String(localized: "Send instantly without confirmation"), isOn: Binding(get: { s.notesInstantSend }, set: { on in
                if on && model.permissions.notesAutomation != .allowed {
                    Task {
                        await model.permissions.requestNotesAutomation()
                        s.notesInstantSend = model.permissions.notesAutomation == .allowed
                    }
                } else {
                    s.notesInstantSend = on
                }
            }))
            SettingsRow(label: String(localized: "Folder for instant sends")) {
                TextField(String(localized: "Notes"), text: $s.notesFolder).frame(width: 180).textFieldStyle(.roundedBorder)
            }
            Toggle(String(localized: "Open Notes after sending"), isOn: $s.notesOpenAfterSending)
        }
        NotesPermissionCard()
    }
}

// MARK: - Screenshots

private struct ScreenshotsPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var s = model.settings
        SettingsSection(title: String(localized: "Capture"),
                        footer: String(localized: "Notlet uses the macOS content picker, so it never needs Screen Recording permission. For a region, pick a display, then drag. Screenshots are stored with the note (never on your Desktop) and sync with it.")) {
            Picker(String(localized: "Format"), selection: $s.screenshotFormat) {
                Text(String(localized: "Automatic (PNG, HEIC when large)")).tag(AppSettings.ScreenshotFormat.automatic)
                Text(verbatim: "PNG").tag(AppSettings.ScreenshotFormat.png)
                Text(verbatim: "HEIC").tag(AppSettings.ScreenshotFormat.heic)
            }
            Toggle(String(localized: "Downscale very large captures"), isOn: $s.screenshotDownscale)
            Toggle(String(localized: "Play the shutter sound"), isOn: $s.screenshotSound)
            Text(String(localized: "The sound also follows System Settings ▸ Sound ▸ Play user interface sound effects."))
                .font(.caption).foregroundStyle(.secondary)
            SettingsRow(label: String(localized: "Global shortcut")) { HotkeyRecorder(hotkey: $s.screenshotHotkey, slot: .screenshot) }
        }
    }
}

// MARK: - Privacy

private struct PrivacyPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsSection {
            Label(String(localized: "Notlet goes online only to check for updates and for iCloud (when sync is on). No analytics, no tracking, no crash reporters."),
                  systemImage: "lock.shield")
                .fixedSize(horizontal: false, vertical: true)
        }
        SettingsSection(title: String(localized: "What Notlet uses")) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Text(String(localized: "Feature")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(String(localized: "How")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(String(localized: "Permission")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                row(String(localized: "Global shortcut"), String(localized: "System hotkey service"), String(localized: "None"))
                row(String(localized: "Menu bar & floating panel"), String(localized: "Standard windows"), String(localized: "None"))
                row(String(localized: "Launch at login"), String(localized: "Login Items"), String(localized: "None"))
                row(String(localized: "Screenshots"), String(localized: "System content picker"), String(localized: "None"))
                row(String(localized: "Send to Apple Notes"), String(localized: "Share sheet"), String(localized: "None"))
                GridRow {
                    Text(String(localized: "Send instantly to Notes"))
                    Text(String(localized: "Apple Events (opt-in)")).foregroundStyle(.secondary)
                    StatusPill(status: model.permissions.notesAutomation)
                }
                row(String(localized: "iCloud sync"), String(localized: "Your iCloud account"), String(localized: "None"))
                row(String(localized: "Import / export"), String(localized: "Files you choose"), String(localized: "None"))
            }
            .font(.callout)
        }
        NotesPermissionCard()
    }

    private func row(_ a: String, _ b: String, _ c: String) -> some View {
        GridRow {
            Text(a)
            Text(b).foregroundStyle(.secondary)
            Text(c).foregroundStyle(.green)
        }
    }
}
