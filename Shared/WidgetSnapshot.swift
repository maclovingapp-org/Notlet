import Foundation

/// A small, denormalized copy of the dots that the app writes to the App Group container so the
/// widget can render without opening the database (widgets have tight memory limits).
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public struct DotEntry: Codable, Sendable, Equatable, Identifiable {
        public var id: UUID
        public var index: Int
        public var name: String?
        public var colorID: String?
        public var customColorHex: String?
        /// First few non-empty lines, already stripped of Markdown syntax.
        public var preview: String
        public var isEmpty: Bool
        public var updatedAt: Date

        public init(id: UUID, index: Int, name: String?, colorID: String?, customColorHex: String?,
                    preview: String, isEmpty: Bool, updatedAt: Date) {
            self.id = id; self.index = index; self.name = name; self.colorID = colorID
            self.customColorHex = customColorHex; self.preview = preview; self.isEmpty = isEmpty
            self.updatedAt = updatedAt
        }

        public var displayName: String {
            if let name, !name.isEmpty { return name }
            let color = DotColorID(rawValue: colorID ?? "")?.localizedName ?? ""
            return String(localized: "Dot \(index + 1)", comment: "Default dot name; number") + (color.isEmpty ? "" : " · \(color)")
        }
    }

    public var dots: [DotEntry]
    public var activeDotID: UUID?
    public var generatedAt: Date

    public init(dots: [DotEntry], activeDotID: UUID?, generatedAt: Date = .now) {
        self.dots = dots; self.activeDotID = activeDotID; self.generatedAt = generatedAt
    }

    public static let placeholder = WidgetSnapshot(
        dots: DotColorID.defaults.enumerated().map { i, c in
            DotEntry(id: UUID(), index: i, name: nil, colorID: c.rawValue, customColorHex: nil,
                     preview: i == 0 ? String(localized: "Groceries: oat milk, lemons, basil") : "",
                     isEmpty: i != 0, updatedAt: .now)
        },
        activeDotID: nil)

    /// Whether the widget would render `other` identically. Timestamps are ignored: the widget
    /// doesn't show them, so a save that changes nothing visible needn't reload any timeline.
    public func rendersSame(as other: WidgetSnapshot) -> Bool {
        guard activeDotID == other.activeDotID, dots.count == other.dots.count else { return false }
        return zip(dots, other.dots).allSatisfy { a, b in
            var b = b
            b.updatedAt = a.updatedAt
            return a == b
        }
    }

    // MARK: Storage

    public static func load() -> WidgetSnapshot? {
        guard let url = SharedContainer.snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Writes atomically. Returns `false` when there is no App Group container.
    @discardableResult
    public func save() -> Bool {
        guard let url = SharedContainer.snapshotURL else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .secondsSince1970
            enc.outputFormatting = [.sortedKeys]
            try enc.encode(self).write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Plain preview text for widgets: drops Markdown markers, keeps the first `maxLines` lines.
    public static func preview(fromMarkdown markdown: String, maxLines: Int = 6) -> String {
        var lines: [String] = []
        // Scans only as far as needed: notes can be long, the preview is a few lines.
        var rest = markdown[...]
        while !rest.isEmpty {
            let end = rest.firstIndex(of: "\n") ?? rest.endIndex
            let raw = rest[..<end]
            rest = end < rest.endIndex ? rest[rest.index(after: end)...] : rest[rest.endIndex...]
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "---" { continue }
            for prefix in ["### ", "## ", "# "] where line.hasPrefix(prefix) { line.removeFirst(prefix.count); break }
            if line.hasPrefix("- [ ] ") { line = "☐ " + line.dropFirst(6) }
            else if line.lowercased().hasPrefix("- [x] ") { line = "☑ " + line.dropFirst(6) }
            else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") { line = "• " + line.dropFirst(2) }
            line = line.replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "~~", with: "")
                .replacingOccurrences(of: "`", with: "")
                .replacingOccurrences(of: "<u>", with: "")
                .replacingOccurrences(of: "</u>", with: "")
            if line.hasPrefix("![") { line = "🖼" }
            lines.append(line)
            if lines.count >= maxLines { break }
        }
        return lines.joined(separator: "\n")
    }
}
