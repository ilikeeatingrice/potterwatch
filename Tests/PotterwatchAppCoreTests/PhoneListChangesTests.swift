import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

extension World {
    func remover(cloud: (any CloudFolder)? = nil, downloader: FakeDownloader = FakeDownloader()) -> ShowRemover {
        ShowRemover(database: database, cloud: cloud ?? self.cloud, downloads: downloads(downloader),
                    now: clock.closure)
    }
}

/// Design 5.3 and 11: adds and removals made on the phone reach iCloud, now or later.
@Suite struct PhoneListChangesTests {
    @Test func aPendingPhoneAddIsWrittenWhenICloudIsThere() async throws {
        let world = try World()
        try world.insertShow(showA) {
            $0.addedBy = .phone
            $0.pendingCardWrite = true
        }
        let result = try await world.cardSync.sync()
        #expect(result.cardsWritten == [showA])
        #expect(result.removed.isEmpty)
        #expect(world.cloud.store.card(id: showA)?.addedBy == .phone)
        #expect(try world.show(showA)?.pendingCardWrite == false)
    }

    @Test func aPendingPhoneAddWaitsWhileICloudIsAway() async throws {
        let world = try World()
        try world.insertShow(showA) { $0.pendingCardWrite = true }
        var away = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        away.currentStatus = .signedOut
        let sync = CardSync(database: world.database, cloud: away, refresher: world.refresher,
                            stateWriter: world.stateWriter, now: world.clock.closure)
        #expect(try await sync.sync() == CardSyncResult())
        #expect(try world.show(showA)?.pendingCardWrite == true)
        #expect(try world.show(showA)?.removedAt == nil)
    }

    @Test func removingOnThePhoneHidesTheShowAndDeletesTheCardAndTheFilesAtOnce() async throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        try world.library.savePosition(.init(showId: showA, guid: "ep-1"), seconds: 300, now: world.clock.now)
        try world.giveDownload(showA, "ep-1")
        try await world.cloud.write(card(showA))
        try await world.cloud.write(ShowState(showId: showA, sort: .newestFirst))

        await world.remover().remove(showId: showA)

        let show = try #require(try world.show(showA))
        #expect(show.removedAt == world.clock.now)
        #expect(show.cardMissingSince == world.clock.now)
        #expect(show.removalConfirmedOnPhone)
        #expect(try world.library.shows(now: world.clock.now).isEmpty)
        #expect(world.cloud.store.card(id: showA) == nil)
        #expect(world.cloud.store.state(id: showA) != nil)
        #expect(world.downloadStore.allFiles().isEmpty)
        #expect(try world.episode(showA, "ep-1")?.positionSec == 300)
    }

    @Test func aCardThatCouldNotBeDeletedThenIsDeletedAtTheNextSync() async throws {
        let world = try World()
        try world.insertShow(showA, addedAt: "2026-12-01T00:00:00Z")
        try await world.cloud.write(card(showA, addedAt: "2026-12-01T00:00:00Z"))
        var away = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        away.currentStatus = .signedOut
        await world.remover(cloud: away).remove(showId: showA)
        #expect(world.cloud.store.card(id: showA) != nil)

        let result = try await world.cardSync.sync()
        #expect(result.cardsRemoved == [showA])
        #expect(result.returned.isEmpty)
        #expect(world.cloud.store.card(id: showA) == nil)
        #expect(try world.show(showA)?.removedAt != nil)
    }

    @Test func aShowAddedAgainAfterAPhoneRemovalComesBack() async throws {
        let world = try World()
        try world.insertShow(showA) {
            $0.removedAt = date("2026-12-02T00:00:00Z")
            $0.cardMissingSince = date("2026-12-02T00:00:00Z")
            $0.removalConfirmedOnPhone = true
        }
        try await world.cloud.write(card(showA, addedAt: "2026-12-03T08:00:00Z"))
        let result = try await world.cardSync.sync()
        #expect(result.returned == [showA])
        let show = try #require(try world.show(showA))
        #expect(show.removedAt == nil)
        #expect(!show.removalConfirmedOnPhone)
        #expect(world.cloud.store.card(id: showA) != nil)
    }
}
