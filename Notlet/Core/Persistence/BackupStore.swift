import Foundation

/// One snapshot on disk.
struct BackupSnapshot: Identifiable, Hashable, Sendable {
    enum Reason: String, Sendable, CaseIterable {
        case autosave, conflictLocal = "conflict-local", conflictRemote = "conflict-remote", beforeRestore = "before-restore"
        case beforeClear = "before-clear", beforeDelete = "before-delete"
    }
    var id: String { markdownURL.lastPathComponent }
    var dotID: UUID
    var date: Date
    var reason: Reason
    var markdownURL: URL
    var rtfURL: URL?
    var isRichText: Bool { rtfURL != nil }
}

/// Which snapshots to keep: the newest `keepLast` per dot, plus the newest snapshot of each
/// calendar day for `keepDays` days. Conflict / safety snapshots are kept for `keepDays` days.
enum BackupRetention {
    struct Item: Hashable, Sendable {
        var id: String
        var date: Date
        var isSafetyCopy: Bool
    }

    static func itemsToDelete(_ items: [Item], now: Date, keepLast: Int, keepDays: Int,
                              calendar: Calendar = .current) -> Set<String> {
        let sorted = items.sorted { $0.date > $1.date }
        var keep = Set(sorted.prefix(keepLast).map(\.id))
        let cutoff = calendar.date(byAdding: .day, value: -keepDays, to: now) ?? now
        var seenDays = Set<DateComponents>()
        for item in sorted where item.date >= cutoff {
            let day = calendar.dateComponents([.year, .month, .day], from: item.date)
            if seenDays.insert(day).inserted { keep.insert(item.id) }
            if item.isSafetyCopy { keep.insert(item.id) }
        }
        return Set(sorted.map(\.id)).subtracting(keep)
    }
}

/// Writes rolling snapshots to `~/Library/Application Support/Notlet/Backups/<dot-id>/`
/// (inside the sandbox container). Each snapshot is a readable `.md` file plus, for rich-text
/// dots, the canonical `.rtf`. Never lose text: this is the trust contract.
actor BackupStore {
    static let shared = BackupStore()

    nonisolated static var rootURL: URL {
        PersistenceController.applicationSupportURL.appendingPathComponent("Backups", isDirectory: true)
    }

    private let fm = FileManager.default
    private var lastHash: [UUID: Int] = [:]

    // File-name timestamps, `yyyyMMdd'T'HHmmss.SSS` in UTC. Sendable format styles built once,
    // instead of a new DateFormatter for every name (listing parses every backup's name).
    private static let stampFormat: Date.FormatString =
        "\(year: .padded(4))\(month: .twoDigits)\(day: .twoDigits)T\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits).\(secondFraction: .fractional(3))"
    private static let stampStyle = Date.VerbatimFormatStyle(format: stampFormat, locale: Locale(identifier: "en_US_POSIX"),
                                                             timeZone: .gmt, calendar: Calendar(identifier: .gregorian))
    private static let stampParser = Date.ParseStrategy(format: stampFormat, locale: Locale(identifier: "en_US_POSIX"), timeZone: .gmt,
                                                        calendar: Calendar(identifier: .gregorian))

    nonisolated static func stamp(_ date: Date) -> String {
        stampStyle.format(date)
    }

    nonisolated static func parseStamp(_ s: String) -> Date? {
        try? stampParser.parse(s)
    }

    private func folder(for dotID: UUID) -> URL {
        let url = Self.rootURL.appendingPathComponent(dotID.uuidString, isDirectory: true)
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Writes a snapshot unless it is identical to the previous autosave for that dot.
    @discardableResult
    func write(dotID: UUID, dotName: String, markdown: String, rtf: Data?, reason: BackupSnapshot.Reason = .autosave,
               date: Date = .now, keepLast: Int = 50, keepDays: Int = 30) -> BackupSnapshot? {
        let hash = markdown.hashValue ^ (rtf?.hashValue ?? 0)
        if reason == .autosave {
            if lastHash[dotID] == hash { return nil }
            if lastHash[dotID] == nil {
                // First write this session: skip if it matches the newest snapshot on disk.
                if markdown.isEmpty { return nil }
                if let latest = list(dotID: dotID).first, contents(of: latest).markdown == markdown {
                    lastHash[dotID] = hash
                    return nil
                }
            }
        }
        let dir = folder(for: dotID)
        let base = Self.stamp(date) + (reason == .autosave ? "" : "-\(reason.rawValue)")
        let md = dir.appendingPathComponent(base + ".md")
        do {
            try Data(markdown.utf8).write(to: md, options: .atomic)
            var rtfURL: URL?
            if let rtf, !rtf.isEmpty {
                let url = dir.appendingPathComponent(base + ".rtf")
                try rtf.write(to: url, options: .atomic)
                rtfURL = url
            }
            let info = ["dotID": dotID.uuidString, "name": dotName]
            if let data = try? JSONSerialization.data(withJSONObject: info) {
                try? data.write(to: dir.appendingPathComponent("info.json"), options: .atomic)
            }
            if reason == .autosave { lastHash[dotID] = hash }
            prune(dotID: dotID, keepLast: keepLast, keepDays: keepDays)
            return BackupSnapshot(dotID: dotID, date: date, reason: reason, markdownURL: md, rtfURL: rtfURL)
        } catch {
            return nil
        }
    }

    func list(dotID: UUID? = nil) -> [BackupSnapshot] {
        let dirs: [URL]
        if let dotID {
            dirs = [Self.rootURL.appendingPathComponent(dotID.uuidString, isDirectory: true)]
        } else {
            dirs = (try? fm.contentsOfDirectory(at: Self.rootURL, includingPropertiesForKeys: nil)) ?? []
        }
        var out: [BackupSnapshot] = []
        for dir in dirs {
            guard let id = UUID(uuidString: dir.lastPathComponent),
                  let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for file in files where file.pathExtension == "md" {
                let name = file.deletingPathExtension().lastPathComponent
                let stampPart = String(name.prefix(19))
                guard let date = Self.parseStamp(stampPart) else { continue }
                let reasonRaw = name.count > 20 ? String(name.dropFirst(20)) : "autosave"
                let rtf = file.deletingPathExtension().appendingPathExtension("rtf")
                out.append(BackupSnapshot(dotID: id, date: date, reason: BackupSnapshot.Reason(rawValue: reasonRaw) ?? .autosave,
                                          markdownURL: file, rtfURL: fm.fileExists(atPath: rtf.path) ? rtf : nil))
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    /// Images used by any backup on disk.
    func referencedAttachmentIDs() -> Set<UUID> {
        Set(list().flatMap { NoteStore.attachmentIDs(inMarkdown: contents(of: $0).markdown) })
    }

    func dotName(for dotID: UUID) -> String? {
        let url = Self.rootURL.appendingPathComponent(dotID.uuidString).appendingPathComponent("info.json")
        guard let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return nil }
        return dict["name"]
    }

    func contents(of snapshot: BackupSnapshot) -> (markdown: String, rtf: Data?) {
        let md = (try? String(contentsOf: snapshot.markdownURL, encoding: .utf8)) ?? ""
        let rtf = snapshot.rtfURL.flatMap { try? Data(contentsOf: $0) }
        return (md, rtf)
    }

    func prune(dotID: UUID, keepLast: Int, keepDays: Int) {
        let snapshots = list(dotID: dotID)
        let items = snapshots.map { BackupRetention.Item(id: $0.id, date: $0.date, isSafetyCopy: $0.reason != .autosave) }
        let doomed = BackupRetention.itemsToDelete(items, now: .now, keepLast: keepLast, keepDays: keepDays)
        for s in snapshots where doomed.contains(s.id) {
            try? fm.removeItem(at: s.markdownURL)
            if let rtf = s.rtfURL { try? fm.removeItem(at: rtf) }
        }
    }

    func totalSize() -> Int64 {
        guard let e = fm.enumerator(at: Self.rootURL, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in e {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}
