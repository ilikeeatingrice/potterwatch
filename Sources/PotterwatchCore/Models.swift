import Foundation

public enum AddedBy: String, Codable, Sendable {
    case agent
    case phone
}

public enum SortOrder: String, Codable, Sendable {
    case newestFirst
    case oldestFirst
}

/// One show on the list. Stored at `shows/<id>.json`.
public struct ShowCard: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var v: Int
    public var id: String
    public var feedUrl: String
    public var title: String
    public var author: String?
    public var artworkUrl: String?
    public var directoryId: Int?
    public var addedAt: Date
    public var addedBy: AddedBy
    public var note: String?

    public init(
        v: Int = ShowCard.currentVersion,
        id: String,
        feedUrl: String,
        title: String,
        author: String? = nil,
        artworkUrl: String? = nil,
        directoryId: Int? = nil,
        addedAt: Date,
        addedBy: AddedBy,
        note: String? = nil
    ) {
        self.v = v
        self.id = id
        self.feedUrl = feedUrl
        self.title = title
        self.author = author
        self.artworkUrl = artworkUrl
        self.directoryId = directoryId
        self.addedAt = addedAt
        self.addedBy = addedBy
        self.note = note
    }
}

/// Listening progress for one episode the owner has started or finished.
public struct EpisodeState: Codable, Equatable, Sendable {
    public var guid: String
    public var title: String
    public var publishedAt: Date?
    public var durationSec: Int?
    public var positionSec: Int
    public var lastPlayedAt: Date?
    public var finishedAt: Date?

    public init(
        guid: String,
        title: String,
        publishedAt: Date? = nil,
        durationSec: Int? = nil,
        positionSec: Int,
        lastPlayedAt: Date? = nil,
        finishedAt: Date? = nil
    ) {
        self.guid = guid
        self.title = title
        self.publishedAt = publishedAt
        self.durationSec = durationSec
        self.positionSec = positionSec
        self.lastPlayedAt = lastPlayedAt
        self.finishedAt = finishedAt
    }
}

/// Listening state for one show. Stored at `state/<showId>.json`. Only the phone writes it.
public struct ShowState: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var v: Int
    public var showId: String
    public var sort: SortOrder
    public var unplayedOnly: Bool
    public var hidePreviews: Bool
    public var lastCheckedAt: Date?
    public var lastCheckError: String?
    public var episodes: [EpisodeState]

    public init(
        v: Int = ShowState.currentVersion,
        showId: String,
        sort: SortOrder,
        unplayedOnly: Bool = false,
        hidePreviews: Bool = true,
        lastCheckedAt: Date? = nil,
        lastCheckError: String? = nil,
        episodes: [EpisodeState] = []
    ) {
        self.v = v
        self.showId = showId
        self.sort = sort
        self.unplayedOnly = unplayedOnly
        self.hidePreviews = hidePreviews
        self.lastCheckedAt = lastCheckedAt
        self.lastCheckError = lastCheckError
        self.episodes = episodes
    }
}

/// The one JSON style used for every file and for the tool's `--json` output.
public enum PotterwatchJSON {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
