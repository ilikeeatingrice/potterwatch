import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

/// "Mark as played" and "Mark as unplayed" go through the player, so the player never writes
/// its old idea of an episode back over the mark (phone check 28, plan 04 deviations).
@MainActor
@Suite struct PlaybackMarkTests {
    let world: World
    let engine = FakeAudioEngine()
    let controller: PlaybackController

    init() throws {
        world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-4", published: "2026-12-03T10:00:00Z", duration: 3000, isNew: true)
        try world.insertEpisode(showA, "ep-3", published: "2026-11-26T10:00:00Z", duration: 3260,
                                position: 1872, lastPlayed: "2026-12-03T09:00:00Z")
        try world.insertEpisode(showA, "ep-2", published: "2026-11-19T10:00:00Z", duration: 2820)
        controller = PlaybackController(
            library: world.library, engine: engine, stateWriter: world.stateWriter,
            now: world.clock.closure)
    }

    private let ep4 = EpisodeKey(showId: showA, guid: "ep-4")
    private let ep3 = EpisodeKey(showId: showA, guid: "ep-3")
    private let ep2 = EpisodeKey(showId: showA, guid: "ep-2")

    @Test func markingTheLoadedEpisodePlayedLoadsTheNextOnePaused() async throws {
        await controller.play(ep3)
        engine.seek(to: 1900)
        await controller.pause()
        await controller.markPlayed(ep3)
        #expect(try world.episode(showA, "ep-3")?.finishedAt == world.clock.now)
        #expect(controller.current?.id == ep4)
        #expect(!controller.isPlaying)
        #expect(!engine.isPlaying)
        #expect(engine.loads.last?.url.absoluteString == "https://example.com/audio/ep-4.mp3")
        #expect(engine.loads.last?.startAt == 0)
        let state = try #require(world.cloud.store.state(id: showA))
        #expect(state.episodes.first { $0.guid == "ep-3" }?.finishedAt == world.clock.now)
    }

    @Test func markingThePlayingEpisodePlayedStopsTheSound() async throws {
        await controller.play(ep3)
        await controller.markPlayed(ep3)
        #expect(!engine.isPlaying)
        #expect(!controller.isPlaying)
        #expect(controller.current?.id == ep4)
    }

    @Test func aLaterSaveDoesNotUndoTheMarkOrStartTheNextEpisode() async throws {
        await controller.play(ep3)
        engine.seek(to: 1900)
        await controller.pause()
        await controller.markPlayed(ep3)
        world.clock.advance(60)
        await controller.saveForBackground()
        await controller.pause()
        let marked = try #require(try world.episode(showA, "ep-3"))
        #expect(marked.finishedAt != nil)
        #expect(marked.positionSec == 1900)
        let next = try #require(try world.episode(showA, "ep-4"))
        #expect(next.lastPlayedAt == nil)
        #expect(next.positionSec == 0)
        let state = try #require(world.cloud.store.state(id: showA))
        #expect(state.episodes.first { $0.guid == "ep-3" }?.finishedAt != nil)
        #expect(state.episodes.first { $0.guid == "ep-4" } == nil)
    }

    @Test func markingTheLastEpisodePlayedEmptiesThePlayer() async throws {
        await controller.play(ep4)
        #expect(controller.next == nil)
        await controller.markPlayed(ep4)
        #expect(controller.current == nil)
        #expect(!engine.isPlaying)
        #expect(try world.episode(showA, "ep-4")?.finishedAt == world.clock.now)
    }

    @Test func markingAnotherEpisodeLeavesThePlayerAloneButUpdatesPlaysNext() async throws {
        try world.library.setFilters(showId: showA, unplayedOnly: true, hidePreviews: true)
        await controller.play(ep3)
        #expect(controller.next?.id == ep4)
        await controller.markPlayed(ep4)
        #expect(controller.current?.id == ep3)
        #expect(engine.isPlaying)
        #expect(controller.next == nil)
        await controller.markUnplayed(ep4)
        #expect(controller.next?.id == ep4)
    }

    @Test func markingTheLoadedEpisodeUnplayedGoesBackToTheStart() async throws {
        await controller.play(ep3)
        engine.seek(to: 1900)
        await controller.pause()
        await controller.markUnplayed(ep3)
        #expect(engine.currentTime == 0)
        #expect(controller.position == 0)
        #expect(controller.current?.id == ep3)
        await controller.saveForBackground()
        let episode = try #require(try world.episode(showA, "ep-3"))
        #expect(episode.positionSec == 0)
        #expect(episode.lastPlayedAt == nil)
        #expect(episode.finishedAt == nil)
        let state = try #require(world.cloud.store.state(id: showA))
        #expect(state.episodes.first { $0.guid == "ep-3" } == nil)
    }

    @Test func aPlayedEpisodeMarkedUnplayedPlaysFromTheStart() async throws {
        await controller.play(ep3)
        await controller.markPlayed(ep3)
        await controller.markUnplayed(ep3)
        await controller.play(ep3)
        #expect(engine.loads.last?.url.absoluteString == "https://example.com/audio/ep-3.mp3")
        #expect(engine.loads.last?.startAt == 0)
        #expect(controller.current?.id == ep3)
        #expect(engine.isPlaying)
    }
}
