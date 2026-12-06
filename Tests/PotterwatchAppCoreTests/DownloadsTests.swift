import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadsTests {
    let fake = FakeDownloader()

    /// Show A with four unplayed episodes, newest first: ep-4 to ep-1.
    private func world() throws -> World {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-4", published: "2026-12-03T10:00:00Z")
        try world.insertEpisode(showA, "ep-3", published: "2026-11-26T10:00:00Z")
        try world.insertEpisode(showA, "ep-2", published: "2026-11-19T10:00:00Z")
        try world.insertEpisode(showA, "ep-1", published: "2026-11-12T10:00:00Z")
        return world
    }

    private func key(_ guid: String) -> EpisodeKey { EpisodeKey(showId: showA, guid: guid) }

    @Test func nothingStartsByItself() async throws {
        let world = try world()
        try world.library.savePosition(key("ep-2"), seconds: 600, now: world.clock.now)
        try world.library.markPlayed(key("ep-1"), now: world.clock.now)
        #expect(await world.downloads(fake).plan() == DownloadPlan())
        #expect(fake.started.isEmpty)
    }

    @Test func aSaveStartsOnWiFiOnly() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.save(key("ep-4"))
        #expect(fake.started.map(\.key.guid) == ["ep-4"])
        #expect(fake.started.allSatisfy { !$0.allowsCellular })
        let first = try #require(fake.started.first)
        #expect(first.url == "https://example.com/audio/ep-4.mp3")
        let row = try #require(try world.episode(showA, "ep-4"))
        #expect(first.file == DownloadStore.file(for: row))
        #expect(row.downloadState == .queued)
        #expect(row.downloadFile == first.file)
        #expect(row.lastDownloadAttemptAt == world.clock.now)
    }

    @Test func theMobileDataSettingTravelsWithEachRequest() async throws {
        let world = try world()
        try world.library.setAllowCellularDownloads(true)
        await world.downloads(fake).save(key("ep-4"))
        #expect(fake.started.map(\.key.guid) == ["ep-4"])
        #expect(fake.started.first?.allowsCellular == true)
    }

    @Test func aSecondPlanStartsNothingTwice() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.save(key("ep-4"))
        await downloads.save(key("ep-3"))
        #expect(await downloads.plan() == DownloadPlan())
        #expect(fake.started.count == 2)
    }

    @Test func aFinishedDownloadIsRecordedAndPlaysFromThePhone() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.save(key("ep-4"))
        let request = try #require(fake.started.first)
        await downloads.handle(.started(request.key))
        #expect(try world.episode(showA, "ep-4")?.downloadState == .downloading)
        let bytes = try world.downloadStore.moveIntoPlace(world.temporaryAudio(bytes: 4321), as: request.file)
        await downloads.handle(.finished(request.key, file: request.file, bytes: bytes))
        let row = try #require(try world.episode(showA, "ep-4"))
        #expect(row.downloadState == .downloaded)
        #expect(row.downloadedBytes == 4321)
        #expect(world.downloadStore.playableFile(for: row) == world.downloadStore.url(for: request.file))
    }

    @Test func aFailedDownloadIsTriedAgainAtMostThreeTimesADay() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        let key = EpisodeKey(showId: showA, guid: "ep-4")
        await downloads.save(key)
        for attempt in 1...3 {
            if attempt > 1 { await downloads.plan() }
            #expect(fake.started.count == attempt)
            await downloads.handle(.failed(key, "The network connection was lost."))
        }
        let row = try #require(try world.episode(showA, "ep-4"))
        #expect(row.downloadState == .failed)
        #expect(row.downloadFailuresToday == 3)
        await downloads.plan()
        #expect(fake.started.count == 3)
        world.clock.advance(24 * 3600)
        await downloads.plan()
        #expect(fake.started.count == 4)
        #expect(try world.episode(showA, "ep-4")?.downloadFailuresToday == 0)
    }

    @Test func aFinishedEpisodesFileGoes24HoursAfterItFinished() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-3")
        let file = try #require(try world.episode(showA, "ep-3")?.downloadFile)
        try world.library.markPlayed(.init(showId: showA, guid: "ep-3"), now: world.clock.now)
        let downloads = world.downloads(fake)
        world.clock.advance(23 * 3600)
        // Nothing is deleted yet, and nothing starts (not even ep-4, which plays next).
        #expect(await downloads.plan() == DownloadPlan())
        #expect(world.downloadStore.exists(file))
        world.clock.advance(3600)
        #expect(await downloads.plan().delete.map(\.guid) == ["ep-3"])
        #expect(!world.downloadStore.exists(file))
        let row = try #require(try world.episode(showA, "ep-3"))
        #expect(row.downloadState == .none)
        #expect(row.downloadFile == nil)
        #expect(row.finishedAt != nil)
    }

    @Test func saveToPhoneFetchesTheEpisode() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        #expect(await downloads.plan() == DownloadPlan())
        await downloads.save(.init(showId: showA, guid: "ep-1"))
        #expect(fake.started.map(\.key.guid) == ["ep-1"])
        #expect(try world.episode(showA, "ep-1")?.savedByHand == true)
    }

    @Test func removeDownloadDeletesTheFileAndKeepsItOff() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-4")
        let file = try #require(try world.episode(showA, "ep-4")?.downloadFile)
        let downloads = world.downloads(fake)
        await downloads.remove(.init(showId: showA, guid: "ep-4"))
        #expect(!world.downloadStore.exists(file))
        let row = try #require(try world.episode(showA, "ep-4"))
        #expect(row.downloadState == DownloadState.none)
        #expect(!row.savedByHand)
        await downloads.plan()
        #expect(!fake.started.map(\.key.guid).contains("ep-4"))
        await downloads.save(.init(showId: showA, guid: "ep-4"))
        #expect(fake.started.map(\.key.guid).contains("ep-4"))
    }

    @Test func removingARunningDownloadCancelsItAndALateFileIsThrownAway() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.save(key("ep-4"))
        let request = try #require(fake.started.first)
        await downloads.remove(request.key)
        #expect(fake.cancelled == [request.key])
        try world.downloadStore.moveIntoPlace(world.temporaryAudio(), as: request.file)
        await downloads.handle(.finished(request.key, file: request.file, bytes: 1000))
        #expect(!world.downloadStore.exists(request.file))
        #expect(try world.episode(showA, "ep-4")?.downloadState == DownloadState.none)
    }

    @Test func reconcileAfterARelaunch() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        for guid in ["ep-4", "ep-3", "ep-2"] { await downloads.save(key(guid)) }
        let requests = fake.started
        // ep-4 still runs in the system; ep-3 finished while the app was not running; ep-2 was lost.
        fake.setRunning([requests[0].key])
        try world.downloadStore.moveIntoPlace(world.temporaryAudio(bytes: 77), as: requests[1].file)
        try world.downloadStore.moveIntoPlace(world.temporaryAudio(), as: "\(showA)/orphan.mp3")
        await downloads.reconcile()
        #expect(try world.episode(showA, "ep-4")?.downloadState == .queued)
        let finished = try #require(try world.episode(showA, "ep-3"))
        #expect(finished.downloadState == .downloaded)
        #expect(finished.downloadedBytes == 77)
        #expect(try world.episode(showA, "ep-2")?.downloadState == DownloadState.none)
        #expect(!world.downloadStore.exists("\(showA)/orphan.mp3"))
    }

    @Test func aDownloadedRowWhoseFileVanishedIsReset() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-4")
        let file = try #require(try world.episode(showA, "ep-4")?.downloadFile)
        world.downloadStore.delete(file)
        await world.downloads(fake).reconcile()
        #expect(try world.episode(showA, "ep-4")?.downloadState == DownloadState.none)
    }

    @Test func aSavedFileThatVanishedIsFetchedAgain() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-4")
        try world.updateEpisode(showA, "ep-4") { $0.savedByHand = true }
        let file = try #require(try world.episode(showA, "ep-4")?.downloadFile)
        world.downloadStore.delete(file)
        let downloads = world.downloads(fake)
        await downloads.reconcile()
        #expect(await downloads.plan().fetch == [key("ep-4")])
        #expect(try world.episode(showA, "ep-4")?.downloadState == .queued)
    }

    @Test func aDownloadTheSystemRunsForARowThatIsNotSavingIsCancelled() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.save(key("ep-4"))
        // ep-3 and an unknown episode still run in the system, but no row is saving them.
        fake.setRunning([key("ep-4"), key("ep-3"), key("unknown")])
        await downloads.reconcile()
        #expect(Set(fake.cancelled) == [key("ep-3"), key("unknown")])
        #expect(try world.episode(showA, "ep-4")?.downloadState == .queued)
        // A late file for ep-3 is thrown away.
        let file = DownloadStore.file(for: try #require(try world.episode(showA, "ep-3")))
        try world.downloadStore.moveIntoPlace(world.temporaryAudio(), as: file)
        await downloads.handle(.finished(key("ep-3"), file: file, bytes: 1000))
        #expect(!world.downloadStore.exists(file))
        #expect(try world.episode(showA, "ep-3")?.downloadState == DownloadState.none)
    }

    @Test func planWithoutStartingOnlyDeletes() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-3")
        let file = try #require(try world.episode(showA, "ep-3")?.downloadFile)
        try world.library.markPlayed(key("ep-3"), now: world.clock.now)
        try world.updateEpisode(showA, "ep-4") { $0.savedByHand = true }
        world.clock.advance(24 * 3600)
        let plan = await world.downloads(fake).plan(startingDownloads: false)
        #expect(plan == DownloadPlan(delete: [key("ep-3")]))
        #expect(!world.downloadStore.exists(file))
        #expect(fake.started.isEmpty)
        #expect(try world.episode(showA, "ep-4")?.downloadState == DownloadState.none)
    }

    @Test func restartAllCancelsAndStartsAgainWithTheNewSetting() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        for guid in ["ep-4", "ep-3", "ep-2"] { await downloads.save(key(guid)) }
        try world.library.setAllowCellularDownloads(true)
        await downloads.restartAll()
        #expect(Set(fake.cancelled.map(\.guid)) == ["ep-4", "ep-3", "ep-2"])
        #expect(fake.started.count == 6)
        #expect(fake.started.suffix(3).allSatisfy { $0.allowsCellular })
    }

    @Test func usageCountsDownloadedEpisodesAndTheirBytes() async throws {
        let world = try world()
        #expect(world.downloads(fake).usage() == DownloadUsage(count: 0, bytes: 0))
        try world.giveDownload(showA, "ep-4", bytes: 3000)
        try world.giveDownload(showA, "ep-3", bytes: 2000)
        #expect(world.downloads(fake).usage() == DownloadUsage(count: 2, bytes: 5000))
    }

    @Test func aShowWhoseCardWentMissingLosesItsFilesAfter24HoursButKeepsItsProgress() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-4")
        try world.library.savePosition(.init(showId: showA, guid: "ep-3"), seconds: 600, now: world.clock.now)
        try await world.cloud.write(ShowState(showId: showA, sort: .newestFirst))
        try await world.cardSync.sync()
        #expect(try world.show(showA)?.removedAt != nil)
        let downloads = world.downloads(fake)
        world.clock.advance(23 * 3600)
        await downloads.plan()
        #expect(try world.episode(showA, "ep-4")?.downloadState == .downloaded)
        world.clock.advance(3600)
        await downloads.plan()
        #expect(try world.episode(showA, "ep-4")?.downloadState == DownloadState.none)
        #expect(world.downloadStore.allFiles().isEmpty)
        #expect(try world.episode(showA, "ep-3")?.positionSec == 600)
        #expect(world.cloud.store.state(id: showA) != nil)
    }
}
