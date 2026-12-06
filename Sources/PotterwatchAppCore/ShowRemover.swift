import Foundation
import GRDB

/// "Remove show" on the phone (design 5.3, 7.2). The show leaves the list at once, its card is
/// deleted (now, or by `CardSync` when iCloud is back), and its downloads are deleted at once
/// because the owner confirmed it on the phone. Listening progress and the state file stay, so
/// adding the show again brings everything back.
public struct ShowRemover: Sendable {
    private let database: AppDatabase
    private let cloud: any CloudFolder
    private let downloads: Downloads?
    private let now: @Sendable () -> Date

    public init(
        database: AppDatabase,
        cloud: any CloudFolder,
        downloads: Downloads?,
        now: @escaping @Sendable () -> Date
    ) {
        self.database = database
        self.cloud = cloud
        self.downloads = downloads
        self.now = now
    }

    public func remove(showId: String) async {
        let stamp = now()
        try? await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE show SET removedAt = ?, cardMissingSince = ?, removalConfirmedOnPhone = 1,
                        pendingCardWrite = 0
                    WHERE id = ?
                    """,
                arguments: [stamp, stamp, showId])
        }
        if await cloud.status == .available {
            try? await cloud.removeCard(id: showId)
        }
        await downloads?.plan()
    }
}
