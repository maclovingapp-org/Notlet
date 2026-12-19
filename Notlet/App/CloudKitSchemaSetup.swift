#if DEBUG
import AppKit
import CloudKit
import CoreData
import SwiftData

/// Creates every record type and field in the CloudKit development environment, ready to deploy to
/// production. Normal sync only creates fields that have held a value, which would leave the
/// production schema incomplete. Run a Debug build with iCloud on and the launch argument
/// `--init-cloudkit-schema`. It uses a throwaway store and exits without touching any notes.
enum CloudKitSchemaSetup {
    static var isRequested: Bool { CommandLine.arguments.contains("--init-cloudkit-schema") }

    /// Runs off the main thread: the CloudKit requests need the main run loop free to finish.
    static func start() {
        // Foreground, so CloudKit doesn't treat the requests as deferrable background work.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        Thread.detachNewThread { runAndExit() }
    }

    private static func runAndExit() -> Never {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NotletSchema-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func finish(_ line: String, code: Int32) -> Never {
            print("NOTLET_SCHEMA \(line)")
            fflush(stdout)
            try? FileManager.default.removeItem(at: folder)
            exit(code)
        }
        do {
            let status = accountStatus()
            print("NOTLET_SCHEMA iCloud account: \(status)")
            print("NOTLET_SCHEMA direct zone test: \(probeZone())")
            fflush(stdout)
            guard let model = NSManagedObjectModel.makeManagedObjectModel(for: [Dot.self, Note.self, Attachment.self]) else {
                finish("failed: couldn't build the Core Data model", code: 1)
            }
            let description = NSPersistentStoreDescription(url: folder.appendingPathComponent("Schema.store"))
            description.shouldAddStoreAsynchronously = false
            description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: PersistenceController.cloudKitContainerID)
            let container = NSPersistentCloudKitContainer(name: "NotletSchema", managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            var loadError: (any Error)?
            container.loadPersistentStores { _, error in loadError = error }
            if let loadError { throw loadError }
            // Let mirroring finish its own setup first; initializing during setup can time out.
            let setupDone = DispatchSemaphore(value: 0)
            let observer = NotificationCenter.default.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                                                  object: container, queue: nil) { note in
                guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                      event.endDate != nil else { return }
                print("NOTLET_SCHEMA event type \(event.type.rawValue) ok \(event.succeeded) \(event.error.map { "\($0)" } ?? "")")
                fflush(stdout)
                if event.type == .setup { setupDone.signal() }
            }
            let waited = setupDone.wait(timeout: .now() + 300)
            print("NOTLET_SCHEMA setup \(waited == .success ? "finished" : "still waiting after 5 minutes")")
            fflush(stdout)
            try container.initializeCloudKitSchema(options: [])
            NotificationCenter.default.removeObserver(observer)
            finish("created in \(PersistenceController.cloudKitContainerID)", code: 0)
        } catch {
            finish("failed: \(error)", code: 1)
        }
    }

    /// Saves and deletes a zone directly, so a stuck request reports its real error.
    private static func probeZone() -> String {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result = "no answer after 90s"
        let database = CKContainer(identifier: PersistenceController.cloudKitContainerID).privateCloudDatabase
        let zone = CKRecordZone(zoneName: "NotletProbe")
        let operation = CKModifyRecordZonesOperation(recordZonesToSave: [zone], recordZoneIDsToDelete: nil)
        operation.qualityOfService = .userInitiated
        operation.configuration.timeoutIntervalForRequest = 60
        operation.modifyRecordZonesResultBlock = { outcome in
            switch outcome {
            case .success: result = "saved"
            case .failure(let error): result = "failed: \(error)"
            }
            done.signal()
        }
        database.add(operation)
        _ = done.wait(timeout: .now() + 90)
        if result == "saved" {
            let cleaned = DispatchSemaphore(value: 0)
            database.delete(withRecordZoneID: zone.zoneID) { _, _ in cleaned.signal() }
            _ = cleaned.wait(timeout: .now() + 30)
        }
        return result
    }

    private static func accountStatus() -> String {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result = "unknown"
        CKContainer(identifier: PersistenceController.cloudKitContainerID).accountStatus { status, error in
            result = "\(status.rawValue) (1 means available)\(error.map { " \($0)" } ?? "")"
            done.signal()
        }
        _ = done.wait(timeout: .now() + 20)
        return result
    }
}
#endif
