import Foundation
import UniformTypeIdentifiers

/// What a click on a link in a note does. Link text can say one thing and point somewhere else, and
/// notes hold text pasted from anywhere, so a link never starts a program: those are shown in Finder.
enum LinkPolicy {
    enum Action: Equatable, Sendable {
        case open, reveal, ignore
    }

    /// Files that run something, or that point to another file or address, without being programs by type.
    private static let launchers: Set<String> = [
        "app", "command", "tool", "terminal", "workflow", "action", "scpt", "scptd", "applescript", "jar", "pkg", "mpkg",
        "prefpane", "saver", "mobileconfig", "fileloc", "inetloc", "webloc", "ftploc", "shortcut", "py", "rb", "pl", "sh",
    ]
    private static let programTypes: [UTType] = [.application, .executable, .script, .aliasFile, .symbolicLink, .pluginBundle]

    static func action(for url: URL) -> Action {
        switch url.scheme?.lowercased() {
        case nil, "javascript", "data", "vbscript": return .ignore
        case "file": return isProgram(url.resolvingSymlinksInPath()) ? .reveal : .open
        default: return .open
        }
    }

    private static func isProgram(_ url: URL) -> Bool {
        if launchers.contains(url.pathExtension.lowercased()) { return true }
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
        if let type = values?.contentType, programTypes.contains(where: { type.conforms(to: $0) }) { return true }
        return values?.isDirectory == false && url.pathExtension.isEmpty && FileManager.default.isExecutableFile(atPath: url.path)
    }
}
