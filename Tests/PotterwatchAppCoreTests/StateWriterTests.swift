import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct StateWriterTests {
    @Test func stateListsOnlyStartedOrFinishedEpisodes() throws {
        let world = try World()
        try world.insertShow(showA) { $0.sort = .oldestFirst }
        try world.insertEpisode(showA, "ep-3", published: "2026-11-26T10:00:00Z",
                                position: 1872.6, lastPlayed: "2026-12-03T09:00:00Z")
        try world.insertEpisode(showA, "ep-2", published: "2026-11-19T10:00:00Z",
                                finished: "2026-11-20T10:00:00Z")
        try world.insertEpisode(showA, "ep-4", published: "2026-12-03T10:00:00Z")
        let state = try #require(try world.stateWriter.state(showId: showA))
        #expect(state.sort == .oldestFirst)
        #expect(state.episodes.map(\.guid) == ["ep-3", "ep-2"])
        #expect(state.episodes[0].positionSec == 1872)
    }

    @Test func flushWritesDirtyShowsAndClearsTheMark() async throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        try world.library.savePosition(.init(showId: showA, guid: "ep-1"), seconds: 42, now: world.clock.now)
        #expect(await world.stateWriter.flush(.pause) == [showA])
        #expect(world.cloud.store.state(id: showA)?.episodes.first?.positionSec == 42)
        let show = try #require(try world.show(showA))
        #expect(!show.stateDirty)
        #expect(show.lastStateWriteAt == world.clock.now)
        #expect(await world.stateWriter.flush(.pause) == [])
    }

    @Test func whilePlayingAShowIsWrittenAtMostOnceAMinute() async throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        let key = EpisodeKey(showId: showA, guid: "ep-1")
        try world.library.savePosition(key, seconds: 5, now: world.clock.now)
        #expect(await world.stateWriter.flush(.playing) == [showA])
        world.clock.advance(30)
        try world.library.savePosition(key, seconds: 35, now: world.clock.now)
        #expect(await world.stateWriter.flush(.playing) == [])
        #expect(await world.stateWriter.flush(.pause) == [showA])
        world.clock.advance(61)
        try world.library.savePosition(key, seconds: 96, now: world.clock.now)
        #expect(await world.stateWriter.flush(.playing) == [showA])
    }

    @Test func nothingIsWrittenWhenTheFolderIsNotAvailable() async throws {
        let world = try World()
        try world.insertShow(showA) { $0.stateDirty = true }
        var cloud = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        cloud.currentStatus = .signedOut
        let writer = StateWriter(database: world.database, cloud: cloud, now: world.clock.closure)
        #expect(await writer.flush(.background) == [])
        #expect(try world.show(showA)?.stateDirty == true)
    }

    @Test func restoreFillsAnEmptyShowAndKeepsEpisodesTheFeedNoLongerHas() throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-3", published: "2026-11-26T10:00:00Z", isNew: true)
        try world.stateWriter.restore(from: [ShowState(
            showId: showA, sort: .oldestFirst,
            episodes: [
                EpisodeState(guid: "ep-3", title: "Three", positionSec: 600,
                             lastPlayedAt: date("2026-12-02T10:00:00Z")),
                EpisodeState(guid: "ep-gone", title: "Gone", positionSec: 0,
                             finishedAt: date("2026-11-01T10:00:00Z")),
            ])])
        let three = try #require(try world.episode(showA, "ep-3"))
        #expect(three.positionSec == 600)
        #expect(!three.isNew)
        let gone = try #require(try world.episode(showA, "ep-gone"))
        #expect(gone.audioUrl == "")
        #expect(gone.finishedAt == date("2026-11-01T10:00:00Z"))
        #expect(try world.show(showA)?.sort == .oldestFirst)
    }

    @Test func restoreLeavesAShowWithProgressAlone() throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-3", published: "2026-11-26T10:00:00Z",
                                position: 100, lastPlayed: "2026-12-03T10:00:00Z")
        try world.stateWriter.restore(from: [ShowState(
            showId: showA, sort: .oldestFirst,
            episodes: [EpisodeState(guid: "ep-3", title: "Three", positionSec: 600)])])
        #expect(try world.episode(showA, "ep-3")?.positionSec == 100)
        #expect(try world.show(showA)?.sort == .newestFirst)
    }
}
