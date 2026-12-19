import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration

struct WidgetDotEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Dot"))
    static let defaultQuery = WidgetDotQuery()
    var id: UUID
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct WidgetDotQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [WidgetDotEntity] {
        (WidgetSnapshot.load()?.dots ?? []).filter { identifiers.contains($0.id) }.map { WidgetDotEntity(id: $0.id, name: $0.displayName) }
    }

    func suggestedEntities() async throws -> [WidgetDotEntity] {
        (WidgetSnapshot.load()?.dots ?? []).map { WidgetDotEntity(id: $0.id, name: $0.displayName) }
    }
}

struct SelectDotIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Dot"
    static let description = IntentDescription("Pick which dot the widget shows. Leave empty to follow the active dot.")
    @Parameter(title: "Dot") var dot: WidgetDotEntity?
}

// MARK: - Timeline

struct NotletEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let dotID: UUID?

    /// `false` when the build has no App Group, so the widget can't read the app's data.
    var hasContainer: Bool { SharedContainer.groupURL != nil }
}

struct SingleDotProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NotletEntry { NotletEntry(date: .now, snapshot: .placeholder, dotID: nil) }

    func snapshot(for configuration: SelectDotIntent, in context: Context) async -> NotletEntry {
        NotletEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .placeholder, dotID: configuration.dot?.id)
    }

    func timeline(for configuration: SelectDotIntent, in context: Context) async -> Timeline<NotletEntry> {
        // The app reloads timelines whenever a note changes; no polling.
        Timeline(entries: [NotletEntry(date: .now, snapshot: WidgetSnapshot.load(), dotID: configuration.dot?.id)], policy: .never)
    }
}

struct AllDotsProvider: TimelineProvider {
    func placeholder(in context: Context) -> NotletEntry { NotletEntry(date: .now, snapshot: .placeholder, dotID: nil) }
    func getSnapshot(in context: Context, completion: @escaping (NotletEntry) -> Void) {
        completion(NotletEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .placeholder, dotID: nil))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NotletEntry>) -> Void) {
        completion(Timeline(entries: [NotletEntry(date: .now, snapshot: WidgetSnapshot.load(), dotID: nil)], policy: .never))
    }
}

// MARK: - Views

private func color(_ dot: WidgetSnapshot.DotEntry) -> Color {
    if let hex = dot.customColorHex, let c = NSColor(hex: hex) { return Color(nsColor: c) }
    return (DotColorID(rawValue: dot.colorID ?? "") ?? .neutral).color
}

struct SingleDotView: View {
    let entry: NotletEntry

    var body: some View {
        if let snapshot = entry.snapshot,
           let dot = snapshot.dots.first(where: { $0.id == entry.dotID }) ?? snapshot.dots.first(where: { $0.id == snapshot.activeDotID }) ?? snapshot.dots.first {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle().fill(color(dot)).frame(width: 10, height: 10)
                    Text(dot.displayName).font(.caption.weight(.semibold)).lineLimit(1)
                }
                if dot.isEmpty {
                    Text(String(localized: "Empty — click to write")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(dot.preview).font(.system(size: 12)).lineLimit(6).foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(NotletURL.dot(dot.id))
        } else {
            SetupView(hasContainer: entry.hasContainer)
        }
    }
}

struct AllDotsView: View {
    let entry: NotletEntry

    var body: some View {
        if let snapshot = entry.snapshot, !snapshot.dots.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(snapshot.dots.prefix(7)) { dot in
                    Link(destination: NotletURL.dot(dot.id)) {
                        HStack(spacing: 8) {
                            if dot.isEmpty {
                                Circle().strokeBorder(color(dot), lineWidth: 1.5).frame(width: 9, height: 9)
                            } else {
                                Circle().fill(color(dot)).frame(width: 9, height: 9)
                            }
                            Text(dot.name?.isEmpty == false ? dot.name! : "\(dot.index + 1)")
                                .font(.caption.weight(.semibold)).frame(width: 64, alignment: .leading).lineLimit(1)
                            Text(dot.isEmpty ? "—" : (dot.preview.split(separator: "\n").first.map(String.init) ?? ""))
                                .font(.caption).foregroundStyle(dot.isEmpty ? .tertiary : .secondary).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            SetupView(hasContainer: entry.hasContainer)
        }
    }
}

struct SetupView: View {
    let hasContainer: Bool
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "circle.grid.3x3.fill").font(.title2).foregroundStyle(.secondary)
            Text(hasContainer ? String(localized: "Open Notlet once to show your dots here.")
                 : String(localized: "The widget needs a build signed with a developer team. See README ▸ Sync setup."))
                .font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .widgetURL(NotletURL.show)
    }
}

// MARK: - Widgets

struct NotletSingleDotWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "NotletSingleDot", intent: SelectDotIntent.self, provider: SingleDotProvider()) { entry in
            SingleDotView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(String(localized: "Dot"))
        .description(String(localized: "The first lines of one dot. Click to open it."))
        .supportedFamilies([.systemSmall])
    }
}

struct NotletAllDotsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NotletAllDots", provider: AllDotsProvider()) { entry in
            AllDotsView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(String(localized: "All Dots"))
        .description(String(localized: "Every dot with its first line. Click a row to open that dot."))
        .supportedFamilies([.systemMedium])
    }
}

@main
struct NotletWidgets: WidgetBundle {
    var body: some Widget {
        NotletSingleDotWidget()
        NotletAllDotsWidget()
    }
}
