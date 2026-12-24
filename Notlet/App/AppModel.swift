import AppKit
import SwiftData
import SwiftUI
import WidgetKit
import os

/// The single observable app state, injected into SwiftUI via the environment. Owns the store,
/// the editor, and all user-facing actions. System services (status item, panel, hotkeys) live in
/// `AppDelegate` and are reached through `panel` / `commands`.
@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    @ObservationIgnored let persistence: PersistenceController
    @ObservationIgnored let store: NoteStore
    @ObservationIgnored let attachments: AttachmentStore
    @ObservationIgnored let editor = EditorController()
    let sync: SyncMonitor
    let permissions = PermissionCenter()

    var dots: [DotState] = []
    var activeDotID: UUID?
    var counts = TextCounts()
    var toast: Toast?
    var overlay: PanelOverlay?
    var footerHidden = false
    var hoveredDotID: UUID?
    var conflicts: [ConflictRecord] = []
    var isPanelVisible = false
    /// Increments whenever the menu bar / Dock icon should redraw.
    var iconRevision = 0

    @ObservationIgnored weak var panel: PanelController?
    @ObservationIgnored weak var commands: AppCommands?
    @ObservationIgnored weak var hotkeys: HotkeyManager?
    /// Called while the hotkey recorder is active, so pressing the current shortcut records it.
    @ObservationIgnored var suspendHotkeys: (Bool) -> Void = { _ in }
    @ObservationIgnored private var dotModels: [UUID: Dot] = [:]
    @ObservationIgnored private var toastHandlers: [UUID: () -> Void] = [:]
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var backupTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?
    @ObservationIgnored private var lastWidgetSnapshot: WidgetSnapshot?
    @ObservationIgnored private var remoteObserver: (any NSObjectProtocol)?

    static let logger = Logger(subsystem: "com.macloving.Notlet", category: "App")

    init(settings: AppSettings, inMemory: Bool = false) {
        self.settings = settings
        persistence = PersistenceController(syncEnabled: settings.syncEnabled, inMemory: inMemory)
        store = NoteStore(context: persistence.container.mainContext)
        attachments = AttachmentStore(store: store, container: persistence.container)
        sync = SyncMonitor(isMirroring: persistence.isCloudKitMirroring, userEnabled: settings.syncEnabled)
        editor.model = self
        applySettingsToEditor()
        attachments.onThumbnail = { [weak self] id, image, pixels in
            self?.editor.thumbnailDidLoad(id: id, image: image, pixelSize: pixels)
        }
    }

    /// Loads (or seeds) the dots. Cheap: note text is decoded lazily when a dot is first shown.
    func start() {
        store.onSaveFailure = { [weak self] in
            self?.showToast(String(localized: "Notlet couldn’t save your changes. Check that your Mac has free space."),
                            symbol: "exclamationmark.triangle", duration: 12)
        }
        reloadDots(store.prepare(defaultRichText: settings.defaultRichText, createMissingNotes: !persistence.isCloudKitMirroring))
        activeDotID = settings.activeDotID.flatMap { id in dots.contains { $0.id == id } ? id : nil } ?? dots.first?.id
        observeRemoteChanges()
        sync.start()
        if persistence.recoveredStoreURL != nil {
            showToast(String(localized: "Notlet couldn’t open its database and started fresh. Your text is in Settings ▸ Backups."),
                      symbol: "exclamationmark.triangle", duration: 12)
        }
        scheduleWidgetSnapshot()
        // Housekeeping (orphaned attachments, old trash) needs the main context; it runs once the
        // launch burst is over instead of competing with it.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self else { return }
            let days = self.settings.backupRetentionDays
            if self.store.hasGarbageCandidates(retentionDays: days) {
                let inBackups = await BackupStore.shared.referencedAttachmentIDs()
                self.store.collectGarbage(retentionDays: days, alsoReferenced: inBackups, keepUnlinked: self.persistence.isCloudKitMirroring)
            }
            await Task.detached(priority: .background) { AttachmentStore.pruneFileCache() }.value
        }
    }

    func dotModel(_ id: UUID) -> Dot? { dotModels[id] }

    var activeDot: DotState? { dots.first { $0.id == activeDotID } }
    var activeIndex: Int? { dots.firstIndex { $0.id == activeDotID } }

    private func reloadDots(_ models: [Dot]? = nil) {
        let models = models ?? store.fetchDots()
        dotModels = Dictionary(models.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let old = Dictionary(dots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var uncounted: [(UUID, String)] = []
        dots = models.enumerated().map { i, dot in
            let text = dot.note?.plainText ?? ""
            let page = editor.pages[dot.id]
            let isEmpty = page?.isEmpty ?? Self.isBlank(text)
            let updatedAt = dot.note?.updatedAt ?? dot.updatedAt
            // Recount only text that is new to us (launch, or changed by sync), and off the main thread.
            let known = old[dot.id].flatMap { $0.updatedAt == updatedAt ? $0.wordCount : nil }
            if known == nil, !isEmpty { uncounted.append((dot.id, text)) }
            return DotState(id: dot.id, index: i, name: dot.name, colorID: DotColorID(rawValue: dot.colorID ?? ""),
                            customHex: dot.customColorHex, isEmpty: isEmpty, isRichText: dot.isRichText,
                            wordCount: known ?? old[dot.id]?.wordCount ?? 0, updatedAt: updatedAt)
        }
        iconRevision += 1
        if !uncounted.isEmpty {
            let pending = uncounted
            Task { [weak self] in
                let counts = await Task.detached(priority: .utility) {
                    pending.map { ($0.0, TextCounter.count($0.1).words) }
                }.value
                for (id, words) in counts { self?.setWordCount(words, of: id) }
            }
        }
    }

    private func setWordCount(_ words: Int, of id: UUID) {
        guard let i = dots.firstIndex(where: { $0.id == id }), dots[i].wordCount != words else { return }
        dots[i].wordCount = words
    }

    /// Whether `text` has nothing visible. Stops at the first visible character, without copying.
    nonisolated static func isBlank(_ text: String) -> Bool {
        !text.unicodeScalars.contains { !CharacterSet.whitespacesAndNewlines.contains($0) }
    }

    // MARK: Dot selection

    func selectDot(id: UUID, animated: Bool = true) {
        guard dots.contains(where: { $0.id == id }) else { return }
        let changed = activeDotID != id
        activeDotID = id
        settings.activeDotID = id
        editor.show(dotID: id, animated: animated && changed)
        if changed {
            iconRevision += 1
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: activeDot?.accessibilityLabel ?? "", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }

    func selectDot(index: Int) {
        guard dots.indices.contains(index) else { return }
        selectDot(id: dots[index].id)
    }

    func selectNextDot() { step(1) }
    func selectPreviousDot() { step(-1) }

    private func step(_ delta: Int) {
        guard let i = activeIndex, !dots.isEmpty else { return }
        selectDot(index: (i + delta + dots.count) % dots.count)
    }

    // MARK: Dot management

    func addDot() {
        guard dots.count < NoteStore.hardCap else {
            showToast(String(localized: "Notlet stays tiny: 20 dots is the limit."), symbol: "circle.grid.3x3")
            return
        }
        editor.flushAll()
        guard let dot = store.addDot(defaultRichText: settings.defaultRichText) else { return }
        Motion.animate { reloadDots() }
        selectDot(id: dot.id)
        if dots.count > NoteStore.softCap {
            showToast(String(localized: "That’s \(dots.count) dots. Notlet works best with a handful."), symbol: "exclamationmark.circle")
        }
    }

    func requestDelete(_ id: UUID? = nil) {
        guard let id = id ?? activeDotID else { return }
        guard dots.count > 1 else {
            showToast(String(localized: "Notlet needs at least one dot."), symbol: "circle")
            return
        }
        overlay = .confirmDelete(id)
    }

    struct DeletedDot {
        var order: Int, name: String?, colorID: String?, customHex: String?, isRich: Bool
        var rtf: Data?, markdown: String, attachments: [(UUID, Data, String, String)]
    }

    func deleteDot(_ id: UUID) {
        overlay = nil
        guard dots.count > 1, let dot = dotModels[id] else { return }
        editor.flushAll()
        let snapshot = DeletedDot(order: dot.order, name: dot.name, colorID: dot.colorID, customHex: dot.customColorHex,
                                  isRich: dot.isRichText, rtf: dot.note?.rtfData, markdown: dot.note?.plainText ?? "",
                                  attachments: (dot.note?.attachments ?? []).compactMap { a in
                                      a.cloudAssetData.map { (a.id, $0, a.utType, a.filename) }
                                  })
        writeBackup(dotID: id, reason: .beforeDelete)
        let wasActive = activeDotID == id
        let index = dots.firstIndex { $0.id == id } ?? 0
        editor.discardPage(id)
        store.delete(dot)
        Motion.animate { reloadDots() }
        if wasActive { selectDot(index: min(index, dots.count - 1)) }
        scheduleWidgetSnapshot()
        showToast(String(localized: "Dot deleted"), symbol: "trash", actions: [
            (String(localized: "Undo"), { [weak self] in self?.restoreDeleted(snapshot) }),
        ], duration: 6)
    }

    private func restoreDeleted(_ s: DeletedDot) {
        guard let dot = store.addDot(defaultRichText: s.isRich) else { return }
        dot.name = s.name
        dot.colorID = s.colorID
        dot.customColorHex = s.customHex
        dot.isRichText = s.isRich
        for (id, data, type, name) in s.attachments { _ = store.addAttachment(to: dot, id: id, data: data, utType: type, filename: name) }
        store.updateNote(of: dot, rtf: s.rtf ?? Data(), markdown: s.markdown)
        store.move(from: dots.count, to: s.order)
        Motion.animate { reloadDots() }
        selectDot(id: dot.id)
    }

    func renameDot(_ id: UUID, to name: String) {
        guard let dot = dotModels[id] else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        dot.name = trimmed.isEmpty ? nil : String(trimmed.prefix(40))
        dot.updatedAt = .now
        store.save()
        reloadDots()
        scheduleWidgetSnapshot()
    }

    func setColor(_ id: UUID, colorID: DotColorID?, customHex: String? = nil) {
        guard let dot = dotModels[id] else { return }
        if let colorID { dot.colorID = colorID.rawValue }
        dot.customColorHex = customHex
        dot.updatedAt = .now
        store.save()
        Motion.animate { reloadDots() }
        scheduleWidgetSnapshot()
    }

    func resetDotColors() {
        for (i, dot) in store.fetchDots().enumerated() {
            dot.colorID = DotColorID.allCases[i % DotColorID.allCases.count].rawValue
            dot.customColorHex = nil
        }
        store.save()
        Motion.animate { reloadDots() }
        scheduleWidgetSnapshot()
    }

    func moveDot(from source: Int, to destination: Int) {
        guard source != destination else { return }
        store.move(from: source, to: destination)
        Motion.animate { reloadDots() }
        scheduleWidgetSnapshot()
    }

    // MARK: Text actions

    func toggleRichText(_ id: UUID? = nil) {
        guard let id = id ?? activeDotID, let dot = dotModels[id] else { return }
        let rich = !dot.isRichText
        dot.isRichText = rich
        store.save()
        editor.setRichText(rich, for: id)
        reloadDots()
        showToast(rich ? String(localized: "Rich text") : String(localized: "Plain text (Markdown)"),
                  symbol: rich ? "textformat" : "number")
    }

    func setAllDots(richText: Bool) {
        for dot in store.fetchDots() where dot.isRichText != richText {
            dot.isRichText = richText
            editor.setRichText(richText, for: dot.id)
        }
        store.save()
        reloadDots()
    }

    func clearDot(_ id: UUID? = nil) {
        guard let id = id ?? activeDotID else { return }
        writeBackup(dotID: id, reason: .beforeClear)
        editor.replaceContents(of: id, with: NSAttributedString(), undoable: true, actionName: String(localized: "Clear All Text"))
        showToast(String(localized: "Cleared. ⌘Z to undo."), symbol: "eraser")
    }

    func clearAllDots() {
        overlay = nil
        for dot in dots {
            writeBackup(dotID: dot.id, reason: .beforeClear)
            editor.replaceContents(of: dot.id, with: NSAttributedString(), undoable: true, actionName: String(localized: "Clear All Dots"))
        }
        editor.flushAll()
        showToast(String(localized: "All dots cleared. Copies are in Backups."), symbol: "eraser")
    }

    /// Adds text to a dot (Shortcuts, Services, drops on the menu bar / Dock icon).
    func append(_ markdown: String, to id: UUID? = nil, atEnd: Bool = true) {
        guard let id = id ?? activeDotID, !markdown.isEmpty else { return }
        editor.insert(markdown: markdown, into: id, atEnd: atEnd)
        editor.flushAll()
    }

    func setText(_ markdown: String, of id: UUID) {
        guard let page = editor.page(for: id) else { return }
        let attributed = editor.attributedContents(markdown: markdown, rtf: nil, rich: page.isRichText)
        editor.replaceContents(of: id, with: attributed, undoable: true, actionName: String(localized: "Set Text"))
        editor.flushAll()
    }

    func zoom(_ delta: Double?) {
        if let delta {
            settings.fontSize = min(36, max(9, settings.fontSize + delta))
        } else {
            settings.fontSize = 14
        }
        applySettingsToEditor()
    }

    func applySettingsToEditor() {
        editor.applyStyle(settings.textStyle)
        editor.smartBulletsEnabled = settings.smartBullets
        editor.defaultDividerStyle = settings.dividerStyle
        editor.autoDetectLinks = settings.autoDetectLinks
        Motion.animationsEnabledSetting = settings.animatePopover
    }

    // MARK: Links

    func presentLinkEditor(range: NSRange, url: String?, text: String) {
        overlay = .link(LinkRequest(range: range, url: url ?? "", text: text))
    }

    func applyLink(_ request: LinkRequest, url: String?) {
        overlay = nil
        var normalized = url?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = normalized, !n.isEmpty, !n.contains(":") { normalized = "https://" + n }
        editor.activeTextView?.applyLink(normalized, text: request.text, to: request.range)
        editor.focusEditor()
    }

    // MARK: State updates from the editor

    func updateFillState(dotID: UUID, isEmpty: Bool) {
        guard let i = dots.firstIndex(where: { $0.id == dotID }), dots[i].isEmpty != isEmpty else { return }
        Motion.animate(Motion.quick) { dots[i].isEmpty = isEmpty }
        iconRevision += 1
    }

    func noteDidSave(dotID: UUID, markdown: String, rtf: Data?) {
        if let i = dots.firstIndex(where: { $0.id == dotID }) {
            dots[i].updatedAt = dotModels[dotID]?.note?.updatedAt ?? .now
            // The active dot's count comes from the footer counter (`activeCountsDidChange`), which
            // already ran on this text. Others (edited by intents, services, sync) are counted here:
            // what the user sees, not Markdown syntax.
            if dotID != editor.activePage?.dotID {
                let text = editor.pages[dotID]?.textView.string ?? markdown
                Task { [weak self] in
                    let words = await Task.detached(priority: .utility) { TextCounter.count(text).words }.value
                    self?.setWordCount(words, of: dotID)
                }
            }
        }
        scheduleBackup(dotID: dotID)
        scheduleWidgetSnapshot()
        sync.noteLocalChange()
    }

    func activeCountsDidChange(_ counts: TextCounts, dotID: UUID) {
        self.counts = counts
        setWordCount(counts.words, of: dotID)
    }

    func typingDidContinue() {
        guard settings.footerAutoHide, !footerHidden else { return }
        Motion.animate(Motion.fade) { footerHidden = true }
    }

    func revealFooter() {
        guard footerHidden else { return }
        Motion.animate(Motion.fade) { footerHidden = false }
    }

    // MARK: Toasts

    func showToast(_ message: String, symbol: String? = nil, actions: [(String, () -> Void)] = [], duration: TimeInterval = 3.5) {
        toastHandlers.removeAll()
        var toast = Toast(message: message, symbol: symbol, duration: duration)
        for (title, handler) in actions {
            let action = Toast.Action(title: title)
            toast.actions.append(action)
            toastHandlers[action.id] = handler
        }
        Motion.animate(Motion.spring) { self.toast = toast }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        toastTask?.cancel()
        let id = toast.id
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self, self.toast?.id == id else { return }
            Motion.animate(Motion.fade) { self.toast = nil }
        }
    }

    func performToastAction(_ action: Toast.Action) {
        let handler = toastHandlers[action.id]
        Motion.animate(Motion.fade) { toast = nil }
        handler?()
    }

    func dismissToast() { Motion.animate(Motion.fade) { toast = nil } }

    // MARK: Panel passthroughs

    func showPanel() { panel?.show() }
    func hidePanel() {
        if overlay != nil { Motion.animate(Motion.fade) { overlay = nil }; return }
        panel?.hide()
    }
    func togglePanel() { panel?.toggle() }

    /// Runs an app-modal panel (open/save/alerts) without the popover hiding underneath it.
    func runModalPanel(_ body: () -> Void) {
        panel?.suppressAutoHide += 1
        NSApp.activate()
        body()
        panel?.suppressAutoHide -= 1
    }

    // MARK: Backups

    private func scheduleBackup(dotID: UUID) {
        backupTasks[dotID]?.cancel()
        backupTasks[dotID] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.writeBackup(dotID: dotID, reason: .autosave)
        }
    }

    func writeBackup(dotID: UUID, reason: BackupSnapshot.Reason, markdown: String? = nil, rtf: Data? = nil) {
        guard let dot = dotModels[dotID] else { return }
        if let page = editor.pages[dotID] { editor.saveNow(page) }
        let md = markdown ?? dot.note?.plainText ?? ""
        let rtfData = rtf ?? (dot.isRichText ? dot.note?.rtfData : nil)
        let name = dots.first { $0.id == dotID }?.displayName ?? ""
        let keepLast = settings.backupRetentionCount, keepDays = settings.backupRetentionDays
        guard !md.isEmpty || reason != .autosave else { return }
        Task.detached(priority: .utility) {
            await BackupStore.shared.write(dotID: dotID, dotName: name, markdown: md, rtf: rtfData, reason: reason,
                                           keepLast: keepLast, keepDays: keepDays)
        }
    }

    func restore(_ snapshot: BackupSnapshot) async {
        let contents = await BackupStore.shared.contents(of: snapshot)
        var targetID = snapshot.dotID
        if dotModels[targetID] == nil {
            // The dot was deleted: restore into a new dot.
            guard let dot = store.addDot(defaultRichText: snapshot.isRichText) else { return }
            dot.name = await BackupStore.shared.dotName(for: snapshot.dotID)
            store.save()
            reloadDots()
            targetID = dot.id
        }
        writeBackup(dotID: targetID, reason: .beforeRestore)
        guard let page = editor.page(for: targetID) else { return }
        let attributed = editor.attributedContents(markdown: contents.markdown, rtf: page.isRichText ? contents.rtf : nil, rich: page.isRichText)
        editor.replaceContents(of: targetID, with: attributed, undoable: true, actionName: String(localized: "Restore Backup"))
        editor.flushAll()
        selectDot(id: targetID)
        showToast(String(localized: "Backup restored. ⌘Z to undo."), symbol: "clock.arrow.circlepath")
    }

    // MARK: Widget snapshot

    func scheduleWidgetSnapshot() {
        // Builds without an App Group have no widget to feed.
        guard SharedContainer.snapshotURL != nil else { return }
        snapshotTask?.cancel()
        snapshotTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            let snapshot = self.makeSnapshot()
            // Most saves don't change what the widget shows (it previews only the first lines).
            if let last = self.lastWidgetSnapshot, last.rendersSame(as: snapshot) { return }
            let saved = await Task.detached(priority: .utility) { snapshot.save() }.value
            if saved {
                self.lastWidgetSnapshot = snapshot
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    /// Uses the saved text: every save schedules a snapshot, so it is current by the time this runs,
    /// and it avoids re-serializing open notes on the main thread.
    func makeSnapshot() -> WidgetSnapshot {
        WidgetSnapshot(dots: dots.map { d in
            let md = dotModels[d.id]?.note?.plainText ?? ""
            return WidgetSnapshot.DotEntry(id: d.id, index: d.index, name: d.name, colorID: d.colorID?.rawValue,
                                           customColorHex: d.customHex, preview: WidgetSnapshot.preview(fromMarkdown: md),
                                           isEmpty: d.isEmpty, updatedAt: d.updatedAt)
        }, activeDotID: activeDotID)
    }

    // MARK: Sync

    private func observeRemoteChanges() {
        remoteObserver = NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleRemoteChange() }
        }
    }

    func handleRemoteChange() {
        sync.noteRemoteImport()
        if persistence.isCloudKitMirroring {
            let inUse = editor.pages.filter { $0.value.isDirty || !$0.value.textView.string.isEmpty }.keys
            store.removeDuplicateDefaultDots(protecting: Set(inUse))
        }
        let models = store.normalize(createMissingNotes: !persistence.isCloudKitMirroring)
        for dot in models {
            if let note = dot.note { editor.reconcileRemote(dotID: dot.id, note: note) }
        }
        // Dots deleted on another Mac.
        let ids = Set(models.map(\.id))
        for id in editor.pages.keys where !ids.contains(id) {
            preserveTextOfRemotelyDeletedPage(id)
            editor.discardPage(id)
        }
        reloadDots(models)
        if let active = activeDotID, !ids.contains(active), let first = dots.first { selectDot(id: first.id) }
        scheduleWidgetSnapshot()
    }

    /// A dot can be deleted on another Mac while this one still has its text open. Keep that text.
    private func preserveTextOfRemotelyDeletedPage(_ id: UUID) {
        guard let page = editor.pages[id], let storage = page.textView.textStorage, storage.length > 0 else { return }
        let encoded = EditorController.encode(NSAttributedString(attributedString: storage), rich: page.isRichText)
        recordConflict(dotID: id, local: encoded.1, remote: "", remoteRTF: nil, keptLocal: false)
    }

    func recordConflict(dotID: UUID, local: String, remote: String, remoteRTF: Data?, keptLocal: Bool) {
        let name = dots.first { $0.id == dotID }?.displayName ?? ""
        let date = Date.now
        Task { [weak self] in
            let localSnap = await BackupStore.shared.write(dotID: dotID, dotName: name, markdown: local, rtf: nil, reason: .conflictLocal, date: date)
            let remoteSnap = await BackupStore.shared.write(dotID: dotID, dotName: name, markdown: remote, rtf: remoteRTF,
                                                            reason: .conflictRemote, date: date.addingTimeInterval(0.001))
            guard let self else { return }
            let other = keptLocal ? remoteSnap : localSnap
            self.conflicts.insert(ConflictRecord(dotID: dotID, dotName: name, date: date, keptLocal: keptLocal, otherVersion: other), at: 0)
            self.showToast(String(localized: "Conflict resolved — view other version"), symbol: "arrow.triangle.2.circlepath",
                           actions: [(String(localized: "View"), { [weak self] in
                               if let other { Task { await self?.restoreOther(other) } }
                           })], duration: 10)
        }
    }

    private func restoreOther(_ snapshot: BackupSnapshot) async {
        await restore(snapshot)
    }
}
