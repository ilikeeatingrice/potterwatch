import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let modelUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let jazzUrl = "https://example.com/jazz.xml"
private let radioUrl = "https://example.com/radio.xml"
private let deepUrl = "https://example.com/deep.xml"
private let newsUrl = "https://example.com/news.xml"
private let modelId = ShowID.make(feedUrl: modelUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!
private let jazzId = ShowID.make(feedUrl: jazzUrl)!
private let radioId = ShowID.make(feedUrl: radioUrl)!
private let deepId = ShowID.make(feedUrl: deepUrl)!
private let newsId = ShowID.make(feedUrl: newsUrl)!

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

private func at(_ world: World, _ now: String) -> World {
    var env = world.env
    let moment = date(now)
    env.now = { moment }
    return World(root: world.root, env: env)
}

/// What the phone writes after playing: `played` episodes with progress, the first `finished`
/// of them finished, all on `day`.
private func playState(_ id: String, played: Int, finished: Int, day: String) -> ShowState {
    ShowState(showId: id, sort: .newestFirst, episodes: (0..<played).map { index in
        EpisodeState(
            guid: "\(id)-\(index)", title: "Episode \(index)", durationSec: 3000,
            positionSec: index < finished ? 3000 : 600,
            lastPlayedAt: date("\(day)T20:00:00Z"),
            finishedAt: index < finished ? date("\(day)T21:00:00Z") : nil)
    })
}

/// Model Talk added by hand on 3 Dec; five suggestions on 4 Dec; the phone plays some; Jazz and
/// Deep are removed on 6 Dec. The clock ends at noon on 7 Dec.
private func storyWorld(cloud: any CloudAccess = LocalFolderAccess()) async throws -> World {
    let start = try makeWorld(routes: [
        modelUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly"),
        jazzUrl: feedResponse(title: "Jazz Hour"),
        radioUrl: feedResponse(title: "Radio Lab Notes"),
        deepUrl: feedResponse(title: "Deep Dives"),
        newsUrl: feedResponse(title: "News Desk"),
    ], cloud: cloud)
    _ = await start.run("add", modelUrl)
    let thursday = at(start, "2026-12-04T09:00:00Z")
    _ = await thursday.run("add", chipsUrl, "--suggest", "onDemand", "--reason",
                           "Dense like Model Talk.", "--like", "model")
    for (url, reason) in [(jazzUrl, "Calm host."), (radioUrl, "Slow stories."),
                          (deepUrl, "One narrator."), (newsUrl, "Short and dry.")] {
        _ = await thursday.run("add", url, "--suggest", "weekly", "--reason", reason)
    }
    try start.store.write(playState(chipsId, played: 2, finished: 2, day: "2026-12-05"))
    try start.store.write(playState(jazzId, played: 1, finished: 0, day: "2026-12-05"))
    try start.store.write(playState(newsId, played: 1, finished: 0, day: "2026-12-05"))
    let saturday = at(start, "2026-12-06T10:00:00Z")
    _ = await saturday.run("remove", "jazz")
    _ = await saturday.run("remove", "deep")
    return at(start, "2026-12-07T12:00:00Z")
}

@Suite struct SuggestionsCommandTests {
    @Test func everySuggestionHasItsOutcome() async throws {
        let world = try await storyWorld()
        let output = try decode(CLI.SuggestionsOutput.self, await world.run("suggestions", "--json"))
        let outcome = Dictionary(uniqueKeysWithValues: output.suggestions.map { ($0.id, $0.outcome) })
        #expect(outcome == [
            chipsId: .keptListened, newsId: .keptStarted, radioId: .untried,
            jazzId: .removedAfterTrying, deepId: .removedUntried,
        ])
        #expect(output.untried == 1)
        #expect(output.maxUntried == 5)
        #expect(output.weeklyMayAdd == 4)
    }

    @Test func aRowCarriesTheCountsTheReasonAndTheDays() async throws {
        let world = try await storyWorld()
        let output = try decode(CLI.SuggestionsOutput.self, await world.run("suggestions", "--json"))
        let chips = try #require(output.suggestions.first { $0.id == chipsId })
        #expect(chips == CLI.SuggestionRow(
            id: chipsId, title: "Chip Wars Weekly", route: .onDemand,
            reason: "Dense like Model Talk.", likeId: modelId, likeTitle: "Model Talk",
            suggestedAt: date("2026-12-04T09:00:00Z"), outcome: .keptListened,
            started: 2, finished: 2, lastPlayedAt: date("2026-12-05T21:00:00Z")))
        let jazz = try #require(output.suggestions.first { $0.id == jazzId })
        #expect(jazz.removedAt == date("2026-12-06T10:00:00Z"))
        #expect(jazz.started == 1 && jazz.finished == 0)
        #expect(!output.suggestions.contains { $0.id == modelId })
    }

    @Test func textHasOneBlockPerSuggestionAndTheCountLine() async throws {
        let world = try makeWorld(routes: [
            modelUrl: feedResponse(), jazzUrl: feedResponse(title: "Jazz Hour"),
        ])
        _ = await world.run("add", modelUrl)
        _ = await world.run("add", jazzUrl, "--suggest", "weekly", "--reason", "Calm host.",
                            "--like", "model")
        try world.store.write(playState(jazzId, played: 1, finished: 0, day: "2026-12-03"))
        _ = await world.run("remove", "jazz")
        let result = await world.run("suggestions")
        #expect(result.exitCode == 0)
        #expect(result.stdout == """
            Jazz Hour (\(jazzId))
              weekly, added 2026-12-03, like Model Talk
              reason: Calm host.
              outcome: removedAfterTrying; 1 started, 0 finished, last played 2026-12-03
              removed 2026-12-03

            untried: 0 of at most 5, so the weekly run may add 5.
            """)
    }

    @Test func noSuggestionsSaysSo() async throws {
        let result = try await makeWorld().run("suggestions")
        #expect(result.exitCode == 0)
        #expect(result.stdout == """
            No suggestions recorded yet.

            untried: 0 of at most 5, so the weekly run may add 5.
            """)
    }

    @Test func untriedSuggestionsLowerWhatTheWeeklyRunMayAdd() async throws {
        let routes = Dictionary(uniqueKeysWithValues: (1...6).map { index in
            ("https://example.com/s\(index).xml", feedResponse(title: "Show \(index)"))
        })
        let world = try makeWorld(routes: routes)
        for index in 1...6 {
            _ = await world.run("add", "https://example.com/s\(index).xml",
                                "--suggest", "weekly", "--reason", "Try it.")
        }
        let output = try decode(CLI.SuggestionsOutput.self, await world.run("suggestions", "--json"))
        #expect(output.untried == 6)
        #expect(output.weeklyMayAdd == 0)
    }

    @Test func itFetchesFirstAndNamesAStateStillInICloud() async throws {
        let cloud = FakeCloud(placeholders: ["state/\(chipsId).json"])
        let world = try await storyWorld(cloud: cloud)
        let before = cloud.fetches
        let result = await world.run("suggestions", "--json")
        #expect(cloud.fetches == before + 1)
        #expect(result.stderr == "note: not downloaded from iCloud yet: Chip Wars Weekly. "
            + "This answer may be old; run the command again in a minute.")
        let output = try decode(CLI.SuggestionsOutput.self, result)
        let chips = try #require(output.suggestions.first { $0.id == chipsId })
        #expect(chips.stateNotDownloaded == true)
        #expect(chips.outcome == .untried)
        #expect(output.suggestions.first { $0.id == radioId }?.stateNotDownloaded == nil)
    }

    @Test func aDamagedJournalStopsTheCommand() async throws {
        let world = try await storyWorld()
        try Data("{ nope".utf8).write(to: try #require(world.env.home).journal)
        let result = await world.run("suggestions")
        #expect(result.exitCode == 1)
        #expect(result.stderr.hasPrefix("error: the journal at "))
        #expect(result.stdout.isEmpty)
    }

    @Test func aMissingFolderExitsWithTwo() async throws {
        #expect(await (try makeWorld(createFolder: false)).run("suggestions").exitCode == 2)
        #expect(await (try makeWorld(createFolder: false)).run("removed").exitCode == 2)
    }
}

@Suite struct RemovedCommandTests {
    @Test func listsEveryShowThatLeftWithWhatWasPlayed() async throws {
        let world = try await storyWorld()
        try FileManager.default.removeItem(
            at: world.env.folder.shows.appendingPathComponent("\(modelId).json"))
        let rows = try decode([CLI.RemovedRow].self, await world.run("removed", "--json"))
        #expect(rows.map(\.id) == [modelId, deepId, jazzId])
        #expect(rows[0].route == nil)
        #expect(rows[0].addedBy == .agent)
        #expect(rows[0].removedAt == date("2026-12-07T12:00:00Z"))
        #expect(rows[2] == CLI.RemovedRow(
            id: jazzId, title: "Jazz Hour", feedUrl: jazzUrl, addedBy: .agent, route: .weekly,
            removedAt: date("2026-12-06T10:00:00Z"), timesRemoved: 1, started: 1, finished: 0,
            lastPlayedAt: date("2026-12-05T20:00:00Z")))
    }

    @Test func aShowThatCameBackIsStillListed() async throws {
        let world = try await storyWorld()
        _ = await world.run("add", deepUrl)
        let rows = try decode([CLI.RemovedRow].self, await world.run("removed", "--json"))
        let deep = try #require(rows.first { $0.id == deepId })
        #expect(deep.backOnListSince == date("2026-12-07T12:00:00Z"))
    }

    @Test func textOutput() async throws {
        let world = try await storyWorld()
        let result = await world.run("removed")
        #expect(result.stdout == """
            Deep Dives (\(deepId))
              removed 2026-12-06, added by agent, weekly suggestion
              listened before: 0 started, 0 finished

            Jazz Hour (\(jazzId))
              removed 2026-12-06, added by agent, weekly suggestion
              listened before: 1 started, 0 finished, last played 2026-12-05
            """)
    }

    @Test func nothingRemovedSaysSo() async throws {
        let result = try await makeWorld().run("removed")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "No show has left the list.")
    }
}
