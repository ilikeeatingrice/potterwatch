import Foundation
import GRDB
import PotterwatchCore

public struct CardSyncResult: Equatable, Sendable {
    public var inserted: [String]
    public var removed: [String]
    public var returned: [String]
    /// Phone-side adds whose card was written during this sync (plan 05).
    public var cardsWritten: [String]
    /// Cards of shows the owner removed on the phone, deleted during this sync (plan 05).
    public var cardsRemoved: [String]

    public init(
        inserted: [String] = [], removed: [String] = [], returned: [String] = [],
        cardsWritten: [String] = [], cardsRemoved: [String] = []
    ) {
        self.inserted = inserted
        self.removed = removed
        self.returned = returned
        self.cardsWritten = cardsWritten
        self.cardsRemoved = cardsRemoved
    }
}

/// Makes the database follow the cards in the iCloud folder. Removal only marks a show;
/// nothing is deleted here (design 5.3).
public struct CardSync: Sendable {
    private let database: AppDatabase
    private let cloud: any CloudFolder
    private let refresher: FeedRefresher
    private let stateWriter: StateWriter
    private let now: @Sendable () -> Date

    public init(
        database: AppDatabase,
        cloud: any CloudFolder,
        refresher: FeedRefresher,
        stateWriter: StateWriter,
        now: @escaping @Sendable () -> Date
    ) {
        self.database = database
        self.cloud = cloud
        self.refresher = refresher
        self.stateWriter = stateWriter
        self.now = now
    }

    @discardableResult
    public func sync() async throws -> CardSyncResult {
        guard await cloud.status == .available else { return CardSyncResult() }
        let written = await writePendingCards()
        let listing = try await cloud.listCards()
        let stamp = now()
        var result = try await database.writer.write { db in
            try Self.reconcile(listing, in: db, now: stamp)
        }
        result.cardsWritten = written
        for id in result.cardsRemoved {
            try? await cloud.removeCard(id: id)
        }
        if !result.inserted.isEmpty {
            await withTaskGroup(of: Void.self) { group in
                for id in result.inserted {
                    group.addTask { _ = await refresher.refresh(showId: id) }
                }
            }
            let states = (try? await cloud.loadStates()) ?? []
            let inserted = Set(result.inserted)
            try stateWriter.restore(from: states.filter { inserted.contains($0.showId) })
        }
        return result
    }

    static func reconcile(_ listing: CardListing, in db: Database, now: Date) throws -> CardSyncResult {
        var result = CardSyncResult()
        var present = listing.unreadableIds
        var seen = Set<String>()
        for card in listing.cards where ShowID.isValid(card.id) && seen.insert(card.id).inserted {
            present.insert(card.id)
            if var show = try ShowRecord.fetchOne(db, key: card.id) {
                // Removed on the phone and the delete has not reached iCloud yet. A card added
                // after the removal is a new add and brings the show back (below).
                if show.removalConfirmedOnPhone, let removedAt = show.removedAt,
                   card.addedAt <= removedAt {
                    result.cardsRemoved.append(card.id)
                    continue
                }
                var changed = false
                if show.removedAt != nil || show.cardMissingSince != nil {
                    show.removedAt = nil
                    show.cardMissingSince = nil
                    show.removalConfirmedOnPhone = false
                    result.returned.append(card.id)
                    changed = true
                }
                if show.feedUrl != card.feedUrl {
                    show.feedUrl = card.feedUrl
                    changed = true
                }
                if changed { try show.update(db) }
            } else {
                try ShowRecord(card: card).insert(db)
                result.inserted.append(card.id)
            }
        }
        if listing.isComplete {
            let missing = try ShowRecord.fetchAll(
                db, sql: "SELECT * FROM show WHERE removedAt IS NULL AND pendingCardWrite = 0")
                .filter { !present.contains($0.id) }
            for var show in missing {
                show.removedAt = now
                show.cardMissingSince = now
                try show.update(db)
                result.removed.append(show.id)
            }
        }
        result.inserted.sort()
        result.removed.sort()
        result.returned.sort()
        result.cardsRemoved.sort()
        return result
    }

    /// Writes the card of every phone-side add that iCloud has not taken yet (design 11).
    private func writePendingCards() async -> [String] {
        let pending = (try? await database.writer.read { db in
            try ShowRecord.fetchAll(
                db, sql: "SELECT * FROM show WHERE pendingCardWrite = 1 AND removedAt IS NULL ORDER BY id")
        }) ?? []
        var written: [String] = []
        for show in pending {
            do {
                try await cloud.write(show.card)
                try await database.writer.write { db in
                    try db.execute(
                        sql: "UPDATE show SET pendingCardWrite = 0 WHERE id = ?", arguments: [show.id])
                }
                written.append(show.id)
            } catch {
                continue
            }
        }
        return written
    }
}
