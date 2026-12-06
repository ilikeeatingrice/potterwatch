import Foundation

/// One check, the same when the app comes to the front, on pull-down, when the folder changes,
/// and in a background refresh (design 6.1): cards in (with pending phone adds and removals out),
/// feeds when asked, the download plan, stuck iCloud files written again, then the iCloud report.
///
/// Downloads are on demand (design 7.6, 2026-12-04). The foreground check's plan only starts
/// again what the owner saved by hand (a failed save, a save that found no room, a saved file
/// that vanished) and deletes what the rules say. The background check starts no download.
public struct CheckCycle: Sendable {
    private let database: AppDatabase
    private let cardSync: CardSync
    private let refresher: FeedRefresher
    private let stateWriter: StateWriter
    private let downloads: Downloads?
    private let health: CloudHealth
    private let now: @Sendable () -> Date

    public init(
        database: AppDatabase,
        cardSync: CardSync,
        refresher: FeedRefresher,
        stateWriter: StateWriter,
        downloads: Downloads?,
        health: CloudHealth,
        now: @escaping @Sendable () -> Date
    ) {
        self.database = database
        self.cardSync = cardSync
        self.refresher = refresher
        self.stateWriter = stateWriter
        self.downloads = downloads
        self.health = health
        self.now = now
    }

    @discardableResult
    public func run(checkFeeds: Bool) async -> CloudReport {
        await check(checkFeeds: checkFeeds, startingDownloads: true)
    }

    /// A background refresh: downloads that ended while the app slept are recorded first, then
    /// one full check that starts no download (feeds, so the New list and the badge stay
    /// current; the plan only deletes), then every changed state file is written, then the time
    /// is recorded so Settings can show that iOS ran it.
    @discardableResult
    public func runInBackground() async -> CloudReport {
        await downloads?.reconcile()
        let report = await check(checkFeeds: true, startingDownloads: false)
        await stateWriter.flush(.background)
        try? Library(database: database).recordBackgroundCheck(at: now())
        return report
    }

    private func check(checkFeeds: Bool, startingDownloads: Bool) async -> CloudReport {
        _ = try? await cardSync.sync()
        if checkFeeds {
            await refresher.refreshAll()
        }
        await downloads?.plan(startingDownloads: startingDownloads)
        await health.rewriteStuckFiles()
        return await health.report()
    }
}
