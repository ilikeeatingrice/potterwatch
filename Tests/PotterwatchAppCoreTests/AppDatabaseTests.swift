import Foundation
import GRDB
import Testing
@testable import PotterwatchAppCore

@Suite struct AppDatabaseTests {
    @Test func migrationCreatesTheThreeTables() throws {
        let database = try AppDatabase.inMemory()
        let tables = try database.writer.read { db in
            try String.fetchAll(
                db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'grdb%' AND name NOT LIKE 'sqlite%' ORDER BY name")
        }
        #expect(tables == ["episode", "setting", "show"])
    }

    @Test func showTableHasEveryContractColumn() throws {
        let database = try AppDatabase.inMemory()
        let columns = try database.writer.read { db in try db.columns(in: "show").map(\.name) }
        #expect(columns == [
            "id", "feedUrl", "title", "author", "artworkUrl", "directoryId", "addedAt", "addedBy",
            "note", "showType", "sort", "unplayedOnly", "hidePreviews", "etag", "lastModified",
            "lastCheckedAt", "lastCheckError", "removedAt", "cardMissingSince",
            "removalConfirmedOnPhone", "pendingCardWrite", "stateDirty", "lastStateWriteAt",
        ])
    }

    @Test func episodeTableHasEveryContractColumn() throws {
        let database = try AppDatabase.inMemory()
        let columns = try database.writer.read { db in try db.columns(in: "episode").map(\.name) }
        #expect(columns == [
            "showId", "guid", "title", "publishedAt", "audioUrl", "audioType", "audioBytes",
            "durationSec", "episodeType", "episodeNumber", "seasonNumber", "artworkUrl", "summary",
            "transcriptUrl", "firstSeenAt", "isNew", "positionSec", "lastPlayedAt", "finishedAt",
            "savedByHand", "downloadState", "downloadFile", "downloadedBytes",
            "downloadFailuresToday", "lastDownloadAttemptAt", "goneFromFeed",
        ])
    }

    @Test func recordsSurviveARoundTrip() throws {
        let world = try World()
        try world.insertShow(showA) { $0.sort = .oldestFirst; $0.etag = "\"x\"" }
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z", position: 61.5)
        let show = try #require(try world.show(showA))
        #expect(show.sort == .oldestFirst)
        #expect(show.etag == "\"x\"")
        #expect(show.hidePreviews)
        let episode = try #require(try world.episode(showA, "ep-1"))
        #expect(episode.positionSec == 61.5)
        #expect(episode.downloadState == .none)
        #expect(episode.publishedAt == date("2026-11-26T10:00:00Z"))
    }

    @Test func deletingAShowDeletesItsEpisodes() throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        try world.database.writer.write { db in _ = try ShowRecord.deleteOne(db, key: showA) }
        #expect(try world.episode(showA, "ep-1") == nil)
    }

    @Test func aDatabaseFileKeepsItsDataWhenOpenedAgain() throws {
        let path = try tempFolder().appendingPathComponent("db/potterwatch.sqlite").path
        do {
            let first = try AppDatabase(path: path)
            try first.writer.write { db in
                try db.execute(sql: "INSERT INTO setting (key, value) VALUES ('speed', '1.5')")
            }
        }
        let second = try AppDatabase(path: path)
        let speed = try second.writer.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM setting WHERE key = 'speed'")
        }
        #expect(speed == "1.5")
    }
}
