import SwiftUI

struct FooterBar: View {
    @Environment(AppModel.self) private var model
    @State private var showNoSpaces = false

    var body: some View {
        HStack(spacing: 8) {
            Button { showNoSpaces.toggle() } label: {
                Text(countsText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Click to switch between characters with and without spaces"))
            .accessibilityLabel(countsText)
            Spacer(minLength: 4)
            Button { model.overlay = .syncDetails } label: {
                HStack(spacing: 4) {
                    Circle().fill(model.sync.dotColor).frame(width: 6, height: 6)
                    if case .syncing = model.sync.state {
                        Text(String(localized: "Syncing")).lineLimit(1)
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.sync.title)
            .accessibilityLabel(String(localized: "Sync status: \(model.sync.title)"))
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.tertiary)
                .help(String(localized: "Drag any edge to resize"))
                .accessibilityHidden(true)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 24)
        .notletGlass(in: Capsule())
    }

    private var countsText: String {
        let c = model.counts
        let chars = showNoSpaces ? c.charactersExcludingSpaces : c.characters
        let charLabel = showNoSpaces ? String(localized: "chars (no spaces)") : String(localized: "chars")
        if let sw = c.selectionWords, let sc = c.selectionCharacters {
            return String(localized: "\(sw) of \(c.words) words · \(sc) of \(chars) \(charLabel)")
        }
        return String(localized: "\(c.words) words · \(chars) \(charLabel)")
    }
}

struct ToastView: View {
    @Environment(AppModel.self) private var model
    let toast: Toast

    var body: some View {
        HStack(spacing: 10) {
            if let symbol = toast.symbol {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            }
            Text(toast.message)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(toast.actions) { action in
                Button(action.title) { model.performToastAction(action) }
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .notletGlass(in: Capsule())
        .onTapGesture { if toast.actions.isEmpty { model.dismissToast() } }
        .accessibilityElement(children: .combine)
    }
}

/// Glass tooltip shown after hovering a dot: name, words, last edited, sync state.
struct DotHoverCard: View {
    @Environment(AppModel.self) private var model
    let dot: DotState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(dot.color).frame(width: 8, height: 8)
                Text(dot.displayName).font(.system(size: 12, weight: .semibold))
            }
            Group {
                Text(dot.isEmpty ? String(localized: "Empty") : String(localized: "\(dot.wordCount) words"))
                Text(String(localized: "Edited \(dot.updatedAt.formatted(.relative(presentation: .named)))"))
                Label(model.sync.title, systemImage: model.sync.symbol)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .fixedSize()
        .notletGlass(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
