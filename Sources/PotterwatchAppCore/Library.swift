import Foundation
import GRDB
import PotterwatchCore

/// An episode with the two things every list row needs from its show.
public struct EpisodeItem: Identifiable, Equatable, Sendable {
    public var episode: EpisodeRecord
    public var showTitle: String
    public var showArtworkUrl: String?

    public init(episode: EpisodeRecord, showTitle: String, showArtworkUrl: String?) {
        self.episode = episode
        self.showTitle = showTitle
        self.showArtworkUrl = showArtworkUrl
    }

    public var id: EpisodeKey { episode.key }
    /// The show's cover first, so a show looks the same everywhere.
    public var artworkUrl: String? { showArtworkUrl ?? episode.artworkUrl }
}

/// One tile on the Shows screen.
public struct ShowSummary: Identifiable, Equatable, Sendable {
    public var show: ShowRecord
    public var newCount: Int
    public var episodeCount: Int
    public var lastEpisodeAt: Date?

    public var id: String { show.id }
}

/// What a show's filters hide. Plan 05 shows it under the episode list.
public struct HiddenCounts: Equatable, Sendable {
    public var played: Int
    public var previews: Int

    public init(played: Int, previews: Int) {
        self.played = played
        self.previews = previews
    }
}

public enum SettingKey: String, Sendable {
    case speed
    case allowCellularDownloads
    case lastFeedCheckAt
    /// When the owner last had the app open.
    case lastOpenAt
    /// Plan 05: when iOS last ran a background refresh.
    case lastBackgroundCheckAt
}

/// Reads and changes what the screens show. Every method is one short database transaction.
public struct Library: Sendable {
    public static let continueLimit = 20
    public static let newLimit = 50
    public static let newMaxAge: TimeInterval = 30 * 24 * 60 * 60
    public static let continueMinimumSec: Double = 30
    /// An episode not played for this long leaves Continue listening (design 7.1). 60 days.
    public static let continueMaxIdle: TimeInterval = 60 * 24 * 60 * 60
    /// History loads this many rows at a time (design 7.8).
    public static let historyPageSize = 100

    public let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    // MARK: Shows

    /// The cover addresses of the shows on the list (not removed), without nil or empty ones.
    public func showCoverAddresses() throws -> Set<String> {
        try database.writer.read { db in
            Set(try String.fetchAll(
                db, sql: "SELECT artworkUrl FROM show WHERE removedAt IS NULL AND artworkUrl IS NOT NULL AND artworkUrl != ''"))
        }
    }

    /// Shows on the list, newest added first. Removed shows are left out.
    public func shows(now: Date) throws -> [ShowSummary] {
        try database.writer.read { db in
            let shows = try ShowRecord.fetchAll(
                db, sql: "SELECT * FROM show WHERE removedAt IS NULL ORDER BY addedAt DESC, id")
            let newCounts = Dictionary(
                grouping: try Self.newItems(db, now: now), by: \.episode.showId
            ).mapValues(\.count)
            return try shows.map { show in
                let row = try Row.fetchOne(
                    db,
                    sql: """
                        SELECT COUNT(*) AS episodeCount, MAX(publishedAt) AS lastEpisodeAt
                        FROM episode WHERE showId = ? AND audioUrl != '' AND goneFromFeed = 0
                        """,
                    arguments: [show.id])
                return ShowSummary(
                    show: show,
                    newCount: newCounts[show.id] ?? 0,
                    episodeCount: row?["episodeCount"] ?? 0,
                    lastEpisodeAt: row?["lastEpisodeAt"])
            }
        }
    }

    public func show(id: String) throws -> ShowRecord? {
        try database.writer.read { db in try ShowRecord.fetchOne(db, key: id) }
    }

    // MARK: Episodes

    /// The episodes of one show in its sort order, with both filters applied.
    public func episodes(showId: String) throws -> [EpisodeRecord] {
        try database.writer.read { db in
            guard let show = try ShowRecord.fetchOne(db, key: showId) else { return [] }
            return try Self.ordered(db, show: show).filter { !show.hides($0) }
        }
    }

    /// Every episode of one show that has audio, in its sort order, no filters.
    public func allEpisodes(showId: String) throws -> [EpisodeRecord] {
        try database.writer.read { db in
            guard let show = try ShowRecord.fetchOne(db, key: showId) else { return [] }
            return try Self.ordered(db, show: show)
        }
    }

    public func hiddenCounts(showId: String) throws -> HiddenCounts {
        try database.writer.read { db in
            guard let show = try ShowRecord.fetchOne(db, key: showId) else {
                return HiddenCounts(played: 0, previews: 0)
            }
            let all = try Self.ordered(db, show: show)
            let previews = show.hidePreviews ? all.filter(\.isShortPreview).count : 0
            let played = show.unplayedOnly
                ? all.filter { $0.isFinished && !(show.hidePreviews && $0.isShortPreview) }.count
                : 0
            return HiddenCounts(played: played, previews: previews)
        }
    }

    /// At least 30 seconds played and not finished, most recently played first, at most 20.
    public func continueListening(now: Date) throws -> [EpisodeItem] {
        try database.writer.read { db in
            try Self.items(
                db,
                where: """
                    episode.positionSec >= ? AND episode.finishedAt IS NULL
                    AND episode.audioUrl != '' AND show.removedAt IS NULL
                    AND episode.lastPlayedAt > ?
                    ORDER BY episode.lastPlayedAt DESC LIMIT ?
                    """,
                arguments: [Self.continueMinimumSec, now.addingTimeInterval(-Self.continueMaxIdle),
                            Self.continueLimit])
        }
    }

    /// Listened episodes from the phone's database, newest first, with one extra row for paging.
    public func history(limit: Int, playing: EpisodeKey? = nil) throws -> HistoryPage {
        let count = max(0, limit)
        let fetchLimit = count == Int.max ? count : count + 1
        return try database.writer.read { db in
            let items = try Self.items(
                db,
                where: """
                    (episode.positionSec >= ? OR episode.finishedAt IS NOT NULL
                     OR (episode.showId = ? AND episode.guid = ?))
                    AND COALESCE(episode.lastPlayedAt, episode.finishedAt) IS NOT NULL
                    AND episode.audioUrl != '' AND show.removedAt IS NULL
                    ORDER BY COALESCE(episode.lastPlayedAt, episode.finishedAt) DESC,
                             episode.showId, episode.guid
                    LIMIT ?
                    """,
                arguments: [Self.continueMinimumSec, playing?.showId, playing?.guid, fetchLimit])
            let entries = items.prefix(count).compactMap { item -> HistoryEntry? in
                guard let listenedAt = item.episode.lastPlayedAt ?? item.episode.finishedAt else {
                    return nil
                }
                return HistoryEntry(item: item, listenedAt: listenedAt)
            }
            return HistoryPage(entries: entries, hasMore: items.count > count)
        }
    }

    /// New, not started, not finished, at most 30 days old, newest first, at most 50.
    /// Short previews are left out for shows that hide them.
    public func newEpisodes(now: Date) throws -> [EpisodeItem] {
        try database.writer.read { db in try Self.newItems(db, now: now) }
    }

    /// New episodes first seen after the last opening. Before any opening, all of New counts.
    public func iconNumber(now: Date) throws -> Int {
        try database.writer.read { db in
            let items = try Self.newItems(db, now: now)
            guard let lastOpen = try Self.setting(db, .lastOpenAt).flatMap(Self.openDate) else {
                return items.count
            }
            return items.filter { $0.episode.firstSeenAt > lastOpen }.count
        }
    }

    /// The episode that plays after `key`, by the core's plays-next rule. Nil means stop.
    public func playsNext(after key: EpisodeKey) throws -> EpisodeItem? {
        try database.writer.read { db in
            guard let show = try ShowRecord.fetchOne(db, key: key.showId) else { return nil }
            let rows = try Self.feedOrder(db, showId: show.id)
            guard let guid = PlayNext.next(
                after: key.guid, in: rows.map(\.playNextCandidate),
                unplayedOnly: show.unplayedOnly, hidePreviews: show.hidePreviews)
            else { return nil }
            return try Self.items(
                db, where: "episode.showId = ? AND episode.guid = ?", arguments: [show.id, guid]
            ).first
        }
    }

    public func item(_ key: EpisodeKey) throws -> EpisodeItem? {
        try database.writer.read { db in
            try Self.items(
                db, where: "episode.showId = ? AND episode.guid = ?",
                arguments: [key.showId, key.guid]
            ).first
        }
    }

    /// The episode played most recently that is not finished. The player loads it at launch.
    public func lastPlayed() throws -> EpisodeItem? {
        try database.writer.read { db in
            try Self.items(
                db,
                where: """
                    episode.lastPlayedAt IS NOT NULL AND episode.finishedAt IS NULL
                    AND episode.audioUrl != '' AND show.removedAt IS NULL
                    ORDER BY episode.lastPlayedAt DESC LIMIT 1
                    """,
                arguments: []
            ).first
        }
    }

    // MARK: Changes

    /// Clears one New row for good. Playback and downloads stay untouched; no iCloud change.
    public func clearFromNew(_ key: EpisodeKey) throws {
        try database.writer.write { db in
            try db.execute(
                sql: "UPDATE episode SET isNew = 0 WHERE showId = ? AND guid = ?",
                arguments: [key.showId, key.guid])
        }
    }

    /// Clears every new mark, including hidden rows. Returns how many were cleared.
    @discardableResult
    public func clearAllNew() throws -> Int {
        try database.writer.write { db in
            try db.execute(sql: "UPDATE episode SET isNew = 0 WHERE isNew = 1")
            return db.changesCount
        }
    }

    public func markPlayed(_ key: EpisodeKey, now: Date) throws {
        try database.writer.write { db in
            try db.execute(
                sql: "UPDATE episode SET finishedAt = ?, isNew = 0 WHERE showId = ? AND guid = ?",
                arguments: [now, key.showId, key.guid])
            try Self.markDirty(db, showId: key.showId)
        }
    }

    public func markUnplayed(_ key: EpisodeKey) throws {
        try database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE episode SET finishedAt = NULL, positionSec = 0, lastPlayedAt = NULL
                    WHERE showId = ? AND guid = ?
                    """,
                arguments: [key.showId, key.guid])
            try Self.markDirty(db, showId: key.showId)
        }
    }

    /// Records where the owner is in an episode. A started episode is no longer new.
    public func savePosition(_ key: EpisodeKey, seconds: Double, now: Date) throws {
        try database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE episode SET positionSec = ?, lastPlayedAt = ?, isNew = 0
                    WHERE showId = ? AND guid = ?
                    """,
                arguments: [max(0, seconds), now, key.showId, key.guid])
            try Self.markDirty(db, showId: key.showId)
        }
    }

    public func setSort(showId: String, _ sort: PotterwatchCore.SortOrder) throws {
        try database.writer.write { db in
            try db.execute(
                sql: "UPDATE show SET sort = ?, stateDirty = 1 WHERE id = ?",
                arguments: [sort.rawValue, showId])
        }
    }

    public func setFilters(showId: String, unplayedOnly: Bool, hidePreviews: Bool) throws {
        try database.writer.write { db in
            try db.execute(
                sql: "UPDATE show SET unplayedOnly = ?, hidePreviews = ?, stateDirty = 1 WHERE id = ?",
                arguments: [unplayedOnly, hidePreviews, showId])
        }
    }

    // MARK: Settings

    public func setting(_ key: SettingKey) throws -> String? {
        try database.writer.read { db in try Self.setting(db, key) }
    }

    public func set(_ key: SettingKey, to value: String) throws {
        try database.writer.write { db in try Self.set(db, key, to: value) }
    }

    /// The one global playback speed. 1.0 until the owner changes it.
    public func speed() throws -> Double {
        try setting(.speed).flatMap(Double.init) ?? 1.0
    }

    public func setSpeed(_ speed: Double) throws {
        try set(.speed, to: String(speed))
    }

    public func lastFeedCheckAt() throws -> Date? {
        try setting(.lastFeedCheckAt).flatMap { ISO8601DateFormatter().date(from: $0) }
    }

    /// Records when the app becomes active or leaves the front, preserving milliseconds.
    public func noteAppOpen(at now: Date) throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        try set(.lastOpenAt, to: formatter.string(from: now))
    }

    public func lastOpenAt() throws -> Date? {
        try setting(.lastOpenAt).flatMap(Self.openDate)
    }

    /// Accepts both fractional timestamps and older whole-second values.
    private static func openDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    // MARK: Shared SQL

    static func setting(_ db: Database, _ key: SettingKey) throws -> String? {
        try String.fetchOne(db, sql: "SELECT value FROM setting WHERE key = ?", arguments: [key.rawValue])
    }

    static func set(_ db: Database, _ key: SettingKey, to value: String) throws {
        try db.execute(
            sql: "INSERT INTO setting (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            arguments: [key.rawValue, value])
    }

    static func markDirty(_ db: Database, showId: String) throws {
        try db.execute(sql: "UPDATE show SET stateDirty = 1 WHERE id = ?", arguments: [showId])
    }

    /// The order the core's rules treat as "feed order": newest first, ties by guid.
    static func feedOrder(_ db: Database, showId: String) throws -> [EpisodeRecord] {
        try EpisodeRecord.fetchAll(
            db,
            sql: "SELECT * FROM episode WHERE showId = ? AND audioUrl != '' ORDER BY publishedAt DESC, guid",
            arguments: [showId])
    }

    /// Every episode of the show in the show's sort order, through the same function plays-next uses.
    static func ordered(_ db: Database, show: ShowRecord) throws -> [EpisodeRecord] {
        let rows = try feedOrder(db, showId: show.id)
        let byGuid = Dictionary(rows.map { ($0.guid, $0) }, uniquingKeysWith: { first, _ in first })
        return PlayNext.ordered(rows.map(\.playNextCandidate), by: show.sort)
            .compactMap { byGuid[$0.guid] }
    }

    static func newItems(_ db: Database, now: Date) throws -> [EpisodeItem] {
        let oldest = now.addingTimeInterval(-newMaxAge)
        let candidates = try items(
            db,
            where: """
                episode.isNew = 1 AND episode.lastPlayedAt IS NULL AND episode.finishedAt IS NULL
                AND episode.positionSec = 0 AND episode.audioUrl != '' AND show.removedAt IS NULL
                AND COALESCE(episode.publishedAt, episode.firstSeenAt) >= ?
                ORDER BY COALESCE(episode.publishedAt, episode.firstSeenAt) DESC, episode.guid
                """,
            arguments: [oldest],
            withFilters: true)
        return Array(candidates.prefix(newLimit))
    }

    /// Episodes joined with their show. With `withFilters`, previews of shows that hide them
    /// are dropped.
    static func items(
        _ db: Database, where clause: String, arguments: StatementArguments,
        withFilters: Bool = false
    ) throws -> [EpisodeItem] {
        let sql = """
            SELECT episode.*, show.title AS showTitle, show.artworkUrl AS showArtworkUrl,
                   show.hidePreviews AS showHidesPreviews
            FROM episode JOIN show ON show.id = episode.showId
            WHERE \(clause)
            """
        return try Row.fetchAll(db, sql: sql, arguments: arguments).compactMap { row in
            let episode = try EpisodeRecord(row: row)
            let hidesPreviews: Bool = row["showHidesPreviews"]
            if withFilters && hidesPreviews && episode.isShortPreview { return nil }
            return EpisodeItem(
                episode: episode, showTitle: row["showTitle"],
                showArtworkUrl: row["showArtworkUrl"])
        }
    }
}
