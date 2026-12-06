import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let searchUrl =
    "https://itunes.apple.com/search?term=chip%20design&media=podcast&entity=podcast&limit=10"
private let lookupUrl = "https://itunes.apple.com/lookup?id=1234567890&entity=podcast"
private let directoryJSON = Data("""
    {"resultCount":1,"results":[{"collectionId":1234567890,"collectionName":"Model Talk",
    "artistName":"Example Media","feedUrl":"https://example.com/feed.xml",
    "artworkUrl600":"https://example.com/cover600.jpg","primaryGenreName":"Technology",
    "trackCount":214,"releaseDate":"2026-12-03T10:00:00Z"}]}
    """.utf8)

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

@Suite struct SearchCommandTests {
    @Test func printsEachShowWithItsFeedAndId() async throws {
        let world = try makeWorld(routes: [searchUrl: HTTPResponse(status: 200, body: directoryJSON)])
        let result = await world.run("search", "chip", "design")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("Model Talk — Example Media"))
        #expect(result.stdout.contains("Technology · 214 episodes · last episode 2026-12-03"))
        #expect(result.stdout.contains("feed: https://example.com/feed.xml"))
        #expect(result.stdout.contains("directory id: 1234567890"))
    }

    @Test func jsonIsTheListOfDirectoryShows() async throws {
        let world = try makeWorld(routes: [searchUrl: HTTPResponse(status: 200, body: directoryJSON)])
        let shows = try decode([DirectoryShow].self, await world.run("search", "chip", "design", "--json"))
        #expect(shows.map(\.directoryId) == [1234567890])
    }

    @Test func needsWords() async throws {
        let result = try await makeWorld().run("search")
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("search needs words"))
    }

    @Test func worksBeforeTheFolderExists() async throws {
        let world = try makeWorld(
            routes: [searchUrl: HTTPResponse(status: 200, body: directoryJSON)], createFolder: false)
        #expect(await world.run("search", "chip", "design").exitCode == 0)
    }
}

@Suite struct AddCommandTests {
    @Test func addsAShowByFeedAddress() async throws {
        let world = try makeWorld(routes: [feedUrl: feedResponse()])
        let result = await world.run("add", feedUrl, "--note", "Asked for small models.", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.AddOutput.self, result)
        #expect(output.status == "added")

        let cards = try world.store.loadCards().cards
        #expect(cards.count == 1)
        #expect(cards[0] == output.card)
        #expect(cards[0].id == ShowID.make(feedUrl: feedUrl))
        #expect(cards[0].feedUrl == feedUrl)
        #expect(cards[0].title == "Model Talk")
        #expect(cards[0].author == "Example Media")
        #expect(cards[0].artworkUrl == "https://example.com/cover.jpg")
        #expect(cards[0].addedBy == .agent)
        #expect(cards[0].addedAt == date("2026-12-03T12:00:00Z"))
        #expect(cards[0].note == "Asked for small models.")
        #expect(cards[0].directoryId == nil)
    }

    @Test func textOutputNamesTheShowAndCountsEpisodes() async throws {
        let world = try makeWorld(routes: [feedUrl: feedResponse()])
        let result = await world.run("add", feedUrl)
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        #expect(result.stdout == "Added: Model Talk (\(id)), 3 episodes in the feed.")
    }

    @Test func addingTwiceChangesNothing() async throws {
        let world = try makeWorld(routes: [feedUrl: feedResponse()])
        _ = await world.run("add", feedUrl, "--note", "first")
        let second = await world.run("add", "HTTPS://EXAMPLE.com/feed.xml", "--note", "second", "--json")
        #expect(second.exitCode == 0)
        #expect(try decode(CLI.AddOutput.self, second).status == "alreadyOnList")
        let cards = try world.store.loadCards().cards
        #expect(cards.count == 1)
        #expect(cards[0].note == "first")
    }

    @Test func addsByDirectoryIdAndByAppleLink() async throws {
        let routes = [
            lookupUrl: HTTPResponse(status: 200, body: directoryJSON),
            feedUrl: feedResponse(),
        ]
        let byId = try makeWorld(routes: routes)
        #expect(await byId.run("add", "1234567890").exitCode == 0)
        #expect(try byId.store.loadCards().cards.first?.directoryId == 1234567890)

        let byLink = try makeWorld(routes: routes)
        let link = "https://podcasts.apple.com/us/podcast/model-talk/id1234567890"
        #expect(await byLink.run("add", link).exitCode == 0)
        #expect(try byLink.store.loadCards().cards.first?.feedUrl == feedUrl)
    }

    @Test func storesTheNewAddressWhenTheFeedMoved() async throws {
        let oldUrl = "https://old.example.com/feed.xml"
        let newUrl = "https://new.example.com/feed.xml"
        let world = try makeWorld(routes: [oldUrl: feedResponse(newFeedUrl: newUrl)])
        #expect(await world.run("add", oldUrl).exitCode == 0)
        let card = try #require(try world.store.loadCards().cards.first)
        #expect(card.feedUrl == newUrl)
        #expect(card.id == ShowID.make(feedUrl: newUrl))
    }

    @Test func aWebPageIsRejectedAndNothingIsWritten() async throws {
        let page = HTTPResponse(status: 200, body: Data("<html><body>hi</body></html>".utf8))
        let world = try makeWorld(routes: [feedUrl: page])
        let result = await world.run("add", feedUrl)
        #expect(result.exitCode == 1)
        #expect(result.stderr == "\(feedUrl) is not a podcast feed.")
        #expect(try world.store.loadCards().cards.isEmpty)
    }

    @Test func garbageIsRejected() async throws {
        let result = try await makeWorld().run("add", "my favourite show")
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("is not a feed address, an Apple Podcasts link, or a directory id"))
    }

    @Test func aDeadFeedReportsTheStatus() async throws {
        let result = try await makeWorld().run("add", feedUrl)
        #expect(result.exitCode == 1)
        #expect(result.stderr == "The server answered with status 404.")
    }

    @Test func aMissingFolderExitsWithTwoBeforeAnyNetworkCall() async throws {
        let world = try makeWorld(routes: [feedUrl: feedResponse()], createFolder: false)
        #expect(await world.run("add", feedUrl).exitCode == 2)
    }
}

@Suite struct RemoveAndListCommandTests {
    private func worldWithTwoShows() async throws -> World {
        let secondUrl = "https://example.com/chips.xml"
        let world = try makeWorld(routes: [
            feedUrl: feedResponse(),
            secondUrl: feedResponse(title: "Chip Wars Weekly"),
        ])
        _ = await world.run("add", feedUrl)
        _ = await world.run("add", secondUrl, "--note", "Hardware news.")
        return world
    }

    @Test func removesByName() async throws {
        let world = try await worldWithTwoShows()
        let result = await world.run("remove", "chip", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.RemoveOutput.self, result)
        #expect(output.status == "removed")
        #expect(output.title == "Chip Wars Weekly")
        #expect(try world.store.loadCards().cards.map(\.title) == ["Model Talk"])
    }

    @Test func removeTextOutput() async throws {
        let world = try await worldWithTwoShows()
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        let result = await world.run("remove", id)
        #expect(result.stdout == "Removed: Model Talk (\(id)).")
    }

    @Test func removeOfAnUnknownShowFailsAndKeepsTheList() async throws {
        let world = try await worldWithTwoShows()
        let result = await world.run("remove", "jazz")
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("No show on the list matches 'jazz'."))
        #expect(try world.store.loadCards().cards.count == 2)
    }

    @Test func removeNeedsExactlyOneShow() async throws {
        let world = try await worldWithTwoShows()
        #expect(await world.run("remove").exitCode == 1)
        #expect(await world.run("remove", "a", "b").exitCode == 1)
    }

    @Test func listShowsEveryCardWithTheLastCheckFromThePhone() async throws {
        let world = try await worldWithTwoShows()
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        try world.store.write(ShowState(
            showId: id, sort: .newestFirst,
            lastCheckedAt: date("2026-12-03T07:02:00Z"), lastCheckError: "timed out"))

        let rows = try decode([CLI.ListRow].self, await world.run("list", "--json"))
        #expect(rows.count == 2)
        let row = try #require(rows.first { $0.id == id })
        #expect(row.title == "Model Talk")
        #expect(row.feedUrl == feedUrl)
        #expect(row.addedBy == .agent)
        #expect(row.lastCheckedAt == date("2026-12-03T07:02:00Z"))
        #expect(row.lastCheckError == "timed out")
        let other = try #require(rows.first { $0.id != id })
        #expect(other.note == "Hardware news.")
        #expect(other.lastCheckedAt == nil)
    }

    @Test func listTextHasOneBlockPerShow() async throws {
        let world = try await worldWithTwoShows()
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("\(id)  Model Talk"))
        #expect(result.stdout.contains("added 2026-12-03 by agent"))
        #expect(result.stdout.contains("note: Hardware news."))
    }

    @Test func anEmptyListSaysSo() async throws {
        let result = try await makeWorld().run("list")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "No shows on the list yet.")
    }

    @Test func listWarnsAboutDamagedCardsOnStderr() async throws {
        let world = try await worldWithTwoShows()
        try Data("{ nope".utf8).write(
            to: world.env.folder.shows.appendingPathComponent("ffffffffffff.json"))
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(result.stderr.contains("ffffffffffff.json"))
    }
}
