import Foundation
import SwiftData
import OSLog

/// Owns the SwiftData container. The store is local-first: it lives in Application Support and is
/// mirrored to the user's private CloudKit database only when the build includes iCloud and the
/// user leaves "Sync with iCloud" on.
@MainActor
final class PersistenceController {
    let container: ModelContainer
    let isCloudKitMirroring: Bool
    /// Set when the store could not be opened and was moved aside (see `recoverCorruptStore`).
    private(set) var recoveredStoreURL: URL?

    nonisolated static let logger = Logger(subsystem: "com.macloving.Notlet", category: "Persistence")

    /// Whether this build carries the iCloud entitlements (Info.plist `NotletCloudKitEnabled`).
    nonisolated static var buildSupportsCloudKit: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "NotletCloudKitEnabled") as? String) == "YES"
    }

    nonisolated static var cloudKitContainerID: String {
        (Bundle.main.object(forInfoDictionaryKey: "NotletCloudKitContainer") as? String) ?? "iCloud.com.macloving.Notlet"
    }

    nonisolated static var applicationSupportURL: URL {
        let base = UnitTestHost.isActive
            ? FileManager.default.temporaryDirectory.appendingPathComponent("NotletTests-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Notlet", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    nonisolated static var storeURL: URL {
        let name = UserDefaults.standard.string(forKey: "NotletStoreName") ?? "Notlet"
        return applicationSupportURL.appendingPathComponent("\(name).store")
    }

    /// Where SwiftData keeps large images, next to the store.
    nonisolated static var externalDataURL: URL {
        let name = storeURL.deletingPathExtension().lastPathComponent
        return applicationSupportURL.appendingPathComponent(".\(name)_SUPPORT", isDirectory: true)
    }

    init(syncEnabled: Bool, inMemory: Bool = false) {
        let schema = Schema([Dot.self, Note.self, Attachment.self])
        let wantsMirror = syncEnabled && Self.buildSupportsCloudKit && !inMemory
        func configuration(mirror: Bool) -> ModelConfiguration {
            if inMemory {
                return ModelConfiguration("Notlet", schema: schema, isStoredInMemoryOnly: true, allowsSave: true,
                                          groupContainer: .none, cloudKitDatabase: .none)
            }
            return ModelConfiguration("Notlet", schema: schema, url: Self.storeURL, allowsSave: true,
                                      cloudKitDatabase: mirror ? .private(Self.cloudKitContainerID) : .none)
        }
        func open(mirror: Bool) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: [configuration(mirror: mirror)])
        }
        var mirrors = wantsMirror
        do {
            do {
                container = try open(mirror: wantsMirror)
            } catch where wantsMirror {
                // A problem with iCloud alone must not cost anyone their notes: open them without sync.
                Self.logger.error("Store failed to open with iCloud: \(error.localizedDescription, privacy: .public)")
                container = try open(mirror: false)
                mirrors = false
            }
        } catch {
            Self.logger.error("Store failed to open: \(error.localizedDescription, privacy: .public). Moving it aside.")
            recoveredStoreURL = Self.recoverCorruptStore()
            do {
                container = try open(mirror: wantsMirror)
            } catch {
                mirrors = false
                Self.logger.fault("Fresh store failed too; falling back to memory: \(error.localizedDescription, privacy: .public)")
                // Last resort so the app still runs; Backups remain on disk for restore.
                let memory = ModelConfiguration("Notlet", schema: schema, isStoredInMemoryOnly: true)
                container = try! ModelContainer(for: schema, configurations: [memory])
            }
        }
        isCloudKitMirroring = mirrors
        container.mainContext.autosaveEnabled = false
    }

    /// Moves the store and its sidecar files into `Recovered-<timestamp>/`. Nothing is deleted.
    private static func recoverCorruptStore() -> URL? {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
        let dest = applicationSupportURL.appendingPathComponent("Recovered-\(stamp)", isDirectory: true)
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        for suffix in ["", "-shm", "-wal"] {
            let src = URL(fileURLWithPath: storeURL.path + suffix)
            if fm.fileExists(atPath: src.path) {
                try? fm.moveItem(at: src, to: dest.appendingPathComponent(src.lastPathComponent))
            }
        }
        // The images belong to the store that was moved; without them it can't be opened again whole.
        if fm.fileExists(atPath: externalDataURL.path) {
            try? fm.moveItem(at: externalDataURL, to: dest.appendingPathComponent(externalDataURL.lastPathComponent))
        }
        return dest
    }
}
