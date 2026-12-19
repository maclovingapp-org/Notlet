import AppKit
import Observation

/// Live status of the only system permission Notlet can ever ask for: Automation (Apple Events)
/// for Notes, used solely by the opt-in "Send instantly" feature. Checking never prompts.
@MainActor
@Observable
final class PermissionCenter {
    enum Status: String {
        case notRequested, allowed, denied, unavailable

        var title: String {
            switch self {
            case .notRequested: String(localized: "Not requested")
            case .allowed: String(localized: "Allowed")
            case .denied: String(localized: "Denied")
            case .unavailable: String(localized: "Notes not installed")
            }
        }
    }

    private(set) var notesAutomation: Status
    private(set) var isRequesting = false
    private let defaultsKey = "notesAutomationStatus"
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init() {
        notesAutomation = Status(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .notRequested
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Re-checks without prompting (e.g. after the user changed System Settings).
    func refresh() {
        Task {
            let status = await Task.detached { AppleNotesExporter.automationStatus(askUserIfNeeded: false) }.value
            apply(status, fromRequest: false)
        }
    }

    /// Shows macOS's "Notlet wants to control Notes" prompt (once), via a harmless probe.
    func requestNotesAutomation() async {
        isRequesting = true
        defer { isRequesting = false }
        // The probe needs Notes running; launch it hidden in the background.
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Notes"),
           NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Notes").isEmpty {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.hides = true
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
            try? await Task.sleep(for: .milliseconds(800))
        }
        let status = await Task.detached { AppleNotesExporter.automationStatus(askUserIfNeeded: true) }.value
        apply(status, fromRequest: true)
    }

    private func apply(_ status: AppleNotesExporter.AutomationStatus, fromRequest: Bool) {
        let mapped: Status? = switch status {
        case .allowed: .allowed
        case .denied: .denied
        case .notesMissing: .unavailable
        case .notDetermined: fromRequest ? .notRequested : nil  // unknown (e.g. Notes not running): keep last known
        }
        guard let mapped else { return }
        notesAutomation = mapped
        UserDefaults.standard.set(mapped.rawValue, forKey: defaultsKey)
    }

    static let automationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
}
