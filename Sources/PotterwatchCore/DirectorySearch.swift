import Foundation

/// One show as Apple's public podcast directory describes it.
public struct DirectoryShow: Codable, Equatable, Sendable {
    public var directoryId: Int
    public var title: String
    public var author: String?
    public var feedUrl: String
    public var artworkUrl: String?
    public var genre: String?
    public var episodeCount: Int?
    public var lastReleaseAt: Date?

    public init(
        directoryId: Int,
        title: String,
        author: String? = nil,
        feedUrl: String,
        artworkUrl: String? = nil,
        genre: String? = nil,
        episodeCount: Int? = nil,
        lastReleaseAt: Date? = nil
    ) {
        self.directoryId = directoryId
        self.title = title
        self.author = author
        self.feedUrl = feedUrl
        self.artworkUrl = artworkUrl
        self.genre = genre
        self.episodeCount = episodeCount
        self.lastReleaseAt = lastReleaseAt
    }
}

private struct ITunesAnswer: Decodable {
    struct Item: Decodable {
        let collectionId: Int?
        let collectionName: String?
        let artistName: String?
        let feedUrl: String?
        let artworkUrl600: String?
        let primaryGenreName: String?
        let trackCount: Int?
        let releaseDate: Date?
    }

    let results: [Item]
}

public struct DirectorySearch: Sendable {
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    /// Shows without a public feed (member-only shows) are left out.
    public func search(_ words: String, limit: Int = 10) async throws -> [DirectoryShow] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: words),
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "entity", value: "podcast"),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        return try await ask(components.string!)
    }

    public func lookup(id: Int) async throws -> DirectoryShow? {
        try await ask("https://itunes.apple.com/lookup?id=\(id)&entity=podcast").first
    }

    /// `https://podcasts.apple.com/us/podcast/some-name/id1234567890` gives `1234567890`.
    public static func directoryId(fromAppleLink link: String) -> Int? {
        guard link.contains("podcasts.apple.com"),
              let regex = try? Regex(#"/id(\d+)"#),
              let match = link.firstMatch(of: regex),
              let digits = match.output[1].substring
        else { return nil }
        return Int(digits)
    }

    private func ask(_ url: String) async throws -> [DirectoryShow] {
        let response = try await transport.get(url, headers: [:])
        guard (200..<300).contains(response.status) else {
            throw FeedFetchError.http(response.status)
        }
        let answer = try PotterwatchJSON.decoder().decode(ITunesAnswer.self, from: response.body)
        return answer.results.compactMap { item in
            guard let id = item.collectionId, let title = item.collectionName,
                  let feedUrl = item.feedUrl, !feedUrl.isEmpty
            else { return nil }
            return DirectoryShow(
                directoryId: id, title: title, author: item.artistName, feedUrl: feedUrl,
                artworkUrl: item.artworkUrl600, genre: item.primaryGenreName,
                episodeCount: item.trackCount, lastReleaseAt: item.releaseDate)
        }
    }
}
