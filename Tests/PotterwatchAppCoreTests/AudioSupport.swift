import Foundation
@testable import PotterwatchAppCore

@MainActor
final class FakeAudioEngine: AudioEngine {
    var currentTime: Double = 0
    var duration: Double?
    let events: AsyncStream<AudioEvent>
    private let continuation: AsyncStream<AudioEvent>.Continuation
    private(set) var loads: [(url: URL, startAt: Double)] = []
    private(set) var isPlaying = false
    private(set) var rate: Double = 1.0

    init() {
        let pair = AsyncStream.makeStream(of: AudioEvent.self)
        events = pair.stream
        continuation = pair.continuation
    }

    func load(url: URL, startAt: Double) {
        loads.append((url, startAt))
        currentTime = startAt
        isPlaying = false
    }

    func play() { isPlaying = true }
    func pause() { isPlaying = false }
    func seek(to seconds: Double) { currentTime = seconds }
    func setRate(_ rate: Double) { self.rate = rate }

    /// Moves the playhead and returns the event the real engine would send.
    func tick(to seconds: Double) -> AudioEvent {
        currentTime = seconds
        return .timeChanged(seconds)
    }
}
