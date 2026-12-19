import AppKit
import SwiftData
import Testing
@testable import Notlet

struct BackupRetentionTests {
    let cal = Calendar(identifier: .gregorian)

    private func item(_ id: String, _ hoursAgo: Double, now: Date, safety: Bool = false) -> BackupRetention.Item {
        .init(id: id, date: now.addingTimeInterval(-hoursAgo * 3600), isSafetyCopy: safety)
    }

    @Test func keepsNewestN() {
        let now = Date()
        let items = (0..<60).map { item("m\($0)", Double($0) * 0.01, now: now) }
        let doomed = BackupRetention.itemsToDelete(items, now: now, keepLast: 50, keepDays: 30, calendar: cal)
        // All 60 are from today, so the 50 newest are kept and the rest go (today's daily copy is the newest).
        #expect(doomed.count == 10)
        #expect(!doomed.contains("m0"))
        #expect(doomed.contains("m59"))
    }

    @Test func keepsOnePerDayWithinWindow() {
        let now = Date()
        var items: [BackupRetention.Item] = []
        for day in 0..<40 {
            for k in 0..<3 { items.append(item("d\(day)-\(k)", Double(day) * 24 + Double(k), now: now)) }
        }
        let doomed = BackupRetention.itemsToDelete(items, now: now, keepLast: 5, keepDays: 30, calendar: cal)
        let kept = Set(items.map(\.id)).subtracting(doomed)
        // One per day for the last 30 days (+ possibly a boundary day) plus the 5 newest.
        #expect(kept.count >= 30 && kept.count <= 36)
        #expect(kept.contains("d0-0"))
        #expect(!kept.contains("d39-0"))
    }

    @Test func keepsSafetyCopiesInWindow() {
        let now = Date()
        let items = [item("new", 0, now: now), item("safety", 48, now: now, safety: true), item("old", 49, now: now)]
        let doomed = BackupRetention.itemsToDelete(items, now: now, keepLast: 1, keepDays: 30, calendar: cal)
        #expect(!doomed.contains("safety"))
    }

    @Test func backupStoreWritesAndDedupes() async throws {
        let store = BackupStore()
        let id = UUID()
        let first = await store.write(dotID: id, dotName: "Test", markdown: "hello", rtf: nil)
        let dup = await store.write(dotID: id, dotName: "Test", markdown: "hello", rtf: nil)
        let changed = await store.write(dotID: id, dotName: "Test", markdown: "hello world", rtf: Data("{\\rtf1}".utf8))
        #expect(first != nil)
        #expect(dup == nil)
        #expect(changed?.isRichText == true)
        let list = await store.list(dotID: id)
        #expect(list.count == 2)
        let contents = await store.contents(of: list[0])
        #expect(contents.markdown == "hello world")
        #expect(await store.dotName(for: id) == "Test")
        for s in list { try? FileManager.default.removeItem(at: s.markdownURL.deletingLastPathComponent()) }
    }
}

struct BackupStampTests {
    /// Backup file names written by earlier versions must still parse, and new names must match them.
    @Test func matchesLegacyDateFormatter() throws {
        let legacy = DateFormatter()
        legacy.locale = Locale(identifier: "en_US_POSIX")
        legacy.timeZone = TimeZone(identifier: "UTC")
        legacy.dateFormat = "yyyyMMdd'T'HHmmss.SSS"
        for seconds in [0.0, 1_700_000_000.123, 1_791_234_567.999, 1_800_000_000.5] {
            let date = Date(timeIntervalSince1970: seconds)
            let stamp = BackupStore.stamp(date)
            #expect(stamp == legacy.string(from: date))
            let parsed = try #require(BackupStore.parseStamp(stamp))
            #expect(parsed == legacy.date(from: stamp))
        }
        #expect(BackupStore.parseStamp("not-a-stamp") == nil)
    }
}

struct ConflictPolicyTests {
    let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func ignoresOwnChanges() {
        let base = ConflictPolicy.Version(markdown: "a", updatedAt: t0)
        let d = ConflictPolicy.decide(base: base, local: base, remote: .init(markdown: "b", updatedAt: t0 + 5), remoteIsFromThisDevice: true)
        #expect(d == ConflictPolicy.Decision.none)
    }

    @Test func appliesRemoteWhenNoLocalEdits() {
        let base = ConflictPolicy.Version(markdown: "a", updatedAt: t0)
        let d = ConflictPolicy.decide(base: base, local: base, remote: .init(markdown: "b", updatedAt: t0 + 5), remoteIsFromThisDevice: false)
        #expect(d == .applyRemote)
    }

    @Test func newerLocalWinsButConflictIsRecorded() {
        let base = ConflictPolicy.Version(markdown: "a", updatedAt: t0)
        let d = ConflictPolicy.decide(base: base, local: .init(markdown: "a local", updatedAt: t0 + 10),
                                      remote: .init(markdown: "a remote", updatedAt: t0 + 5), remoteIsFromThisDevice: false)
        #expect(d == .conflict(keepLocal: true))
    }

    @Test func newerRemoteWinsButConflictIsRecorded() {
        let base = ConflictPolicy.Version(markdown: "a", updatedAt: t0)
        let d = ConflictPolicy.decide(base: base, local: .init(markdown: "a local", updatedAt: t0 + 5),
                                      remote: .init(markdown: "a remote", updatedAt: t0 + 10), remoteIsFromThisDevice: false)
        #expect(d == .conflict(keepLocal: false))
    }

    @Test func identicalTextIsNoConflict() {
        let base = ConflictPolicy.Version(markdown: "a", updatedAt: t0)
        let d = ConflictPolicy.decide(base: base, local: .init(markdown: "same", updatedAt: t0 + 5),
                                      remote: .init(markdown: "same", updatedAt: t0 + 6), remoteIsFromThisDevice: false)
        #expect(d == ConflictPolicy.Decision.none)
    }
}

@MainActor
struct NoteStoreTests {
    /// The container must outlive its context, so the test keeps it.
    let container: ModelContainer

    init() throws {
        let schema = Schema([Dot.self, Note.self, Attachment.self])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
    }

    private func makeStore() throws -> NoteStore {
        NoteStore(context: container.mainContext)
    }

    @Test func seedsSevenDefaultDots() throws {
        let store = try makeStore()
        let dots = store.prepare(defaultRichText: true)
        #expect(dots.count == 7)
        #expect(dots.map(\.colorID) == DotColorID.defaults.map(\.rawValue))
        #expect(dots.allSatisfy { $0.note != nil })
    }

    @Test func mergesDuplicateIDsWithoutLosingText() throws {
        let store = try makeStore()
        let dots = store.prepare(defaultRichText: true)
        let original = dots[0]
        let twin = Dot(order: 99, colorID: .red, isRichText: true)
        twin.id = original.id
        let note = Note()
        note.plainText = "from the other Mac"
        note.updatedAt = .now.addingTimeInterval(60)
        twin.note = note
        store.context.insert(twin)
        store.save()
        let merged = store.normalize()
        #expect(merged.count == 7)
        #expect(merged.first { $0.id == original.id }?.note?.plainText == "from the other Mac")
        #expect(merged.map(\.order) == Array(0..<7))
    }

    /// A second Mac's default dots, created together a while after the first Mac's.
    private func insertSecondMacDefaults(_ store: NoteStore, createdAt: Date) -> [Dot] {
        DotColorID.defaults.enumerated().map { i, color in
            let dot = Dot(order: 10 + i, colorID: color, isRichText: true)
            dot.createdAt = createdAt
            dot.note = Note()
            store.context.insert(dot)
            return dot
        }
    }

    @Test func secondMacsEmptyDefaultDotsAreRemoved() throws {
        let store = try makeStore()
        let first = store.prepare(defaultRichText: true)
        _ = insertSecondMacDefaults(store, createdAt: .now.addingTimeInterval(3600))
        store.save()
        #expect(store.removeDuplicateDefaultDots() == 7)
        #expect(Set(store.normalize().map(\.id)) == Set(first.map(\.id)))
    }

    @Test func defaultDotsWithContentOrInUseAreKept() throws {
        let store = try makeStore()
        store.prepare(defaultRichText: true)
        let second = insertSecondMacDefaults(store, createdAt: .now.addingTimeInterval(3600))
        second[0].note?.plainText = "typed on the second Mac"
        second[1].name = "Work"
        store.save()
        #expect(store.removeDuplicateDefaultDots(protecting: [second[2].id]) == 4)
        let left = Set(store.fetchDots().map(\.id))
        #expect(left.contains(second[0].id) && left.contains(second[1].id) && left.contains(second[2].id))
    }

    @Test func olderDotsAndSingleNewDotsAreNeverRemoved() throws {
        let store = try makeStore()
        let first = store.prepare(defaultRichText: true)
        // An empty dot added by hand in an already used color is not part of a batch.
        let added = Dot(order: 7, colorID: DotColorID.defaults[0], isRichText: true)
        added.createdAt = .now.addingTimeInterval(3600)
        added.note = Note()
        store.context.insert(added)
        store.save()
        #expect(store.removeDuplicateDefaultDots() == 0)
        #expect(store.fetchDots().count == first.count + 1)
    }

    @Test func enforcesHardCap() throws {
        let store = try makeStore()
        store.prepare(defaultRichText: true)
        for _ in 0..<30 { _ = store.addDot(defaultRichText: true) }
        #expect(store.fetchDots().count == NoteStore.hardCap)
    }

    @Test func findsAttachmentReferences() {
        let a = UUID(), b = UUID()
        let md = "x ![](notlet-attachment:\(a.uuidString)) y\n![](notlet-attachment:\(b.uuidString))"
        #expect(NoteStore.attachmentIDs(inMarkdown: md) == [a, b])
    }
}

struct HotkeyTests {
    @Test func rejectsModifierOnlyAndBareKeys() {
        #expect(Hotkey(keyCode: 58, modifiers: NSEvent.ModifierFlags.option.rawValue).validation == .modifierOnly)
        #expect(Hotkey(keyCode: 0, modifiers: 0).validation == .needsModifier)
        #expect(Hotkey(keyCode: 0, modifiers: NSEvent.ModifierFlags.shift.rawValue).validation == .needsModifier)
        #expect(Hotkey.defaultToggle.validation == .valid)
    }

    @Test func rejectsSystemReservedChords() {
        let cmdSpace = Hotkey(keyCode: 49, modifiers: NSEvent.ModifierFlags.command.rawValue)
        if case .reserved = cmdSpace.validation {} else { Issue.record("⌘Space must be reserved") }
    }

    @Test func allowsFunctionKeysWithoutModifiers() {
        #expect(Hotkey(keyCode: 0x7A, modifiers: 0).validation == .valid) // F1
    }

    @Test func displaysSymbols() {
        #expect(Hotkey.defaultToggle.displayString.hasPrefix("⌥"))
        #expect(Hotkey(keyCode: 49, modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue).modifierSymbols == "⇧⌘")
    }
}

struct SharedTests {
    @Test func widgetPreviewStripsMarkdown() {
        let md = "# Title\n- [ ] milk\n- [x] eggs\n- **bold** item\n---\n`code`"
        #expect(WidgetSnapshot.preview(fromMarkdown: md) == "Title\n☐ milk\n☑ eggs\n• bold item\ncode")
    }

    @Test func widgetPreviewStopsAtMaxLines() {
        let md = "\n\n" + (1...500).map { "line \($0)" }.joined(separator: "\n") + "\nlast"
        #expect(WidgetSnapshot.preview(fromMarkdown: md, maxLines: 3) == "line 1\nline 2\nline 3")
        #expect(WidgetSnapshot.preview(fromMarkdown: "only\n") == "only")
        #expect(WidgetSnapshot.preview(fromMarkdown: "") == "")
    }

    @Test func widgetSnapshotIgnoresTimestamps() {
        let id = UUID()
        func entry(_ preview: String, _ date: Date) -> WidgetSnapshot.DotEntry {
            .init(id: id, index: 0, name: nil, colorID: "red", customColorHex: nil, preview: preview, isEmpty: false, updatedAt: date)
        }
        let a = WidgetSnapshot(dots: [entry("hi", .distantPast)], activeDotID: id, generatedAt: .distantPast)
        #expect(a.rendersSame(as: WidgetSnapshot(dots: [entry("hi", .now)], activeDotID: id)))
        #expect(!a.rendersSame(as: WidgetSnapshot(dots: [entry("hi there", .distantPast)], activeDotID: id)))
        #expect(!a.rendersSame(as: WidgetSnapshot(dots: [entry("hi", .distantPast)], activeDotID: nil)))
        #expect(!a.rendersSame(as: WidgetSnapshot(dots: [], activeDotID: id)))
    }

    @Test func routesURLs() {
        let id = UUID()
        #expect(NotletURL.route(for: NotletURL.dot(id)) == .dot(id))
        #expect(NotletURL.route(for: NotletURL.show) == .show)
        #expect(NotletURL.route(for: URL(string: "https://apple.com")!) == nil)
    }

    @Test func hexColors() {
        #expect(NSColor(hex: "#0A84FF")?.hexString == "#0A84FF")
        #expect(NSColor(hex: "nope") == nil)
    }
}

@MainActor
struct AppSettingsTests {
    @Test func loadingNeverPersistsDefaults() {
        let name = "NotletTests.settings.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        #expect(settings.toggleHotkey == .defaultToggle)
        #expect((suite.persistentDomain(forName: name) ?? [:]).isEmpty, "Reading settings must not write them")
        settings.fontSize = 18
        #expect(suite.double(forKey: AppSettings.Key.fontSize) == 18)
    }

    @Test func existingInstallsStayOffICloudUntilTheyChoose() {
        let name = "NotletTests.settings.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        defer { suite.removePersistentDomain(forName: name) }
        suite.set(true, forKey: AppSettings.Key.onboardingCompleted)
        let settings = AppSettings(defaults: suite)
        #expect(!settings.syncEnabled)
        settings.syncEnabled = true
        #expect(AppSettings(defaults: suite).syncEnabled, "Their choice must survive the next launch")
    }

    @Test func newInstallsKeepTheirOnboardingChoice() {
        let name = "NotletTests.settings.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        #expect(settings.syncEnabled)
        settings.onboardingCompleted = true
        #expect(AppSettings(defaults: suite).syncEnabled)
    }

    @Test func menuBarAndDockCannotBothBeOff() {
        let name = "NotletTests.settings.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        defer { suite.removePersistentDomain(forName: name) }
        suite.set(false, forKey: AppSettings.Key.showInMenuBar)
        suite.set(false, forKey: AppSettings.Key.showInDock)
        #expect(AppSettings(defaults: suite).showInMenuBar)
    }
}

@MainActor
struct EditorResourceTests {
    private func makeModel() -> (AppModel, () -> Void) {
        let name = "NotletTests.model.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        let model = AppModel(settings: AppSettings(defaults: suite), inMemory: true)
        model.start()
        return (model, { suite.removePersistentDomain(forName: name) })
    }

    @Test func memoryPressureKeepsPagesThatCannotBeRebuilt() throws {
        let (model, cleanup) = makeModel()
        defer { cleanup() }
        let ids = model.dots.map(\.id)
        try #require(ids.count >= 4)
        model.selectDot(id: ids[0])
        _ = model.editor.page(for: ids[1])                       // clean: reloadable
        model.editor.page(for: ids[2])?.isDirty = true           // unsaved edits
        let undoable = try #require(model.editor.page(for: ids[3]))
        undoable.undoManager.registerUndo(withTarget: undoable) { _ in }   // has undo history
        model.editor.discardReloadablePages()
        #expect(model.editor.pages[ids[0]] != nil, "the visible page stays")
        #expect(model.editor.pages[ids[1]] == nil)
        #expect(model.editor.pages[ids[2]] != nil)
        #expect(model.editor.pages[ids[3]] != nil)
    }

    @Test func sameNamedImagesGetTheirOwnFiles() throws {
        let (model, cleanup) = makeModel()
        defer { cleanup() }
        let first = try #require(model.dots.first)
        let dot = try #require(model.dotModel(first.id))
        let a = model.store.addAttachment(to: dot, data: Data("first".utf8), utType: "public.png", filename: "Pasted Image.png")
        let b = model.store.addAttachment(to: dot, data: Data("second".utf8), utType: "public.png", filename: "Pasted Image.png")
        let urlA = try #require(model.attachments.fileURL(for: a))
        let urlB = try #require(model.attachments.fileURL(for: b))
        defer {
            try? FileManager.default.removeItem(at: urlA.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: urlB.deletingLastPathComponent())
        }
        #expect(urlA != urlB)
        #expect(urlA.lastPathComponent == "Pasted Image.png")
        #expect(try Data(contentsOf: urlA) == Data("first".utf8))
        #expect(try Data(contentsOf: urlB) == Data("second".utf8))
    }
}
