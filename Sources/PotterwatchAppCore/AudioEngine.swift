import Foundation

public enum AudioEvent: Equatable, Sendable {
    /// The playhead moved. Sent about once a second while playing.
    case timeChanged(Double)
    case reachedEnd
    /// The network could not keep up. The engine has stopped.
    case stalled
    case failed(String)
    /// iOS paused the audio: a phone call began, or the headphones were unplugged.
    case pausedBySystem
    /// iOS allowed the audio to go on after an interruption, and the engine resumed it.
    case resumedBySystem
}

/// The audio player behind `PlaybackController`. The app's `AVPlayerEngine` plays real audio;
/// tests use a fake.
@MainActor
public protocol AudioEngine: AnyObject {
    var currentTime: Double { get }
    /// The real length once the audio is loaded; nil before.
    var duration: Double? { get }
    var events: AsyncStream<AudioEvent> { get }
    func load(url: URL, startAt: Double)
    func play()
    func pause()
    func seek(to seconds: Double)
    func setRate(_ rate: Double)
}
