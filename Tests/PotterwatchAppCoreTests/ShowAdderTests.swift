import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

extension World {
    func adder(cloud: (any CloudFolder)? = nil) -> ShowAdder {
        ShowAdder(database: database, cloud: cloud ?? self.cloud, transport: transport(routes),
                  stateWriter: stateWriter, now: clock.closure)
    }
}

@Suite struct ShowAdderTests {
    let feed = "https://feeds.example.com/model-talk.xml"
    var id: String { ShowID.make(feedUrl: feed)! }
    let appleLink = "https://podcasts.apple.com/us/podcast/model-talk/id1234567890"
    let lookup = "https://itunes.apple.com/lookup?id=1234567890&entity=podcast"

    private func lookupAnswer(feedUrl: String?) -> HTTPResponse {
        let item = feedUrl.map {
            #"{"collectionId":1234567890,"collectionName":"Model Talk","artistName":"Example Media","feedUrl":"\#($0)"}"#
        }
        return HTTPResponse(status: 200, body: Data(#"{"results":[\#(item ?? "")]}"#.utf8))
    }

    @Test func aFeedAddressAddsTheShowAndWritesAPhoneCard() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        let result = try await world.adder().add("  \(feed)\n")
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: false))
        let card = try #require(world.cloud.store.card(id: id))
        #expect(card.addedBy == .phone)
        #expect(card.feedUrl == feed)
        #expect(card.addedAt == world.clock.now)
        #expect(try world.library.shows(now: world.clock.now).map(\.id) == [id])
        #expect(try world.episode(id, "ep-214")?.isNew == true)
        #expect(try world.show(id)?.pendingCardWrite == false)
    }

    @Test func anAppleLinkIsResolvedThroughTheDirectory() async throws {
        let world = try World(routes: [
            lookup: lookupAnswer(feedUrl: feed),
            feed: HTTPResponse(status: 200, body: feedXML()),
        ])
        let result = try await world.adder().add(appleLink)
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: false))
        #expect(world.cloud.store.card(id: id)?.directoryId == 1234567890)
    }

    @Test func anAddressWithoutTheSchemeStillWorks() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        let result = try await world.adder().add("feeds.example.com/model-talk.xml")
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: false))
    }

    @Test func whatIsNotAFeedIsRefusedWithAPlainReason() async throws {
        let page = "https://example.com/page"
        let world = try World(routes: [page: HTTPResponse(status: 200, body: Data("<html></html>".utf8))])
        let adder = world.adder()
        await #expect(throws: AddShowError.notAFeed) { try await adder.add(page) }
        await #expect(throws: AddShowError.notALink) { try await adder.add("hello there") }
        await #expect(throws: AddShowError.empty) { try await adder.add("   ") }
        await #expect(throws: AddShowError.unreachable("The server answered 404.")) {
            try await adder.add("https://example.com/missing.xml")
        }
        await #expect(throws: AddShowError.noPublicFeed) {
            try await World(routes: [lookup: lookupAnswer(feedUrl: nil)]).adder().add(appleLink)
        }
        #expect(try world.library.shows(now: world.clock.now).isEmpty)
        #expect(AddShowError.noPublicFeed.message
            == "Apple has no public feed for this show. Member-only shows cannot be added.")
    }

    @Test func aShowAlreadyOnTheListChangesNothing() async throws {
        let world = try World()
        try world.insertShow(showA, title: "Old Friend")
        let result = try await world.adder().add("https://example.com/\(showA).xml")
        #expect(result == .alreadyOnList(id: showA, title: "Old Friend"))
    }

    @Test func withoutICloudTheShowIsKeptAndItsCardWaits() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        var away = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        away.currentStatus = .signedOut
        let result = try await world.adder(cloud: away).add(feed)
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: true))
        #expect(try world.show(id)?.pendingCardWrite == true)
        #expect(try world.library.shows(now: world.clock.now).map(\.id) == [id])

        let sync = try await world.cardSync.sync()
        #expect(sync.cardsWritten == [id])
        #expect(world.cloud.store.card(id: id)?.addedBy == .phone)
    }

    @Test func addingAgainAfterARemovalBringsTheShowAndItsProgressBack() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        _ = try await world.adder().add(feed)
        try world.library.savePosition(.init(showId: id, guid: "ep-213"), seconds: 900, now: world.clock.now)
        await world.remover().remove(showId: id)
        world.clock.advance(3600)
        let result = try await world.adder().add(feed)
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: false))
        let show = try #require(try world.show(id))
        #expect(show.removedAt == nil)
        #expect(!show.removalConfirmedOnPhone)
        #expect(try world.episode(id, "ep-213")?.positionSec == 900)
        #expect(world.cloud.store.card(id: id)?.addedAt == world.clock.now)
    }

    @Test func aNewPhoneRestoresProgressFromTheStateFile() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        try await world.cloud.write(ShowState(
            showId: id, sort: .oldestFirst,
            episodes: [EpisodeState(guid: "ep-213", title: "Small models keep winning", positionSec: 1200,
                                    lastPlayedAt: date("2026-12-01T09:00:00Z"))]))
        _ = try await world.adder().add(feed)
        #expect(try world.episode(id, "ep-213")?.positionSec == 1200)
        #expect(try world.show(id)?.sort == .oldestFirst)
    }
}
