import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct FeedRefresherTests {
    let feedA = "https://example.com/\(showA).xml"

    @Test func firstCheckAddsEpisodesAndOnlyTheNewestIsNew() async throws {
        let world = try World(routes: [feedA: HTTPResponse(
            status: 200, headers: ["etag": "\"v1\""], body: feedXML())])
        try world.insertShow(showA)
        let outcome = await world.refresher.refresh(showId: showA)
        #expect(outcome == .updated(newEpisodes: 3))
        #expect(try world.episode(showA, "ep-214")?.isNew == true)
        #expect(try world.episode(showA, "ep-213")?.isNew == false)
        #expect(try world.episode(showA, "trailer-1")?.isNew == false)
        let show = try #require(try world.show(showA))
        #expect(show.etag == "\"v1\"")
        #expect(show.lastCheckedAt == world.clock.now)
        #expect(show.lastCheckError == nil)
        #expect(show.showType == .episodic)
    }

    @Test func episodesSeenOnALaterCheckAreNew() async throws {
        let later = [FeedItem(guid: "ep-215", title: "Fresh", pubDate: "Thu, 03 Dec 2026 11:00:00 +0000")]
            + standardItems
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML(items: later))])
        try world.insertShow(showA) { $0.lastCheckedAt = date("2026-12-02T00:00:00Z") }
        try world.insertEpisode(showA, "ep-214", published: "2026-12-03T10:00:00Z")
        await world.refresher.refresh(showId: showA)
        #expect(try world.episode(showA, "ep-215")?.isNew == true)
        #expect(try world.episode(showA, "ep-214")?.isNew == false)
    }

    @Test func aCheckKeepsListeningProgress() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML())])
        try world.insertShow(showA) { $0.lastCheckedAt = date("2026-12-02T00:00:00Z") }
        try world.insertEpisode(showA, "ep-213", published: "2026-11-26T10:00:00Z",
                                position: 1872, lastPlayed: "2026-12-03T09:00:00Z")
        await world.refresher.refresh(showId: showA)
        let episode = try #require(try world.episode(showA, "ep-213"))
        #expect(episode.positionSec == 1872)
        #expect(episode.durationSec == 3260)
        #expect(episode.audioUrl == "https://example.com/audio/ep-213.mp3")
    }

    @Test func aSerialShowStartsOldestFirst() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML(serial: true))])
        try world.insertShow(showA)
        await world.refresher.refresh(showId: showA)
        let show = try #require(try world.show(showA))
        #expect(show.showType == .serial)
        #expect(show.sort == .oldestFirst)
    }

    @Test func notModifiedOnlyRecordsTheCheck() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 304)])
        try world.insertShow(showA) { $0.etag = "\"v1\""; $0.lastCheckError = "old" }
        #expect(await world.refresher.refresh(showId: showA) == .notModified)
        let show = try #require(try world.show(showA))
        #expect(show.lastCheckedAt == world.clock.now)
        #expect(show.lastCheckError == nil)
    }

    @Test func aFailureKeepsOldEpisodesAndRecordsTheError() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 503)])
        try world.insertShow(showA) { $0.lastCheckedAt = date("2026-12-01T00:00:00Z") }
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        #expect(await world.refresher.refresh(showId: showA) == .failed("The server answered 503."))
        let show = try #require(try world.show(showA))
        #expect(show.lastCheckError == "The server answered 503.")
        #expect(show.lastCheckedAt == date("2026-12-01T00:00:00Z"))
        #expect(try world.episode(showA, "ep-1") != nil)
    }

    @Test func anEpisodeThatLeftTheFeedIsKeptAndMarked() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML())])
        try world.insertShow(showA) { $0.lastCheckedAt = date("2026-12-01T00:00:00Z") }
        try world.insertEpisode(showA, "ep-old", published: "2026-10-01T10:00:00Z")
        await world.refresher.refresh(showId: showA)
        #expect(try world.episode(showA, "ep-old")?.goneFromFeed == true)
    }

    @Test func aMovedFeedRewritesTheAddressAndTheCard() async throws {
        let world = try World(routes: [feedA: HTTPResponse(
            status: 200, body: feedXML(newFeedUrl: "https://new.example.com/feed.xml"))])
        try world.insertShow(showA)
        await world.refresher.refresh(showId: showA)
        #expect(try world.show(showA)?.feedUrl == "https://new.example.com/feed.xml")
        #expect(world.cloud.store.card(id: showA)?.feedUrl == "https://new.example.com/feed.xml")
    }

    @Test func aFeedThatNeverAnswersFailsAtTheLimit() async throws {
        let database = try AppDatabase.inMemory()
        let refresher = FeedRefresher(
            database: database, client: FeedClient(transport: SilentTransport()), cloud: nil,
            now: TestClock().closure, limit: .milliseconds(50))
        try await database.writer.write { db in try ShowRecord(card: card(showA)).insert(db) }
        #expect(await refresher.refresh(showId: showA) == .failed("No answer within 20 seconds."))
    }

    @Test func refreshAllChecksEveryShowSixAtATimeAndRecordsTheTime() async throws {
        let counting = CountingTransport()
        let database = try AppDatabase.inMemory()
        let clock = TestClock()
        let refresher = FeedRefresher(
            database: database, client: FeedClient(transport: counting), cloud: nil,
            now: clock.closure)
        try await database.writer.write { db in
            for index in 0..<10 {
                let id = String(format: "%012x", index)
                try ShowRecord(card: card(id)).insert(db)
            }
        }
        await refresher.refreshAll()
        #expect(counting.total == 10)
        #expect(counting.peak <= 6)
        #expect(try Library(database: database).lastFeedCheckAt() == clock.now)
    }
}
