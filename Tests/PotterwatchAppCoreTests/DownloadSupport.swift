import Foundation
@testable import PotterwatchAppCore

/// A downloader that only records what it is asked. The test sends the events.
final class FakeDownloader: Downloader, @unchecked Sendable {
    private let lock = NSLock()
    private var startedRequests: [DownloadRequest] = []
    private var cancelledKeys: [EpisodeKey] = []
    private var runningKeys: Set<EpisodeKey> = []
    private let stream: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
    }

    var started: [DownloadRequest] { lock.withLock { startedRequests } }
    var cancelled: [EpisodeKey] { lock.withLock { cancelledKeys } }

    /// Pretends the system still runs these downloads (after a relaunch).
    func setRunning(_ keys: Set<EpisodeKey>) { lock.withLock { runningKeys = keys } }

    func start(episode request: DownloadRequest) async {
        lock.withLock {
            startedRequests.append(request)
            runningKeys.insert(request.key)
        }
    }

    func cancel(episode key: EpisodeKey) async {
        lock.withLock {
            cancelledKeys.append(key)
            runningKeys.remove(key)
        }
    }

    func running() async -> Set<EpisodeKey> { lock.withLock { runningKeys } }

    func events() async -> AsyncStream<DownloadEvent> { stream }

    func send(_ event: DownloadEvent) { continuation.yield(event) }
}

extension World {
    var downloadRoot: URL { cloudRoot.appendingPathComponent("downloads", isDirectory: true) }
    var downloadStore: DownloadStore { DownloadStore(root: downloadRoot) }

    /// A finished download sitting in the system's temporary folder, as URLSession leaves it.
    func temporaryAudio(bytes: Int = 1000) throws -> URL {
        let url = try tempFolder().appendingPathComponent("CFNetworkDownload_\(UUID()).tmp")
        try Data(count: bytes).write(to: url)
        return url
    }
}

extension World {
    /// `freeBytes` defaults to 100 GB, far above the floor.
    func downloads(
        _ downloader: FakeDownloader,
        freeBytes: @escaping @Sendable () -> Int64? = { 100_000_000_000 }
    ) -> Downloads {
        Downloads(database: database, downloader: downloader, store: downloadStore,
                  now: clock.closure, calendar: utc, freeBytes: freeBytes)
    }

    /// Changes one episode row in place.
    func updateEpisode(_ showId: String, _ guid: String, _ edit: (inout EpisodeRecord) -> Void) throws {
        try database.writer.write { db in
            guard var episode = try EpisodeRecord.fetchOne(db, key: ["showId": showId, "guid": guid])
            else { return }
            edit(&episode)
            try episode.update(db)
        }
    }

    /// Puts a downloaded file for the episode on disk and marks the row downloaded.
    func giveDownload(_ showId: String, _ guid: String, bytes: Int = 1000) throws {
        guard let episode = try episode(showId, guid) else { return }
        let file = DownloadStore.file(for: episode)
        try downloadStore.moveIntoPlace(temporaryAudio(bytes: bytes), as: file)
        try updateEpisode(showId, guid) {
            $0.downloadState = .downloaded
            $0.downloadFile = file
            $0.downloadedBytes = bytes
        }
    }
}

/// Free space a test can change.
final class FreeSpace: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Int64

    init(_ bytes: Int64) { self.bytes = bytes }

    func set(_ bytes: Int64) { lock.withLock { self.bytes = bytes } }

    var read: @Sendable () -> Int64? { { [self] in lock.withLock { bytes } } }
}
