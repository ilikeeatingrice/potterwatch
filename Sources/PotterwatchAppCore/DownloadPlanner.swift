import Foundation
import PotterwatchCore

/// Which audio files of one show to fetch and which to delete, in the order the episodes came in.
public struct DownloadPlan: Equatable, Sendable {
    public var fetch: [EpisodeKey]
    /// Files to delete, and downloads still running to cancel.
    public var delete: [EpisodeKey]

    public init(fetch: [EpisodeKey] = [], delete: [EpisodeKey] = []) {
        self.fetch = fetch
        self.delete = delete
    }
}

/// The download rules of design 5.3, 7.6 (downloads on demand, 2026-12-04) and 11, as one pure
/// function per show.
///
/// - Nothing downloads by itself. Only an unfinished episode the owner saved by hand is fetched,
///   when nothing is on the phone for it (`none`), when it found no room (`noSpace`), or when it
///   failed and may be tried again (at most 3 failures a day).
/// - A finished episode's file is deleted 24 hours after it finished, saved by hand or not.
/// - A show whose card went missing keeps its files for 24 hours; a removal confirmed on the
///   phone deletes them at once.
/// - Nothing else is deleted: the file of an unfinished episode of a live show stays, whatever
///   `savedByHand` says (build 6 downloaded episodes by itself; they stay as saved episodes).
public enum DownloadPlanner {
    public static let finishedKeep: TimeInterval = 24 * 60 * 60
    public static let removedKeep: TimeInterval = 24 * 60 * 60
    public static let failuresPerDay = 3

    public static func plan(
        show: ShowRecord, episodes: [EpisodeRecord], now: Date, calendar: Calendar
    ) -> DownloadPlan {
        if let removedAt = show.removedAt {
            let missingSince = show.cardMissingSince ?? removedAt
            guard show.removalConfirmedOnPhone
                    || now.timeIntervalSince(missingSince) >= removedKeep
            else { return DownloadPlan() }
            return DownloadPlan(delete: episodes.filter(\.hasDownload).map(\.key))
        }

        var plan = DownloadPlan()
        for episode in episodes {
            if let finishedAt = episode.finishedAt {
                if episode.hasDownload && now.timeIntervalSince(finishedAt) >= finishedKeep {
                    plan.delete.append(episode.key)
                }
                continue
            }
            guard episode.savedByHand else { continue }
            let due = episode.downloadState == .none || episode.downloadState == .noSpace
                || (episode.downloadState == .failed && mayRetry(episode, now: now, calendar: calendar))
            if due && isFetchable(episode) { plan.fetch.append(episode.key) }
        }
        return plan
    }

    /// True unless the episode already failed 3 times on the day of its last try.
    public static func mayRetry(_ episode: EpisodeRecord, now: Date, calendar: Calendar) -> Bool {
        guard let last = episode.lastDownloadAttemptAt, calendar.isDate(last, inSameDayAs: now)
        else { return true }
        return episode.downloadFailuresToday < failuresPerDay
    }

    /// A web address of an episode the feed still lists.
    static func isFetchable(_ episode: EpisodeRecord) -> Bool {
        !episode.goneFromFeed
            && (episode.audioUrl.hasPrefix("https://") || episode.audioUrl.hasPrefix("http://"))
    }
}

// MARK: Room on the phone (design 7.6)

/// Which of the due saves by hand one check starts, and which find no room.
public struct SaveRoom: Equatable, Sendable {
    public var start: [EpisodeKey]
    /// Saves that would leave less than `DownloadPlanner.freeSpaceFloor` free. Not a failure.
    public var noSpace: [EpisodeKey]

    public init(start: [EpisodeKey] = [], noSpace: [EpisodeKey] = []) {
        self.start = start
        self.noSpace = noSpace
    }
}

extension DownloadPlanner {
    /// A save keeps this much space free on the phone (decimal units, as iOS counts).
    public static let freeSpaceFloor: Int64 = 5_000_000_000
    /// The size counted for a file whose feed gives no size.
    public static let unknownFileSize: Int64 = 300_000_000

    /// The bytes a file is counted as: its size from the feed, else `unknownFileSize`.
    public static func countedSize(_ bytes: Int?) -> Int64 {
        guard let bytes, bytes > 0 else { return unknownFileSize }
        return Int64(bytes)
    }

    /// "If the phone has no room for the file (less than 5 GB would stay free), the row says so."
    ///
    /// A save starts only if the free bytes, less the counted size of every download already
    /// running (`running`, sizes from the feed), less the saves started earlier in the same
    /// check, less its own counted size, stay at or above `freeSpaceFloor`. Otherwise it goes to
    /// `noSpace`. With `freeBytes` nil (the system did not answer) every save starts. There is no
    /// cap on how many start.
    public static func room(
        for saves: [(key: EpisodeKey, bytes: Int?)], running: [Int?], freeBytes: Int64?
    ) -> SaveRoom {
        guard let freeBytes else { return SaveRoom(start: saves.map(\.key)) }
        var available = running.reduce(freeBytes) { $0 - countedSize($1) }
        var room = SaveRoom()
        for save in saves {
            let size = countedSize(save.bytes)
            if available - size >= freeSpaceFloor {
                room.start.append(save.key)
                available -= size
            } else {
                room.noSpace.append(save.key)
            }
        }
        return room
    }
}

extension EpisodeRecord {
    /// A file on the phone, or a download on its way.
    public var hasDownload: Bool {
        downloadState == .downloaded || downloadState == .queued || downloadState == .downloading
    }

    /// Queued or downloading: the "Saving" mark.
    public var isSaving: Bool {
        downloadState == .queued || downloadState == .downloading
    }
}
