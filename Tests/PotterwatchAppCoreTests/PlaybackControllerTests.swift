import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@MainActor
@Suite struct PlaybackControllerTests {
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

    @Test func playResumesAtTheSavedSecond() async throws {
        await controller.play(ep3)
        #expect(engine.loads.map(\.startAt) == [1872])
        #expect(engine.loads.first?.url.absoluteString == "https://example.com/audio/ep-3.mp3")
        #expect(engine.isPlaying)
        #expect(controller.isPlaying)
        #expect(controller.current?.id == ep3)
        #expect(controller.next?.id == ep4)
    }

    @Test func startingANewEpisodeTakesItOutOfNew() async throws {
        await controller.play(ep4)
        let episode = try #require(try world.episode(showA, "ep-4"))
        #expect(!episode.isNew)
        #expect(episode.lastPlayedAt == world.clock.now)
    }

    @Test func aDownloadedFileWinsOverTheStream() async throws {
        let file = URL(fileURLWithPath: "/tmp/ep-3.mp3")
        let local = PlaybackController(
            library: world.library, engine: engine, stateWriter: world.stateWriter,
            now: world.clock.closure, localFile: { $0.guid == "ep-3" ? file : nil })
        await local.play(ep3)
        #expect(engine.loads.first?.url == file)
    }

    @Test func positionIsSavedEveryFiveSeconds() async throws {
        await controller.play(ep3)
        world.clock.advance(4)
        await controller.handle(engine.tick(to: 1876))
        #expect(try world.episode(showA, "ep-3")?.positionSec == 1872)
        world.clock.advance(1)
        await controller.handle(engine.tick(to: 1877))
        #expect(try world.episode(showA, "ep-3")?.positionSec == 1877)
    }

    @Test func pauseSavesAndWritesTheStateFileAtOnce() async throws {
        await controller.play(ep3)
        engine.seek(to: 1900)
        await controller.pause()
        #expect(!engine.isPlaying)
        #expect(try world.episode(showA, "ep-3")?.positionSec == 1900)
        let state = try #require(world.cloud.store.state(id: showA))
        #expect(state.episodes.first { $0.guid == "ep-3" }?.positionSec == 1900)
    }

    @Test func theLastThirtySecondsCountAsFinished() async throws {
        await controller.play(ep3)
        engine.duration = 3260
        await controller.handle(engine.tick(to: 3229))
        #expect(try world.episode(showA, "ep-3")?.finishedAt == nil)
        await controller.handle(engine.tick(to: 3231))
        #expect(try world.episode(showA, "ep-3")?.finishedAt == world.clock.now)
    }

    @Test func theEndPlaysTheNextEpisodeOfTheSameShow() async throws {
        await controller.play(ep3)
        await controller.handle(.reachedEnd)
        #expect(try world.episode(showA, "ep-3")?.finishedAt != nil)
        #expect(controller.current?.id == ep4)
        #expect(engine.loads.last?.startAt == 0)
        #expect(controller.isPlaying)
    }

    @Test func afterTheLastEpisodePlaybackStops() async throws {
        await controller.play(ep4)
        await controller.handle(.reachedEnd)
        #expect(controller.current == nil)
        #expect(!controller.isPlaying)
        #expect(!engine.isPlaying)
    }

    @Test func aFinishedEpisodeStartsAgainFromTheBeginning() async throws {
        try world.library.markPlayed(ep3, now: world.clock.now)
        await controller.play(ep3)
        #expect(engine.loads.last?.startAt == 0)
        #expect(try world.episode(showA, "ep-3")?.finishedAt == nil)
    }

    @Test func skipsMoveFifteenBackAndThirtyForwardWithinTheEpisode() async throws {
        await controller.play(ep3)
        controller.skipBack()
        #expect(engine.currentTime == 1857)
        controller.skipForward()
        #expect(engine.currentTime == 1887)
        controller.seek(to: 99_999)
        #expect(engine.currentTime == 3260)
        controller.seek(to: -5)
        #expect(engine.currentTime == 0)
    }

    @Test func speedStepsAndIsRemembered() async throws {
        await controller.play(ep3)
        controller.cycleSpeed()
        #expect(controller.speed == 1.2)
        #expect(engine.rate == 1.2)
        for _ in 0..<4 { controller.cycleSpeed() }
        #expect(controller.speed == 0.8)
        let again = PlaybackController(
            library: world.library, engine: FakeAudioEngine(), stateWriter: world.stateWriter,
            now: world.clock.closure)
        #expect(again.speed == 0.8)
    }

    @Test func restoreLastLoadsTheLastEpisodePausedAtItsSecond() async throws {
        controller.restoreLast()
        #expect(controller.current?.id == ep3)
        #expect(controller.position == 1872)
        #expect(!controller.isPlaying)
        #expect(engine.loads.map(\.startAt) == [1872])
        #expect(!engine.isPlaying)
    }

    @Test func goingToTheBackgroundSavesAndWritesAtOnceEvenWhilePlaying() async throws {
        await controller.play(ep3)
        world.clock.advance(10)
        engine.seek(to: 1882)
        await controller.saveForBackground()
        #expect(controller.isPlaying)
        #expect(try world.episode(showA, "ep-3")?.positionSec == 1882)
        #expect(world.cloud.store.state(id: showA)?.episodes.first { $0.guid == "ep-3" }?.positionSec == 1882)
    }

    @Test func aStallOrAPhoneCallPausesAndSaves() async throws {
        await controller.play(ep3)
        engine.seek(to: 1880)
        await controller.handle(.pausedBySystem)
        #expect(!controller.isPlaying)
        #expect(try world.episode(showA, "ep-3")?.positionSec == 1880)
        await controller.handle(.resumedBySystem)
        #expect(controller.isPlaying)
        await controller.handle(.stalled)
        #expect(!controller.isPlaying)
    }
}
