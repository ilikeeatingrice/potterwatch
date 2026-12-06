import PotterwatchAppCore
import PotterwatchCore
import SwiftUI

/// One show (design 7.3, mockup `Show.dc.html`): cover, name, cadence, the sort switch and the
/// episode list with "Plays next".
struct ShowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var showId: String

    @State private var detail: ShowDetail?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 6) {
                        ChevronGlyph(direction: .back)
                            .stroke(Theme.graphite, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                            .frame(width: 14, height: 14)
                        Text("Shows").pwText(.label)
                    }
                    .foregroundStyle(Theme.graphite)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to Shows")

                if let detail {
                    HStack(spacing: 16) {
                        CoverView(url: detail.show.artworkUrl, size: 72, radius: 8, shadow: .soft)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(detail.show.title)
                                .pwText(.showTitle)
                                .foregroundStyle(Theme.graphite)
                                .accessibilityAddTraits(.isHeader)
                            Text(Formats.showLine(cadence: detail.cadence, episodeCount: detail.episodeCount))
                                .pwText(.secondary)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .riseIn(index: 0)

                    SortSwitch(selection: detail.show.sort) { sort in
                        Task { await model.setSort(showId: showId, sort) }
                    }

                    HStack(spacing: 8) {
                        FilterChip(title: "Unplayed only", isOn: detail.show.unplayedOnly) {
                            Task {
                                await model.setFilters(
                                    showId: showId, unplayedOnly: !detail.show.unplayedOnly,
                                    hidePreviews: detail.show.hidePreviews)
                            }
                        }
                        FilterChip(title: "Hide short previews", isOn: detail.show.hidePreviews) {
                            Task {
                                await model.setFilters(
                                    showId: showId, unplayedOnly: detail.show.unplayedOnly,
                                    hidePreviews: !detail.show.hidePreviews)
                            }
                        }
                    }

                    LazyVStack(spacing: 0) {
                        ForEach(Array(detail.episodes.enumerated()), id: \.element.guid) { index, episode in
                            DatedEpisodeRow(episode: episode, showTitle: detail.show.title)
                                .riseIn(index: index + 1)
                        }
                    }
                    .overlay(alignment: .top) {
                        Rectangle().fill(Theme.graphite).frame(height: 1)
                    }

                    if let hidden = Formats.hiddenLine(detail.hidden) {
                        Text(hidden)
                            .pwText(.small)
                            .foregroundStyle(Theme.muted)
                            .accessibilityIdentifier("show.hidden")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Theme.ground)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: model.revision) {
            detail = model.detail(showId: showId)
        }
    }
}

/// Newest first / Oldest first (design 7.3). The selected side sits on the panel colour.
private struct SortSwitch: View {
    var selection: PotterwatchCore.SortOrder
    var onChange: (PotterwatchCore.SortOrder) -> Void

    var body: some View {
        HStack(spacing: 4) {
            side("Newest first", .newestFirst)
            side("Oldest first", .oldestFirst)
        }
        .padding(4)
        .background(Theme.track, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Episode order")
    }

    private func side(_ title: String, _ value: PotterwatchCore.SortOrder) -> some View {
        let selected = selection == value
        return Button {
            if !selected { onChange(value) }
        } label: {
            Text(title)
                .pwText(.switchLabel)
                .foregroundStyle(Theme.graphite)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Theme.panel)
                            .shadow(color: Theme.shadowInk.opacity(0.18), radius: 1, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressScale()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A row with the date as a large day number over the month (mockup `Show.dc.html`).
private struct DatedEpisodeRow: View {
    @Environment(AppModel.self) private var model
    var episode: EpisodeRecord
    var showTitle: String

    var body: some View {
        let playback = model.playback
        let isCurrent = playback.current?.id == episode.key
        let isPlaying = isCurrent && playback.isPlaying
        let playsNext = playback.next?.id == episode.key
        let download = model.downloadStatus(for: episode)
        let note = download.flatMap(Formats.downloadNote)

        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Formats.dayNumber(episode.publishedAt, calendar: .app))
                    .pwText(.dayNumber)
                    .foregroundStyle(Theme.graphite)
                Text(Formats.monthLabel(episode.publishedAt, calendar: .app))
                    .pwText(.tinyLabel)
                    .foregroundStyle(Theme.muted)
            }
            .frame(width: 34, alignment: .leading)

            VStack(alignment: .leading, spacing: isCurrent ? 4 : 3) {
                if playsNext {
                    HStack(spacing: 6) {
                        Dot()
                        Text("Plays next").pwText(.tinyLabel)
                    }
                    .foregroundStyle(Theme.graphite)
                }
                Text(episode.title)
                    .pwText(.episodeTitle)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(3)
                if isCurrent {
                    let length = playback.duration ?? Double(episode.durationSec ?? 0)
                    HStack(spacing: 8) {
                        EqualizerBars(isPlaying: isPlaying, height: 12)
                        Text(length > 0
                             ? "\(isPlaying ? "Playing" : "Paused") · \(Formats.minutesLeft(position: playback.position, duration: length))"
                             : (isPlaying ? "Playing" : "Paused"))
                    }
                    .font(Theme.font(13, .semibold, relativeTo: .footnote))
                    .foregroundStyle(Theme.graphite)
                    ProgressLine(fraction: length > 0 ? playback.position / length : 0, height: 3)
                    if let note {
                        Text(note)
                            .pwText(.secondary)
                            .foregroundStyle(Theme.muted)
                    }
                } else {
                    Text([meta, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .pwText(.secondary)
                        .foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // The download button right beside play. Without one, an empty column of the same
            // width keeps every play button in line (only when this model can download).
            HStack(spacing: 0) {
                if let download {
                    DownloadButton(
                        status: download, identifier: "download-\(episode.guid)",
                        onSave: { Task { await model.saveToPhone(episode.key) } },
                        onRemove: { Task { await model.removeDownload(episode.key) } })
                } else if model.canDownload {
                    Color.clear
                        .frame(width: DownloadButton.target, height: DownloadButton.target)
                        .accessibilityHidden(true)
                }
                RoundPlayButton(
                    isPlaying: isPlaying, label: "\(isPlaying ? "Pause" : "Play") \(episode.title)"
                ) {
                    Task {
                        if isCurrent { await model.togglePlayback() } else { await model.play(episode.key) }
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("episode-\(episode.guid)")
        .contextMenu { EpisodeMenu(episode: episode) }
    }

    /// `52 min · 31 min left`. Whether it is saved is the download button's to say (task 09);
    /// the row adds "Waiting for Wi-Fi" or the no-room note after this.
    private var meta: String {
        var parts: [String] = []
        if let length = Formats.length(episode.durationSec) { parts.append(length) }
        if episode.isFinished {
            parts.append("Played")
        } else if episode.positionSec > 0, let seconds = episode.durationSec {
            parts.append(Formats.minutesLeft(position: episode.positionSec, duration: Double(seconds)))
        }
        return parts.joined(separator: " · ")
    }
}
