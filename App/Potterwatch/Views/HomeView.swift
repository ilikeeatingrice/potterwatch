import PotterwatchAppCore
import SwiftUI

/// Home (design 7.1, mockup `Main.dc.html`): Continue listening, then New.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var settingsOpen = false
    @State private var historyOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Whether the Continue rows beyond the first few are shown (design 7.1).
    @Binding var continueOpen: Bool

    var body: some View {
        let now = model.now()
        let allRows = resumeRows
        let rows = Array(allRows.prefix(ContinueFold.visibleCount(total: allRows.count, isOpen: continueOpen)))
        let foldLine = ContinueFold.line(
            rows: allRows.count, count: model.continueItems.count, isOpen: continueOpen)
        List {
            header(now: now)
                .padding(.top, 24)
                .padding(.horizontal, 20)
                .plainRow()

            if let hero = heroItem {
                HeroPanel(item: hero)
                    .padding(.top, 18)
                    .padding(.horizontal, 16)
                    .riseIn(index: 0)
                    .plainRow()
            }

            ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                EpisodeRow(
                    item: item, kind: .resume, now: now,
                    // With the fold line below, the last row keeps its rule (mockup HomeMany).
                    showsRule: index < rows.count - 1 || foldLine != nil,
                    download: model.downloadStatus(for: item.episode),
                    onPlay: { Task { await model.play(item.id) } },
                    onSave: { Task { await model.saveToPhone(item.id) } },
                    onRemove: { Task { await model.removeDownload(item.id) } })
                .padding(.horizontal, 16)
                .padding(.top, index == 0 ? 6 : 0)
                .riseIn(index: index + 1)
                .plainRow()
                .swipeActions(edge: .trailing) {
                    Button("Mark as played") {
                        Task { await model.markPlayed(item.id) }
                    }
                    .tint(Theme.graphite)
                }
            }

            if let foldLine {
                foldButton(foldLine)
                    .padding(.top, 6)
                    .padding(.horizontal, 16)
                    .plainRow()
            }

            if !model.newItems.isEmpty {
                SectionHeading(
                    title: "New", trailing: Formats.episodes(model.newItems.count),
                    action: .init(
                        title: "Clear all", label: "Clear all new episodes",
                        identifier: "home.clearAllNew",
                        perform: { clear { model.clearAllNew() } }))
                    .padding(.top, 18)
                    .padding(.horizontal, 20)
                    .plainRow()
                ForEach(Array(model.newItems.enumerated()), id: \.element.id) { index, item in
                    EpisodeRow(
                        item: item, kind: .new, now: now,
                        showsRule: index < model.newItems.count - 1,
                        download: model.downloadStatus(for: item.episode),
                        onPlay: { Task { await model.play(item.id) } },
                        onSave: { Task { await model.saveToPhone(item.id) } },
                        onRemove: { Task { await model.removeDownload(item.id) } })
                    .padding(.horizontal, 20)
                    .riseIn(index: rows.count + index + 2)
                    .plainRow()
                    // Like "Mark as played" on the Continue rows: a graphite "Clear". The episode
                    // leaves New and stays in its show, unplayed.
                    .swipeActions(edge: .trailing) {
                        Button("Clear") { clear { model.clearFromNew(item.id) } }
                            .tint(Theme.graphite)
                    }
                    .contextMenu {
                        Button("Clear from New") { clear { model.clearFromNew(item.id) } }
                        EpisodeMenu(episode: item.episode)
                    }
                }
            }

            if let message = emptyMessage {
                Text(message)
                    .pwText(.note)
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 18)
                    .padding(.horizontal, 20)
                    .plainRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .refreshable { await model.pullToRefresh() }
        .sheet(isPresented: $settingsOpen) {
            SettingsView()
        }
        .sheet(isPresented: $historyOpen) {
            HistoryView()
        }
    }

    /// A clear in New: the rows leave with the list's own removal animation (none with Reduce Motion).
    private func clear(_ change: () -> Void) {
        if reduceMotion { change() } else { withAnimation { change() } }
    }

    /// "Show all 20" / "Show fewer": one line under the rows, the whole line is the button
    /// (mockups `HomeMany`, `HomeManyOpen`).
    private func foldButton(_ text: String) -> some View {
        Button {
            continueOpen.toggle()
        } label: {
            HStack {
                Text(text)
                    .font(Theme.font(13, .semibold, relativeTo: .footnote))
                    .foregroundStyle(Theme.muted)
                Spacer()
                ChevronGlyph(direction: continueOpen ? .up : .down)
                    .stroke(Theme.muted, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .frame(width: 16, height: 16)
            }
            .padding(.leading, 4)
            .padding(.trailing, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressScale()
        .accessibilityLabel(text)
        .accessibilityIdentifier("home.showAll")
    }

    private func header(now: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Home")
                .pwText(.screenTitle)
                .foregroundStyle(Theme.graphite)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            Text(Formats.checkedLine(model.lastFeedCheckAt, now: now, calendar: .app))
                .pwText(.small)
                .foregroundStyle(Theme.muted)
                // One line at every text size: it shrinks a little before it would wrap, now
                // that the History button takes 44 pt of the header.
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.trailing, 4)
            // History, then Settings, both 44 pt targets with the same 22 pt line glyph
            // (mockup HomeMany: the text, the clock, the settings button).
            Button {
                historyOpen = true
            } label: {
                ClockGlyph()
                    .stroke(Theme.graphite, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .frame(width: 22, height: 22)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pressScale()
            .accessibilityLabel("History")
            .accessibilityIdentifier("home.history")
            Button {
                settingsOpen = true
            } label: {
                SlidersGlyph()
                    .stroke(Theme.graphite, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .frame(width: 22, height: 22)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pressScale()
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("home.settings")
        }
    }

    /// The large panel: what is loaded in the player, else the first Continue listening row.
    private var heroItem: EpisodeItem? {
        model.playback.current ?? model.continueItems.first
    }

    private var resumeRows: [EpisodeItem] {
        let heroId = heroItem?.id
        return model.continueItems.filter { $0.id != heroId }
    }

    private var emptyMessage: String? {
        if model.shows.isEmpty {
            return "No shows yet. Ask your agent to add one; it arrives here in about a minute."
        }
        if heroItem == nil && model.newItems.isEmpty {
            return "Nothing new. Pull down to check the feeds."
        }
        return nil
    }
}

/// The "Playing now" panel: the only panel on Home (design 10.3).
private struct HeroPanel: View {
    @Environment(AppModel.self) private var model
    var item: EpisodeItem

    var body: some View {
        let playback = model.playback
        let isCurrent = playback.current?.id == item.id
        let isPlaying = isCurrent && playback.isPlaying
        let position = isCurrent ? playback.position : item.episode.positionSec
        let length = (isCurrent ? playback.duration : nil) ?? item.episode.durationSec.map(Double.init) ?? 0
        let download = model.downloadStatus(for: model.freshest(item))

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                CoverView(url: item.artworkUrl, size: 76, radius: 8, shadow: .soft)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if isCurrent {
                            EqualizerBars(isPlaying: isPlaying, height: 12)
                        }
                        Text(isPlaying ? "Playing now" : isCurrent ? "Paused" : "Continue")
                            .pwText(.label)
                            .foregroundStyle(Theme.muted)
                    }
                    Text(item.episode.title)
                        .pwText(.panelTitle)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(3)
                    Text(item.showTitle)
                        .pwText(.secondary)
                        .foregroundStyle(Theme.muted)
                    if let note = download.flatMap(Formats.downloadNote) {
                        Text(note)
                            .pwText(.secondary)
                            .foregroundStyle(Theme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 16) {
                VStack(spacing: 8) {
                    ProgressLine(fraction: length > 0 ? position / length : 0, height: 3)
                    HStack {
                        Text(Formats.clock(position))
                        Spacer()
                        if length > 0 {
                            Text(Formats.minutesLeft(position: position, duration: length))
                        }
                    }
                    .pwText(.small)
                    .foregroundStyle(Theme.muted)
                }
                // The download button sits right beside play, the two as one group.
                HStack(spacing: 4) {
                    if let download {
                        DownloadButton(
                            status: download, identifier: "download-\(item.episode.guid)",
                            onSave: { Task { await model.saveToPhone(item.id) } },
                            onRemove: { Task { await model.removeDownload(item.id) } })
                    }
                    RoundPlayButton(
                        isPlaying: isPlaying, diameter: 56, playIcon: 20, pauseIcon: 22,
                        label: "\(isPlaying ? "Pause" : "Play") \(item.episode.title)"
                    ) {
                        Task {
                            if isCurrent { await model.togglePlayback() } else { await model.play(item.id) }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Theme.hairline, radius: 0, y: 1)
    }
}

extension View {
    /// A List row with no insets, no separator and no background: the screen draws its own rules.
    func plainRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
