import Foundation

public enum PreviewRule {
    public static let shortLimitSec = 300

    /// A trailer, or an episode with a known length under five minutes.
    public static func isShortPreview(episodeType: String?, durationSec: Int?) -> Bool {
        if episodeType?.lowercased() == "trailer" { return true }
        if let durationSec, durationSec > 0, durationSec < shortLimitSec { return true }
        return false
    }
}

public struct PlayNextCandidate: Equatable, Sendable {
    public var guid: String
    public var publishedAt: Date?
    public var isShortPreview: Bool
    public var isFinished: Bool

    public init(guid: String, publishedAt: Date?, isShortPreview: Bool, isFinished: Bool) {
        self.guid = guid
        self.publishedAt = publishedAt
        self.isShortPreview = isShortPreview
        self.isFinished = isFinished
    }
}

public enum PlayNext {
    /// `episodes` is every episode of one show in feed order.
    /// Newest first: by date, newest on top; equal dates keep feed order; undated count as oldest.
    /// Oldest first is the exact mirror image.
    public static func ordered(
        _ episodes: [PlayNextCandidate], by sort: SortOrder
    ) -> [PlayNextCandidate] {
        let newestFirst = episodes.enumerated().sorted { left, right in
            let leftDate = left.element.publishedAt ?? .distantPast
            let rightDate = right.element.publishedAt ?? .distantPast
            if leftDate != rightDate { return leftDate > rightDate }
            return left.offset < right.offset
        }.map(\.element)
        return sort == .newestFirst ? newestFirst : Array(newestFirst.reversed())
    }

    /// The next newer episode in oldest-first order, skipping hidden previews and finished
    /// episodes when their filters are on. List sort does not affect playback. Nil means stop.
    public static func next(
        after currentGuid: String,
        in episodes: [PlayNextCandidate],
        unplayedOnly: Bool,
        hidePreviews: Bool
    ) -> String? {
        let list = ordered(episodes, by: .oldestFirst)
        guard let index = list.firstIndex(where: { $0.guid == currentGuid }) else { return nil }
        for candidate in list[(index + 1)...] {
            if hidePreviews && candidate.isShortPreview { continue }
            if unplayedOnly && candidate.isFinished { continue }
            return candidate.guid
        }
        return nil
    }
}
