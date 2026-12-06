import Foundation
import GRDB
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct NewClearTests {
    @Test func clearingOneEpisodeOnlyChangesItsNewMark() throws {
        let world = try World()
        try world.insertShow(showA)
        for guid in ["clear", "keep"] {
            try world.insertEpisode(showA, guid, published: "2026-12-03T10:00:00Z", isNew: true)
        }
        try world.updateEpisode(showA, "clear") {
            $0.savedByHand = true
            $0.downloadState = .downloaded
            $0.downloadFile = "saved.mp3"
            $0.downloadedBytes = 1234
            $0.downloadFailuresToday = 2
            $0.lastDownloadAttemptAt = world.clock.now
        }
        var expected = try #require(try world.episode(showA, "clear"))
        expected.isNew = false
        try world.library.clearFromNew(expected.key)
        #expect(try world.library.newEpisodes(now: world.clock.now).map(\.id.guid) == ["keep"])
        let cleared = try #require(try world.episode(showA, "clear"))
        #expect(cleared == expected)
        #expect(cleared.finishedAt == nil)
        #expect(cleared.positionSec == 0)
        #expect(cleared.lastPlayedAt == nil)
        #expect(!cleared.isNew)
        #expect(try world.library.episodes(showId: showA).contains(cleared))
        #expect(try world.show(showA)?.stateDirty == false)
        #expect(try world.library.continueListening(now: world.clock.now).isEmpty)
        #expect(try world.library.history(limit: 100).entries.isEmpty)
    }

    @Test func aClearedEpisodeStaysClearedWhenTheFeedListsItAgain() async throws {
        let items = [
            FeedItem(guid: "clear", title: "Old", pubDate: "Thu, 03 Dec 2026 10:00:00 +0000"),
            FeedItem(guid: "fresh", title: "Fresh", pubDate: "Thu, 03 Dec 2026 11:00:00 +0000"),
        ]
        let world = try World(routes: ["https://example.com/\(showA).xml":
            HTTPResponse(status: 200, body: feedXML(items: items))])
        try world.insertShow(showA) { $0.lastCheckedAt = date("2026-12-02T00:00:00Z") }
        try await world.cloud.write(card(showA))
        try world.insertEpisode(showA, "clear", published: "2026-12-03T10:00:00Z", isNew: true)
        try world.library.clearFromNew(.init(showId: showA, guid: "clear"))
        await world.refresher.refreshAll()
        #expect(try world.episode(showA, "clear")?.isNew == false)
        #expect(try world.episode(showA, "fresh")?.isNew == true)
        #expect(try world.library.newEpisodes(now: world.clock.now).map(\.id.guid) == ["fresh"])
    }

    @Test func theClearedMarkSurvivesReopeningTheDatabase() throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("library.sqlite").path
        let now = TestClock().now
        let episode = EpisodeRecord(showId: showA, guid: "clear", title: "Clear",
                                    audioUrl: "https://example.com/clear.mp3", firstSeenAt: now,
                                    isNew: true)
        do {
            let database = try AppDatabase(path: path)
            try database.writer.write { db in
                try ShowRecord(card: card(showA)).insert(db)
                try episode.insert(db)
            }
            try Library(database: database).clearFromNew(episode.key)
        }
        let library = Library(database: try AppDatabase(path: path))
        #expect(try library.newEpisodes(now: now).isEmpty)
        #expect(try library.item(episode.key)?.episode.isNew == false)
    }

    @Test func clearAllAlsoClearsHiddenOldAndOverflowEpisodes() throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertShow(showB)
        for index in 0..<60 {
            try world.insertEpisode(showA, "new-\(index)", published: "2026-12-03T10:00:00Z", isNew: true)
        }
        try world.insertEpisode(showB, "preview", published: "2026-12-03T10:00:00Z",
                                duration: 90, type: "trailer", isNew: true)
        try world.insertEpisode(showB, "old", published: "2026-10-01T00:00:00Z", isNew: true)
        try world.insertEpisode(showB, "started", published: "2026-12-03T10:00:00Z",
                                position: 123, lastPlayed: "2026-12-03T11:00:00Z")
        try world.insertEpisode(showB, "finished", published: "2026-12-03T10:00:00Z",
                                finished: "2026-12-03T11:00:00Z")
        let before = try world.database.writer.read { db in
            try EpisodeRecord.fetchAll(db, sql: "SELECT * FROM episode ORDER BY showId, guid")
        }
        #expect(try world.library.newEpisodes(now: world.clock.now).count == Library.newLimit)
        #expect(try world.library.clearAllNew() == 62)
        let after = try world.database.writer.read { db in
            try EpisodeRecord.fetchAll(db, sql: "SELECT * FROM episode ORDER BY showId, guid")
        }
        #expect(after == before.map { row in
            var cleared = row
            cleared.isNew = false
            return cleared
        })
        #expect(try world.library.newEpisodes(now: world.clock.now).isEmpty)
        // Change only the filter so any dirty mark would have come from clearing.
        try world.database.writer.write { db in
            try db.execute(sql: "UPDATE show SET hidePreviews = 0")
        }
        #expect(try world.library.newEpisodes(now: world.clock.now).isEmpty)
        #expect(try world.episode(showB, "started")?.positionSec == 123)
        #expect(try world.library.shows(now: world.clock.now).allSatisfy { !$0.show.stateDirty })
        #expect(try world.library.clearAllNew() == 0)
    }

    @Test func aBuild9DatabaseReopensWithoutLosingAnyRows() throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("build9.sqlite").path
        let now = TestClock().now
        var show = ShowRecord(card: card(showA))
        show.lastCheckedAt = now
        show.note = "Keep this show"
        let originalShow = show
        var saved = EpisodeRecord(showId: showA, guid: "saved", title: "Saved",
                                  audioUrl: "https://example.com/saved.mp3", firstSeenAt: now)
        saved.savedByHand = true
        saved.downloadState = .downloaded
        saved.downloadFile = "saved.mp3"
        saved.downloadedBytes = 4321
        let rows = [
            EpisodeRecord(showId: showA, guid: "new", title: "New", audioUrl: "https://example.com/new.mp3",
                          firstSeenAt: now, isNew: true),
            EpisodeRecord(showId: showA, guid: "started", title: "Started", audioUrl: "https://example.com/started.mp3",
                          firstSeenAt: now, positionSec: 456, lastPlayedAt: now),
            EpisodeRecord(showId: showA, guid: "finished", title: "Finished", audioUrl: "https://example.com/finished.mp3",
                          firstSeenAt: now, finishedAt: now),
            saved,
        ]
        do {
            let queue = try DatabaseQueue(path: path)
            try AppDatabase.migrator.migrate(queue)
            try queue.write { db in
                try originalShow.insert(db)
                for row in rows { try row.insert(db) }
                try db.execute(sql: "INSERT INTO setting (key, value) VALUES ('speed', '1.5')")
            }
        }
        let database = try AppDatabase(path: path)
        let library = Library(database: database)
        let stored = try database.writer.read { db in
            try EpisodeRecord.fetchAll(db, sql: "SELECT * FROM episode ORDER BY guid")
        }
        #expect(stored == rows.sorted { $0.guid < $1.guid })
        #expect(try library.show(id: showA) == originalShow)
        #expect(try library.setting(.speed) == "1.5")
        #expect(try database.writer.read { db in
            try AppDatabase.migrator.appliedMigrations(db)
        } == ["v1", "v2-downloads-on-demand"])
        #expect(try library.lastOpenAt() == nil)
        try library.clearFromNew(.init(showId: showA, guid: "new"))
        #expect(try library.newEpisodes(now: now).isEmpty)
        #expect(try library.item(.init(showId: showA, guid: "new"))?.episode.isNew == false)
    }
}
