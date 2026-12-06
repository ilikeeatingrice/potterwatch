import Foundation
import GRDB
import PotterwatchCore

public enum RefreshOutcome: Equatable, Sendable {
    case updated(newEpisodes: Int)
    case notModified
    case failed(String)
    case noSuchShow
}

struct RefreshTimedOut: Error {}

/// Checks feeds and applies what they say to the database.
public struct FeedRefresher: Sendable {
    public static let parallelChecks = 6
    public static let timeLimit: Duration = .seconds(20)

    private let database: AppDatabase
    private let client: FeedClient
    private let cloud: (any CloudFolder)?
    private let now: @Sendable () -> Date
    private let limit: Duration

    public init(
        database: AppDatabase,
        client: FeedClient,
        cloud: (any CloudFolder)?,
        now: @escaping @Sendable () -> Date,
        limit: Duration = FeedRefresher.timeLimit
    ) {
        self.database = database
        self.client = client
        self.cloud = cloud
        self.now = now
        self.limit = limit
    }

    /// Checks every show on the list, 6 at a time, then records the time of the check.
    public func refreshAll() async {
        let ids = (try? await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM show WHERE removedAt IS NULL ORDER BY id")
        }) ?? []
        await withTaskGroup(of: Void.self) { group in
            var waiting = ids.makeIterator()
            for _ in 0..<Self.parallelChecks {
                guard let id = waiting.next() else { break }
                group.addTask { _ = await self.refresh(showId: id) }
            }
            while await group.next() != nil {
                if let id = waiting.next() {
                    group.addTask { _ = await self.refresh(showId: id) }
                }
            }
        }
        let stamp = ISO8601DateFormatter().string(from: now())
        try? await database.writer.write { db in
            try Library.set(db, .lastFeedCheckAt, to: stamp)
        }
    }

    /// Checks one show. Never throws: a failure is recorded on the show and returned.
    @discardableResult
    public func refresh(showId: String) async -> RefreshOutcome {
        guard let show = try? await database.writer.read({ db in
            try ShowRecord.fetchOne(db, key: showId)
        }) else { return .noSuchShow }

        let result: FeedFetchResult
        do {
            result = try await fetchWithLimit(show)
        } catch {
            let message = Self.describe(error)
            try? await database.writer.write { db in
                try db.execute(
                    sql: "UPDATE show SET lastCheckError = ?, stateDirty = 1 WHERE id = ?",
                    arguments: [message, showId])
            }
            return .failed(message)
        }

        let checkedAt = now()
        switch result {
        case .notModified:
            try? await database.writer.write { db in
                try db.execute(
                    sql: "UPDATE show SET lastCheckedAt = ?, lastCheckError = NULL, stateDirty = 1 WHERE id = ?",
                    arguments: [checkedAt, showId])
            }
            return .notModified
        case .fetched(let feed, let validators, let movedTo):
            do {
                let (added, moved) = try await database.writer.write { db in
                    try Self.apply(
                        feed, validators: validators, movedTo: movedTo, to: showId, in: db,
                        now: checkedAt)
                }
                if let moved, let cloud {
                    try? await cloud.write(moved.card)
                }
                return .updated(newEpisodes: added)
            } catch {
                return .failed(Self.describe(error))
            }
        }
    }

    /// Writes one fetched feed into the database. Returns how many episodes were added, and
    /// the show when its address moved.
    static func apply(
        _ feed: FeedShow, validators: FeedValidators, movedTo: String?, to showId: String,
        in db: Database, now: Date
    ) throws -> (Int, ShowRecord?) {
        guard var show = try ShowRecord.fetchOne(db, key: showId) else { return (0, nil) }
        let firstCheck = show.lastCheckedAt == nil
        let existing = try EpisodeRecord.fetchAll(
            db, sql: "SELECT * FROM episode WHERE showId = ?", arguments: [showId])
        var byGuid = Dictionary(existing.map { ($0.guid, $0) }, uniquingKeysWith: { first, _ in first })

        // On the first check only the single newest episode counts as new.
        let newestGuid = firstCheck
            ? PlayNext.ordered(
                feed.episodes.map {
                    PlayNextCandidate(
                        guid: $0.guid, publishedAt: $0.publishedAt, isShortPreview: false,
                        isFinished: false)
                },
                by: .newestFirst
            ).first?.guid
            : nil

        var seen = Set<String>()
        var added = 0
        for item in feed.episodes {
            guard seen.insert(item.guid).inserted else { continue }
            if let old = byGuid[item.guid] {
                var updated = old
                updated.update(from: item)
                if updated != old { try updated.update(db) }
            } else {
                let record = EpisodeRecord(
                    showId: showId, feed: item, firstSeenAt: now,
                    isNew: firstCheck ? item.guid == newestGuid : true)
                try record.insert(db)
                byGuid[item.guid] = record
                added += 1
            }
        }
        for old in existing where !seen.contains(old.guid) && !old.goneFromFeed {
            var gone = old
            gone.goneFromFeed = true
            try gone.update(db)
        }

        show.showType = feed.isSerial ? .serial : .episodic
        if firstCheck && existing.isEmpty && feed.isSerial {
            show.sort = .oldestFirst
        }
        show.etag = validators.etag
        show.lastModified = validators.lastModified
        show.lastCheckedAt = now
        show.lastCheckError = nil
        show.stateDirty = true
        var moved: ShowRecord?
        if let movedTo {
            show.feedUrl = movedTo
            moved = show
        }
        try show.update(db)
        return (added, moved)
    }

    private func fetchWithLimit(_ show: ShowRecord) async throws -> FeedFetchResult {
        let client = self.client
        let limit = self.limit
        let url = show.feedUrl
        let validators = FeedValidators(etag: show.etag, lastModified: show.lastModified)
        return try await withThrowingTaskGroup(of: FeedFetchResult?.self) { group in
            group.addTask { try await client.fetch(feedUrl: url, validators: validators) }
            group.addTask {
                try await Task.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let result = first else {
                throw RefreshTimedOut()
            }
            return result
        }
    }

    /// One short sentence for `lastCheckError`.
    public static func describe(_ error: any Error) -> String {
        switch error {
        case FeedFetchError.http(let status): return "The server answered \(status)."
        case FeedFetchError.badUrl: return "The feed address is not valid."
        case FeedError.notAFeed: return "The address is not a podcast feed."
        case FeedError.malformed: return "The feed is broken."
        case is RefreshTimedOut: return "No answer within 20 seconds."
        default: return "The feed could not be fetched."
        }
    }
}
