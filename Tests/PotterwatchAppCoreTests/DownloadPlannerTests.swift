import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadPlannerTests {
    let now = date("2026-12-04T12:00:00Z")

    private func show(_ edit: (inout ShowRecord) -> Void = { _ in }) -> ShowRecord {
        var show = ShowRecord(card: card(showA))
        edit(&show)
        return show
    }

    /// One episode of show A, published `day` days before 4 Dec 2026.
    private func episode(
        _ guid: String, day: Int, position: Double = 0, finished: Date? = nil,
        state: DownloadState = .none, saved: Bool = false, type: String? = nil,
        duration: Int = 3000, failures: Int = 0, lastAttempt: Date? = nil,
        gone: Bool = false, audioUrl: String? = nil, played: Date? = nil
    ) -> EpisodeRecord {
        var record = EpisodeRecord(
            showId: showA, guid: guid, title: guid,
            publishedAt: now.addingTimeInterval(-Double(day) * 86_400),
            audioUrl: audioUrl ?? "https://example.com/audio/\(guid).mp3", durationSec: duration,
            episodeType: type, firstSeenAt: date("2026-11-01T00:00:00Z"),
            positionSec: position, finishedAt: finished)
        record.downloadState = state
        record.downloadFile = state == .downloaded ? "\(showA)/\(guid).mp3" : nil
        record.savedByHand = saved
        record.downloadFailuresToday = failures
        record.lastDownloadAttemptAt = lastAttempt
        record.goneFromFeed = gone
        record.lastPlayedAt = played
        return record
    }

    private func hours(_ count: Double) -> Date { now.addingTimeInterval(-count * 3600) }

    private var oldestFirst: ShowRecord { show { $0.sort = .oldestFirst } }

    /// Seven episodes, ep-6 the oldest. The owner finished ep-5 three days ago, is in the middle
    /// of ep-4 (played an hour ago: the anchor), and finished ep-2 two days ago.
    private func listenedShow(downloaded: Set<String> = []) -> [EpisodeRecord] {
        func state(_ guid: String) -> DownloadState { downloaded.contains(guid) ? .downloaded : .none }
        return [
            episode("ep-6", day: 6, state: state("ep-6")),
            episode("ep-5", day: 5, finished: hours(72), played: hours(72)),
            episode("ep-4", day: 4, position: 600, state: state("ep-4"), played: hours(1)),
            episode("ep-3", day: 3, state: state("ep-3")),
            episode("ep-2", day: 2, finished: hours(48), played: hours(48)),
            episode("ep-1", day: 1, state: state("ep-1")),
            episode("ep-0", day: 0, state: state("ep-0")),
        ]
    }

    private func plan(
        _ episodes: [EpisodeRecord], show: ShowRecord? = nil
    ) -> (fetch: [String], delete: [String]) {
        let result = DownloadPlanner.plan(
            show: show ?? self.show(), episodes: episodes, now: now, calendar: utc)
        return (result.fetch.map(\.guid), result.delete.map(\.guid))
    }

    @Test func nothingIsFetchedByItself() {
        // Not the newest unplayed, not what plays next after ep-4, not the started ep-4.
        let episodes = listenedShow()
        #expect(plan(episodes) == ([], []))
        #expect(plan(episodes, show: oldestFirst) == ([], []))
        let unplayed = (1...5).map { episode("ep-\($0)", day: $0) }
        #expect(plan(unplayed) == ([], []))
    }

    @Test func onlyAnEpisodeSavedByHandIsFetched() {
        let episodes = [
            episode("new", day: 1),
            episode("started", day: 20, position: 600),
            episode("saved", day: 40, saved: true),
            episode("saved-started", day: 50, position: 300, saved: true),
        ]
        #expect(plan(episodes).fetch == ["saved", "saved-started"])
    }

    @Test func aSaveThatFoundNoRoomIsDueAgain() {
        #expect(plan([episode("a", day: 1, state: .noSpace, saved: true)]).fetch == ["a"])
    }

    @Test func anUnfinishedFileIsNeverDeletedWhateverItsSaveMark() {
        // Build 6 downloaded episodes by itself (not saved by hand). Their files stay.
        let episodes = [
            episode("ep-1", day: 1),
            episode("ep-2", day: 2, state: .downloaded),
            episode("ep-3", day: 3, state: .downloaded, saved: true),
            episode("ep-4", day: 4, position: 600, state: .downloaded, played: hours(1)),
            episode("ep-5", day: 5, state: .queued, saved: true),
            episode("ep-6", day: 6, state: .downloading),
            episode("ep-7", day: 7, finished: hours(72), state: .none, played: hours(72)),
        ]
        #expect(plan(episodes).delete == [])
        #expect(plan(episodes, show: oldestFirst).delete == [])
        let filtered = show {
            $0.unplayedOnly = true
            $0.hidePreviews = true
        }
        #expect(plan(episodes, show: filtered).delete == [])
    }

    @Test func whatIsOnThePhoneOrOnItsWayIsNotFetchedAgain() {
        let episodes = [
            episode("done", day: 1, state: .downloaded, saved: true),
            episode("waiting", day: 2, state: .queued, saved: true),
            episode("coming", day: 3, state: .downloading, saved: true),
            episode("ep-4", day: 4, saved: true),
        ]
        #expect(plan(episodes) == (["ep-4"], []))
    }

    @Test func aSavedShortPreviewIsFetchedWhateverTheFilter() {
        let episodes = [
            episode("trailer", day: 1, saved: true, type: "trailer"),
            episode("teaser", day: 2, saved: true, duration: 120),
            episode("ep-3", day: 3),
        ]
        #expect(plan(episodes).fetch == ["trailer", "teaser"])
        let showing = show { $0.hidePreviews = false }
        #expect(plan(episodes, show: showing).fetch == ["trailer", "teaser"])
    }

    @Test func onlyWebAddressesStillInTheFeedAreFetched() {
        let episodes = [
            episode("gone", day: 1, saved: true, gone: true),
            episode("restored", day: 2, position: 100, saved: true, audioUrl: ""),
            episode("local", day: 3, saved: true, audioUrl: "file:///tmp/a.mp3"),
            episode("ep-4", day: 4, saved: true),
        ]
        #expect(plan(episodes).fetch == ["ep-4"])
    }

    @Test func aFinishedEpisodeIsDeleted24HoursAfterItFinished() {
        let recent = episode("recent", day: 3, finished: now.addingTimeInterval(-23 * 3600), state: .downloaded)
        let old = episode("old", day: 4, finished: now.addingTimeInterval(-24 * 3600), state: .downloaded)
        let savedOld = episode(
            "saved-old", day: 5, finished: now.addingTimeInterval(-30 * 3600), state: .downloaded,
            saved: true)
        #expect(plan([recent, old, savedOld]) == ([], ["old", "saved-old"]))
    }

    @Test func aFinishedEpisodeIsNeverFetched() {
        let finished = episode("finished", day: 1, finished: now.addingTimeInterval(-3600), saved: true)
        #expect(plan([finished]) == ([], []))
    }

    @Test func aFailedDownloadIsRetriedAtMostThreeTimesADay() {
        let today = now.addingTimeInterval(-3600)
        let yesterday = now.addingTimeInterval(-20 * 3600)
        func failed(_ failures: Int, _ last: Date) -> EpisodeRecord {
            episode("a", day: 1, state: .failed, saved: true, failures: failures, lastAttempt: last)
        }
        #expect(plan([failed(2, today)]).fetch == ["a"])
        #expect(plan([failed(3, today)]).fetch == [])
        #expect(plan([failed(3, yesterday)]).fetch == ["a"])
    }

    @Test func aShowWhoseCardWentMissingKeepsItsDownloadsFor24Hours() {
        let episodes = [
            episode("saved", day: 1, state: .downloaded),
            episode("coming", day: 2, state: .downloading),
            episode("plain", day: 3, saved: true),
        ]
        let missing23h = show {
            $0.removedAt = now.addingTimeInterval(-23 * 3600)
            $0.cardMissingSince = now.addingTimeInterval(-23 * 3600)
        }
        #expect(plan(episodes, show: missing23h) == ([], []))
        let missing24h = show {
            $0.removedAt = now.addingTimeInterval(-24 * 3600)
            $0.cardMissingSince = now.addingTimeInterval(-24 * 3600)
        }
        #expect(plan(episodes, show: missing24h) == ([], ["saved", "coming"]))
    }

    @Test func aRemovalConfirmedOnThePhoneDeletesAtOnce() {
        let removed = show {
            $0.removedAt = now
            $0.cardMissingSince = now
            $0.removalConfirmedOnPhone = true
        }
        #expect(plan([episode("saved", day: 1, state: .downloaded)], show: removed) == ([], ["saved"]))
    }
}
