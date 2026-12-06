import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

extension World {
    var cardSync: CardSync {
        CardSync(database: database, cloud: cloud, refresher: refresher, stateWriter: stateWriter,
                 now: clock.closure)
    }
}

@Suite struct CardSyncTests {
    let feedA = "https://example.com/\(showA).xml"

    @Test func aNewCardInsertsTheShowAndChecksItsFeed() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML())])
        try await world.cloud.write(card(showA))
        let result = try await world.cardSync.sync()
        #expect(result.inserted == [showA])
        #expect(try world.show(showA)?.addedBy == .agent)
        #expect(try world.episode(showA, "ep-214")?.isNew == true)
    }

    @Test func aMissingCardMarksTheShowRemovedButKeepsEverything() async throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        let result = try await world.cardSync.sync()
        #expect(result.removed == [showA])
        let show = try #require(try world.show(showA))
        #expect(show.removedAt == world.clock.now)
        #expect(show.cardMissingSince == world.clock.now)
        #expect(try world.episode(showA, "ep-1") != nil)
        #expect(try world.library.shows(now: world.clock.now).isEmpty)
    }

    @Test func aReturnedCardClearsTheRemoval() async throws {
        let world = try World()
        try world.insertShow(showA) {
            $0.removedAt = date("2026-12-02T00:00:00Z")
            $0.cardMissingSince = date("2026-12-02T00:00:00Z")
        }
        try await world.cloud.write(card(showA))
        let result = try await world.cardSync.sync()
        #expect(result.returned == [showA])
        let show = try #require(try world.show(showA))
        #expect(show.removedAt == nil)
        #expect(show.cardMissingSince == nil)
    }

    @Test func anIncompleteListingRemovesNothing() async throws {
        let world = try World()
        try world.insertShow(showA)
        let cloud = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: false))
        let sync = CardSync(database: world.database, cloud: cloud, refresher: world.refresher,
                            stateWriter: world.stateWriter, now: world.clock.closure)
        #expect(try await sync.sync() == CardSyncResult())
        #expect(try world.show(showA)?.removedAt == nil)
    }

    @Test func anUnreadableCardKeepsItsShow() async throws {
        let world = try World()
        try world.insertShow(showA)
        let cloud = ScriptedCloudFolder(
            listing: CardListing(cards: [], unreadableIds: [showA], isComplete: true))
        let sync = CardSync(database: world.database, cloud: cloud, refresher: world.refresher,
                            stateWriter: world.stateWriter, now: world.clock.closure)
        _ = try await sync.sync()
        #expect(try world.show(showA)?.removedAt == nil)
    }

    @Test func aFolderThatIsNotAvailableChangesNothing() async throws {
        let world = try World()
        try world.insertShow(showA)
        var cloud = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        cloud.currentStatus = .signedOut
        let sync = CardSync(database: world.database, cloud: cloud, refresher: world.refresher,
                            stateWriter: world.stateWriter, now: world.clock.closure)
        _ = try await sync.sync()
        #expect(try world.show(showA)?.removedAt == nil)
    }

    @Test func aPendingPhoneAddIsNotRemoved() async throws {
        let world = try World()
        try world.insertShow(showA) { $0.pendingCardWrite = true }
        _ = try await world.cardSync.sync()
        #expect(try world.show(showA)?.removedAt == nil)
    }

    @Test func aCardWithANewAddressUpdatesTheShow() async throws {
        let world = try World()
        try world.insertShow(showA)
        try await world.cloud.write(card(showA, feedUrl: "https://moved.example.com/feed.xml"))
        _ = try await world.cardSync.sync()
        #expect(try world.show(showA)?.feedUrl == "https://moved.example.com/feed.xml")
    }

    @Test func aNewCardRestoresProgressFromItsStateFile() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML())])
        try await world.cloud.write(card(showA))
        try await world.cloud.write(ShowState(
            showId: showA, sort: .oldestFirst, unplayedOnly: true, hidePreviews: false,
            episodes: [EpisodeState(
                guid: "ep-213", title: "Small models keep winning", positionSec: 1872,
                lastPlayedAt: date("2026-12-03T09:00:00Z"))]))
        _ = try await world.cardSync.sync()
        let show = try #require(try world.show(showA))
        #expect(show.sort == .oldestFirst)
        #expect(show.unplayedOnly)
        #expect(!show.hidePreviews)
        #expect(try world.episode(showA, "ep-213")?.positionSec == 1872)
        #expect(try world.library.continueListening(now: world.clock.now).map(\.episode.guid) == ["ep-213"])
    }
}
