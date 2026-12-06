import Foundation
import PotterwatchAppCore

/// `Downloader` over a background `URLSession` (design 7.6). The system runs the transfers, also
/// while the app is suspended or not running, and wakes the app when they end.
///
/// URLSession calls the delegate on its own serial queue, never on the main actor. So this class
/// is not main-actor isolated: its few mutable fields sit behind a lock, and it reports through
/// an `AsyncStream`, which any thread may feed.
final class BackgroundDownloads: NSObject, Downloader, URLSessionDownloadDelegate, @unchecked Sendable {
    nonisolated static let sessionId = "app.potterwatch.player.downloads"

    private let store: DownloadStore
    private let stream: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private let lock = NSLock()
    private var startedKeys: Set<EpisodeKey> = []
    private var eventsDelivered = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var session: URLSession!

    init(store: DownloadStore) {
        self.store = store
        (stream, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionId)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        // Each request says whether it may use mobile data (the Settings switch).
        configuration.allowsCellularAccess = true
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    // MARK: Downloader

    func start(episode request: DownloadRequest) async {
        guard let url = URL(string: request.url) else {
            continuation.yield(.failed(request.key, "The audio address is not valid."))
            return
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.allowsCellularAccess = request.allowsCellular
        urlRequest.setValue("Potterwatch/1.0", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: urlRequest)
        task.taskDescription = request.taskDescription
        task.resume()
    }

    func cancel(episode key: EpisodeKey) async {
        for task in await session.allTasks where Self.request(of: task)?.key == key {
            task.cancel()
        }
    }

    func running() async -> Set<EpisodeKey> {
        Set(await session.allTasks.compactMap { task in
            task.state == .completed ? nil : Self.request(of: task)?.key
        })
    }

    func events() async -> AsyncStream<DownloadEvent> {
        stream
    }

    /// Returns once the system has delivered every event of a background launch (or at once
    /// if it already has). The `.urlSession` background task waits on this.
    func waitForBackgroundEvents() async {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let resumeNow = lock.withLock {
                if eventsDelivered {
                    eventsDelivered = false
                    return true
                }
                waiters.append(waiter)
                return false
            }
            if resumeNow { waiter.resume() }
        }
    }

    // MARK: URLSessionDownloadDelegate (called on the session's queue)

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard let request = Self.request(of: downloadTask) else { return }
        let first = lock.withLock { startedKeys.insert(request.key).inserted }
        if first { continuation.yield(.started(request.key)) }
    }

    /// The file at `location` is deleted when this method returns, so it is moved here.
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let request = Self.request(of: downloadTask) else { return }
        lock.withLock { _ = startedKeys.remove(request.key) }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            continuation.yield(.failed(request.key, "The server answered \(status)."))
            return
        }
        do {
            let bytes = try store.moveIntoPlace(location, as: request.file)
            continuation.yield(.finished(request.key, file: request.file, bytes: bytes))
        } catch {
            continuation.yield(.failed(request.key, error.localizedDescription))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let request = Self.request(of: task) else { return }
        lock.withLock { _ = startedKeys.remove(request.key) }
        if (error as NSError).code == NSURLErrorCancelled { return }
        continuation.yield(.failed(request.key, error.localizedDescription))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let ready = lock.withLock {
            let ready = waiters
            waiters = []
            if ready.isEmpty { eventsDelivered = true }
            return ready
        }
        ready.forEach { $0.resume() }
    }

    /// The phone's free space in bytes, as iOS counts it for files the owner asked for (the
    /// number iPhone Storage shows), for the download floor. Nil if the system does not answer.
    nonisolated static func freeBytes(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    private static func request(of task: URLSessionTask) -> DownloadRequest? {
        task.taskDescription.flatMap(DownloadRequest.init(taskDescription:))
    }
}
