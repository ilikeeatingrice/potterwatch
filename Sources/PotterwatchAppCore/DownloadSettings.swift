import Foundation
import GRDB

/// The download setting (design 7.6 and 7.7). "Episodes kept per show" went with automatic
/// downloads on 2026-12-04.
public struct DownloadSettings: Equatable, Sendable {
    /// False: downloads wait for Wi-Fi.
    public var allowCellular: Bool

    public init(allowCellular: Bool = false) {
        self.allowCellular = allowCellular
    }
}

extension Library {
    public func downloadSettings() throws -> DownloadSettings {
        try database.writer.read { db in try Self.downloadSettings(db) }
    }

    public func setAllowCellularDownloads(_ allow: Bool) throws {
        try set(.allowCellularDownloads, to: allow ? "true" : "false")
    }

    /// When a background refresh last ran. Settings shows it, so the owner can tell iOS ran one.
    public func lastBackgroundCheckAt() throws -> Date? {
        try setting(.lastBackgroundCheckAt).flatMap { ISO8601DateFormatter().date(from: $0) }
    }

    public func recordBackgroundCheck(at date: Date) throws {
        try set(.lastBackgroundCheckAt, to: ISO8601DateFormatter().string(from: date))
    }

    static func downloadSettings(_ db: Database) throws -> DownloadSettings {
        DownloadSettings(allowCellular: try setting(db, .allowCellularDownloads) == "true")
    }
}
