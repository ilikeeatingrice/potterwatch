import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

/// The tool prints days in the Mac's time zone. A show added at 23:00 at UTC-8 is
/// added "today", not "tomorrow" (README, small fix owed after plan 07).
@Suite struct TimeZoneTests {
    let utcMinus8 = TimeZone(identifier: "Pacific/Pitcairn")!   // UTC-8 all year, no daylight saving
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    @Test func dayUsesTheGivenZone() {
        let lateEvening = date("2026-12-04T07:00:00Z")   // 23:00 on 3 Dec at UTC-8
        #expect(Format.day(lateEvening, in: utcMinus8) == "2026-12-03")
        #expect(Format.day(lateEvening, in: utcZone) == "2026-12-04")
        let earlyMorning = date("2026-12-03T20:00:00Z")  // 05:00 on 4 Dec in Tokyo
        #expect(Format.day(earlyMorning, in: tokyo) == "2026-12-04")
        #expect(Format.day(nil, in: utcMinus8) == "no date")
    }

    @Test func theEnvironmentDefaultsToTheMacsZone() throws {
        let env = CLIEnvironment(
            folder: PotterwatchFolder(root: try tempFolder()),
            transport: ScriptedTransport { _, _ in throw FeedFetchError.http(404) })
        #expect(env.timeZone == TimeZone.current)
    }

    @Test func listPrintsTheAddedDayInTheMacsZone() async throws {
        let world = try makeWorld(timeZone: utcMinus8)
        try world.store.write(ShowCard(
            id: "aaaaaaaaaaaa", feedUrl: "https://example.com/a.xml", title: "Model Talk",
            addedAt: date("2026-12-04T07:00:00Z"), addedBy: .agent))
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("added 2026-12-03 by agent"))
    }

    @Test func historyPrintsThePlayedDayInTheMacsZone() async throws {
        let world = try makeWorld(timeZone: utcMinus8)
        try world.store.write(ShowCard(
            id: "aaaaaaaaaaaa", feedUrl: "https://example.com/a.xml", title: "Model Talk",
            addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent))
        try world.store.write(ShowState(showId: "aaaaaaaaaaaa", sort: .newestFirst, episodes: [
            EpisodeState(guid: "ep-1", title: "Late listening", durationSec: 3000, positionSec: 60,
                         lastPlayedAt: date("2026-12-03T06:30:00Z")),
        ]))
        let result = await world.run("history")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("2026-12-02  in progress"))
    }
}
