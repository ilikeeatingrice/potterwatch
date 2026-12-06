import Foundation
import GRDB
import PotterwatchCore

public enum AddShowResult: Equatable, Sendable {
    /// `waitingForICloud`: iCloud is not available; the card is written when it returns.
    case added(id: String, title: String, waitingForICloud: Bool)
    case alreadyOnList(id: String, title: String)
}

public enum AddShowError: Error, Equatable, Sendable {
    case empty
    case notALink
    case noPublicFeed
    case notAFeed
    case broken
    case unreachable(String)

    /// One plain sentence for the add sheet.
    public var message: String {
        switch self {
        case .empty: "Paste a feed address or an Apple Podcasts link."
        case .notALink: "That is not a feed address or an Apple Podcasts link."
        case .noPublicFeed: "Apple has no public feed for this show. Member-only shows cannot be added."
        case .notAFeed: "That address is not a podcast feed."
        case .broken: "The feed at that address is broken."
        case .unreachable(let reason): "The feed could not be fetched. \(reason)"
        }
    }
}

/// "Add a show" on the phone (design 7.2): resolves an Apple Podcasts link through Apple's public
/// lookup, fetches and checks the feed, puts the show and its episodes in the database, and
/// writes a card with `addedBy: "phone"`. Without iCloud the show is kept with
/// `pendingCardWrite`, and `CardSync` writes the card when iCloud returns (design 11).
public struct ShowAdder: Sendable {
    private let database: AppDatabase
    private let cloud: any CloudFolder
    private let transport: any HTTPTransport
    private let stateWriter: StateWriter
    private let now: @Sendable () -> Date

    public init(
        database: AppDatabase,
        cloud: any CloudFolder,
        transport: any HTTPTransport,
        stateWriter: StateWriter,
        now: @escaping @Sendable () -> Date
    ) {
        self.database = database
        self.cloud = cloud
        self.transport = transport
        self.stateWriter = stateWriter
        self.now = now
    }

    public func add(_ text: String) async throws -> AddShowResult {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { throw AddShowError.empty }

        var directory: DirectoryShow?
        var feedUrl: String
        if let directoryId = DirectorySearch.directoryId(fromAppleLink: input) {
            do {
                directory = try await DirectorySearch(transport: transport).lookup(id: directoryId)
            } catch {
                throw AddShowError.unreachable(FeedRefresher.describe(error))
            }
            guard let directory else { throw AddShowError.noPublicFeed }
            feedUrl = directory.feedUrl
        } else {
            feedUrl = input.contains("://") ? input : "https://" + input
        }
        guard ShowID.make(feedUrl: feedUrl) != nil else { throw AddShowError.notALink }
        if let existing = try onList(feedUrl) {
            return .alreadyOnList(id: existing.id, title: existing.title)
        }

        let feed: FeedShow
        let validators: FeedValidators
        let movedTo: String?
        do {
            guard case .fetched(let fetched, let fresh, let moved) =
                try await FeedClient(transport: transport).fetch(feedUrl: feedUrl)
            else { throw AddShowError.notAFeed }
            (feed, validators, movedTo) = (fetched, fresh, moved)
        } catch let error as AddShowError {
            throw error
        } catch FeedError.notAFeed {
            throw AddShowError.notAFeed
        } catch FeedError.malformed {
            throw AddShowError.broken
        } catch {
            throw AddShowError.unreachable(FeedRefresher.describe(error))
        }

        let finalUrl = movedTo ?? feedUrl
        guard let id = ShowID.make(feedUrl: finalUrl) else { throw AddShowError.notALink }
        if let existing = try onList(finalUrl) {
            return .alreadyOnList(id: existing.id, title: existing.title)
        }

        let stamp = now()
        let card = ShowCard(
            id: id,
            feedUrl: finalUrl,
            title: feed.title.isEmpty ? (directory?.title ?? finalUrl) : feed.title,
            author: feed.author ?? directory?.author,
            artworkUrl: feed.artworkUrl ?? directory?.artworkUrl,
            directoryId: directory?.directoryId,
            addedAt: Date(timeIntervalSince1970: stamp.timeIntervalSince1970.rounded(.down)),
            addedBy: .phone)
        try await database.writer.write { db in
            // A show removed earlier comes back with its episodes and progress.
            let earlier = try ShowRecord.fetchOne(db, key: id)
            var show = earlier ?? ShowRecord(card: card)
            show.feedUrl = card.feedUrl
            show.title = card.title
            show.author = card.author
            show.artworkUrl = card.artworkUrl
            show.directoryId = card.directoryId
            show.addedAt = card.addedAt
            show.addedBy = card.addedBy
            show.removedAt = nil
            show.cardMissingSince = nil
            show.removalConfirmedOnPhone = false
            show.pendingCardWrite = true
            if earlier == nil { try show.insert(db) } else { try show.update(db) }
            _ = try FeedRefresher.apply(
                feed, validators: validators, movedTo: nil, to: id, in: db, now: stamp)
        }

        let available = await cloud.status == .available
        if available {
            let states = (try? await cloud.loadStates()) ?? []
            try? stateWriter.restore(from: states.filter { $0.showId == id })
        }
        var waiting = true
        if available, (try? await cloud.write(card)) != nil {
            try? await database.writer.write { db in
                try db.execute(sql: "UPDATE show SET pendingCardWrite = 0 WHERE id = ?", arguments: [id])
            }
            waiting = false
        }
        return .added(id: id, title: card.title, waitingForICloud: waiting)
    }

    /// A show on the list (not removed) with this id or the same normalised address.
    private func onList(_ feedUrl: String) throws -> ShowRecord? {
        let id = ShowID.make(feedUrl: feedUrl)
        let normalized = ShowID.normalize(feedUrl)
        return try database.writer.read { db in
            try ShowRecord.fetchAll(db, sql: "SELECT * FROM show WHERE removedAt IS NULL")
                .first { $0.id == id || ShowID.normalize($0.feedUrl) == normalized }
        }
    }
}
