import SwiftUI

/// Card container used by all in-panel overlays (rename, link, confirmations, sync, shortcuts).
struct OverlayCard<Content: View>: View {
    @Environment(AppModel.self) private var model
    var width: CGFloat = 280
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.18)
                .contentShape(Rectangle())
                .onTapGesture { Motion.animate(Motion.fade) { model.overlay = nil } }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 12) { content }
                .padding(16)
                .frame(maxWidth: width)
                .notletGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(16)
                .onKeyPress(.escape) {
                    Motion.animate(Motion.fade) { model.overlay = nil }
                    model.editor.focusEditor()
                    return .handled
                }
        }
    }
}

struct RenameOverlay: View {
    @Environment(AppModel.self) private var model
    let dotID: UUID
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        OverlayCard {
            Text(String(localized: "Rename Dot")).font(.headline)
            TextField(String(localized: "Name"), text: $name, prompt: Text(String(localized: "Untitled")))
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(save)
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { close() }.buttonStyle(.glass).keyboardShortcut(.cancelAction)
                Button(String(localized: "Rename"), action: save).buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            name = model.dots.first { $0.id == dotID }?.name ?? ""
            focused = true
        }
    }

    private func save() {
        model.renameDot(dotID, to: name)
        close()
    }

    private func close() {
        Motion.animate(Motion.fade) { model.overlay = nil }
        model.editor.focusEditor()
    }
}

struct LinkOverlay: View {
    @Environment(AppModel.self) private var model
    let request: LinkRequest
    @State private var url = ""
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        OverlayCard(width: 320) {
            Text(request.url.isEmpty ? String(localized: "Add Link") : String(localized: "Edit Link")).font(.headline)
            TextField(String(localized: "Text"), text: $text).textFieldStyle(.roundedBorder)
            TextField(String(localized: "URL"), text: $url, prompt: Text(verbatim: "https://"))
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { model.applyLink(req, url: url) }
            HStack {
                if !request.url.isEmpty {
                    Button(String(localized: "Remove Link"), role: .destructive) { model.applyLink(req, url: nil) }
                        .buttonStyle(.glass)
                }
                Spacer()
                Button(String(localized: "Cancel")) {
                    Motion.animate(Motion.fade) { model.overlay = nil }
                    model.editor.focusEditor()
                }
                .buttonStyle(.glass).keyboardShortcut(.cancelAction)
                Button(String(localized: "Apply")) { model.applyLink(req, url: url) }
                    .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                    .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty || text.isEmpty)
            }
        }
        .onAppear {
            url = request.url
            text = request.text
            focused = true
        }
    }

    private var req: LinkRequest { var r = request; r.text = text; return r }
}

struct ConfirmOverlay: View {
    @Environment(AppModel.self) private var model
    let title: String
    let message: String
    let confirmTitle: String
    let action: () -> Void

    var body: some View {
        OverlayCard {
            Text(title).font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { Motion.animate(Motion.fade) { model.overlay = nil } }
                    .buttonStyle(.glass).keyboardShortcut(.cancelAction)
                Button(confirmTitle, role: .destructive, action: action)
                    .buttonStyle(.glassProminent).tint(.red).keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct SyncDetailsOverlay: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sync = model.sync
        OverlayCard(width: 320) {
            Label(sync.title, systemImage: sync.symbol).font(.headline)
            Text(sync.explanation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if sync.isMirroring {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow {
                        Text(String(localized: "Last sync")).foregroundStyle(.secondary)
                        Text(sync.lastSync.map { $0.formatted(.relative(presentation: .named)) } ?? String(localized: "Not yet"))
                    }
                    GridRow {
                        Text(String(localized: "Pending changes")).foregroundStyle(.secondary)
                        Text("\(sync.pendingLocalChanges)")
                    }
                }
                .font(.callout)
            }
            if !model.conflicts.isEmpty {
                Divider()
                Text(String(localized: "Resolved conflicts")).font(.subheadline.weight(.semibold))
                ForEach(model.conflicts.prefix(4)) { c in
                    HStack {
                        Text("\(c.dotName) · \(c.date.formatted(date: .omitted, time: .shortened))").font(.callout)
                        Spacer()
                        if let other = c.otherVersion {
                            Button(String(localized: "View other version")) { Task { await model.restore(other) } }
                                .buttonStyle(.glass).controlSize(.small)
                        }
                    }
                }
            }
            HStack {
                if case .notSignedIn = sync.state {
                    Button(String(localized: "Learn more")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")!)
                    }
                    .buttonStyle(.glass)
                }
                Spacer()
                Button(String(localized: "Sync Settings…")) {
                    model.overlay = nil
                    model.commands?.showSettings(pane: .sync)
                }
                .buttonStyle(.glass)
                Button(String(localized: "Done")) { Motion.animate(Motion.fade) { model.overlay = nil } }
                    .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// ⌘/ — every shortcut, grouped. Also shown in the menus.
struct CheatSheetOverlay: View {
    @Environment(AppModel.self) private var model

    static let groups: [(String, [(String, String)])] = [
        (String(localized: "Notlet"), [
            (String(localized: "Show / hide Notlet"), "⌥Space"), (String(localized: "Hide"), "Esc"),
            (String(localized: "Pin on top"), "⇧⌘P"), (String(localized: "Open as window / return"), "⌥⌘D"),
            (String(localized: "Size presets"), "⌥⌘1–4"), (String(localized: "Settings"), "⌘,"),
            (String(localized: "Keyboard shortcuts"), "⌘/"), (String(localized: "Quit"), "⌘Q"),
        ]),
        (String(localized: "Dots"), [
            (String(localized: "Go to dot 1–9"), "⌘1–9"), (String(localized: "Previous / next dot"), "⌘[  ⌘]"),
            (String(localized: "Previous / next dot"), "⌃⇧⇥  ⌃⇥"), (String(localized: "New dot"), "⌘N"),
            (String(localized: "Rename dot"), "⌘R"), (String(localized: "Delete dot"), "⌘⌫"),
            (String(localized: "Clear dot"), "⌥⌘⌫"),
        ]),
        (String(localized: "Formatting"), [
            (String(localized: "Rich / plain text"), "⇧⌘T"), (String(localized: "Bold"), "⌘B"), (String(localized: "Italic"), "⌘I"),
            (String(localized: "Underline"), "⌘U"), (String(localized: "Strikethrough"), "⇧⌘X"), (String(localized: "Link"), "⌘K"),
            (String(localized: "Checkbox"), "⇧⌘L"), (String(localized: "Divider"), "⇧⌘-"), (String(localized: "Indent / outdent"), "⇥  ⇧⇥"),
            (String(localized: "Bigger / smaller / actual size"), "⌘+  ⌘−  ⌘0"),
        ]),
        (String(localized: "Text"), [
            (String(localized: "Find"), "⌘F"), (String(localized: "Find & replace"), "⌥⌘F"),
            (String(localized: "Copy as Markdown"), "⇧⌘C"), (String(localized: "Emoji & symbols"), "⌃⌘Space"),
        ]),
        (String(localized: "Share"), [
            (String(localized: "Screenshot into note"), "⇧⌘5"), (String(localized: "Send to Apple Notes"), "⇧⌘N"),
            (String(localized: "Export"), "⇧⌘E"), (String(localized: "Import"), "⇧⌘I"), (String(localized: "Print"), "⌘P"),
        ]),
    ]

    var body: some View {
        OverlayCard(width: 520) {
            HStack {
                Text(String(localized: "Keyboard Shortcuts")).font(.headline)
                Spacer()
                Button {
                    Motion.animate(Motion.fade) { model.overlay = nil }
                } label: { Image(systemName: "xmark").frame(width: 14, height: 14) }
                .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(String(localized: "Close"))
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), alignment: .top)], alignment: .leading, spacing: 14) {
                    ForEach(Self.groups, id: \.0) { group in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.0).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                            ForEach(Array(group.1.enumerated()), id: \.offset) { _, row in
                                HStack {
                                    Text(row.0).font(.callout)
                                    Spacer(minLength: 8)
                                    Text(row.1 == "⌥Space" ? (model.settings.toggleHotkey?.displayString ?? String(localized: "Off")) : row.1)
                                        .font(.system(.callout, design: .rounded).weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 420)
        }
    }
}
