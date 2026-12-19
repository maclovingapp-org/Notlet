import SwiftUI

/// First-launch welcome: six short pages, skippable at any time, honest about permissions
/// (the only card is the optional Apple Notes one, and it never triggers a prompt by itself).
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    var onFinish: () -> Void
    @State private var page = 0
    @State private var forward = true
    @Namespace private var progressNS

    private let pageCount = 6

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                progress
                Spacer()
                Button(String(localized: "Skip")) { onFinish() }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 24)
            .padding(.top, 38)

            ZStack {
                content
                    .id(page)
                    .transition(transition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 36)

            HStack {
                if page > 0 {
                    Button(String(localized: "Back")) { go(-1) }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                }
                Spacer()
                Button(page == pageCount - 1 ? String(localized: "Open Notlet") : String(localized: "Continue")) {
                    if page == pageCount - 1 { onFinish() } else { go(1) }
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
            .padding(24)
        }
        .frame(width: 560, height: 620)
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .init("NotletDebugOnboardingNext"))) { _ in go(1) }
        #endif
        .glassEffect(.regular, in: .rect(cornerRadius: 0))
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))
    }

    private var transition: AnyTransition {
        guard Motion.isEnabled else { return .opacity }
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private func go(_ delta: Int) {
        forward = delta > 0
        Motion.animate(Motion.spring) { page = min(max(0, page + delta), pageCount - 1) }
    }

    /// Morphing progress capsule: the current step stretches into a pill.
    private var progress: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(0..<pageCount, id: \.self) { i in
                    Capsule()
                        .fill(i == page ? Color.accentColor : Color.primary.opacity(i < page ? 0.45 : 0.18))
                        .frame(width: i == page ? 26 : 8, height: 8)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .capsule)
        }
        .animation(Motion.spring, value: page)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Step \(page + 1) of \(pageCount)"))
    }

    @ViewBuilder private var content: some View {
        switch page {
        case 0: WelcomePage()
        case 1: DotsPage()
        case 2: PlacementPage()
        case 3: SyncPage()
        case 4: PermissionsPage { go(1) }
        default: ReadyPage()
        }
    }
}

private struct PageHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 26, weight: .semibold)).multilineTextAlignment(.center)
            Text(subtitle).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: 1. Welcome

private struct WelcomePage: View {
    @State private var assembled = false

    var body: some View {
        VStack(spacing: 34) {
            Spacer()
            HStack(spacing: 16) {
                ForEach(Array(DotColorID.defaults.enumerated()), id: \.offset) { i, color in
                    Circle()
                        .fill(color.color)
                        .frame(width: 22, height: 22)
                        .shadow(color: color.color.opacity(0.5), radius: 8)
                        .offset(x: assembled ? 0 : CGFloat([-120, 90, -60, 140, -150, 70, 110][i]),
                                y: assembled ? 0 : CGFloat([-80, 60, 110, -100, 40, -130, 90][i]))
                        .scaleEffect(assembled ? 1 : 0.3)
                        .opacity(assembled ? 1 : 0)
                        .animation(Motion.isEnabled ? .spring(response: 0.6, dampingFraction: 0.72).delay(Double(i) * 0.06) : nil,
                                   value: assembled)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .glassEffect(.regular, in: .capsule)
            .accessibilityHidden(true)
            PageHeader(title: String(localized: "Welcome to Notlet"),
                       subtitle: String(localized: "A tiny scratchpad in your menu bar: a few colored dots, one quick note in each."))
            Spacer()
        }
        .onAppear { assembled = true }
    }
}

// MARK: 2. Your dots

private struct DotsPage: View {
    @Environment(AppModel.self) private var model
    @State private var active = 0
    @State private var texts = Array(repeating: "", count: 7)

    var body: some View {
        @Bindable var s = model.settings
        VStack(spacing: 18) {
            PageHeader(title: String(localized: "Your dots"),
                       subtitle: String(localized: "Each dot is one note. Click a dot and type — it fills in when it has something. ⌘1…⌘9 jump between dots."))
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    ForEach(0..<7, id: \.self) { i in
                        let color = DotColorID.defaults[i].color
                        ZStack {
                            if i == active {
                                Circle().strokeBorder(color, lineWidth: 2).frame(width: 22, height: 22)
                            }
                            if texts[i].isEmpty {
                                Circle().strokeBorder(color, lineWidth: 1.5).frame(width: 12, height: 12)
                            } else {
                                Circle().fill(color).frame(width: 12, height: 12)
                            }
                        }
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                        .onTapGesture { Motion.animate { active = i } }
                        .accessibilityLabel(String(localized: "Demo dot \(i + 1)"))
                        .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glassEffect(.regular.interactive(), in: .capsule)
                TextField(String(localized: "Type something…"), text: $texts[active], axis: .vertical)
                    .lineLimit(3...4)
                    .textFieldStyle(.plain)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .textBackgroundColor).opacity(0.9)))
                    .frame(width: 330)
            }
            VStack(spacing: 6) {
                Text(String(localized: "Open Notlet from anywhere with")).font(.callout).foregroundStyle(.secondary)
                HotkeyRecorder(hotkey: $s.toggleHotkey, slot: .toggle)
            }
        }
    }
}

// MARK: 3. Menu bar & Dock

private struct PlacementPage: View {
    @Environment(AppModel.self) private var model

    enum Choice: CaseIterable { case menuBar, dock, both }

    var body: some View {
        VStack(spacing: 20) {
            PageHeader(title: String(localized: "Menu bar & Dock"),
                       subtitle: String(localized: "Choose where Notlet lives. You can change this any time in Settings."))
            HStack(spacing: 12) {
                ForEach(Choice.allCases, id: \.self) { choice in
                    let selected = current == choice
                    Button { apply(choice) } label: {
                        VStack(spacing: 10) {
                            PlacementPreview(choice: choice)
                            Text(title(choice)).font(.callout.weight(.medium))
                        }
                        .padding(12)
                        .frame(width: 150)
                        .glassEffect(selected ? .regular.tint(.accentColor.opacity(0.3)).interactive() : .regular.interactive(),
                                     in: .rect(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
            Text(current == .menuBar ? String(localized: "Look up in your menu bar — the three dots are Notlet.")
                 : current == .dock ? String(localized: "Notlet now shows in the Dock. Click it to open your dots.")
                 : String(localized: "Notlet is in both the menu bar and the Dock."))
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var current: Choice {
        let s = model.settings
        if s.showInMenuBar && s.showInDock { return .both }
        return s.showInDock ? .dock : .menuBar
    }

    private func apply(_ choice: Choice) {
        Motion.animate {
            model.settings.showInMenuBar = choice != .dock
            model.settings.showInDock = choice != .menuBar
        }
    }

    private func title(_ c: Choice) -> String {
        switch c {
        case .menuBar: String(localized: "Menu bar only")
        case .dock: String(localized: "Dock only")
        case .both: String(localized: "Both")
        }
    }
}

private struct PlacementPreview: View {
    let choice: PlacementPage.Choice
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Spacer()
                if choice != .dock {
                    MiniMenuBarGlyph(dot: .orange, size: 8)
                }
                RoundedRectangle(cornerRadius: 1).fill(.primary.opacity(0.35)).frame(width: 14, height: 4)
                RoundedRectangle(cornerRadius: 1).fill(.primary.opacity(0.35)).frame(width: 10, height: 4)
            }
            .padding(.horizontal, 6).frame(height: 12)
            .background(Color.primary.opacity(0.08))
            Spacer()
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.2)).frame(width: 12, height: 12) }
                if choice != .menuBar {
                    MiniAppIcon(size: 13)
                }
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
            .padding(.bottom, 4)
        }
        .frame(width: 120, height: 76)
        .background(RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [.blue.opacity(0.25), .purple.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}

// MARK: 4. iCloud

private struct SyncPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var s = model.settings
        VStack(spacing: 18) {
            Image(systemName: "icloud").font(.system(size: 44, weight: .light)).foregroundStyle(.tint)
                .accessibilityHidden(true)
            PageHeader(title: String(localized: "iCloud sync"),
                       subtitle: String(localized: "Your dots sync through the iCloud account already signed in on this Mac, straight into your private iCloud database. Notlet never sees your data — there is no Notlet server."))
            VStack(alignment: .leading, spacing: 10) {
                Toggle(String(localized: "Sync my dots with iCloud"), isOn: $s.syncEnabled)
                    .disabled(!PersistenceController.buildSupportsCloudKit)
                Text(String(localized: "With iCloud off, everything stays on this Mac and works the same."))
                    .font(.callout).foregroundStyle(.secondary)
                switch model.sync.state {
                case .notSignedIn:
                    Label(String(localized: "Not signed in to iCloud. Go to System Settings ▸ Apple Account ▸ iCloud ▸ iCloud Drive ▸ Apps syncing to iCloud Drive ▸ Notlet."),
                          systemImage: "person.crop.circle.badge.exclamationmark")
                        .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                default:
                    EmptyView()
                }
            }
            .padding(16)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
        }
    }
}

// MARK: 5. Permissions

private struct PermissionsPage: View {
    @Environment(AppModel.self) private var model
    var onNotNow: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            PageHeader(title: String(localized: "Permissions"),
                       subtitle: String(localized: "Notlet needs no special access to work. There’s one optional extra — skip it if you like."))
            NotesPermissionCard(notNow: onNotNow)
            Text(String(localized: "Nothing is requested unless you click “Allow…”. “Not now” is the default."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: 6. Ready

private struct ReadyPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let s = model.settings
        VStack(spacing: 22) {
            PageHeader(title: String(localized: "You’re ready"),
                       subtitle: String(localized: "Press this anywhere to open or hide Notlet:"))
            KeyCaps(hotkey: s.toggleHotkey)
            if let conflict = HotkeyConflicts.warning(for: s.toggleHotkey) {
                Label(conflict, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 400)
            }
            VStack(alignment: .leading, spacing: 8) {
                summary("menubar.rectangle", s.showInMenuBar && s.showInDock ? String(localized: "Menu bar and Dock")
                        : s.showInDock ? String(localized: "Dock only") : String(localized: "Menu bar only"))
                summary("icloud", model.sync.state == .needsTeam ? String(localized: "iCloud sync off")
                        : s.syncEnabled ? String(localized: "iCloud sync on") : String(localized: "iCloud sync off"))
                summary("note.text", s.notesInstantSend ? String(localized: "Send to Notes instantly")
                        : String(localized: "Send to Notes with the share sheet"))
                summary("keyboard", String(localized: "⌘/ shows every shortcut"))
            }
            .padding(16)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
        }
    }

    private func summary(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).font(.callout)
    }
}
