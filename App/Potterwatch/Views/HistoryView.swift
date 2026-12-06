import PotterwatchAppCore
import SwiftUI

/// History (design 7.8, mockup `History.dc.html`): every episode he listened to, newest first,
/// grouped by day. Opened from Home as a sheet, like Settings. It loads one page of
/// `Library.historyPageSize` rows at a time: when the last row appears and more exist, it asks
/// for one more page.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    /// Nil until the first load, so "Nothing listened to yet." does not flash first.
    @State private var list: (days: [HistoryDay], hasMore: Bool)?
    @State private var pages = 1

    private struct LoadKey: Hashable {
        var revision: Int
        var pages: Int
    }

    var body: some View {
        let now = model.now()
        let days = list?.days ?? []
        let hasMore = list?.hasMore ?? false
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                header

                if let list, list.days.isEmpty {
                    Text("Nothing listened to yet.")
                        .pwText(.note)
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 20)
                        .accessibilityIdentifier("history.empty")
                }

                ForEach(Array(days.enumerated()), id: \.element.id) { dayIndex, day in
                    let base = days[..<dayIndex].reduce(0) { $0 + 1 + $1.entries.count }
                    let isLastDay = dayIndex == days.count - 1
                    VStack(alignment: .leading, spacing: 2) {
                        // While more pages exist the last loaded day may be cut off: no count.
                        SectionHeading(
                            title: Formats.historyDay(day.day, now: now, calendar: .app),
                            trailing: hasMore && isLastDay ? nil : Formats.episodes(day.entries.count))
                            .riseIn(index: base)
                        ForEach(Array(day.entries.enumerated()), id: \.element.id) { index, entry in
                            row(entry, now: now, showsRule: index < day.entries.count - 1)
                                .riseIn(index: base + 1 + index)
                                .onAppear {
                                    if hasMore, isLastDay, index == day.entries.count - 1 {
                                        pages += 1
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .background(Theme.ground)
        .task(id: LoadKey(revision: model.revision, pages: pages)) {
            list = model.history(limit: pages * Library.historyPageSize)
        }
    }

    /// The same header as Settings: the title, and "Done" in the small upper-case label style.
    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("History")
                .pwText(.screenTitle)
                .foregroundStyle(Theme.graphite)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Done") { dismiss() }
                .pwText(.label)
                .foregroundStyle(Theme.graphite)
                .frame(minWidth: 44, minHeight: 44)
                .pressScale()
                .accessibilityIdentifier("history.done")
        }
        .padding(.horizontal, 20)
    }

    private func row(_ entry: HistoryEntry, now: Date, showsRule: Bool) -> some View {
        let item = entry.item
        let playback = model.playback
        let isCurrent = playback.current?.id == item.id
        let isPlaying = isCurrent && playback.isPlaying
        return EpisodeRow(
            item: item, kind: .history, now: now, showsRule: showsRule,
            download: model.downloadStatus(for: item.episode), isPlaying: isPlaying,
            onPlay: {
                Task {
                    if isCurrent { await model.togglePlayback() } else { await model.play(item.id) }
                }
            },
            onSave: { Task { await model.saveToPhone(item.id) } },
            onRemove: { Task { await model.removeDownload(item.id) } })
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history-\(item.episode.guid)")
        .contextMenu { EpisodeMenu(episode: item.episode) }
    }
}
