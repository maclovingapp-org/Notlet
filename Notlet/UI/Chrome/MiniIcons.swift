import SwiftUI

/// A tiny SwiftUI rendering of the app icon (cream square, note card with a dark dot bar), for
/// illustrations where the real icon would be too small or not yet registered.
struct MiniAppIcon: View {
    var size: CGFloat = 16

    var body: some View {
        let s = size
        ZStack {
            RoundedRectangle(cornerRadius: s * 0.22, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.965, green: 0.933, blue: 0.886),
                                              Color(red: 0.929, green: 0.886, blue: 0.824)],
                                     startPoint: .top, endPoint: .bottom))
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color(red: 0.173, green: 0.184, blue: 0.290))
                    .frame(height: s * 0.135)
                    .overlay {
                        HStack(spacing: s * 0.04) {
                            ForEach([Color(red: 0.298, green: 0.616, blue: 1), Color(red: 1, green: 0.478, blue: 0.42),
                                     Color(red: 0.655, green: 0.518, blue: 1), Color(red: 1, green: 0.761, blue: 0.294),
                                     Color(red: 0.275, green: 0.788, blue: 0.478)], id: \.self) { c in
                                Circle().fill(c).frame(width: s * 0.065, height: s * 0.065)
                            }
                        }
                    }
                Rectangle().fill(.white)
            }
            .frame(width: s * 0.61, height: s * 0.7)
            .clipShape(RoundedRectangle(cornerRadius: s * 0.05, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: s * 0.03, y: s * 0.015)
        }
        .frame(width: s, height: s)
        .accessibilityHidden(true)
    }
}

/// The menu bar glyph (a note card with three dots, the first colored), drawn in SwiftUI for previews.
struct MiniMenuBarGlyph: View {
    var dot: Color = .orange
    var size: CGFloat = 12

    var body: some View {
        let s = size
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: s * 0.22, style: .continuous)
                .strokeBorder(Color.primary, lineWidth: max(1, s * 0.107))
            HStack(spacing: s * 0.022) {
                Circle().fill(dot).frame(width: s * 0.205, height: s * 0.205)
                Circle().fill(Color.primary).frame(width: s * 0.205, height: s * 0.205)
                Circle().fill(Color.primary).frame(width: s * 0.205, height: s * 0.205)
            }
            .offset(x: s * 0.17, y: s * 0.18)
            VStack(alignment: .leading, spacing: s * 0.08) {
                Capsule().fill(Color.primary.opacity(0.5)).frame(width: s * 0.54, height: s * 0.116)
                Capsule().fill(Color.primary.opacity(0.5)).frame(width: s * 0.65, height: s * 0.116)
            }
            .offset(x: s * 0.17, y: s * 0.5)
        }
        .frame(width: s, height: s)
        .accessibilityHidden(true)
    }
}
