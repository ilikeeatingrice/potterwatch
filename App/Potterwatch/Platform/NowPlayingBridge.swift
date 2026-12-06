import MediaPlayer
import PotterwatchAppCore
import UIKit

/// The lock screen, Control Center and headset buttons.
@MainActor
final class NowPlayingBridge {
    private let playback: PlaybackController
    private var artworkUrl: String?
    private var artwork: MPMediaItemArtwork?

    init(playback: PlaybackController) {
        self.playback = playback
        let center = MPRemoteCommandCenter.shared()
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: PlaybackController.skipBackSeconds)]
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: PlaybackController.skipForwardSeconds)]
        center.playCommand.addTarget(handler: Self.handler(playback) { $0.resume() })
        center.pauseCommand.addTarget(handler: Self.handler(playback) { await $0.pause() })
        center.togglePlayPauseCommand.addTarget(handler: Self.handler(playback) { await $0.toggle() })
        center.skipBackwardCommand.addTarget(handler: Self.handler(playback) { $0.skipBack() })
        center.skipForwardCommand.addTarget(handler: Self.handler(playback) { $0.skipForward() })
        // Headset double and triple presses arrive as next and previous track.
        center.nextTrackCommand.addTarget(handler: Self.handler(playback) { $0.skipForward() })
        center.previousTrackCommand.addTarget(handler: Self.handler(playback) { $0.skipBack() })
        center.changePlaybackPositionCommand.addTarget(handler: Self.seekHandler(playback))
    }

    /// Rewrites what the lock screen shows. `PlaybackController.onNowPlayingChange` calls it.
    func update() {
        let info = MPNowPlayingInfoCenter.default()
        guard let current = playback.current else {
            info.nowPlayingInfo = nil
            return
        }
        var values: [String: Any] = [
            MPMediaItemPropertyTitle: current.episode.title,
            MPMediaItemPropertyArtist: current.showTitle,
            MPMediaItemPropertyAlbumTitle: current.showTitle,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playback.position,
            MPNowPlayingInfoPropertyPlaybackRate: playback.isPlaying ? playback.speed : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: playback.speed,
        ]
        if let duration = playback.duration {
            values[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let artwork, artworkUrl == current.artworkUrl {
            values[MPMediaItemPropertyArtwork] = artwork
        }
        info.nowPlayingInfo = values
        loadArtwork(for: current.artworkUrl)
    }

    private func loadArtwork(for url: String?) {
        guard url != artworkUrl else { return }
        artworkUrl = url
        artwork = nil
        guard let url else { return }
        Task {
            guard let image = await ArtworkStore.shared.image(for: url),
                  url == artworkUrl
            else { return }
            artwork = Self.artwork(image)
            update()
        }
    }

    // Built outside the main actor: iOS calls these from its own threads.

    nonisolated private static func handler(
        _ playback: PlaybackController,
        _ action: @escaping @MainActor @Sendable (PlaybackController) async -> Void
    ) -> (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        { _ in
            Task { @MainActor in await action(playback) }
            return .success
        }
    }

    nonisolated private static func seekHandler(
        _ playback: PlaybackController
    ) -> (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let seconds = event.positionTime
            Task { @MainActor in playback.seek(to: seconds) }
            return .success
        }
    }

    nonisolated private static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
