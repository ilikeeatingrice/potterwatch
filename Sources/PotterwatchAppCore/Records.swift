import Foundation
import GRDB
import PotterwatchCore

public enum ShowType: String, Codable, Sendable {
    case episodic
    case serial
}

public enum DownloadState: String, Codable, Sendable {
    case none
    case queued
    case downloading
    case downloaded
    case failed
    /// The owner saved it by hand and the phone has no room for the file (less than 5 GB would
    /// stay free). The row says so; the next check tries again when there is room.
    /// (Build 6's "removed by hand" state became `none` in the "v2-downloads-on-demand" migration.)
    case noSpace
}

/// One row of the `show` table.
public struct ShowRecord: Codable, Equatable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "show"

    public var id: String
    public var feedUrl: String
    public var title: String
    public var author: String?
    public var artworkUrl: String?
    public var directoryId: Int?
    public var addedAt: Date
    public var addedBy: AddedBy
    public var note: String?
    public var showType: ShowType
    public var sort: PotterwatchCore.SortOrder
    public var unplayedOnly: Bool
    public var hidePreviews: Bool
    public var etag: String?
    public var lastModified: String?
    public var lastCheckedAt: Date?
    public var lastCheckError: String?
    public var removedAt: Date?
    public var cardMissingSince: Date?
    public var removalConfirmedOnPhone: Bool
    public var pendingCardWrite: Bool
    public var stateDirty: Bool
    public var lastStateWriteAt: Date?

    /// A show that a card has just brought in. It has not been checked yet.
    public init(card: ShowCard) {
        id = card.id
        feedUrl = card.feedUrl
        title = card.title
        author = card.author
        artworkUrl = card.artworkUrl
        directoryId = card.directoryId
        addedAt = card.addedAt
        addedBy = card.addedBy
        note = card.note
        showType = .episodic
        sort = .newestFirst
        unplayedOnly = false
        hidePreviews = true
        etag = nil
        lastModified = nil
        lastCheckedAt = nil
        lastCheckError = nil
        removedAt = nil
        cardMissingSince = nil
        removalConfirmedOnPhone = false
        pendingCardWrite = false
        stateDirty = false
        lastStateWriteAt = nil
    }

    /// The card this show was made from, with the current feed address.
    public var card: ShowCard {
        ShowCard(
            id: id, feedUrl: feedUrl, title: title, author: author, artworkUrl: artworkUrl,
            directoryId: directoryId, addedAt: addedAt, addedBy: addedBy, note: note)
    }

    /// True when the show's filters hide this episode.
    public func hides(_ episode: EpisodeRecord) -> Bool {
        (hidePreviews && episode.isShortPreview) || (unplayedOnly && episode.isFinished)
    }
}

/// Names one episode: the show it belongs to and its guid.
public struct EpisodeKey: Hashable, Codable, Sendable {
    public var showId: String
    public var guid: String

    public init(showId: String, guid: String) {
        self.showId = showId
        self.guid = guid
    }
}

/// One row of the `episode` table.
public struct EpisodeRecord: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "episode"

    public var showId: String
    public var guid: String
    public var title: String
    public var publishedAt: Date?
    /// Empty for a row restored from a state file before the feed was read.
    public var audioUrl: String
    public var audioType: String?
    public var audioBytes: Int?
    public var durationSec: Int?
    public var episodeType: String?
    public var episodeNumber: Int?
    public var seasonNumber: Int?
    public var artworkUrl: String?
    public var summary: String?
    public var transcriptUrl: String?
    public var firstSeenAt: Date
    public var isNew: Bool
    public var positionSec: Double
    public var lastPlayedAt: Date?
    public var finishedAt: Date?
    public var savedByHand: Bool
    public var downloadState: DownloadState
    public var downloadFile: String?
    public var downloadedBytes: Int?
    public var downloadFailuresToday: Int
    public var lastDownloadAttemptAt: Date?
    public var goneFromFeed: Bool

    public init(
        showId: String,
        guid: String,
        title: String,
        publishedAt: Date? = nil,
        audioUrl: String,
        durationSec: Int? = nil,
        episodeType: String? = nil,
        firstSeenAt: Date,
        isNew: Bool = false,
        positionSec: Double = 0,
        lastPlayedAt: Date? = nil,
        finishedAt: Date? = nil
    ) {
        self.showId = showId
        self.guid = guid
        self.title = title
        self.publishedAt = publishedAt
        self.audioUrl = audioUrl
        audioType = nil
        audioBytes = nil
        self.durationSec = durationSec
        self.episodeType = episodeType
        episodeNumber = nil
        seasonNumber = nil
        artworkUrl = nil
        summary = nil
        transcriptUrl = nil
        self.firstSeenAt = firstSeenAt
        self.isNew = isNew
        self.positionSec = positionSec
        self.lastPlayedAt = lastPlayedAt
        self.finishedAt = finishedAt
        savedByHand = false
        downloadState = .none
        downloadFile = nil
        downloadedBytes = nil
        downloadFailuresToday = 0
        lastDownloadAttemptAt = nil
        goneFromFeed = false
    }

    /// A row for an episode the feed has just shown for the first time.
    public init(showId: String, feed: FeedEpisode, firstSeenAt: Date, isNew: Bool) {
        self.init(
            showId: showId, guid: feed.guid, title: feed.title, audioUrl: feed.audioUrl,
            firstSeenAt: firstSeenAt, isNew: isNew)
        update(from: feed)
    }

    /// Copies what the feed says about the episode. Listening progress is left alone.
    public mutating func update(from feed: FeedEpisode) {
        title = feed.title
        publishedAt = feed.publishedAt
        audioUrl = feed.audioUrl
        audioType = feed.audioType
        audioBytes = feed.audioBytes
        durationSec = feed.durationSec
        episodeType = feed.episodeType
        episodeNumber = feed.episodeNumber
        seasonNumber = feed.seasonNumber
        artworkUrl = feed.artworkUrl
        summary = feed.summary
        transcriptUrl = feed.preferredTranscript?.url
        goneFromFeed = false
    }

    public var key: EpisodeKey { EpisodeKey(showId: showId, guid: guid) }
    public var isFinished: Bool { finishedAt != nil }
    public var isShortPreview: Bool {
        PreviewRule.isShortPreview(episodeType: episodeType, durationSec: durationSec)
    }

    var playNextCandidate: PlayNextCandidate {
        PlayNextCandidate(
            guid: guid, publishedAt: publishedAt, isShortPreview: isShortPreview,
            isFinished: isFinished)
    }
}
