import Foundation

/// Decides what to do when a synced (remote) version of a note arrives while the editor holds
/// a version of its own. Last-writer-wins by `updatedAt`, but text is never discarded: whenever
/// the losing side has text the winner doesn't, both are written to Backups first.
enum ConflictPolicy {
    struct Version: Equatable, Sendable {
        var markdown: String
        var updatedAt: Date
    }

    enum Decision: Equatable, Sendable {
        /// Nothing to do (the remote change is ours, or identical).
        case none
        /// No local edits pending: show the remote version.
        case applyRemote
        /// Both sides changed. Back up both; keep whichever is newer.
        case conflict(keepLocal: Bool)
    }

    /// - Parameters:
    ///   - base: the version the editor was last in sync with.
    ///   - local: what the editor shows now (`updatedAt` = time of the last keystroke).
    ///   - remote: what the store holds after the sync import.
    static func decide(base: Version, local: Version, remote: Version, remoteIsFromThisDevice: Bool) -> Decision {
        if remoteIsFromThisDevice || remote.markdown == local.markdown { return .none }
        if remote.updatedAt <= base.updatedAt && remote.markdown == base.markdown { return .none }
        let localChanged = local.markdown != base.markdown
        if !localChanged { return .applyRemote }
        return .conflict(keepLocal: local.updatedAt >= remote.updatedAt)
    }
}
