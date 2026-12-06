import PotterwatchAppCore
import SwiftUI

/// A Home row with a cover. `.resume`: Continue listening (progress line, outlined play).
/// `.new`: the New list (date, length; the whole row plays). `.history`: a History row (task 10:
/// "Show · Played" or minutes left, the thin progress line while unfinished, the download button
/// and the outlined play button, which shows pause while this episode is the one playing).
/// All carry the download button.
struct EpisodeRow: View {
    enum Kind { case resume, new, history }

    var item: EpisodeItem
    var kind: Kind
    var now: Date
    var showsRule: Bool
    /// The download button's state (task 09); nil draws no button.
    var download: DownloadStatus?
    /// `.history` only: this episode is the one playing, so its button shows pause.
    var isPlaying = false
    var onPlay: () -> Void
    var onSave: () -> Void = {}
    var onRemove: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            // The cover and the texts are one element for VoiceOver; the buttons beside them
            // stay their own, so the download button can be found and tapped by itself.
            HStack(spacing: 12) {
                CoverView(url: item.artworkUrl, size: kind == .resume ? 48 : 40, radius: 6)
                VStack(alignment: .leading, spacing: kind == .new ? 2 : 4) {
                    Text(item.episode.title)
                        .pwText(.episodeTitle)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(2)
                    Text(subtitle)
                        .pwText(.secondary)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                    // "Waiting for Wi-Fi" or "Not saved: not enough free space", on its own
                    // line so the one-line subtitle does not cut it off.
                    if let note = download.flatMap(Formats.downloadNote) {
                        Text(note)
                            .pwText(.secondary)
                            .foregroundStyle(Theme.muted)
                    }
                    if kind == .resume || (kind == .history && !item.episode.isFinished) {
                        ProgressLine(fraction: fraction, height: 2, rounded: false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(kind == .new ? .isButton : [])
            .accessibilityAction { if kind == .new { onPlay() } }

            // Tight: the download glyph sits 12 pt from the play ring inside the two targets.
            HStack(spacing: 0) {
                if let download {
                    DownloadButton(
                        status: download, identifier: "download-\(item.episode.guid)",
                        onSave: onSave, onRemove: onRemove)
                }
                if kind == .resume {
                    RoundPlayButton(isPlaying: false, label: "Resume \(item.episode.title)", action: onPlay)
                } else if kind == .history {
                    RoundPlayButton(
                        isPlaying: isPlaying,
                        label: "\(isPlaying ? "Pause" : "Play") \(item.episode.title)", action: onPlay)
                }
            }
        }
        .padding(.vertical, kind == .resume ? 12 : kind == .history ? 8 : 10)
        .padding(.horizontal, kind == .resume ? 4 : 0)
        .contentShape(Rectangle())
        // On a New row the whole row plays; the download button keeps its own tap.
        .onTapGesture { if kind == .new { onPlay() } }
        .overlay(alignment: .bottom) {
            if showsRule { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
    }

    private var subtitle: String {
        let episode = item.episode
        switch kind {
        case .resume:
            let length = Double(episode.durationSec ?? 0)
            guard length > 0 else { return item.showTitle }
            return "\(item.showTitle) · \(Formats.minutesLeft(position: episode.positionSec, duration: length))"
        case .history:
            return [item.showTitle, Formats.listened(episode)]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        case .new:
            let parts = [
                item.showTitle,
                Formats.relativeDay(episode.publishedAt, now: now, calendar: .app),
                Formats.length(episode.durationSec),
            ]
            return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    private var fraction: Double {
        guard let length = item.episode.durationSec, length > 0 else { return 0 }
        return item.episode.positionSec / Double(length)
    }
}
