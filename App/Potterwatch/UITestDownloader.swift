import Foundation
import PotterwatchAppCore

/// The UI test world's `Downloader` (launch argument `-uiTestWorld`): it "downloads" by copying
/// one of the world's silent WAV files into place after a delay, so UI tests can drive the
/// download button through all its states without a network.
///
/// It sends `.started` at once and `.finished` after the delay, like the real
/// `BackgroundDownloads` (whose first bytes arrive soon and whose file arrives later). The delay
/// comes from the launch argument `-uiTestDownloadSeconds <n>` (default 1.5 s); a test that
/// needs to see "saving" for a while gives a large value. `cancel` stops it before it finishes,
/// and nothing is sent for a cancelled download, again like the real one.
actor UITestDownloader: Downloader {
    nonisolated static let defaultSeconds = 1.5

    private let store: DownloadStore
    private let seconds: Double
    /// Maps an episode's audio address to the local file that stands in for it.
    private let source: @Sendable (String) -> URL?
    private let stream: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    /// The download running for each episode, with a token that tells a restarted one apart.
    private var tasks: [EpisodeKey: (token: UUID, task: Task<Void, Never>)] = [:]

    init(store: DownloadStore, seconds: Double, source: @escaping @Sendable (String) -> URL?) {
        self.store = store
        self.seconds = seconds
        self.source = source
        (stream, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
    }

    /// `-uiTestDownloadSeconds <n>`, else the default.
    nonisolated static func secondsFromArguments() -> Double {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-uiTestDownloadSeconds"),
           index + 1 < arguments.count, let seconds = Double(arguments[index + 1]), seconds >= 0 {
            return seconds
        }
        return defaultSeconds
    }

    // MARK: Downloader

    func start(episode request: DownloadRequest) async {
        tasks.removeValue(forKey: request.key)?.task.cancel()
        guard let file = source(request.url) else {
            continuation.yield(.failed(request.key, "The UI test world has no file for this address."))
            return
        }
        let store = store
        let seconds = seconds
        let continuation = continuation
        let token = UUID()
        let task = Task {
            continuation.yield(.started(request.key))
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            let event: DownloadEvent
            do {
                let temporary = FileManager.default.temporaryDirectory
                    .appendingPathComponent("uitest-download-\(UUID().uuidString)")
                    .appendingPathExtension(file.pathExtension)
                try FileManager.default.copyItem(at: file, to: temporary)
                let bytes = try store.moveIntoPlace(temporary, as: request.file)
                event = .finished(request.key, file: request.file, bytes: bytes)
            } catch {
                event = .failed(request.key, error.localizedDescription)
            }
            // The task runs on this actor (it inherits the isolation of `start`).
            guard self.finish(request.key, token: token) else { return }
            continuation.yield(event)
        }
        tasks[request.key] = (token, task)
    }

    func cancel(episode key: EpisodeKey) async {
        tasks.removeValue(forKey: key)?.task.cancel()
    }

    func running() async -> Set<EpisodeKey> {
        Set(tasks.keys)
    }

    func events() async -> AsyncStream<DownloadEvent> {
        stream
    }

    /// Forgets a download that ran to its end. False if it was cancelled meanwhile, so no
    /// event is sent for it (`Downloads` would delete a file it no longer expects anyway).
    private func finish(_ key: EpisodeKey, token: UUID) -> Bool {
        guard let running = tasks[key], running.token == token, !running.task.isCancelled
        else { return false }
        tasks[key] = nil
        return true
    }
}
