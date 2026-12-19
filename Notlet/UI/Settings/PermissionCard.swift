import SwiftUI

/// Explains one permission before macOS asks for it: why, what we can and cannot access, when
/// it's used, a button that triggers the system prompt, and a live status pill. When denied, it
/// expands into step-by-step fix instructions with an illustration drawn in SwiftUI.
struct PermissionCard: View {
    let symbol: String
    let title: String
    let why: String
    let canAccess: String
    let cannotAccess: String
    let whenUsed: String
    let status: PermissionCenter.Status
    let isRequesting: Bool
    var primaryTitle = String(localized: "Allow…")
    /// Optional "Not now" action (onboarding), shown as the default choice.
    var notNow: (() -> Void)?
    let request: () -> Void
    @State private var showFix = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.tint(.accentColor.opacity(0.25)), in: .rect(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(title).font(.headline)
                        Spacer()
                        StatusPill(status: status)
                    }
                    Text(why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 6) {
                row("checkmark.circle", String(localized: "Can access"), canAccess, .green)
                row("xmark.circle", String(localized: "Cannot access"), cannotAccess, .red)
                row("clock", String(localized: "When it’s used"), whenUsed, .secondary)
            }
            .font(.callout)
            HStack {
                if status == .denied {
                    Button(showFix ? String(localized: "Hide steps") : String(localized: "Fix it in System Settings")) {
                        Motion.animate { showFix.toggle() }
                    }
                    .buttonStyle(.glass)
                }
                Spacer()
                if let notNow, status == .notRequested {
                    Button(String(localized: "Not now"), action: notNow)
                        .buttonStyle(.glass)
                }
                if status != .allowed && status != .unavailable {
                    Button(action: request) {
                        if isRequesting { ProgressView().controlSize(.small) } else { Text(primaryTitle) }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(isRequesting || status == .denied)
                }
            }
            if showFix && status == .denied {
                FixInSystemSettings()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .onChange(of: status) { _, new in if new == .denied { showFix = true } }
    }

    private func row(_ symbol: String, _ label: String, _ text: String, _ color: Color) -> some View {
        GridRow {
            Label(label, systemImage: symbol).foregroundStyle(color).labelStyle(.titleAndIcon).font(.callout.weight(.medium))
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct StatusPill: View {
    let status: PermissionCenter.Status
    var body: some View {
        Text(status.title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
            .accessibilityLabel(String(localized: "Status: \(status.title)"))
    }

    private var color: Color {
        switch status {
        case .allowed: .green
        case .denied: .red
        case .notRequested: .secondary
        case .unavailable: .orange
        }
    }
}

/// Step-by-step fix for a denied Automation permission, with a schematic of the Settings pane.
struct FixInSystemSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                step(1, String(localized: "Open System Settings ▸ Privacy & Security ▸ Automation."))
                step(2, String(localized: "Find Notlet in the list and click it to expand."))
                step(3, String(localized: "Turn on the switch next to Notes."))
                step(4, String(localized: "Come back here — the status updates by itself."))
            }
            .font(.callout)
            Text(String(localized: "If Notlet isn’t in the list yet, press “Allow…” once and choose OK in the macOS dialog — that adds Notlet to the allow list."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            AutomationIllustration()
            Button(String(localized: "Open System Settings")) {
                NSWorkspace.shared.open(PermissionCenter.automationSettingsURL)
            }
            .buttonStyle(.glassProminent)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)").font(.caption.weight(.bold)).frame(width: 18, height: 18).background(Circle().fill(.tint.opacity(0.2)))
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A drawn (not screenshotted) sketch of Privacy & Security ▸ Automation, so it never goes stale.
struct AutomationIllustration: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.caption2)
                Text(String(localized: "Automation")).font(.caption.weight(.semibold))
            }
            .padding(8)
            Divider()
            HStack(spacing: 8) {
                MiniAppIcon(size: 16)
                Text(verbatim: "Notlet").font(.caption.weight(.medium))
                Spacer()
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(8)
            .background(Color.accentColor.opacity(0.1))
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4).fill(.yellow).frame(width: 16, height: 16)
                    .overlay(Image(systemName: "note.text").font(.system(size: 9)).foregroundStyle(.white))
                Text(verbatim: "Notes").font(.caption)
                Spacer()
                Capsule().fill(Color.accentColor).frame(width: 30, height: 17)
                    .overlay(alignment: .trailing) { Circle().fill(.white).padding(2) }
                    .overlay(alignment: .leading) {
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.red)
                            .offset(x: -18)
                    }
            }
            .padding(.leading, 30).padding(8)
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)))
        .frame(maxWidth: 320)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Illustration: in Automation settings, expand Notlet and turn on Notes."))
    }
}

/// The Apple Notes "Send instantly" permission card, shared by onboarding and Settings.
struct NotesPermissionCard: View {
    @Environment(AppModel.self) private var model
    var notNow: (() -> Void)?

    var body: some View {
        PermissionCard(
            symbol: "note.text",
            title: String(localized: "Apple Notes — Send instantly (optional)"),
            why: String(localized: "Lets “Send to Apple Notes” create the note directly, without the share sheet. Everything else in Notlet works without it."),
            canAccess: String(localized: "Create new notes in the Notes app, only when you send one."),
            cannotAccess: String(localized: "Read, change or delete any of your existing notes, or anything in other apps."),
            whenUsed: String(localized: "Only when you choose Send to Apple Notes with “Send instantly” turned on."),
            status: model.permissions.notesAutomation,
            isRequesting: model.permissions.isRequesting,
            notNow: notNow
        ) {
            Task {
                await model.permissions.requestNotesAutomation()
                if model.permissions.notesAutomation == .allowed { model.settings.notesInstantSend = true }
            }
        }
    }
}
