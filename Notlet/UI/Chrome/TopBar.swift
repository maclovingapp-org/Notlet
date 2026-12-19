import SwiftUI

/// Dot bar + glass icon buttons, grouped in one `GlassEffectContainer` so they merge and morph.
struct TopBar: View {
    @Environment(AppModel.self) private var model
    var namespace: Namespace.ID

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                DotBar(namespace: namespace)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        actionGroup {
                            richButton; screenshotButton; notesButton
                            if !model.settings.isDetached { pinButton }
                        }
                        MoreMenu().glassEffectID("more", in: namespace)
                    }
                    if !model.settings.isDetached {
                        HStack(spacing: 8) {
                            actionGroup { pinButton }
                            MoreMenu().glassEffectID("more", in: namespace)
                        }
                    }
                    MoreMenu().glassEffectID("more", in: namespace)
                }
            }
        }
    }

    private var isRich: Bool { model.activeDot?.isRichText ?? true }

    /// Related actions share one glass capsule, like a toolbar group.
    private func actionGroup<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 0) { content() }
            .padding(.horizontal, 3)
            .frame(height: 30)
            .notletGlass(.regular.interactive(), in: Capsule())
            .glassEffectID("actions", in: namespace)
    }

    private var richButton: some View {
        GlassIconButton(symbol: isRich ? "textformat" : "number",
                        help: isRich ? String(localized: "Rich Text — switch to Plain (⇧⌘T)") : String(localized: "Plain Text — switch to Rich (⇧⌘T)"),
                        label: isRich ? String(localized: "Rich text. Switch to plain text") : String(localized: "Plain text. Switch to rich text")) {
            model.toggleRichText()
        }
    }

    private var screenshotButton: some View {
        GlassIconButton(symbol: "camera.viewfinder", help: String(localized: "Capture Screenshot (⇧⌘5)"),
                        label: String(localized: "Capture screenshot")) {
            model.commands?.captureScreenshot(nil)
        }
    }

    private var notesButton: some View {
        GlassIconButton(symbol: "note.text.badge.plus", help: String(localized: "Send to Apple Notes (⇧⌘N)"),
                        label: String(localized: "Send to Apple Notes")) {
            model.commands?.sendToNotes(nil)
        }
    }

    private var pinButton: some View {
        let pinned = model.settings.isPinned
        return GlassIconButton(symbol: pinned ? "pin.fill" : "pin",
                               help: pinned ? String(localized: "Unpin (⇧⌘P)") : String(localized: "Pin on Top (⇧⌘P)"),
                               label: pinned ? String(localized: "Unpin") : String(localized: "Pin on top"),
                               tint: pinned ? Color.accentColor : nil) {
            model.commands?.togglePin(nil)
        }
    }
}

/// An icon button inside a glass capsule group: no glass of its own (no glass on glass), just a
/// soft hover/press highlight.
struct GlassIconButton: View {
    let symbol: String
    let help: String
    let label: String
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint ?? .primary)
                .frame(width: 18, height: 18)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(CapsuleItemButtonStyle())
        .help(help)
        .accessibilityLabel(label)
    }
}

struct CapsuleItemButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 26, height: 24)
            .background {
                Capsule()
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : (hovering ? 0.07 : 0)))
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && Motion.isEnabled ? 0.92 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

struct MoreMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            let isRich = model.activeDot?.isRichText ?? true
            Button(isRich ? String(localized: "Switch to Plain Text") : String(localized: "Switch to Rich Text")) { model.toggleRichText() }
            Menu(String(localized: "Capture Screenshot")) {
                Button(String(localized: "Region…")) { model.commands?.capture(.region) }
                Button(String(localized: "Window…")) { model.commands?.capture(.window) }
                Button(String(localized: "Entire Display…")) { model.commands?.capture(.display) }
            }
            Button(String(localized: "Send to Apple Notes")) { model.commands?.sendToNotes(nil) }
            Button(String(localized: "Send All Dots to Apple Notes")) { model.commands?.sendAllToNotes(nil) }
            Divider()
            Button(String(localized: "Copy as Markdown")) { model.editor.activeTextView?.copyAsMarkdown(nil) }
            Button(String(localized: "Import…")) { model.commands?.importFile(nil) }
            Button(String(localized: "Export…")) { model.commands?.exportActive(nil) }
            Button(String(localized: "Print…")) { model.commands?.printActive(nil) }
            Divider()
            Menu(String(localized: "Size")) {
                ForEach(AppSettings.PanelSize.allCases) { preset in
                    Button(preset.title) { model.panel?.setSize(preset) }
                }
            }
            if !model.settings.isDetached {
                Button(model.settings.isPinned ? String(localized: "Unpin") : String(localized: "Pin on Top")) { model.commands?.togglePin(nil) }
            }
            Button(model.settings.isDetached ? String(localized: "Return to Menu Bar") : String(localized: "Open as Window")) {
                model.commands?.toggleDetach(nil)
            }
            Divider()
            Button(String(localized: "Clear All Text")) { model.clearDot() }
            Button(String(localized: "Clear All Dots…")) { model.overlay = .confirmClearAll }
            Divider()
            Button(String(localized: "Keyboard Shortcuts")) { model.overlay = .cheatSheet }
            Button(String(localized: "Settings…")) { model.commands?.showSettings(nil) }
            Button(String(localized: "Quit Notlet")) { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 18, height: 18)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .fixedSize()
        .help(String(localized: "More"))
        .accessibilityLabel(String(localized: "More actions"))
    }
}
