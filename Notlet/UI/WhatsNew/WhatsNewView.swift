import SwiftUI

/// Shown once per new marketing version. Content is this version's CHANGELOG.md section,
/// bundled at build time.
struct WhatsNewView: View {
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            AppIconBadge(size: 64)
                .padding(.top, 34)
            VStack(spacing: 4) {
                Text(String(localized: "What’s New in Notlet")).font(.title2.weight(.semibold))
                Text(String(localized: "Version \(AppInfo.version)")).font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        line
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
            }
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            .padding(.horizontal, 24)
            Button(String(localized: "Continue"), action: onClose)
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 24)
        }
        .frame(width: 460, height: 520)
        .background(.background.opacity(0.6))
    }

    private var lines: [AnyView] {
        let text = AppInfo.whatsNew.isEmpty ? String(localized: "- Bug fixes and improvements.") : AppInfo.whatsNew
        return text.split(separator: "\n", omittingEmptySubsequences: true).map { raw in
            let line = String(raw)
            if line.hasPrefix("### ") {
                return AnyView(Text(String(line.dropFirst(4))).font(.headline).padding(.top, 6))
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                let item = (try? AttributedString(markdown: String(line.dropFirst(2)))) ?? AttributedString(String(line.dropFirst(2)))
                return AnyView(HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(.tint).frame(width: 5, height: 5).offset(y: -2)
                    Text(item).fixedSize(horizontal: false, vertical: true)
                })
            }
            let para = (try? AttributedString(markdown: line)) ?? AttributedString(line)
            return AnyView(Text(para).foregroundStyle(.secondary))
        }
    }
}

/// The app icon rendered in SwiftUI (used in onboarding, What's New and About).
struct AppIconBadge: View {
    var size: CGFloat = 64
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage ?? NSImage())
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
