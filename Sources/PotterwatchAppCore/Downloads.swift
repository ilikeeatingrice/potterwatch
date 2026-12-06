import Foundation
import GRDB

/// What Settings shows about downloads.
public struct DownloadUsage: Equatable, Sendable {
    public var count: Int
    public var bytes: Int

    public init(count: Int, bytes: Int) {
        self.count = count
        self.bytes = bytes
    }
}

/// Runs the download rules: plans every show with `DownloadPlanner`, starts and cancels
/// downloads through a `Downloader`, deletes files, and records what happened. Each decision is
/// taken inside one database transaction, so two plans at once never start a file twice.
public struct Downloads: Sendable {
    public let store: DownloadStore
    private let database: AppDatabase
    private let downloader: any Downloader
    private let now: @Sendable () -> Date
    private let calendar: Calendar
    private let freeBytes: @Sendable () -> Int64?

    /// `freeBytes` is the phone's free space in bytes (the iOS adapter reads the volume; tests
    /// set it). Nil means the system did not say, and then no room check applies.
    public init(
        database: AppDatabase,
        downloader: any Downloader,
        store: DownloadStore,
        now: @escaping @Sendable () -> Date,
        calendar: Calendar = .current,
        freeBytes: @escaping @Sendable () -> Int64?
    ) {
        self.database = database
        self.downloader = downloader
        self.store = store
        self.now = now
        self.calendar = calendar
        self.freeBytes = freeBytes
    }

    /// A file to delete, and whether a download is still running for it.
    struct Removal: Sendable {
        var key: EpisodeKey
        var file: String?
        var wasRunning: Bool
    }

    // MARK: Planning

    /// Plans every show, then starts and deletes what the plans say. Returns what was started
    /// and deleted. Only saves by hand start (design 7.6): a save that would leave less than
    /// `DownloadPlanner.freeSpaceFloor` free goes to `noSpace` and is planned again at the next
    /// check. With `startingDownloads` false (the background check) nothing starts; the plan
    /// only deletes.
    @discardableResult
    public func plan(startingDownloads: Bool = true) async -> DownloadPlan {
        let stamp = now()
        let calendar = self.calendar
        let free = startingDownloads ? freeBytes() : nil
        guard let (requests, removals) = try? await database.writer.write({ db in
            try Self.claim(
                db, now: stamp, calendar: calendar, freeBytes: free,
                startingDownloads: startingDownloads)
        }) else { return DownloadPlan() }
        await carryOut(removals)
        for request in requests {
            await downloader.start(episode: request)
        }
        return DownloadPlan(fetch: requests.map(\.key), delete: removals.map(\.key))
    }

    static func claim(
        _ db: Database, now: Date, calendar: Calendar, freeBytes: Int64?, startingDownloads: Bool
    ) throws -> ([DownloadRequest], [Removal]) {
        let settings = try Library.downloadSettings(db)
        var episodes: [EpisodeKey: EpisodeRecord] = [:]
        var delete: [EpisodeKey] = []
        var fetch: [EpisodeKey] = []
        // The Shows screen's order (`Library.shows`): newest added first. Inside a show, newest
        // published first.
        let shows = try ShowRecord.fetchAll(db, sql: "SELECT * FROM show ORDER BY addedAt DESC, id")
        for show in shows {
            let rows = try EpisodeRecord.fetchAll(
                db, sql: "SELECT * FROM episode WHERE showId = ? ORDER BY publishedAt DESC, guid",
                arguments: [show.id])
            let plan = DownloadPlanner.plan(show: show, episodes: rows, now: now, calendar: calendar)
            for episode in rows { episodes[episode.key] = episode }
            delete += plan.delete
            fetch += plan.fetch
        }

        var removals: [Removal] = []
        for key in delete {
            guard var episode = episodes[key] else { continue }
            removals.append(Removal(key: key, file: episode.downloadFile, wasRunning: episode.isSaving))
            episode.downloadState = .none
            episode.downloadFile = nil
            episode.downloadedBytes = nil
            if episode.isFinished { episode.savedByHand = false }
            try episode.update(db)
        }
        guard startingDownloads, !fetch.isEmpty else { return ([], removals) }

        // Downloads on their way that this check does not cancel count against the room.
        let deleted = Set(delete)
        let running = episodes.values
            .filter { $0.isSaving && !deleted.contains($0.key) }
            .map(\.audioBytes)
        let room = DownloadPlanner.room(
            for: fetch.compactMap { key in episodes[key].map { (key, $0.audioBytes) } },
            running: running, freeBytes: freeBytes)

        var requests: [DownloadRequest] = []
        for key in room.start {
            guard var episode = episodes[key] else { continue }
            if let last = episode.lastDownloadAttemptAt, !calendar.isDate(last, inSameDayAs: now) {
                episode.downloadFailuresToday = 0
            }
            let file = DownloadStore.file(for: episode)
            episode.downloadState = .queued
            episode.downloadFile = file
            episode.lastDownloadAttemptAt = now
            try episode.update(db)
            requests.append(DownloadRequest(
                key: key, url: episode.audioUrl, file: file,
                allowsCellular: settings.allowCellular))
        }
        // A save with no room says so on its row. Not a failure: no try is used up.
        for key in room.noSpace {
            guard var episode = episodes[key], episode.downloadState != .noSpace else { continue }
            episode.downloadState = .noSpace
            try episode.update(db)
        }
        return (requests, removals)
    }

    // MARK: Events

    public func handle(_ event: DownloadEvent) async {
        switch event {
        case .started(let key):
            try? await database.writer.write { db in
                try db.execute(
                    sql: """
                        UPDATE episode SET downloadState = 'downloading'
                        WHERE showId = ? AND guid = ? AND downloadState = 'queued'
                        """,
                    arguments: [key.showId, key.guid])
            }
        case .finished(let key, let file, let bytes):
            let kept = (try? await database.writer.write { db -> Bool in
                guard var episode = try EpisodeRecord.fetchOne(
                    db, key: ["showId": key.showId, "guid": key.guid])
                else { return false }
                if episode.downloadState == .downloaded && episode.downloadFile == file { return true }
                guard episode.isSaving else { return false }
                episode.downloadState = .downloaded
                episode.downloadFile = file
                episode.downloadedBytes = bytes
                episode.downloadFailuresToday = 0
                try episode.update(db)
                return true
            }) ?? false
            if !kept { store.delete(file) }
        case .failed(let key, _):
            try? await database.writer.write { db in
                try db.execute(
                    sql: """
                        UPDATE episode SET downloadState = 'failed',
                            downloadFailuresToday = downloadFailuresToday + 1
                        WHERE showId = ? AND guid = ? AND downloadState IN ('queued', 'downloading')
                        """,
                    arguments: [key.showId, key.guid])
            }
        }
    }

    // MARK: The owner's choices

    /// "Save to phone" (the row's button when not saved): fetch this episode and keep it on the
    /// phone until it is finished for 24 hours or removed.
    public func save(_ key: EpisodeKey) async {
        try? await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE episode SET savedByHand = 1,
                        downloadState = CASE WHEN downloadState IN ('failed', 'noSpace')
                            THEN 'none' ELSE downloadState END
                    WHERE showId = ? AND guid = ?
                    """,
                arguments: [key.showId, key.guid])
        }
        await plan()
    }

    /// "Remove download", and the row's button while saving ("tap stops"): cancel the download,
    /// delete the file, and do not fetch it again until it is saved.
    public func remove(_ key: EpisodeKey) async {
        let removal = try? await database.writer.write { db -> Removal? in
            guard var episode = try EpisodeRecord.fetchOne(
                db, key: ["showId": key.showId, "guid": key.guid])
            else { return nil }
            let removal = Removal(key: key, file: episode.downloadFile, wasRunning: episode.isSaving)
            episode.savedByHand = false
            episode.downloadState = .none
            episode.downloadFile = nil
            episode.downloadedBytes = nil
            try episode.update(db)
            return removal
        }
        if let removal { await carryOut([removal]) }
    }

    /// The mobile data setting changed: cancel what runs and start it again under the new rule.
    /// Only saves by hand run, so only they start again.
    public func restartAll() async {
        for key in await downloader.running() {
            await downloader.cancel(episode: key)
        }
        try? await database.writer.write { db in
            try db.execute(
                sql: "UPDATE episode SET downloadState = 'none' WHERE downloadState IN ('queued', 'downloading')")
        }
        await plan()
    }

    // MARK: After a launch

    /// Makes the rows match the system and the disk: a download the system no longer runs is
    /// either finished (its file is there) or lost; a downloaded row whose file vanished is reset;
    /// a file no row knows is deleted; a download the system still runs for a row that is not
    /// saving is cancelled (build 6 started downloads by itself; after the update they stop, and
    /// a file that still arrives is thrown away by `handle`).
    public func reconcile() async {
        let running = await downloader.running()
        let store = self.store
        let saving = (try? await database.writer.read { db -> Set<EpisodeKey> in
            let rows = try EpisodeRecord.fetchAll(
                db, sql: "SELECT * FROM episode WHERE downloadState IN ('queued', 'downloading')")
            return Set(rows.map(\.key))
        })
        if let saving {
            for key in running.subtracting(saving) {
                await downloader.cancel(episode: key)
            }
        }
        let referenced = (try? await database.writer.write { db -> Set<String> in
            let rows = try EpisodeRecord.fetchAll(
                db,
                sql: "SELECT * FROM episode WHERE downloadState IN ('queued', 'downloading', 'downloaded')")
            var keep = Set<String>()
            for var episode in rows {
                let file = episode.downloadFile ?? DownloadStore.file(for: episode)
                if episode.isSaving && running.contains(episode.key) {
                    keep.insert(file)
                    continue
                }
                if store.exists(file) {
                    episode.downloadState = .downloaded
                    episode.downloadFile = file
                    episode.downloadedBytes = store.size(file)
                    keep.insert(file)
                } else {
                    episode.downloadState = .none
                    episode.downloadFile = nil
                    episode.downloadedBytes = nil
                }
                try episode.update(db)
            }
            return keep
        }) ?? Set(store.allFiles())
        for file in store.allFiles() where !referenced.contains(file) {
            store.delete(file)
        }
    }

    // MARK: Read-out

    public func usage() -> DownloadUsage {
        let count = (try? database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM episode WHERE downloadState = 'downloaded'") ?? 0
        }) ?? 0
        return DownloadUsage(count: count, bytes: store.totalBytes())
    }

    // MARK: Private

    private func carryOut(_ removals: [Removal]) async {
        for removal in removals {
            if removal.wasRunning { await downloader.cancel(episode: removal.key) }
            if let file = removal.file { store.delete(file) }
        }
    }
}
