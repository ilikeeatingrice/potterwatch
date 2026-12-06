import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct DirectorySearchTests {
    @Test func searchAsksAppleAndMapsTheAnswer() async throws {
        let body = try fixture("itunes-search.json")
        let directory = DirectorySearch(transport: ScriptedTransport { url, _ in
            #expect(url.hasPrefix("https://itunes.apple.com/search?"))
            #expect(url.contains("term=chip%20design"))
            #expect(url.contains("media=podcast"))
            #expect(url.contains("entity=podcast"))
            #expect(url.contains("limit=5"))
            return HTTPResponse(status: 200, body: body)
        })
        let shows = try await directory.search("chip design", limit: 5)
        #expect(shows == [DirectoryShow(
            directoryId: 1234567890,
            title: "Model Talk",
            author: "Example Media",
            feedUrl: "https://example.com/feed.xml",
            artworkUrl: "https://example.com/cover600.jpg",
            genre: "Technology",
            episodeCount: 214,
            lastReleaseAt: date("2026-12-03T10:00:00Z")
        )])
    }

    @Test func searchLeavesOutShowsWithoutAPublicFeed() async throws {
        let body = try fixture("itunes-search.json")
        let directory = DirectorySearch(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body)
        })
        let shows = try await directory.search("anything")
        #expect(shows.map(\.title) == ["Model Talk"])
    }

    @Test func lookupFindsOneShowById() async throws {
        let body = try fixture("itunes-lookup.json")
        let directory = DirectorySearch(transport: ScriptedTransport { url, _ in
            #expect(url == "https://itunes.apple.com/lookup?id=1234567890&entity=podcast")
            return HTTPResponse(status: 200, body: body)
        })
        let show = try await directory.lookup(id: 1234567890)
        #expect(show?.feedUrl == "https://example.com/feed.xml")
    }

    @Test func lookupIsNilWhenAppleFindsNothing() async throws {
        let directory = DirectorySearch(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: Data(#"{"resultCount":0,"results":[]}"#.utf8))
        })
        #expect(try await directory.lookup(id: 1) == nil)
    }

    @Test func aServerErrorThrowsItsStatus() async throws {
        let directory = DirectorySearch(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 500)
        })
        await #expect(throws: FeedFetchError.http(500)) {
            _ = try await directory.search("x")
        }
    }

    @Test func readsTheIdOutOfAnApplePodcastsLink() {
        #expect(DirectorySearch.directoryId(
            fromAppleLink: "https://podcasts.apple.com/us/podcast/model-talk/id1234567890") == 1234567890)
        #expect(DirectorySearch.directoryId(
            fromAppleLink: "https://podcasts.apple.com/cn/podcast/id987654321?i=1000") == 987654321)
        #expect(DirectorySearch.directoryId(fromAppleLink: "https://example.com/feed.xml") == nil)
    }
}
