import Foundation
import GRDB
import PotterwatchCore

public enum StateWriteReason: Sendable {
    /// Called every few seconds while audio plays. Writes a show at most once a minute.
    case playing
    case pause
    case finish
    case background
}

/// Writes `state/<show-id>.json` for every show whose listening state changed, and reads
/// those files back into a fresh database.
public struct StateWriter: Sendable {
    public static let playingInterval: TimeInterval = 60

    private let database: AppDatabase
    private let cloud: any CloudFolder
    private let now: @Sendable () -> Date

    public init(database: AppDatabase, cloud: any CloudFolder, now: @escaping @Sendable () -> Date) {
        self.database = database
        self.cloud = cloud
        self.now = now
    }

    /// The state file content for one show, built from the database.
    public func state(showId: String) throws -> ShowState? {
        try database.writer.read { db in
            guard let show = try ShowRecord.fetchOne(db, key: showId) else { return nil }
            return try Self.build(db, show: show)
        }
    }

    /// Writes every changed show. Returns the ids it wrote.
    @discardableResult
    public func flush(_ reason: StateWriteReason) async -> [String] {
        guard await cloud.status == .available else { return [] }
        let stamp = now()
        let due: [ShowState]
        do {
            due = try await database.writer.write { db in
                var states: [ShowState] = []
                let dirty = try ShowRecord.fetchAll(
                    db, sql: "SELECT * FROM show WHERE stateDirty = 1 ORDER BY id")
                for var show in dirty {
                    if reason == .playing, let last = show.lastStateWriteAt,
                       stamp.timeIntervalSince(last) < Self.playingInterval {
                        continue
                    }
                    states.append(try Self.build(db, show: show))
                    show.stateDirty = false
                    show.lastStateWriteAt = stamp
                    try show.update(db)
                }
                return states
            }
        } catch {
            return []
        }
        var written: [String] = []
        for state in due {
            do {
                try await cloud.write(state)
                written.append(state.showId)
            } catch {
                try? await database.writer.write { db in
                    try Library.markDirty(db, showId: state.showId)
                }
            }
        }
        return written
    }

    /// Fills progress, sort and filters from state files. A show that already has progress
    /// in the database is left alone, so this only ever fills an empty show.
    public func restore(from states: [ShowState]) throws {
        let stamp = now()
        try database.writer.write { db in
            for state in states where state.v == ShowState.currentVersion {
                guard var show = try ShowRecord.fetchOne(db, key: state.showId) else { continue }
                let hasProgress = try Bool.fetchOne(
                    db,
                    sql: """
                        SELECT EXISTS(SELECT 1 FROM episode WHERE showId = ?
                        AND (lastPlayedAt IS NOT NULL OR finishedAt IS NOT NULL))
                        """,
                    arguments: [show.id]) ?? false
                guard !hasProgress else { continue }
                show.sort = state.sort
                show.unplayedOnly = state.unplayedOnly
                show.hidePreviews = state.hidePreviews
                try show.update(db)
                for saved in state.episodes {
                    if var row = try EpisodeRecord.fetchOne(
                        db, key: ["showId": show.id, "guid": saved.guid]) {
                        row.positionSec = Double(saved.positionSec)
                        row.lastPlayedAt = saved.lastPlayedAt
                        row.finishedAt = saved.finishedAt
                        row.isNew = false
                        try row.update(db)
                    } else {
                        // Not in the feed (yet). Keep the progress; the next check fills the
                        // audio address if the feed still has the episode.
                        var row = EpisodeRecord(
                            showId: show.id, guid: saved.guid, title: saved.title,
                            publishedAt: saved.publishedAt, audioUrl: "",
                            durationSec: saved.durationSec, firstSeenAt: stamp,
                            positionSec: Double(saved.positionSec),
                            lastPlayedAt: saved.lastPlayedAt, finishedAt: saved.finishedAt)
                        row.goneFromFeed = true
                        try row.insert(db)
                    }
                }
            }
        }
    }

    static func build(_ db: Database, show: ShowRecord) throws -> ShowState {
        let played = try EpisodeRecord.fetchAll(
            db,
            sql: """
                SELECT * FROM episode WHERE showId = ?
                AND (lastPlayedAt IS NOT NULL OR finishedAt IS NOT NULL)
                ORDER BY COALESCE(lastPlayedAt, finishedAt) DESC, guid
                """,
            arguments: [show.id])
        return ShowState(
            showId: show.id,
            sort: show.sort,
            unplayedOnly: show.unplayedOnly,
            hidePreviews: show.hidePreviews,
            lastCheckedAt: show.lastCheckedAt,
            lastCheckError: show.lastCheckError,
            episodes: played.map { episode in
                EpisodeState(
                    guid: episode.guid,
                    title: episode.title,
                    publishedAt: episode.publishedAt,
                    durationSec: episode.durationSec,
                    positionSec: Int(episode.positionSec),
                    lastPlayedAt: episode.lastPlayedAt,
                    finishedAt: episode.finishedAt)
            })
    }
}
