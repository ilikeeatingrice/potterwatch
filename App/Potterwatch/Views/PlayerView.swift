import PotterwatchAppCore
import SwiftUI

/// The full player (design 7.4, mockup `Player.dc.html`).
struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var scrubbing: Double?

    var body: some View {
        let playback = model.playback
        VStack(alignment: .leading, spacing: 20) {
            Button {
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    ChevronGlyph(direction: .down)
                        .stroke(Theme.graphite, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                        .frame(width: 14, height: 14)
                    Text("Close").pwText(.label)
                }
                .foregroundStyle(Theme.graphite)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("player.close")

            if let item = playback.current {
                let length = playback.duration ?? Double(item.episode.durationSec ?? 0)
                let position = scrubbing ?? playback.position

                // At large text sizes the cover gives up its room first, so the title, the
                // controls and "Plays next" stay on the screen.
                CoverView(url: item.artworkUrl, size: nil, radius: 10, shadow: .deep)
                    .frame(maxWidth: 248, maxHeight: 248)
                    .drift()
                    .frame(maxWidth: .infinity)
                    .layoutPriority(-1)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        EqualizerBars(isPlaying: playback.isPlaying, height: 12)
                        Text(Formats.showAndDate(
                            item.showTitle, item.episode.publishedAt, now: model.now(), calendar: .app))
                            .pwText(.label)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                    Text(item.episode.title)
                        .pwText(.playerTitle)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(3)
                }
                .riseIn(index: 0)

                VStack(spacing: 10) {
                    Scrubber(fraction: length > 0 ? position / length : 0) { fraction, done in
                        let target = fraction * length
                        if done {
                            scrubbing = nil
                            playback.seek(to: target)
                        } else {
                            scrubbing = target
                        }
                    }
                    HStack {
                        Text(Formats.clock(position))
                            .accessibilityIdentifier("player.elapsed")
                        Spacer()
                        if length > 0 {
                            Text(Formats.clockLeft(position: position, duration: length))
                        }
                    }
                    .pwText(.small)
                    .foregroundStyle(Theme.muted)
                }

                HStack(spacing: 0) {
                    Button {
                        playback.cycleSpeed()
                    } label: {
                        Text(Formats.speed(playback.speed))
                            .pwText(.controlNumber)
                            .foregroundStyle(Theme.graphite)
                            .frame(width: 52, height: 44)
                    }
                    .buttonStyle(.plain)
                    .pressScale()
                    .accessibilityLabel("Playback speed, \(Formats.speed(playback.speed))")
                    Spacer(minLength: 12)
                    skipButton("−15", label: "Back 15 seconds") { playback.skipBack() }
                    Spacer(minLength: 12)
                    RoundPlayButton(
                        isPlaying: playback.isPlaying, diameter: 76, playIcon: 26, pauseIcon: 28,
                        raised: true, label: playback.isPlaying ? "Pause" : "Play"
                    ) {
                        Task { await model.togglePlayback() }
                    }
                    .accessibilityIdentifier("player.playPause")
                    Spacer(minLength: 12)
                    skipButton("+30", label: "Forward 30 seconds") { playback.skipForward() }
                    Spacer(minLength: 12)
                    // The slot that balances the speed button holds the download button
                    // (task 09); empty when there is nothing to save.
                    Group {
                        if let download = model.downloadStatus(for: model.freshest(item)) {
                            DownloadButton(
                                status: download, identifier: "player.download",
                                onSave: { Task { await model.saveToPhone(item.id) } },
                                onRemove: { Task { await model.removeDownload(item.id) } })
                        } else {
                            Color.clear
                        }
                    }
                    .frame(width: 52, height: 44)
                }

                if let next = playback.next {
                    PlaysNextBlock(next: next)
                        .riseIn(index: 1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 12, leading: 28, bottom: 24, trailing: 28))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.ground)
        .onChange(of: playback.current == nil) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    private func skipButton(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .pwText(.controlNumber)
                .foregroundStyle(Theme.graphite)
                .frame(width: 52, height: 52)
                .overlay(Circle().strokeBorder(Theme.graphite, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pressScale()
        .accessibilityLabel(label)
    }
}

/// The scrubber: a 3 pt line with a 14 pt knob, 14 pt tall, dragged to seek.
private struct Scrubber: View {
    var fraction: Double
    /// Called while dragging with `done` false, and once at the end with `done` true.
    var onScrub: (Double, Bool) -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let clamped = min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                ProgressLine(fraction: clamped, height: 3)
                Circle()
                    .fill(Theme.graphite)
                    .frame(width: 14, height: 14)
                    .offset(x: width * clamped - 7)
            }
            .frame(height: 14)
            .contentShape(Rectangle().inset(by: -15))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onScrub(min(max($0.location.x / width, 0), 1), false) }
                    .onEnded { onScrub(min(max($0.location.x / width, 0), 1), true) }
            )
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(Int(fraction * 100)) percent")
    }
}

/// "Plays next" under the controls: always the next episode of the same show.
private struct PlaysNextBlock: View {
    var next: EpisodeItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Dot()
                Text("Plays next").pwText(.tinyLabel)
            }
            .foregroundStyle(Theme.graphite)
            HStack(spacing: 12) {
                CoverView(url: next.artworkUrl, size: 44, radius: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(next.episode.title)
                        .pwText(.episodeTitle)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(2)
                    Text([next.showTitle, Formats.length(next.episode.durationSec)]
                        .compactMap { $0 }.joined(separator: " · "))
                        .pwText(.secondary)
                        .foregroundStyle(Theme.muted)
                }
            }
            Text("Always the next episode of the same show. After the last one, playback stops.")
                .pwText(.small)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.graphite).frame(height: 1)
        }
    }
}
