import PotterwatchAppCore
import SwiftUI

/// The graphite bar above the tab bar (design 7.4). Tapping it opens the full player.
struct MiniPlayerBar: View {
    @Environment(AppModel.self) private var model
    var openPlayer: () -> Void

    var body: some View {
        let playback = model.playback
        if let item = playback.current {
            let length = playback.duration ?? Double(item.episode.durationSec ?? 0)
            HStack(spacing: 10) {
                Button(action: openPlayer) {
                    HStack(spacing: 10) {
                        CoverView(url: item.artworkUrl, size: 40, radius: 6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.episode.title)
                                .pwText(.miniTitle)
                                .foregroundStyle(Theme.white)
                                .lineLimit(1)
                            Text(length > 0
                                 ? "\(item.showTitle) · \(Formats.minutesLeft(position: playback.position, duration: length))"
                                 : item.showTitle)
                                .font(Theme.font(12, .regular, relativeTo: .caption))
                                .foregroundStyle(Theme.onDarkMuted)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayer.open")
                .accessibilityLabel("Open player, \(item.episode.title)")

                EqualizerBars(isPlaying: playback.isPlaying, height: 14, color: Theme.white)

                RoundPlayButton(
                    isPlaying: playback.isPlaying, playIcon: 16, pauseIcon: 18, surface: .dark,
                    label: playback.isPlaying ? "Pause" : "Play"
                ) {
                    Task { await model.togglePlayback() }
                }
                .accessibilityIdentifier("miniPlayer.playPause")
            }
            .padding(EdgeInsets(top: 8, leading: 8, bottom: 10, trailing: 8))
            .background(Theme.graphite)
            .overlay(alignment: .bottomLeading) {
                ProgressLine(
                    fraction: length > 0 ? playback.position / length : 0, height: 2,
                    rounded: false, track: .clear, fill: Theme.white)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("miniPlayer")
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }
}
