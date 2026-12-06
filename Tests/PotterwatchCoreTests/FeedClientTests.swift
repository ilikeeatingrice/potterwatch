import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct FeedClientTests {
    @Test func fetchParsesTheFeedAndKeepsTheValidators() async throws {
        let body = try fixture("basic.xml")
        let client = FeedClient(transport: ScriptedTransport { url, headers in
            #expect(url == "https://example.com/feed.xml")
            #expect(headers["If-None-Match"] == nil)
            return HTTPResponse(
                status: 200,
                headers: ["etag": "\"abc\"", "last-modified": "Thu, 03 Dec 2026 10:00:00 GMT"],
                body: body
            )
        })
        let result = try await client.fetch(feedUrl: "https://example.com/feed.xml")
        guard case .fetched(let show, let validators, let movedTo) = result else {
            Issue.record("expected .fetched, got \(result)")
            return
        }
        #expect(show.title == "Model Talk")
        #expect(validators == FeedValidators(
            etag: "\"abc\"", lastModified: "Thu, 03 Dec 2026 10:00:00 GMT"))
        #expect(movedTo == nil)
    }

    @Test func sendsTheStoredValidatorsAndUnderstandsNotModified() async throws {
        let client = FeedClient(transport: ScriptedTransport { _, headers in
            #expect(headers["If-None-Match"] == "\"abc\"")
            #expect(headers["If-Modified-Since"] == "Thu, 03 Dec 2026 10:00:00 GMT")
            return HTTPResponse(status: 304)
        })
        let result = try await client.fetch(
            feedUrl: "https://example.com/feed.xml",
            validators: FeedValidators(
                etag: "\"abc\"", lastModified: "Thu, 03 Dec 2026 10:00:00 GMT")
        )
        #expect(result == .notModified)
    }

    @Test func aServerErrorThrowsItsStatus() async throws {
        let client = FeedClient(transport: ScriptedTransport { _, _ in HTTPResponse(status: 503) })
        await #expect(throws: FeedFetchError.http(503)) {
            _ = try await client.fetch(feedUrl: "https://example.com/feed.xml")
        }
    }

    @Test func aWebPageThrowsNotAFeed() async throws {
        let body = try fixture("notfeed.html")
        let client = FeedClient(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body)
        })
        await #expect(throws: FeedError.notAFeed) {
            _ = try await client.fetch(feedUrl: "https://example.com/feed.xml")
        }
    }

    @Test func reportsTheAddressFromTheFeedWhenItMoved() async throws {
        let body = try fixture("moved.xml")
        let client = FeedClient(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body)
        })
        let result = try await client.fetch(feedUrl: "https://old.example.com/long-build.xml")
        guard case .fetched(_, _, let movedTo) = result else {
            Issue.record("expected .fetched")
            return
        }
        #expect(movedTo == "https://new.example.com/long-build.xml")
    }

    @Test func reportsAPermanentRedirect() async throws {
        let body = try fixture("basic.xml")
        let client = FeedClient(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body,
                         permanentRedirectUrl: "https://cdn.example.com/feed.xml")
        })
        let result = try await client.fetch(feedUrl: "https://example.com/feed.xml")
        guard case .fetched(_, _, let movedTo) = result else {
            Issue.record("expected .fetched")
            return
        }
        #expect(movedTo == "https://cdn.example.com/feed.xml")
    }

    @Test func doesNotReportAMoveToTheSameAddress() async throws {
        let body = try fixture("moved.xml")
        let client = FeedClient(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body,
                         permanentRedirectUrl: "https://NEW.example.com/long-build.xml/")
        })
        let result = try await client.fetch(feedUrl: "https://new.example.com/long-build.xml")
        guard case .fetched(_, _, let movedTo) = result else {
            Issue.record("expected .fetched")
            return
        }
        #expect(movedTo == nil)
    }
}
