import Foundation

/// One row of History: the episode and the last time the owner listened to it.
public struct HistoryEntry: Identifiable, Equatable, Sendable {
    public var item: EpisodeItem
    public var listenedAt: Date

    public init(item: EpisodeItem, listenedAt: Date) {
        self.item = item
        self.listenedAt = listenedAt
    }

    public var id: EpisodeKey { item.id }
}

public struct HistoryPage: Equatable, Sendable {
    public var entries: [HistoryEntry]
    public var hasMore: Bool

    public init(entries: [HistoryEntry], hasMore: Bool) {
        self.entries = entries
        self.hasMore = hasMore
    }
}

/// The entries of one calendar day, for one day heading.
public struct HistoryDay: Identifiable, Equatable, Sendable {
    /// The start of the day in the calendar that grouped it.
    public var day: Date
    public var entries: [HistoryEntry]

    public init(day: Date, entries: [HistoryEntry]) {
        self.day = day
        self.entries = entries
    }

    public var id: Date { day }
}

public enum History {
    /// Groups entries (already newest first) by calendar day in `calendar`'s time zone.
    /// Days come out newest first; entries keep their order.
    public static func days(_ entries: [HistoryEntry], calendar: Calendar) -> [HistoryDay] {
        let grouped = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.listenedAt) }
        return grouped.keys.sorted(by: >).map { HistoryDay(day: $0, entries: grouped[$0] ?? []) }
    }
}

extension Formats {
    /// `Played` for a finished episode, minutes left otherwise, or nil without a length.
    public static func listened(_ episode: EpisodeRecord) -> String? {
        if episode.isFinished { return "Played" }
        guard let duration = episode.durationSec, duration > 0 else { return nil }
        return minutesLeft(position: episode.positionSec, duration: Double(duration))
    }
}
