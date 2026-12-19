import SwiftUI

/// Settings ▸ Backups: every automatic snapshot, with preview and one-click restore.
struct BackupsPane: View {
    @Environment(AppModel.self) private var model
    @State private var snapshots: [BackupSnapshot] = []
    @State private var selection: BackupSnapshot.ID?
    @State private var preview = ""
    @State private var filterDot: UUID?
    @State private var totalSize: Int64 = 0
    @State private var deletedDotNames: [UUID: String] = [:]

    var body: some View {
        @Bindable var s = model.settings
        SettingsSection(footer: String(localized: "Notlet saves a copy a couple of seconds after each change, keeping the newest \(s.backupRetentionCount) per dot plus one per day for \(s.backupRetentionDays) days. Copies are also made before clearing, deleting, restoring and resolving sync conflicts.")) {
            HStack {
                Picker(String(localized: "Dot"), selection: $filterDot) {
                    Text(String(localized: "All dots")).tag(UUID?.none)
                    ForEach(model.dots) { dot in Text(dot.displayName).tag(Optional(dot.id)) }
                }
                .frame(maxWidth: 240)
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)).foregroundStyle(.secondary)
                Button(String(localized: "Show in Finder")) {
                    try? FileManager.default.createDirectory(at: BackupStore.rootURL, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(BackupStore.rootURL)
                }
            }
            HSplitView {
                List(filtered, selection: $selection) { snap in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Circle().fill(color(for: snap.dotID)).frame(width: 7, height: 7)
                            Text(name(for: snap.dotID)).font(.callout.weight(.medium))
                        }
                        Text(snap.date.formatted(date: .abbreviated, time: .standard)).font(.caption).foregroundStyle(.secondary)
                        if snap.reason != .autosave {
                            Text(reasonTitle(snap.reason)).font(.caption2).foregroundStyle(.orange)
                        }
                    }
                    .tag(snap.id)
                }
                .frame(minWidth: 180, idealWidth: 200)
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView {
                        Text(preview.isEmpty ? String(localized: "Select a backup to preview it.") : preview)
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(preview.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                    HStack {
                        Spacer()
                        Button(String(localized: "Restore This Version")) {
                            guard let snap = selectedSnapshot else { return }
                            Task {
                                await model.restore(snap)
                                model.showPanel()
                                await reload()
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(selectedSnapshot == nil)
                    }
                }
                .frame(minWidth: 220)
                .padding(.leading, 8)
            }
            .frame(height: 300)
        }
        SettingsSection(title: String(localized: "Retention")) {
            SettingsRow(label: String(localized: "Newest copies kept per dot")) {
                Stepper("\(s.backupRetentionCount)", value: $s.backupRetentionCount, in: 5...500, step: 5).monospacedDigit()
            }
            SettingsRow(label: String(localized: "Daily copies kept for")) {
                Stepper(String(localized: "\(s.backupRetentionDays) days"), value: $s.backupRetentionDays, in: 1...365).monospacedDigit()
            }
        }
        .task { await reload() }
        .onChange(of: selection) { _, _ in Task { await loadPreview() } }
    }

    private var filtered: [BackupSnapshot] {
        guard let filterDot else { return snapshots }
        return snapshots.filter { $0.dotID == filterDot }
    }

    private var selectedSnapshot: BackupSnapshot? { snapshots.first { $0.id == selection } }

    private func reload() async {
        snapshots = await BackupStore.shared.list()
        totalSize = await BackupStore.shared.totalSize()
        if selection == nil { selection = filtered.first?.id }
        var names: [UUID: String] = [:]
        for id in Set(snapshots.map(\.dotID)) where !model.dots.contains(where: { $0.id == id }) {
            names[id] = await BackupStore.shared.dotName(for: id)
        }
        deletedDotNames = names
    }

    private func loadPreview() async {
        guard let snap = selectedSnapshot else { preview = ""; return }
        preview = await BackupStore.shared.contents(of: snap).markdown
    }

    private func name(for id: UUID) -> String {
        if let dot = model.dots.first(where: { $0.id == id }) { return dot.displayName }
        return (deletedDotNames[id] ?? String(localized: "Deleted dot")) + " " + String(localized: "(deleted)")
    }

    private func color(for id: UUID) -> Color {
        model.dots.first { $0.id == id }?.color ?? .secondary
    }

    private func reasonTitle(_ r: BackupSnapshot.Reason) -> String {
        switch r {
        case .autosave: ""
        case .conflictLocal: String(localized: "Sync conflict — this Mac’s version")
        case .conflictRemote: String(localized: "Sync conflict — other Mac’s version")
        case .beforeRestore: String(localized: "Before restoring a backup")
        case .beforeClear: String(localized: "Before clearing")
        case .beforeDelete: String(localized: "Before deleting the dot")
        }
    }
}
