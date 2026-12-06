import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

extension World {
    func cycle(_ downloader: FakeDownloader, cloud: (any CloudFolder)? = nil) -> CheckCycle {
        let folder = cloud ?? self.cloud
        let refresher = FeedRefresher(
            database: database, client: FeedClient(transport: transport(routes)), cloud: folder,
            now: clock.closure)
        let stateWriter = StateWriter(database: database, cloud: folder, now: clock.closure)
        return CheckCycle(
            database: database,
            cardSync: CardSync(database: database, cloud: folder, refresher: refresher,
                               stateWriter: stateWriter, now: clock.closure),
            refresher: refresher, stateWriter: stateWriter, downloads: downloads(downloader),
            health: CloudHealth(database: database, cloud: folder, stateWriter: stateWriter),
            now: clock.closure)
    }
}

@Suite struct CheckCycleTests {
    let feedA = "https://example.com/\(showA).xml"
    let fake = FakeDownloader()

    @Test func oneCheckBringsCardsFeedsDownloadsAndTheReport() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML())])
        try await world.cloud.write(card(showA))
        try world.insertShow(showB) {
            $0.addedBy = .phone
            $0.pendingCardWrite = true
        }
        let report = await world.cycle(fake).run(checkFeeds: true)
        #expect(report == CloudReport(status: .available))
        #expect(try world.episode(showA, "ep-214") != nil)
        #expect(world.cloud.store.card(id: showB)?.addedBy == .phone)
        // Nothing downloads by itself (design 7.6, 2026-12-04).
        #expect(fake.started.isEmpty)
        #expect(try world.library.lastFeedCheckAt() == world.clock.now)
    }

    @Test func theForegroundCheckStartsAgainASaveThatFailedOrFoundNoRoom() async throws {
        let world = try World()
        try world.insertShow(showA)
        try await world.cloud.write(card(showA))
        try world.insertEpisode(showA, "ep-2", published: "2026-11-26T10:00:00Z")
        try world.insertEpisode(showA, "ep-1", published: "2026-11-19T10:00:00Z")
        try world.insertEpisode(showA, "ep-0", published: "2026-11-12T10:00:00Z")
        try world.updateEpisode(showA, "ep-2") {
            $0.savedByHand = true
            $0.downloadState = .failed
            $0.downloadFailuresToday = 1
            $0.lastDownloadAttemptAt = world.clock.now
        }
        try world.updateEpisode(showA, "ep-1") {
            $0.savedByHand = true
            $0.downloadState = .noSpace
        }
        await world.cycle(fake).run(checkFeeds: false)
        #expect(fake.started.map(\.key.guid) == ["ep-2", "ep-1"])
    }

    @Test func withoutFeedsOnlyNewCardsAreChecked() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML())])
        try world.insertShow(showB)
        try await world.cloud.write(card(showB))
        try await world.cloud.write(card(showA))
        await world.cycle(fake).run(checkFeeds: false)
        #expect(try world.episode(showA, "ep-214") != nil)
        #expect(try world.show(showB)?.lastCheckedAt == nil)
        #expect(try world.library.lastFeedCheckAt() == nil)
    }

    @Test func aFullICloudComesBackInTheReport() async throws {
        let world = try World()
        try world.insertShow(showA)
        try await world.cloud.write(card(showA))
        let report = await world.cycle(fake, cloud: SimulatedFullCloudFolder(base: world.cloud))
            .run(checkFeeds: false)
        #expect(report.notice == .full)
        #expect(world.cloud.store.state(id: showA) != nil)
    }

    @Test func theBackgroundRunRecordsItselfAndWritesStateFiles() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 304)])
        try world.insertShow(showA)
        try await world.cloud.write(card(showA))
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        try world.insertEpisode(showA, "ep-2", published: "2026-11-27T10:00:00Z")
        try world.insertEpisode(showA, "ep-3", published: "2026-11-28T10:00:00Z")
        try world.library.savePosition(.init(showId: showA, guid: "ep-1"), seconds: 120, now: world.clock.now)
        // A save by hand that is due, and a file finished more than 24 hours ago.
        try world.updateEpisode(showA, "ep-2") { $0.savedByHand = true }
        try world.giveDownload(showA, "ep-3")
        let file = try #require(try world.episode(showA, "ep-3")?.downloadFile)
        try world.library.markPlayed(.init(showId: showA, guid: "ep-3"), now: world.clock.now.addingTimeInterval(-25 * 3600))
        await world.cycle(fake).runInBackground()
        #expect(try world.library.lastBackgroundCheckAt() == world.clock.now)
        #expect(try world.library.lastFeedCheckAt() == world.clock.now)
        #expect(world.cloud.store.state(id: showA)?.episodes.first { $0.guid == "ep-1" }?.positionSec == 120)
        // The background check starts no download, not even a save by hand; it still deletes.
        #expect(fake.started.isEmpty)
        #expect(!world.downloadStore.exists(file))
    }
}
