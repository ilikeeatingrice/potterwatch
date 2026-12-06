import Foundation

/// What the server gave us last time, sent back so an unchanged feed costs one small request.
public struct FeedValidators: Codable, Equatable, Sendable {
    public var etag: String?
    public var lastModified: String?

    public init(etag: String? = nil, lastModified: String? = nil) {
        self.etag = etag
        self.lastModified = lastModified
    }
}

public enum FeedFetchResult: Equatable, Sendable {
    case notModified
    /// `movedTo` is the feed's new address when the feed or a permanent redirect names one.
    case fetched(show: FeedShow, validators: FeedValidators, movedTo: String?)
}

public enum FeedFetchError: Error, Equatable, Sendable {
    case http(Int)
    case badUrl
}

public struct FeedClient: Sendable {
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    public func fetch(
        feedUrl: String, validators: FeedValidators = FeedValidators()
    ) async throws -> FeedFetchResult {
        var headers: [String: String] = [:]
        if let etag = validators.etag { headers["If-None-Match"] = etag }
        if let lastModified = validators.lastModified { headers["If-Modified-Since"] = lastModified }

        let response = try await transport.get(feedUrl, headers: headers)
        if response.status == 304 { return .notModified }
        guard (200..<300).contains(response.status) else {
            throw FeedFetchError.http(response.status)
        }

        let show = try FeedParser.parse(response.body)
        let fresh = FeedValidators(
            etag: response.headers["etag"], lastModified: response.headers["last-modified"])
        return .fetched(
            show: show, validators: fresh,
            movedTo: movedAddress(from: feedUrl, show: show, response: response))
    }

    private func movedAddress(
        from feedUrl: String, show: FeedShow, response: HTTPResponse
    ) -> String? {
        let current = ShowID.normalize(feedUrl)
        for candidate in [show.newFeedUrl, response.permanentRedirectUrl] {
            guard let candidate, let normalized = ShowID.normalize(candidate) else { continue }
            if normalized != current { return candidate }
        }
        return nil
    }
}
