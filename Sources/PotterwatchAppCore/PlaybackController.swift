import Foundation
import Observation
import PotterwatchCore

/// Owns "what is playing": resume, saving, finishing, plays next, speed and skips.
@MainActor
@Observable
public final class PlaybackController {
    nonisolated public static let speeds: [Double] = [0.8, 1.0, 1.2, 1.5, 1.8, 2.0]
    nonisolated public static let saveInterval: TimeInterval = 5
    nonisolated public static let finishWindow: Double = 30
    nonisolated public static let skipBackSeconds: Double = 15
    nonisolated public static let skipForwardSeconds: Double = 30

    public private(set) var current: EpisodeItem?
    public private(set) var next: EpisodeItem?
    public private(set) var isPlaying = false
    public private(set) var position: Double = 0
    public private(set) var duration: Double?
    public private(set) var speed: Double = 1.0
    public private(set) var lastError: String?

    /// Called after progress is saved, so the screens can reload their lists.
    @ObservationIgnored public var onSave: (@MainActor () -> Void)?
    /// Called when what the lock screen shows must change: episode, play state, seek, speed.
    @ObservationIgnored public var onNowPlayingChange: (@MainActor () -> Void)?

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let engine: any AudioEngine
    @ObservationIgnored private let stateWriter: StateWriter
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let localFile: @Sendable (EpisodeRecord) -> URL?
    @ObservationIgnored private var lastSaveAt: Date?
    @ObservationIgnored private var finishMarked = false
    /// True once the loaded episode was played or moved. An episode only loaded (at launch, or
    /// after "Mark as played" loads the next one) is not started, so a save leaves it alone.
    @ObservationIgnored private var touched = false
    @ObservationIgnored private var listening: Task<Void, Never>?

    /// `localFile` returns the downloaded file of an episode, or nil to stream. Plan 05 passes
    /// the downloads folder lookup; until then every episode streams.
    public init(
        library: Library,
        engine: any AudioEngine,
        stateWriter: StateWriter,
        now: @escaping @Sendable () -> Date,
        localFile: @escaping @Sendable (EpisodeRecord) -> URL? = { _ in nil }
    ) {
        self.library = library
        self.engine = engine
        self.stateWriter = stateWriter
        self.now = now
        self.localFile = localFile
        speed = (try? library.speed()) ?? 1.0
    }

    /// Starts reading the engine's events. Call once.
    public func startListening() {
        guard listening == nil else { return }
        let events = engine.events
        listening = Task { [weak self] in
            for await event in events {
                await self?.handle(event)
            }
        }
    }

    // MARK: Commands

    /// Plays an episode from its saved second. A finished episode starts again from 0.
    public func play(_ key: EpisodeKey) async {
        if current?.id == key {
            resume()
            return
        }
        if current != nil {
            engine.pause()
            await save(.pause)
        }
        guard let item = try? library.item(key) else { return }
        start(item, autoplay: true)
    }

    /// Loads the episode played last, paused at its saved second. Called at launch.
    public func restoreLast() {
        guard current == nil, let item = try? library.lastPlayed() else { return }
        start(item, autoplay: false)
    }

    public func resume() {
        guard let current else { return }
        engine.setRate(speed)
        engine.play()
        isPlaying = true
        touched = true
        lastSaveAt = now()
        try? library.savePosition(current.id, seconds: engine.currentTime, now: now())
        onSave?()
        onNowPlayingChange?()
    }

    public func pause() async {
        guard current != nil else { return }
        engine.pause()
        isPlaying = false
        position = engine.currentTime
        onNowPlayingChange?()
        await save(.pause)
    }

    /// Saves the position and writes the state file now. The app calls it when it goes to the
    /// background, so a killed app loses at most the seconds since this call.
    public func saveForBackground() async {
        await save(.background)
    }

    public func toggle() async {
        if isPlaying { await pause() } else { resume() }
    }

    public func seek(to seconds: Double) {
        guard current != nil else { return }
        let upper = duration ?? max(seconds, 0)
        let target = min(max(0, seconds), upper)
        engine.seek(to: target)
        position = target
        touched = true
        onNowPlayingChange?()
    }

    public func skipBack() {
        seek(to: engine.currentTime - Self.skipBackSeconds)
    }

    public func skipForward() {
        seek(to: engine.currentTime + Self.skipForwardSeconds)
    }

    /// 0.8, 1.0, 1.2, 1.5, 1.8, 2.0, then back to 0.8. Remembered for every episode.
    public func cycleSpeed() {
        let index = Self.speeds.firstIndex { abs($0 - speed) < 0.01 } ?? 1
        speed = Self.speeds[(index + 1) % Self.speeds.count]
        engine.setRate(speed)
        try? library.setSpeed(speed)
        onNowPlayingChange?()
    }

    // MARK: Marks

    /// Marks an episode played. When it is the one in the player, the sound stops and the
    /// episode that plays next is loaded paused in its place (nothing after the last one), as at
    /// the end of an episode but without starting. The player never writes the old position
    /// back over the mark.
    public func markPlayed(_ key: EpisodeKey) async {
        try? library.markPlayed(key, now: now())
        if current?.id == key {
            engine.pause()
            isPlaying = false
            finishMarked = true
            if let next, let fresh = try? library.item(next.id) {
                start(fresh, autoplay: false)
            } else {
                stop()
            }
        } else {
            refreshNext()
        }
        onSave?()
        await stateWriter.flush(.finish)
    }

    /// Marks an episode unplayed: no progress, not finished. When it is the one in the player,
    /// the player goes back to the start, so a later save cannot bring the old position back.
    public func markUnplayed(_ key: EpisodeKey) async {
        try? library.markUnplayed(key)
        if var item = current, item.id == key {
            engine.seek(to: 0)
            position = 0
            finishMarked = false
            touched = isPlaying
            item.episode.positionSec = 0
            item.episode.lastPlayedAt = nil
            item.episode.finishedAt = nil
            current = item
            if isPlaying {
                try? library.savePosition(key, seconds: 0, now: now())
            }
            onNowPlayingChange?()
        }
        refreshNext()
        onSave?()
        await stateWriter.flush(.pause)
    }

    // MARK: Engine events

    public func handle(_ event: AudioEvent) async {
        guard let current else { return }
        switch event {
        case .timeChanged(let seconds):
            position = seconds
            if let real = engine.duration, real > 0 { duration = real }
            if !finishMarked, let length = duration, length > Self.finishWindow,
               seconds >= length - Self.finishWindow {
                finishMarked = true
                try? library.savePosition(current.id, seconds: seconds, now: now())
                try? library.markPlayed(current.id, now: now())
                lastSaveAt = now()
                onSave?()
                await stateWriter.flush(.finish)
            } else if isPlaying, let last = lastSaveAt,
                      now().timeIntervalSince(last) >= Self.saveInterval {
                await save(.playing)
            }
        case .reachedEnd:
            if !finishMarked {
                finishMarked = true
                try? library.markPlayed(current.id, now: now())
            }
            onSave?()
            await stateWriter.flush(.finish)
            if let next, let fresh = try? library.item(next.id) {
                start(fresh, autoplay: true)
            } else {
                stop()
            }
        case .stalled, .pausedBySystem:
            isPlaying = false
            position = engine.currentTime
            onNowPlayingChange?()
            await save(.pause)
        case .failed(let message):
            isPlaying = false
            lastError = message
            onNowPlayingChange?()
            await save(.pause)
        case .resumedBySystem:
            isPlaying = true
            lastSaveAt = now()
            onNowPlayingChange?()
        }
    }

    // MARK: Private

    private func start(_ item: EpisodeItem, autoplay: Bool) {
        var item = item
        if item.episode.isFinished {
            try? library.markUnplayed(item.id)
            item.episode.finishedAt = nil
            item.episode.positionSec = 0
        }
        guard let url = localFile(item.episode) ?? URL(string: item.episode.audioUrl) else {
            lastError = "This episode has no audio address."
            return
        }
        current = item
        position = item.episode.positionSec
        duration = item.episode.durationSec.map(Double.init)
        finishMarked = false
        touched = autoplay
        lastError = nil
        engine.load(url: url, startAt: item.episode.positionSec)
        engine.setRate(speed)
        next = try? library.playsNext(after: item.id)
        if autoplay {
            engine.play()
            isPlaying = true
            lastSaveAt = now()
            try? library.savePosition(item.id, seconds: item.episode.positionSec, now: now())
            onSave?()
        } else {
            isPlaying = false
        }
        onNowPlayingChange?()
    }

    /// A mark can change what plays next (the "unplayed only" filter drops finished episodes).
    private func refreshNext() {
        guard let current else { return }
        next = try? library.playsNext(after: current.id)
    }

    /// After the last episode of a show: nothing is loaded any more.
    private func stop() {
        engine.pause()
        current = nil
        next = nil
        isPlaying = false
        position = 0
        duration = nil
        onNowPlayingChange?()
    }

    private func save(_ reason: StateWriteReason) async {
        guard let current else { return }
        let seconds = engine.currentTime
        position = seconds
        if touched || isPlaying {
            try? library.savePosition(current.id, seconds: seconds, now: now())
        }
        lastSaveAt = now()
        onSave?()
        await stateWriter.flush(reason)
    }
}
