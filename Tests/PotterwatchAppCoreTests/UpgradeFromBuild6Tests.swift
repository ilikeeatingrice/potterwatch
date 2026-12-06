import Foundation
import GRDB
import Testing
@testable import PotterwatchAppCore

/// Design 7.6: "Episodes that an earlier version downloaded by itself stay on the phone as saved
/// episodes." Version 1.0 build 6 kept the next 3 unplayed episodes
/// of each show. This opens a database in build 6's shape as the new app does at launch.
@Suite struct UpgradeFromBuild6Tests {
    let fake = FakeDownloader()
    let clock = TestClock()

    private func key(_ guid: String) -> EpisodeKey { EpisodeKey(showId: showA, guid: guid) }

    private func record(
        _ guid: String, day: Int, position: Double = 0, lastPlayed: Date? = nil, finished: Date? = nil
    ) -> EpisodeRecord {
        EpisodeRecord(
            showId: showA, guid: guid, title: guid,
            publishedAt: clock.now.addingTimeInterval(-Double(day) * 86_400),
            audioUrl: "https://example.com/audio/\(guid).mp3", durationSec: 3000,
            firstSeenAt: date("2026-11-01T00:00:00Z"), positionSec: position,
            lastPlayedAt: lastPlayed, finishedAt: finished)
    }

    @Test func build6DownloadsStaySavedAndNothingStarts() async throws {
        let folder = try tempFolder()
        let path = folder.appendingPathComponent("db/potterwatch.sqlite").path
        let store = DownloadStore(root: folder.appendingPathComponent("downloads", isDirectory: true))
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("db", isDirectory: true), withIntermediateDirectories: true)

        let now = clock.now
        let rows = [
            record("auto", day: 1),
            record("hand", day: 2),
            record("started", day: 3, position: 600, lastPlayed: now.addingTimeInterval(-3600)),
            record("finished", day: 4, lastPlayed: now.addingTimeInterval(-23 * 3600),
                   finished: now.addingTimeInterval(-23 * 3600)),
            record("queued", day: 5),
            record("removed", day: 6),
        ]
        let files = Dictionary(uniqueKeysWithValues: rows.map { ($0.guid, DownloadStore.file(for: $0)) })
        let onDisk = ["auto", "hand", "started", "finished"]

        // Build 6: only the "v1" migration, its rows and its setting.
        do {
            let queue = try DatabaseQueue(path: path)
            try AppDatabase.migrator.migrate(queue, upTo: "v1")
            try await queue.write { db in
                try ShowRecord(card: card(showA)).insert(db)
                for row in rows { try row.insert(db) }
                for guid in onDisk {
                    try db.execute(
                        sql: """
                            UPDATE episode SET downloadState = 'downloaded', downloadFile = ?,
                                downloadedBytes = 1000 WHERE guid = ?
                            """,
                        arguments: [files[guid], guid])
                }
                try db.execute(sql: "UPDATE episode SET savedByHand = 1 WHERE guid = 'hand'")
                try db.execute(
                    sql: """
                        UPDATE episode SET downloadState = 'queued', downloadFile = ?,
                            lastDownloadAttemptAt = ? WHERE guid = 'queued'
                        """,
                    arguments: [files["queued"], now.addingTimeInterval(-600)])
                try db.execute(sql: "UPDATE episode SET downloadState = 'removedByHand' WHERE guid = 'removed'")
                try db.execute(sql: "INSERT INTO setting (key, value) VALUES ('keepPerShow', '3')")
                try db.execute(sql: "INSERT INTO setting (key, value) VALUES ('speed', '1.5')")
            }
        }
        for guid in onDisk {
            let temporary = try tempFolder().appendingPathComponent("\(guid).tmp")
            try Data(count: 1000).write(to: temporary)
            try store.moveIntoPlace(temporary, as: files[guid]!)
        }
        // The system still runs build 6's automatic download of "queued".
        fake.setRunning([key("queued")])

        // The new app opens it as it does at launch.
        let database = try AppDatabase(path: path)
        let downloads = Downloads(
            database: database, downloader: fake, store: store, now: clock.closure, calendar: utc,
            freeBytes: { 100_000_000_000 })
        await downloads.reconcile()
        let plan = await downloads.plan()

        func row(_ guid: String) throws -> EpisodeRecord {
            try #require(try database.writer.read { db in
                try EpisodeRecord.fetchOne(db, key: ["showId": showA, "guid": guid])
            })
        }

        #expect(plan == DownloadPlan())
        #expect(fake.started.isEmpty)
        for guid in ["auto", "hand", "started"] {
            let episode = try row(guid)
            #expect(episode.downloadState == .downloaded, "\(guid)")
            #expect(episode.savedByHand, "\(guid)")
            #expect(episode.downloadStatus(onWiFi: true, allowCellular: false) == .saved, "\(guid)")
            #expect(store.exists(files[guid]!), "\(guid)")
        }
        #expect(try row("finished").downloadState == .downloaded)
        #expect(store.exists(files["finished"]!))

        // Build 6's automatic download on its way is stopped and forgotten.
        #expect(fake.cancelled == [key("queued")])
        let queued = try row("queued")
        #expect(queued.downloadState == DownloadState.none)
        #expect(queued.downloadFile == nil)
        #expect(!queued.savedByHand)
        #expect(queued.downloadStatus(onWiFi: true, allowCellular: false) == .notSaved)
        // Its file arriving late is thrown away.
        let late = try tempFolder().appendingPathComponent("late.tmp")
        try Data(count: 1000).write(to: late)
        try store.moveIntoPlace(late, as: files["queued"]!)
        await downloads.handle(.finished(key("queued"), file: files["queued"]!, bytes: 1000))
        #expect(!store.exists(files["queued"]!))
        #expect(try row("queued").downloadState == DownloadState.none)

        // A file removed by hand in build 6 reads as not saved.
        let removed = try row("removed")
        #expect(removed.downloadState == DownloadState.none)
        #expect(!removed.savedByHand)

        let settings = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT key, value FROM setting ORDER BY key")
                .map { "\($0["key"] as String)=\($0["value"] as String)" }
        }
        #expect(settings == ["speed=1.5"])

        // One hour later the finished episode is 24 hours finished: only its file goes.
        clock.advance(3600)
        #expect(await downloads.plan() == DownloadPlan(delete: [key("finished")]))
        #expect(!store.exists(files["finished"]!))
        #expect(try row("finished").downloadState == DownloadState.none)
        for guid in ["auto", "hand", "started"] {
            #expect(try row(guid).downloadState == .downloaded, "\(guid)")
            #expect(store.exists(files[guid]!), "\(guid)")
        }
        #expect(fake.started.isEmpty)
    }

    @Test func theMigrationsRunInOrder() throws {
        let database = try AppDatabase.inMemory()
        let applied = try database.writer.read { db in try AppDatabase.migrator.appliedMigrations(db) }
        #expect(applied == ["v1", "v2-downloads-on-demand"])
    }
}
