import Foundation

/// Unit tests run inside the app: it must then show nothing and stay away from the user's real data.
public enum UnitTestHost {
    public static let isActive = ["XCTestConfigurationFilePath", "XCTestBundlePath"].contains { ProcessInfo.processInfo.environment[$0] != nil }
}

/// Locations and identifiers shared between the app, its widget and its App Intents.
public enum SharedContainer {
    /// `group.<bundle-id>`, injected into Info.plist from the build settings.
    public static var appGroupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "NotletAppGroup") as? String) ?? "group.com.macloving.Notlet"
    }

    /// The App Group container, or `nil` when the build has no App Group entitlement (a build
    /// signed to run locally without a team). Callers must degrade gracefully.
    /// Resolved once: the entitlement can't change while the process runs.
    public static let groupURL: URL? = UnitTestHost.isActive ? nil : FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)

    public static let snapshotURL: URL? = groupURL?.appendingPathComponent("Library/Application Support/Notlet/widget-snapshot.json")
}

/// `notlet://` deep links.
public enum NotletURL {
    public static let scheme = "notlet"

    public static func dot(_ id: UUID) -> URL { URL(string: "\(scheme)://dot/\(id.uuidString)")! }
    public static let show = URL(string: "\(scheme)://show")!

    public enum Route: Equatable, Sendable {
        case show
        case dot(UUID)
    }

    public static func route(for url: URL) -> Route? {
        guard url.scheme == scheme else { return nil }
        switch url.host() {
        case "show": return .show
        case "dot":
            let comps = url.pathComponents.filter { $0 != "/" }
            if let first = comps.first, let id = UUID(uuidString: first) { return .dot(id) }
            return .show
        default: return nil
        }
    }
}
