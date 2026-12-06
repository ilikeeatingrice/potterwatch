import Foundation
import GRDB

/// The phone's database. "v1" creates every table that plans 04 to 07 use; "v2-downloads-on-demand"
/// (task 09) carries build 6's automatic downloads over to downloads on demand.
public struct AppDatabase: Sendable {
    public let writer: any DatabaseWriter

    /// Opens (or creates) the database file at `path` and runs the migration.
    public init(path: String) throws {
        let folder = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try self.init(writer: DatabasePool(path: path))
    }

    private init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// A database that lives in memory only. Tests use it.
    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(writer: DatabaseQueue())
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "show") { t in
                t.primaryKey("id", .text)
                t.column("feedUrl", .text).notNull()
                t.column("title", .text).notNull()
                t.column("author", .text)
                t.column("artworkUrl", .text)
                t.column("directoryId", .integer)
                t.column("addedAt", .datetime).notNull()
                t.column("addedBy", .text).notNull()
                t.column("note", .text)
                t.column("showType", .text).notNull().defaults(to: "episodic")
                t.column("sort", .text).notNull().defaults(to: "newestFirst")
                t.column("unplayedOnly", .boolean).notNull().defaults(to: false)
                t.column("hidePreviews", .boolean).notNull().defaults(to: true)
                t.column("etag", .text)
                t.column("lastModified", .text)
                t.column("lastCheckedAt", .datetime)
                t.column("lastCheckError", .text)
                t.column("removedAt", .datetime)
                t.column("cardMissingSince", .datetime)
                t.column("removalConfirmedOnPhone", .boolean).notNull().defaults(to: false)
                t.column("pendingCardWrite", .boolean).notNull().defaults(to: false)
                t.column("stateDirty", .boolean).notNull().defaults(to: false)
                t.column("lastStateWriteAt", .datetime)
            }
            try db.create(table: "episode") { t in
                t.column("showId", .text).notNull()
                    .references("show", onDelete: .cascade)
                t.column("guid", .text).notNull()
                t.primaryKey(["showId", "guid"])
                t.column("title", .text).notNull()
                t.column("publishedAt", .datetime)
                t.column("audioUrl", .text).notNull()
                t.column("audioType", .text)
                t.column("audioBytes", .integer)
                t.column("durationSec", .integer)
                t.column("episodeType", .text)
                t.column("episodeNumber", .integer)
                t.column("seasonNumber", .integer)
                t.column("artworkUrl", .text)
                t.column("summary", .text)
                t.column("transcriptUrl", .text)
                t.column("firstSeenAt", .datetime).notNull()
                t.column("isNew", .boolean).notNull().defaults(to: false)
                t.column("positionSec", .double).notNull().defaults(to: 0)
                t.column("lastPlayedAt", .datetime)
                t.column("finishedAt", .datetime)
                t.column("savedByHand", .boolean).notNull().defaults(to: false)
                t.column("downloadState", .text).notNull().defaults(to: "none")
                t.column("downloadFile", .text)
                t.column("downloadedBytes", .integer)
                t.column("downloadFailuresToday", .integer).notNull().defaults(to: 0)
                t.column("lastDownloadAttemptAt", .datetime)
                t.column("goneFromFeed", .boolean).notNull().defaults(to: false)
            }
            try db.create(indexOn: "episode", columns: ["lastPlayedAt"])
            try db.create(indexOn: "episode", columns: ["isNew"])
            try db.create(table: "setting") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
            }
        }
        // Task 09, design 7.6: nothing downloads by itself any more. Episodes build 6 downloaded
        // by itself stay on the phone as saved episodes; its automatic downloads still on their
        // way are forgotten (`Downloads.reconcile` cancels them); "removed by hand" is plain
        // "not saved"; the "episodes kept per show" setting goes.
        migrator.registerMigration("v2-downloads-on-demand") { db in
            try db.execute(sql: """
                UPDATE episode SET savedByHand = 1 WHERE downloadState = 'downloaded';
                UPDATE episode SET downloadState = 'none', downloadFile = NULL, downloadedBytes = NULL
                    WHERE downloadState IN ('queued', 'downloading') AND savedByHand = 0;
                UPDATE episode SET downloadState = 'none' WHERE downloadState = 'removedByHand';
                DELETE FROM setting WHERE key = 'keepPerShow';
                """)
        }
        return migrator
    }
}
