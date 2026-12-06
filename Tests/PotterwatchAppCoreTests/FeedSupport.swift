import Foundation
import PotterwatchCore
@testable import PotterwatchAppCore

struct FeedItem {
    var guid: String
    var title: String
    var pubDate: String
    var duration: String = "3000"
    var type: String? = nil
}

/// Three episodes: today's, a trailer from yesterday, and last week's.
let standardItems = [
    FeedItem(guid: "ep-214", title: "Agents that write their own tools",
             pubDate: "Thu, 03 Dec 2026 10:00:00 +0000", duration: "3120"),
    FeedItem(guid: "trailer-1", title: "Coming next week",
             pubDate: "Wed, 02 Dec 2026 10:00:00 +0000", duration: "90", type: "trailer"),
    FeedItem(guid: "ep-213", title: "Small models keep winning",
             pubDate: "Thu, 26 Nov 2026 10:00:00 +0000", duration: "54:20"),
]

func feedXML(
    title: String = "Model Talk", serial: Bool = false, newFeedUrl: String? = nil,
    items: [FeedItem] = standardItems
) -> Data {
    var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
    xml += "<rss version=\"2.0\" xmlns:itunes=\"http://www.itunes.com/dtds/podcast-1.0.dtd\"><channel>"
    xml += "<title>\(title)</title><itunes:author>Example Media</itunes:author>"
    xml += "<itunes:image href=\"https://example.com/cover.jpg\"/>"
    if serial { xml += "<itunes:type>serial</itunes:type>" }
    if let newFeedUrl { xml += "<itunes:new-feed-url>\(newFeedUrl)</itunes:new-feed-url>" }
    for item in items {
        xml += "<item><title>\(item.title)</title><guid>\(item.guid)</guid>"
        xml += "<pubDate>\(item.pubDate)</pubDate>"
        xml += "<enclosure url=\"https://example.com/audio/\(item.guid).mp3\" type=\"audio/mpeg\"/>"
        xml += "<itunes:duration>\(item.duration)</itunes:duration>"
        if let type = item.type { xml += "<itunes:episodeType>\(type)</itunes:episodeType>" }
        xml += "</item>"
    }
    xml += "</channel></rss>"
    return Data(xml.utf8)
}

/// Answers each address from `routes`; any other address is a 404.
func transport(_ routes: [String: HTTPResponse]) -> ScriptedTransport {
    ScriptedTransport { url, _ in
        guard let response = routes[url] else { return HTTPResponse(status: 404) }
        return response
    }
}

/// Never answers until cancelled. Proves the time limit without waiting 20 seconds.
struct SilentTransport: HTTPTransport {
    func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse {
        try await Task.sleep(for: .seconds(3600))
        return HTTPResponse(status: 500)
    }
}

/// Counts how many requests are open at once.
final class CountingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var open = 0
    private var highest = 0
    private var count = 0

    var peak: Int { lock.withLock { highest } }
    var total: Int { lock.withLock { count } }

    func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse {
        lock.withLock {
            open += 1
            count += 1
            highest = max(highest, open)
        }
        for _ in 0..<20 { await Task.yield() }
        lock.withLock { open -= 1 }
        return HTTPResponse(status: 304)
    }
}

extension World {
    var refresher: FeedRefresher {
        FeedRefresher(
            database: database, client: FeedClient(transport: transport(routes)), cloud: cloud,
            now: clock.closure)
    }
}
