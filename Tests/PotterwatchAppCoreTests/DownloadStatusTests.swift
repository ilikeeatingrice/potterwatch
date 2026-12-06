import Foundation
import Testing
@testable import PotterwatchAppCore

/// What an episode row's download button shows (design 7.6, changed 2026-12-04).
@Suite struct DownloadStatusTests {
    private func episode(
        _ state: DownloadState, finished: Bool = false, gone: Bool = false,
        audioUrl: String = "https://example.com/audio/ep-1.mp3"
    ) -> EpisodeRecord {
        var record = EpisodeRecord(
            showId: showA, guid: "ep-1", title: "ep-1", audioUrl: audioUrl,
            firstSeenAt: date("2026-11-01T00:00:00Z"),
            finishedAt: finished ? date("2026-12-04T10:00:00Z") : nil)
        record.downloadState = state
        record.goneFromFeed = gone
        return record
    }

    private func status(
        _ record: EpisodeRecord, onWiFi: Bool = true, allowCellular: Bool = false
    ) -> DownloadStatus? {
        record.downloadStatus(onWiFi: onWiFi, allowCellular: allowCellular)
    }

    @Test func aFileOnThePhoneIsSaved() {
        #expect(status(episode(.downloaded)) == .saved)
        // A finished episode keeps its file for 24 hours, and it still says so.
        #expect(status(episode(.downloaded, finished: true)) == .saved)
        #expect(status(episode(.downloaded, gone: true)) == .saved)
    }

    @Test func aDownloadOnItsWayIsSaving() {
        #expect(status(episode(.queued)) == .saving)
        #expect(status(episode(.downloading)) == .saving)
    }

    @Test func withoutWiFiAndWithoutMobileDataItWaitsForWiFi() {
        #expect(status(episode(.queued), onWiFi: false) == .waitingForWiFi)
        #expect(status(episode(.downloading), onWiFi: false) == .waitingForWiFi)
        #expect(status(episode(.queued), onWiFi: false, allowCellular: true) == .saving)
    }

    @Test func nothingOnThePhoneIsNotSaved() {
        #expect(status(episode(.none)) == .notSaved)
        #expect(status(episode(.failed)) == .notSaved)
    }

    @Test func noRoomSaysSo() {
        #expect(status(episode(.noSpace)) == .noSpace)
    }

    @Test func anEpisodeThatCannotBeSavedHasNoButton() {
        #expect(status(episode(.none, finished: true)) == nil)
        #expect(status(episode(.noSpace, finished: true)) == nil)
        #expect(status(episode(.none, gone: true)) == nil)
        #expect(status(episode(.none, audioUrl: "")) == nil)
    }

    @Test func onlyWaitingAndNoRoomPutTextOnTheRow() {
        #expect(Formats.downloadNote(.waitingForWiFi) == "Waiting for Wi-Fi")
        #expect(Formats.downloadNote(.noSpace) == "Not saved: not enough free space")
        #expect(Formats.downloadNote(.notSaved) == nil)
        #expect(Formats.downloadNote(.saving) == nil)
        #expect(Formats.downloadNote(.saved) == nil)
    }
}
