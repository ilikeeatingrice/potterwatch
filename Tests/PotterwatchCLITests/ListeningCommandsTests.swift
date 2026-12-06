import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

/// Model Talk and Chip Wars Weekly are on the list. Chip Wars has one episode from yesterday.
private func worldWithTwoShows(chips: HTTPResponse? = nil) async throws -> (World, String, String) {
    let chipItems = [FeedItem(guid: "cw-9", title: "Who builds the next fab",
                              pubDate: "Wed, 02 Dec 2026 09:00:00 +0000", duration: "2800")]
    let setup = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly", items: chipItems),
    ])
    _ = await setup.run("add", feedUrl)
    _ = await setup.run("add", chipsUrl)
    // Same folder, but the network may now answer differently for the second show.
    let transport = ScriptedTransport { url, _ in
        if url == feedUrl { return feedResponse() }
        if url == chipsUrl {
            return chips ?? feedResponse(title: "Chip Wars Weekly", items: chipItems)
        }
        throw FeedFetchError.http(404)
    }
    let env = CLIEnvironment(
        folder: setup.env.folder, transport: transport, now: { date("2026-12-03T12:00:00Z") },
        timeZone: utcZone)
    let world = World(root: setup.root, env: env)
    return (world, try #require(ShowID.make(feedUrl: feedUrl)), try #require(ShowID.make(feedUrl: chipsUrl)))
}

@Suite struct EpisodesCommandTests {
    @Test func listsNewestFirstWithPreviewsAndProgressMarked() async throws {
        let (world, id, _) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst, episodes: [
            EpisodeState(guid: "ep-213", title: "Small models keep winning", positionSec: 1872),
            EpisodeState(guid: "ep-214", title: "Agents that write their own tools",
                         positionSec: 3120, finishedAt: date("2026-12-03T11:00:00Z")),
        ]))
        let rows = try decode([CLI.EpisodeRow].self, await world.run("episodes", "model", "--json"))
        #expect(rows.map(\.guid) == ["ep-214", "trailer-1", "ep-213"])
        #expect(rows.map(\.isShortPreview) == [false, true, false])
        #expect(rows.map(\.finished) == [true, false, false])
        #expect(rows.map(\.positionSec) == [3120, 0, 1872])
        #expect(rows[2].durationSec == 3260)
        #expect(rows[0].publishedAt == date("2026-12-03T10:00:00Z"))
    }

    @Test func limitCutsTheList() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        let rows = try decode([CLI.EpisodeRow].self,
                              await world.run("episodes", "model", "--limit", "1", "--json"))
        #expect(rows.map(\.guid) == ["ep-214"])
    }

    @Test func textMarksPreviewFinishedAndPosition() async throws {
        let (world, id, _) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst, episodes: [
            EpisodeState(guid: "ep-213", title: "Small models keep winning", positionSec: 1872),
            EpisodeState(guid: "ep-214", title: "Agents that write their own tools",
                         positionSec: 3120, finishedAt: date("2026-12-03T11:00:00Z")),
        ]))
        let result = await world.run("episodes", id)
        let lines = result.stdout.split(separator: "\n").map(String.init)
        #expect(lines == [
            "Model Talk",
            "2026-12-03  52 min  Agents that write their own tools  [finished]",
            "2026-12-02  1 min  Coming next week  [short preview]",
            "2026-11-26  54 min  Small models keep winning  [at 31 min]",
        ])
    }

    /// Model Talk where the newest episode and the trailer publish transcript links.
    private func worldWithTranscripts() async throws -> (World, String) {
        var items = standardItems
        items[0].transcripts = [
            (url: "https://example.com/214.html", type: "text/html"),
            (url: "https://example.com/214.vtt", type: "text/vtt"),
        ]
        items[1].transcripts = [(url: "https://example.com/trailer.txt", type: "text/plain")]
        let world = try makeWorld(routes: [feedUrl: feedResponse(items: items)])
        _ = await world.run("add", feedUrl)
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        try world.store.write(ShowState(showId: id, sort: .newestFirst, episodes: [
            EpisodeState(guid: "ep-213", title: "Small models keep winning", positionSec: 1872),
            EpisodeState(guid: "ep-214", title: "Agents that write their own tools",
                         positionSec: 3120, finishedAt: date("2026-12-03T11:00:00Z")),
        ]))
        return (world, id)
    }

    @Test func jsonGivesThePreferredTranscriptLink() async throws {
        let (world, _) = try await worldWithTranscripts()
        let rows = try decode([CLI.EpisodeRow].self, await world.run("episodes", "model", "--json"))
        #expect(rows.map(\.guid) == ["ep-214", "trailer-1", "ep-213"])
        #expect(rows.map(\.transcriptUrl) == [
            "https://example.com/214.vtt", "https://example.com/trailer.txt", nil,
        ])
    }

    @Test func jsonHasNoTranscriptLinkWhenTheFeedHasNone() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        let rows = try decode([CLI.EpisodeRow].self, await world.run("episodes", "model", "--json"))
        #expect(rows.map(\.transcriptUrl) == [nil, nil, nil])
    }

    @Test func textMarksTranscriptsAfterTheOtherMarks() async throws {
        let (world, id) = try await worldWithTranscripts()
        let result = await world.run("episodes", id)
        let lines = result.stdout.split(separator: "\n").map(String.init)
        #expect(lines == [
            "Model Talk",
            "2026-12-03  52 min  Agents that write their own tools  [finished]  [transcript]",
            "2026-12-02  1 min  Coming next week  [short preview]  [transcript]",
            "2026-11-26  54 min  Small models keep winning  [at 31 min]",
        ])
    }

    @Test func needsOneShow() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        #expect(await world.run("episodes").exitCode == 1)
    }
}

@Suite struct NewCommandTests {
    @Test func listsRecentEpisodesWithoutShortPreviews() async throws {
        let (world, id, chipsId) = try await worldWithTwoShows()
        let output = try decode(CLI.NewOutput.self, await world.run("new", "--json"))
        #expect(output.failed.isEmpty)
        #expect(output.episodes.map(\.guid) == ["ep-214", "cw-9"])
        #expect(output.episodes.map(\.showId) == [id, chipsId])
        #expect(output.episodes[1].showTitle == "Chip Wars Weekly")
        #expect(output.episodes[0].durationSec == 3120)
    }

    @Test func daysWidensTheWindow() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        let output = try decode(CLI.NewOutput.self, await world.run("new", "--days", "10", "--json"))
        #expect(output.episodes.map(\.guid) == ["ep-214", "cw-9", "ep-213"])
    }

    @Test func showsWithThePreviewFilterOffKeepTheirShortEpisodes() async throws {
        let (world, id, _) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst, hidePreviews: false))
        let output = try decode(CLI.NewOutput.self, await world.run("new", "--json"))
        #expect(output.episodes.map(\.guid) == ["ep-214", "trailer-1", "cw-9"])
    }

    @Test func aFailingFeedIsReportedAndTheRestStillListed() async throws {
        let (world, _, chipsId) = try await worldWithTwoShows(chips: HTTPResponse(status: 503))
        let result = await world.run("new", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.NewOutput.self, result)
        #expect(output.episodes.map(\.guid) == ["ep-214"])
        #expect(output.failed == [CLI.FailedRow(
            showId: chipsId, showTitle: "Chip Wars Weekly",
            error: "The server answered with status 503.")])
    }

    @Test func textGroupsByDayAndListsFailures() async throws {
        let (world, _, _) = try await worldWithTwoShows(chips: HTTPResponse(status: 503))
        let result = await world.run("new")
        #expect(result.stdout ==
            "2026-12-03  Model Talk — Agents that write their own tools (52 min)")
        #expect(result.stderr ==
            "warning: Chip Wars Weekly could not be checked: The server answered with status 503.")
    }

    @Test func nothingNewSaysSo() async throws {
        let world = try makeWorld()
        let result = await world.run("new")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "No new episodes in the last 2 days.")
    }
}

@Suite struct HistoryCommandTests {
    private func worldWithHistory() async throws -> (World, String, String) {
        let (world, id, chipsId) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst, episodes: [
            EpisodeState(guid: "ep-213", title: "Small models keep winning",
                         durationSec: 3260, positionSec: 1872,
                         lastPlayedAt: date("2026-12-03T09:00:00Z")),
            EpisodeState(guid: "ep-200", title: "An old one", durationSec: 3000, positionSec: 3000,
                         lastPlayedAt: date("2026-10-01T09:00:00Z"),
                         finishedAt: date("2026-10-01T10:00:00Z")),
        ]))
        try world.store.write(ShowState(showId: chipsId, sort: .newestFirst, episodes: [
            EpisodeState(guid: "cw-8", title: "The lithography race", durationSec: 2700,
                         positionSec: 2700, lastPlayedAt: date("2026-12-02T20:00:00Z"),
                         finishedAt: date("2026-12-02T21:00:00Z")),
        ]))
        return (world, id, chipsId)
    }

    @Test func listsEverythingMostRecentFirst() async throws {
        let (world, id, chipsId) = try await worldWithHistory()
        let rows = try decode([CLI.HistoryRow].self, await world.run("history", "--json"))
        #expect(rows.map(\.guid) == ["ep-213", "cw-8", "ep-200"])
        #expect(rows.map(\.status) == ["inProgress", "finished", "finished"])
        #expect(rows.map(\.showId) == [id, chipsId, id])
        #expect(rows[0].showTitle == "Model Talk")
        #expect(rows[0].positionSec == 1872)
        #expect(rows[1].finishedAt == date("2026-12-02T21:00:00Z"))
    }

    @Test func showAndDaysNarrowTheList() async throws {
        let (world, _, _) = try await worldWithHistory()
        let byShow = try decode([CLI.HistoryRow].self,
                                await world.run("history", "--show", "chip", "--json"))
        #expect(byShow.map(\.guid) == ["cw-8"])
        let recent = try decode([CLI.HistoryRow].self,
                                await world.run("history", "--days", "7", "--json"))
        #expect(recent.map(\.guid) == ["ep-213", "cw-8"])
    }

    @Test func keepsHistoryOfARemovedShow() async throws {
        let (world, _, chipsId) = try await worldWithHistory()
        _ = await world.run("remove", chipsId)
        let rows = try decode([CLI.HistoryRow].self, await world.run("history", "--json"))
        let row = try #require(rows.first { $0.guid == "cw-8" })
        #expect(row.showTitle == "removed show \(chipsId)")
    }

    @Test func textOutput() async throws {
        let (world, _, _) = try await worldWithHistory()
        let result = await world.run("history", "--days", "7")
        #expect(result.stdout == """
            2026-12-03  in progress, 31 of 54 min  Model Talk — Small models keep winning
            2026-12-02  finished  Chip Wars Weekly — The lithography race
            """)
    }

    @Test func noHistorySaysSo() async throws {
        let result = try await makeWorld().run("history")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "Nothing has been played yet.")
    }
}

@Suite struct DoctorCommandTests {
    @Test func aHealthyFolderPasses() async throws {
        let (world, id, _) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst))
        let result = await world.run("doctor", "--json")
        #expect(result.exitCode == 0)
        #expect(try decode(CLI.DoctorOutput.self, result) == CLI.DoctorOutput(
            folder: world.root.path, available: true, shows: 2, states: 1, problems: []))
    }

    @Test func damagedFilesAreListedAndTheExitCodeIsOne() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        try Data("{ nope".utf8).write(
            to: world.env.folder.shows.appendingPathComponent("ffffffffffff.json"))
        try FileManager.default.createDirectory(
            at: world.env.folder.state, withIntermediateDirectories: true)
        try Data(#"{"v": 9, "showId": "eeeeeeeeeeee"}"#.utf8).write(
            to: world.env.folder.state.appendingPathComponent("eeeeeeeeeeee.json"))

        let result = await world.run("doctor", "--json")
        #expect(result.exitCode == 1)
        let output = try decode(CLI.DoctorOutput.self, result)
        #expect(output.shows == 2)
        #expect(output.problems.count == 2)
        #expect(output.problems.contains { $0.hasPrefix("shows/ffffffffffff.json") })
        #expect(output.problems.contains("state/eeeeeeeeeeee.json: unknown version 9"))
    }

    @Test func aMissingFolderExitsWithTwoAndStillReports() async throws {
        let world = try makeWorld(createFolder: false)
        let result = await world.run("doctor", "--json")
        #expect(result.exitCode == 2)
        #expect(try decode(CLI.DoctorOutput.self, result) == CLI.DoctorOutput(
            folder: world.root.path, available: false, shows: 0, states: 0,
            problems: ["The folder does not exist. Open the Potterwatch app on the iPhone once."]))
    }

    @Test func textOutput() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        let result = await world.run("doctor")
        #expect(result.stdout == """
            folder: \(world.root.path)
            available: yes
            shows: 2
            state files: 0
            problems: none
            """)
    }
}
