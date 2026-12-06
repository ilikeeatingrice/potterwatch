import AVFoundation
import PotterwatchAppCore

/// `AudioEngine` over `AVPlayer`: spoken-audio session, phone calls, unplugged headphones.
@MainActor
final class AVPlayerEngine: AudioEngine {
    let events: AsyncStream<AudioEvent>
    private let continuation: AsyncStream<AudioEvent>.Continuation
    private let player = AVPlayer()
    private var rate: Double = 1.0
    /// The second to seek to once the item is ready. `currentTime` reports it until then.
    private var pendingStart: Double?
    /// The owner asked to play (and has not paused since).
    private var wantsToPlay = false
    private var itemObservers: [NSObjectProtocol] = []
    private var statusObservation: NSKeyValueObservation?
    private var timeObserver: Any?

    init() {
        let pair = AsyncStream.makeStream(of: AudioEvent.self)
        events = pair.stream
        continuation = pair.continuation
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .spokenAudio, policy: .longFormAudio, options: [])
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main,
            using: Self.timeHandler(continuation))
        observeSession()
    }

    var currentTime: Double {
        if let pendingStart { return pendingStart }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    var duration: Double? {
        guard let seconds = player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0
        else { return nil }
        return seconds
    }

    func load(url: URL, startAt: Double) {
        let item = AVPlayerItem(url: url)
        let center = NotificationCenter.default
        itemObservers.forEach(center.removeObserver)
        itemObservers = [
            center.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main,
                using: Self.forward(.reachedEnd, continuation)),
            center.addObserver(
                forName: AVPlayerItem.playbackStalledNotification, object: item, queue: .main,
                using: Self.forward(.stalled, continuation)),
            center.addObserver(
                forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main,
                using: Self.forward(.failed("The audio stopped loading."), continuation)),
        ]
        statusObservation = item.observe(\.status, options: [.new], changeHandler: Self.statusHandler { [weak self] status in
            self?.itemStatusChanged(status)
        })
        pendingStart = startAt > 0 ? startAt : nil
        wantsToPlay = false
        player.replaceCurrentItem(with: item)
    }

    func play() {
        try? AVAudioSession.sharedInstance().setActive(true)
        wantsToPlay = true
        guard pendingStart == nil else { return }
        player.defaultRate = Float(rate)
        player.play()
    }

    func pause() {
        wantsToPlay = false
        player.pause()
    }

    func seek(to seconds: Double) {
        if pendingStart != nil {
            pendingStart = seconds
            return
        }
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setRate(_ rate: Double) {
        self.rate = rate
        player.defaultRate = Float(rate)
        if player.rate > 0 { player.rate = Float(rate) }
    }

    // MARK: Item and session events

    private func itemStatusChanged(_ status: AVPlayerItem.Status) {
        switch status {
        case .readyToPlay:
            guard let start = pendingStart else { return }
            player.seek(
                to: CMTime(seconds: start, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero,
                completionHandler: Self.seekHandler { [weak self] in self?.startFinished() })
        case .failed:
            continuation.yield(.failed("This episode cannot be played."))
        default:
            break
        }
    }

    private func startFinished() {
        pendingStart = nil
        if wantsToPlay {
            player.defaultRate = Float(rate)
            player.play()
        }
    }

    private func observeSession() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            MainActor.assumeIsolated { self?.interruption(type: type, options: options) }
        }
        center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated { self?.routeChanged(reason: reason) }
        }
    }

    /// A phone call pauses; when iOS says the audio may go on, it goes on.
    private func interruption(type: UInt?, options: UInt?) {
        guard let type, let kind = AVAudioSession.InterruptionType(rawValue: type) else { return }
        switch kind {
        case .began:
            if wantsToPlay { continuation.yield(.pausedBySystem) }
        case .ended:
            let shouldResume = options.map {
                AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume)
            } ?? false
            if wantsToPlay && shouldResume {
                try? AVAudioSession.sharedInstance().setActive(true)
                player.defaultRate = Float(rate)
                player.play()
                continuation.yield(.resumedBySystem)
            } else {
                wantsToPlay = false
            }
        @unknown default:
            break
        }
    }

    /// Unplugging headphones pauses.
    private func routeChanged(reason: UInt?) {
        guard let reason, AVAudioSession.RouteChangeReason(rawValue: reason) == .oldDeviceUnavailable,
              wantsToPlay
        else { return }
        wantsToPlay = false
        player.pause()
        continuation.yield(.pausedBySystem)
    }

    // Closures handed to AVFoundation are built here, outside the main actor, so Swift does not
    // treat them as main-actor code and stop the app when iOS calls one from another thread.

    nonisolated private static func timeHandler(
        _ continuation: AsyncStream<AudioEvent>.Continuation
    ) -> @Sendable (CMTime) -> Void {
        { time in continuation.yield(.timeChanged(time.seconds)) }
    }

    nonisolated private static func forward(
        _ event: AudioEvent, _ continuation: AsyncStream<AudioEvent>.Continuation
    ) -> @Sendable (Notification) -> Void {
        { _ in continuation.yield(event) }
    }

    nonisolated private static func statusHandler(
        _ onMain: @escaping @MainActor @Sendable (AVPlayerItem.Status) -> Void
    ) -> @Sendable (AVPlayerItem, NSKeyValueObservedChange<AVPlayerItem.Status>) -> Void {
        { item, _ in
            let status = item.status
            Task { @MainActor in onMain(status) }
        }
    }

    nonisolated private static func seekHandler(
        _ onMain: @escaping @MainActor @Sendable () -> Void
    ) -> @Sendable (Bool) -> Void {
        { _ in Task { @MainActor in onMain() } }
    }
}
