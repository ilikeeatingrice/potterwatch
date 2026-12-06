import Foundation

/// What an episode row's download button shows (design 7.6, changed 2026-12-04: downloads on
/// demand). Home, One show and the player all read it from here.
public enum DownloadStatus: Equatable, Sendable {
    /// Nothing on the phone. Tap saves.
    case notSaved
    /// On its way. Tap stops.
    case saving
    /// On its way, but Wi-Fi is off and the mobile-data setting is off. Tap stops.
    case waitingForWiFi
    /// The owner saved it and the phone has no room for the file. Tap tries again.
    case noSpace
    /// The file is on the phone. Tap asks "Remove download".
    case saved
}

extension EpisodeRecord {
    /// The button's state. Nil when there is no file and none can be fetched: the episode is
    /// finished (the phone never fetches a finished episode) or its address is not a web
    /// address the feed still lists.
    ///
    /// `onWiFi` is true when the phone has a Wi-Fi (or wired) connection.
    public func downloadStatus(onWiFi: Bool, allowCellular: Bool) -> DownloadStatus? {
        switch downloadState {
        case .downloaded:
            return .saved
        case .queued, .downloading:
            return onWiFi || allowCellular ? .saving : .waitingForWiFi
        default:
            guard !isFinished, DownloadPlanner.isFetchable(self) else { return nil }
            return downloadState == .noSpace ? .noSpace : .notSaved
        }
    }
}

extension Formats {
    /// The short text on a row beside the button. Only the two states the button cannot say by
    /// itself have one.
    public static func downloadNote(_ status: DownloadStatus) -> String? {
        switch status {
        case .waitingForWiFi: return "Waiting for Wi-Fi"
        case .noSpace: return noSpaceNote
        case .notSaved, .saving, .saved: return nil
        }
    }
}
