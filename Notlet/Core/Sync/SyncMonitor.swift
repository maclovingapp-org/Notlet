import CloudKit
import CoreData
import Network
import SwiftUI

/// Reports iCloud sync health for the footer indicator and Settings ▸ Sync. Event-driven only
/// (CloudKit mirroring notifications, account-change notifications, network path updates):
/// no timers, no polling.
@MainActor
@Observable
final class SyncMonitor {
    enum State: Equatable {
        /// This build has no iCloud entitlement (a local build without iCloud; releases always have it).
        case needsTeam
        /// The user turned sync off.
        case off
        case checking
        case notSignedIn
        case restricted
        case idle
        case syncing
        case offline
        case error(String)
    }

    private(set) var state: State
    private(set) var lastSync: Date?
    private(set) var pendingLocalChanges = 0
    private(set) var log: [String] = []
    let isMirroring: Bool

    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var isOnline = true
    @ObservationIgnored private var activeEvents = Set<UUID>()

    init(isMirroring: Bool, userEnabled: Bool) {
        self.isMirroring = isMirroring
        if !PersistenceController.buildSupportsCloudKit {
            state = .needsTeam
        } else if !userEnabled {
            state = .off
        } else {
            state = .checking
        }
    }

    func start() {
        guard isMirroring else { return }
        refreshAccountStatus()
        observers.append(NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAccountStatus() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                                                object: nil, queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event else { return }
            let info = (event.identifier, event.type, event.endDate, event.succeeded, event.error?.localizedDescription)
            MainActor.assumeIsolated { self?.handle(info) }
        })
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = Self.pathHandler { [weak self] online in self?.setOnline(online) }
        monitor.start(queue: .global(qos: .utility))
        pathMonitor = monitor
    }

    func refreshAccountStatus() {
        guard isMirroring else { return }
        Task { [weak self] in
            let (status, message) = await Self.fetchAccountStatus()
            guard let self else { return }
            do {
                switch status {
                case .available: if self.state == .checking || self.state == .notSignedIn || self.state == .restricted { self.state = self.isOnline ? .idle : .offline }
                case .noAccount: self.state = .notSignedIn
                case .restricted: self.state = .restricted
                case .temporarilyUnavailable: self.state = .error(String(localized: "iCloud is temporarily unavailable."))
                default: self.state = .error(message ?? String(localized: "Couldn’t check the iCloud account."))
                }
                self.append("Account status: \(status.rawValue)")
            }
        }
    }

    private nonisolated static func fetchAccountStatus() async -> (CKAccountStatus, String?) {
        do {
            return (try await CKContainer(identifier: PersistenceController.cloudKitContainerID).accountStatus(), nil)
        } catch {
            return (.couldNotDetermine, error.localizedDescription)
        }
    }

    /// Built outside the main actor: NWPathMonitor calls it on its own queue.
    private nonisolated static func pathHandler(_ update: @escaping @MainActor @Sendable (Bool) -> Void) -> @Sendable (NWPath) -> Void {
        { path in
            let online = path.status == .satisfied
            Task { @MainActor in update(online) }
        }
    }

    private func setOnline(_ online: Bool) {
        isOnline = online
        if !online, state == .idle || state == .syncing { state = .offline }
        if online, state == .offline { state = .idle }
    }

    private func handle(_ info: (UUID, NSPersistentCloudKitContainer.EventType, Date?, Bool, String?)) {
        let (id, type, end, succeeded, error) = info
        if end == nil {
            activeEvents.insert(id)
            if state == .idle { state = .syncing }
            return
        }
        activeEvents.remove(id)
        if succeeded {
            if type == .export { pendingLocalChanges = 0 }
            if type == .import || type == .export { lastSync = end }
            if activeEvents.isEmpty, state == .syncing || state.isError { state = isOnline ? .idle : .offline }
        } else if let error {
            state = .error(error)
        }
        let kind = switch type {
        case .setup: "setup"
        case .import: "import"
        case .export: "export"
        @unknown default: "event"
        }
        append("\(kind) \(succeeded ? "ok" : "failed")\(error.map { ": \($0)" } ?? "")")
    }

    func noteLocalChange() {
        guard isMirroring else { return }
        pendingLocalChanges += 1
    }

    func noteRemoteImport() {
        lastSync = .now
    }

    private func append(_ line: String) {
        log.insert("\(Date.now.formatted(date: .omitted, time: .standard))  \(line)", at: 0)
        if log.count > 50 { log.removeLast() }
    }

    // MARK: Presentation

    var title: String {
        switch state {
        case .needsTeam, .off: String(localized: "Sync is off")
        case .checking: String(localized: "Checking iCloud…")
        case .notSignedIn: String(localized: "Not signed in to iCloud")
        case .restricted: String(localized: "iCloud is restricted")
        case .idle: String(localized: "Synced")
        case .syncing: String(localized: "Syncing…")
        case .offline: String(localized: "Offline — changes will sync later")
        case .error: String(localized: "Sync problem")
        }
    }

    var explanation: String {
        switch state {
        case .needsTeam:
            String(localized: "With iCloud off, everything stays on this Mac and works the same.")
        case .off:
            String(localized: "Your notes stay on this Mac. Turn on “Sync with iCloud” to use them on your other Macs.")
        case .checking:
            String(localized: "Looking for your iCloud account.")
        case .notSignedIn:
            String(localized: "Sign in to iCloud to sync: System Settings ▸ Apple Account ▸ iCloud ▸ iCloud Drive ▸ Apps syncing to iCloud Drive ▸ Notlet.")
        case .restricted:
            String(localized: "iCloud use is restricted on this Mac (for example by Screen Time or a device profile).")
        case .idle:
            String(localized: "Your dots are up to date on every Mac signed in to your iCloud account.")
        case .syncing:
            String(localized: "Sending and receiving changes.")
        case .offline:
            String(localized: "No internet connection. You can keep typing; changes sync when you’re back online.")
        case .error(let message):
            message
        }
    }

    var symbol: String {
        switch state {
        case .needsTeam, .off: "icloud.slash"
        case .checking, .syncing: "arrow.triangle.2.circlepath.icloud"
        case .notSignedIn, .restricted: "person.crop.circle.badge.exclamationmark"
        case .idle: "checkmark.icloud"
        case .offline: "icloud.slash"
        case .error: "exclamationmark.icloud"
        }
    }

    var dotColor: Color {
        switch state {
        case .idle: .green
        case .syncing, .checking: .blue
        case .offline, .off, .needsTeam: .secondary
        case .notSignedIn, .restricted: .orange
        case .error: .red
        }
    }
}

private extension SyncMonitor.State {
    var isError: Bool { if case .error = self { true } else { false } }
}
