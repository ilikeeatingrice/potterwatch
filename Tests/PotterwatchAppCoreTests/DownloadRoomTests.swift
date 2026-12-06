import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

private let showC = "cccccccccccc"
private let gigabyte: Int64 = 1_000_000_000
private let megabyte = 1_000_000

/// Design 7.6: "If the phone has no room for the file (less than 5 GB would stay free), the row
/// says so." The pure part: which of the due saves by hand one check starts.
@Suite struct DownloadRoomTests {
    private func key(_ episode: Int) -> EpisodeKey {
        EpisodeKey(showId: showA, guid: "ep-\(episode)")
    }

    private func save(_ episode: Int, bytes: Int? = 50 * megabyte) -> (key: EpisodeKey, bytes: Int?) {
        (key(episode), bytes)
    }

    @Test func theNumbersAreNamed() {
        #expect(DownloadPlanner.freeSpaceFloor == 5_000_000_000)
        #expect(DownloadPlanner.unknownFileSize == 300_000_000)
    }

    @Test func aSaveStartsOnlyIfFiveGigabytesStayFree() {
        let file = save(1, bytes: 290 * megabyte)
        #expect(DownloadPlanner.room(for: [file], running: [], freeBytes: 5_290_000_000)
                == SaveRoom(start: [key(1)]))
        #expect(DownloadPlanner.room(for: [file], running: [], freeBytes: 5_289_999_999)
                == SaveRoom(noSpace: [key(1)]))
        // Far below the floor: nothing starts, however small.
        #expect(DownloadPlanner.room(for: [save(1, bytes: 1)], running: [], freeBytes: 4 * gigabyte)
                == SaveRoom(noSpace: [key(1)]))
    }

    @Test func aFileOfUnknownSizeCountsAs300Megabytes() {
        for bytes in [nil, 0, -1] as [Int?] {
            let file = [save(1, bytes: bytes)]
            #expect(DownloadPlanner.room(for: file, running: [], freeBytes: 5_299_999_999).start.isEmpty)
            #expect(DownloadPlanner.room(for: file, running: [], freeBytes: 5_300_000_000).start == [key(1)])
        }
    }

    @Test func runningDownloadsAndSavesStartedEarlierUseUpTheRoom() {
        // A running file of unknown size holds 300 MB: 5.5 GB - 0.3 GB leaves room for 200 MB.
        let saves = [save(1, bytes: 250 * megabyte), save(2, bytes: 200 * megabyte)]
        #expect(DownloadPlanner.room(for: saves, running: [nil], freeBytes: 5_500_000_000)
                == SaveRoom(start: [key(2)], noSpace: [key(1)]))
        // Two 200 MB files in one check: the second would cross the floor; a smaller third fits.
        let three = [save(1, bytes: 200 * megabyte), save(2, bytes: 200 * megabyte),
                     save(3, bytes: 100 * megabyte)]
        #expect(DownloadPlanner.room(for: three, running: [], freeBytes: 5_300_000_000)
                == SaveRoom(start: [key(1), key(3)], noSpace: [key(2)]))
    }

    @Test func thereIsNoCapOnHowManySavesStart() {
        let saves = (1...20).map { save($0, bytes: 10 * megabyte) }
        let busy = Array(repeating: Int?(10 * megabyte), count: 8)
        #expect(DownloadPlanner.room(for: saves, running: busy, freeBytes: 100 * gigabyte).start.count == 20)
    }

    @Test func unknownFreeSpaceAppliesNoCheck() {
        let saves = (1...30).map { save($0, bytes: nil) }
        #expect(DownloadPlanner.room(for: saves, running: [nil], freeBytes: nil).start.count == 30)
    }
}

/// The same rule through `Downloads`, on a database.
@Suite struct DownloadRoomOnTheDatabaseTests {
    let fake = FakeDownloader()

    /// Three shows with three unplayed episodes each. On the Shows screen (newest added first):
    /// C, B, A.
    private func world() throws -> World {
        let world = try World()
        for (show, added) in [(showA, "2026-11-01T00:00:00Z"), (showB, "2026-11-15T00:00:00Z"),
                              (showC, "2026-12-01T00:00:00Z")] {
            try world.insertShow(show, addedAt: added)
            try world.insertEpisode(show, "ep-3", published: "2026-12-03T10:00:00Z")
            try world.insertEpisode(show, "ep-2", published: "2026-11-26T10:00:00Z")
            try world.insertEpisode(show, "ep-1", published: "2026-11-19T10:00:00Z")
        }
        return world
    }

    @Test func aSaveWithoutRoomSaysSoAndIsTriedAgainLater() async throws {
        let world = try world()
        let space = FreeSpace(5_200_000_000)
        let downloads = world.downloads(fake, freeBytes: space.read)
        let key = EpisodeKey(showId: showA, guid: "ep-1")
        try world.updateEpisode(showA, "ep-1") { $0.audioBytes = 290_000_000 }
        // 5.2 GB free, a 290 MB file: less than 5 GB would stay free.
        await downloads.save(key)
        #expect(fake.started.isEmpty)
        let row = try #require(try world.episode(showA, "ep-1"))
        #expect(row.downloadState == .noSpace)
        #expect(row.savedByHand)
        #expect(row.downloadFailuresToday == 0)
        #expect(row.lastDownloadAttemptAt == nil)
        // Still no room: the next check leaves it as it is.
        #expect(await downloads.plan() == DownloadPlan())
        // Room again: the next check starts it.
        space.set(6_000_000_000)
        let plan = await downloads.plan()
        #expect(plan.fetch == [key])
        #expect(try world.episode(showA, "ep-1")?.downloadState == .queued)
    }

    @Test func aFailedSaveWithoutRoomKeepsItsCountOfTries() async throws {
        let world = try world()
        let space = FreeSpace(4_000_000_000)
        let downloads = world.downloads(fake, freeBytes: space.read)
        let attempt = world.clock.now.addingTimeInterval(-60)
        try world.updateEpisode(showC, "ep-3") {
            $0.savedByHand = true
            $0.downloadState = .failed
            $0.downloadFailuresToday = 2
            $0.lastDownloadAttemptAt = attempt
        }
        #expect(await downloads.plan().fetch.isEmpty)
        let row = try #require(try world.episode(showC, "ep-3"))
        #expect(row.downloadState == .noSpace)
        #expect(row.downloadFailuresToday == 2)
        #expect(row.lastDownloadAttemptAt == attempt)
        // Space comes back: it starts, and only the saved one starts.
        space.set(50_000_000_000)
        #expect(await downloads.plan().fetch == [EpisodeKey(showId: showC, guid: "ep-3")])
        #expect(try world.episode(showC, "ep-3")?.downloadState == .queued)
        #expect(try world.episode(showC, "ep-3")?.downloadFailuresToday == 2)
    }

    @Test func manySavesStartAtOnce() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        for show in [showA, showB, showC] {
            for guid in ["ep-1", "ep-2", "ep-3"] {
                await downloads.save(EpisodeKey(showId: show, guid: guid))
            }
        }
        #expect(fake.started.count == 9)
    }

    @Test func runningSavesCountAgainstTheRoom() async throws {
        let world = try world()
        // 5.5 GB free. Two saves of unknown size (300 MB each) do not both fit.
        let downloads = world.downloads(fake, freeBytes: { 5_500_000_000 })
        await downloads.save(EpisodeKey(showId: showA, guid: "ep-1"))
        #expect(fake.started.count == 1)
        await downloads.save(EpisodeKey(showId: showB, guid: "ep-1"))
        #expect(fake.started.count == 1)
        #expect(try world.episode(showB, "ep-1")?.downloadState == .noSpace)
    }
}
