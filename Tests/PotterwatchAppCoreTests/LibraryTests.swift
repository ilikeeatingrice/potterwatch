import Foundation
import Testing
@testable import PotterwatchAppCore

extension World {
    var library: Library { Library(database: database) }
}

@Suite struct LibraryTests {
    let now = date("2026-12-03T12:00:00Z")

    /// Show A: four episodes, one of them a trailer, one finished.
    private func worldWithEpisodes() throws -> World {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-4", published: "2026-12-03T10:00:00Z", isNew: true)
        try world.insertEpisode(showA, "trailer", published: "2026-12-02T10:00:00Z", duration: 90,
                                type: "trailer", isNew: true)
        try world.insertEpisode(showA, "ep-3", published: "2026-11-26T10:00:00Z",
                                position: 1872, lastPlayed: "2026-12-03T09:00:00Z")
        try world.insertEpisode(showA, "ep-2", published: "2026-11-19T10:00:00Z",
                                finished: "2026-11-20T10:00:00Z")
        return world
    }

    @Test func showsAreNewestAddedFirstAndSkipRemovedOnes() throws {
        let world = try World()
        try world.insertShow(showA, title: "Old", addedAt: "2026-11-01T00:00:00Z")
        try world.insertShow(showB, title: "Recent", addedAt: "2026-12-01T00:00:00Z")
        try world.insertShow("cccccccccccc", title: "Gone") { $0.removedAt = date("2026-12-02T00:00:00Z") }
        #expect(try world.library.shows(now: now).map(\.show.title) == ["Recent", "Old"])
    }

    @Test func showSummaryCountsNewAndKnowsTheLastEpisodeDate() throws {
        let world = try worldWithEpisodes()
        let summary = try #require(try world.library.shows(now: now).first)
        #expect(summary.newCount == 1)
        #expect(summary.episodeCount == 4)
        #expect(summary.lastEpisodeAt == date("2026-12-03T10:00:00Z"))
    }

    @Test func episodesFollowTheSortAndHidePreviewsByDefault() throws {
        let world = try worldWithEpisodes()
        #expect(try world.library.episodes(showId: showA).map(\.guid) == ["ep-4", "ep-3", "ep-2"])
        try world.library.setSort(showId: showA, .oldestFirst)
        #expect(try world.library.episodes(showId: showA).map(\.guid) == ["ep-2", "ep-3", "ep-4"])
    }

    @Test func unplayedOnlyHidesFinishedEpisodes() throws {
        let world = try worldWithEpisodes()
        try world.library.setFilters(showId: showA, unplayedOnly: true, hidePreviews: false)
        #expect(try world.library.episodes(showId: showA).map(\.guid) == ["ep-4", "trailer", "ep-3"])
    }

    @Test func hiddenCountsCountWhatEachFilterHides() throws {
        let world = try worldWithEpisodes()
        #expect(try world.library.hiddenCounts(showId: showA) == HiddenCounts(played: 0, previews: 1))
        try world.library.setFilters(showId: showA, unplayedOnly: true, hidePreviews: true)
        #expect(try world.library.hiddenCounts(showId: showA) == HiddenCounts(played: 1, previews: 1))
    }

    @Test func continueListeningNeedsThirtySecondsAndNoFinish() throws {
        let world = try worldWithEpisodes()
        try world.insertEpisode(showA, "ep-1", published: "2026-11-12T10:00:00Z",
                                position: 12, lastPlayed: "2026-12-03T11:00:00Z")
        #expect(try world.library.continueListening(now: now).map(\.episode.guid) == ["ep-3"])
    }

    @Test func continueListeningIsMostRecentFirstAndAtMostTwenty() throws {
        let world = try World()
        try world.insertShow(showA)
        for index in 0..<25 {
            let minute = String(format: "%02d", index)
            try world.insertEpisode(showA, "ep-\(index)", published: "2026-11-01T10:00:00Z",
                                    position: 100, lastPlayed: "2026-12-03T10:\(minute):00Z")
        }
        let list = try world.library.continueListening(now: now)
        #expect(list.count == 20)
        #expect(list.first?.episode.guid == "ep-24")
        #expect(list.first?.showTitle == "Model Talk")
    }

    @Test func newLeavesOutPreviewsStartedAndOldEpisodes() throws {
        let world = try worldWithEpisodes()
        try world.insertEpisode(showA, "ep-old", published: "2026-10-01T10:00:00Z", isNew: true)
        #expect(try world.library.newEpisodes(now: now).map(\.episode.guid) == ["ep-4"])
        try world.library.setFilters(showId: showA, unplayedOnly: false, hidePreviews: false)
        #expect(try world.library.newEpisodes(now: now).map(\.episode.guid) == ["ep-4", "trailer"])
    }

    @Test func startingAnEpisodeTakesItOutOfNew() throws {
        let world = try worldWithEpisodes()
        try world.library.savePosition(.init(showId: showA, guid: "ep-4"), seconds: 3, now: now)
        #expect(try world.library.newEpisodes(now: now).isEmpty)
        let episode = try #require(try world.episode(showA, "ep-4"))
        #expect(!episode.isNew)
        #expect(episode.lastPlayedAt == now)
        #expect(try world.show(showA)?.stateDirty == true)
    }

    @Test func newIsAtMostFifty() throws {
        let world = try World()
        try world.insertShow(showA)
        for index in 0..<60 {
            try world.insertEpisode(showA, "ep-\(index)", published: "2026-12-02T10:00:00Z", isNew: true)
        }
        #expect(try world.library.newEpisodes(now: now).count == 50)
    }

    @Test func playsNextFollowsTheCoreRuleAndSkipsHiddenEpisodes() throws {
        let world = try worldWithEpisodes()
        #expect(try world.library.playsNext(after: .init(showId: showA, guid: "ep-3"))?.episode.guid == "ep-4")
        #expect(try world.library.playsNext(after: .init(showId: showA, guid: "ep-4")) == nil)
        try world.library.setSort(showId: showA, .oldestFirst)
        #expect(try world.library.playsNext(after: .init(showId: showA, guid: "ep-3"))?.episode.guid == "ep-4")
        #expect(try world.library.playsNext(after: .init(showId: showA, guid: "ep-4")) == nil)
    }

    @Test func playsNextNeverCrossesToAnotherShow() throws {
        let world = try worldWithEpisodes()
        try world.insertShow(showB)
        try world.insertEpisode(showB, "b-1", published: "2026-12-04T10:00:00Z")
        #expect(try world.library.playsNext(after: .init(showId: showA, guid: "ep-4")) == nil)
    }

    @Test func markPlayedAndUnplayed() throws {
        let world = try worldWithEpisodes()
        let key = EpisodeKey(showId: showA, guid: "ep-3")
        try world.library.markPlayed(key, now: now)
        #expect(try world.episode(showA, "ep-3")?.finishedAt == now)
        #expect(try world.library.continueListening(now: now).isEmpty)
        try world.library.markUnplayed(key)
        let episode = try #require(try world.episode(showA, "ep-3"))
        #expect(episode.finishedAt == nil)
        #expect(episode.positionSec == 0)
    }

    @Test func lastPlayedIsTheMostRecentUnfinishedEpisode() throws {
        let world = try worldWithEpisodes()
        #expect(try world.library.lastPlayed()?.episode.guid == "ep-3")
    }

    @Test func speedIsOneUntilChanged() throws {
        let world = try World()
        #expect(try world.library.speed() == 1.0)
        try world.library.setSpeed(1.8)
        #expect(try world.library.speed() == 1.8)
    }

    @Test func continueListeningForgetsAnEpisodeNotPlayedForSixtyDays() throws {
        let world = try World()
        try world.insertShow(showA)
        for days in [59, 60, 61] {
            let key = EpisodeKey(showId: showA, guid: "day-\(days)")
            try world.insertEpisode(showA, key.guid, published: "2026-09-01T00:00:00Z")
            try world.library.savePosition(key, seconds: 1000,
                                          now: now.addingTimeInterval(-Double(days) * 86400))
        }
        try world.insertEpisode(showA, "no-date", published: "2026-09-01T00:00:00Z", position: 1000)
        #expect(try world.library.continueListening(now: now).map(\.id.guid) == ["day-59"])
        let episodes = try world.library.episodes(showId: showA)
        for days in [60, 61] {
            #expect(episodes.first { $0.guid == "day-\(days)" }?.positionSec == 1000)
        }
        #expect(try world.library.history(limit: 100).entries.map(\.id.guid) == ["day-59", "day-60", "day-61"])
    }

    @Test func aNewPlayBringsAForgottenEpisodeBack() throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "old", published: "2026-09-01T00:00:00Z")
        let key = EpisodeKey(showId: showA, guid: "old")
        try world.library.savePosition(key, seconds: 1000, now: now.addingTimeInterval(-61 * 86400))
        #expect(try world.library.continueListening(now: now).isEmpty)
        #expect(try world.library.lastPlayed()?.id == key)
        try world.insertEpisode(showA, "recent", published: "2026-09-01T00:00:00Z",
                                position: 1000, lastPlayed: "2026-12-02T00:00:00Z")
        #expect(try world.library.continueListening(now: now).map(\.id.guid) == ["recent"])
        #expect(try world.library.lastPlayed()?.id.guid == "recent")
        try world.library.savePosition(key, seconds: 1010, now: now)
        #expect(try world.library.continueListening(now: now).map(\.id.guid) == ["old", "recent"])
    }

    @Test func theContinueNumbersAreNamed() {
        #expect(Library.continueMaxIdle == 60 * 24 * 60 * 60)
        #expect(Library.continueLimit == 20)
    }
}
