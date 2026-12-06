import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct IconNumberTests {
    @Test(arguments: [false, true])
    func theNumberCountsBackgroundArrivalsUntilTheNextOpening(startInsteadOfClear: Bool) async throws {
        try await checkOpeningSequence(startInsteadOfClear: startInsteadOfClear, directoryCloud: true)
    }

    @Test(arguments: [false, true])
    func theOpeningSequenceAlsoWorksWithAScriptedCloud(startInsteadOfClear: Bool) async throws {
        try await checkOpeningSequence(startInsteadOfClear: startInsteadOfClear, directoryCloud: false)
    }

    private func checkOpeningSequence(startInsteadOfClear: Bool, directoryCloud: Bool) async throws {
        let clock = TestClock()
        let items = (1...5).map {
            FeedItem(guid: "ep-\($0)", title: "Episode \($0)", pubDate: "Thu, 03 Dec 2026 10:00:00 +0000")
        }
        let world = try World(routes: ["https://example.com/\(showA).xml":
            HTTPResponse(status: 200, body: feedXML(items: items))], clock: clock)
        try world.insertShow(showA) { $0.lastCheckedAt = date("2026-12-02T00:00:00Z") }
        let cloud: any CloudFolder
        if directoryCloud {
            try await world.cloud.write(card(showA))
            cloud = world.cloud
        } else {
            cloud = ScriptedCloudFolder(listing: CardListing(cards: [card(showA)], isComplete: true))
        }
        for index in 1...3 {
            try world.insertEpisode(showA, "ep-\(index)", published: "2026-12-03T10:00:00Z", isNew: true)
        }
        try world.library.noteAppOpen(at: clock.now)
        #expect(try world.library.iconNumber(now: clock.now) == 0)
        clock.advance(60)
        await world.cycle(FakeDownloader(), cloud: cloud).runInBackground()
        #expect(try world.library.iconNumber(now: clock.now) == 2)
        #expect(try world.library.newEpisodes(now: clock.now).count == 5)
        let key = EpisodeKey(showId: showA, guid: "ep-4")
        if startInsteadOfClear {
            try world.library.savePosition(key, seconds: 5, now: clock.now)
        } else {
            try world.library.clearFromNew(key)
        }
        #expect(try world.library.iconNumber(now: clock.now) == 1)
        let remaining = try world.library.newEpisodes(now: clock.now)
        #expect(remaining.count == 4)
        clock.advance(60)
        try world.library.noteAppOpen(at: clock.now)
        #expect(try world.library.iconNumber(now: clock.now) == 0)
        #expect(try world.library.newEpisodes(now: clock.now) == remaining)
        // Seeing the same feed again cannot restore a cleared or started New mark.
        clock.advance(60)
        await world.cycle(FakeDownloader(), cloud: cloud).runInBackground()
        #expect(try world.library.newEpisodes(now: clock.now) == remaining)
        #expect(try world.library.iconNumber(now: clock.now) == 0)
    }

    @Test func beforeTheFirstOpeningTheNumberEqualsTheNewListCount() throws {
        let world = try World()
        try world.insertShow(showA)
        for index in 0..<60 {
            try world.insertEpisode(showA, "ep-\(index)", published: "2026-12-03T10:00:00Z", isNew: true)
        }
        #expect(try world.library.lastOpenAt() == nil)
        #expect(try world.library.iconNumber(now: world.clock.now) == world.library.newEpisodes(now: world.clock.now).count)
    }

    @Test func arrivalsInTheOpeningSecondAreComparedByTheirActualTime() throws {
        let clock = TestClock(date("2026-12-03T12:00:00Z").addingTimeInterval(0.25))
        let world = try World(clock: clock)
        try world.insertShow(showA)
        try world.library.noteAppOpen(at: clock.now)
        for (guid, offset) in [("before", -0.125), ("equal", 0.0), ("after", 0.5)] {
            let row = EpisodeRecord(showId: showA, guid: guid, title: guid,
                                    audioUrl: "https://example.com/\(guid).mp3",
                                    firstSeenAt: clock.now.addingTimeInterval(offset), isNew: true)
            try world.database.writer.write { db in try row.insert(db) }
        }
        clock.advance(1)
        #expect(try world.library.newEpisodes(now: clock.now).count == 3)
        #expect(try world.library.iconNumber(now: clock.now) == 1)
        try world.library.clearFromNew(.init(showId: showA, guid: "after"))
        #expect(try world.library.iconNumber(now: clock.now) == 0)
    }

    @Test func anOpeningRoundTripsToTheMillisecondAndSurvivesAReopen() throws {
        let clock = TestClock(date("2026-12-03T12:00:00Z").addingTimeInterval(0.123))
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("opening.sqlite").path
        do {
            let library = Library(database: try AppDatabase(path: path))
            try library.noteAppOpen(at: clock.now)
            let read = try #require(try library.lastOpenAt())
            #expect(abs(read.timeIntervalSince(clock.now)) < 0.001)
            #expect(try library.setting(.lastOpenAt)?.contains(".123") == true)
        }
        let library = Library(database: try AppDatabase(path: path))
        let read = try #require(try library.lastOpenAt())
        #expect(abs(read.timeIntervalSince(clock.now)) < 0.001)
    }

    @Test func anOpeningWithoutFractionalSecondsCanStillBeRead() throws {
        let world = try World()
        try world.library.set(.lastOpenAt, to: "2026-12-03T12:00:00Z")
        #expect(try world.library.lastOpenAt() == world.clock.now)
    }

    @Test func theNumberUsesTheSameAgePreviewAndLimitRulesAsNew() throws {
        let clock = TestClock()
        let world = try World(clock: clock)
        try world.insertShow(showA)
        try world.library.noteAppOpen(at: clock.now)
        clock.advance(60)
        try world.insertEpisode(showA, "old", published: "2026-10-01T00:00:00Z", isNew: true)
        try world.insertEpisode(showA, "preview", published: "2026-12-03T10:00:00Z",
                                duration: 90, type: "trailer", isNew: true)
        for guid in ["old", "preview"] {
            try world.updateEpisode(showA, guid) { $0.firstSeenAt = clock.now }
        }
        #expect(try world.library.newEpisodes(now: clock.now).isEmpty)
        #expect(try world.library.iconNumber(now: clock.now) == 0)
        for index in 0..<60 {
            try world.insertEpisode(showA, "ep-\(index)", published: "2026-12-03T10:00:00Z", isNew: true)
        }
        // Only the oldest item in the capped list arrived after the opening.
        let listed = try world.library.newEpisodes(now: clock.now)
        let listedKey = try #require(listed.last?.id)
        let overflow = try #require(try world.library.episodes(showId: showA).first {
            $0.guid.hasPrefix("ep-") && !listed.map(\.id).contains($0.key)
        })
        for key in [listedKey, overflow.key] {
            try world.updateEpisode(key.showId, key.guid) { $0.firstSeenAt = clock.now }
        }
        #expect(try world.library.iconNumber(now: clock.now) == 1)
    }
}
