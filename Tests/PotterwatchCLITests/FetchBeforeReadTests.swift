import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let modelId = ShowID.make(feedUrl: feedUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!
private let note = "note: not downloaded from iCloud yet: Model Talk. "
    + "This answer may be old; run the command again in a minute."

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

/// Model Talk and Chip Wars Weekly on the list, each with one played episode, read through
/// `cloud`.
private func worldWithHistory(_ cloud: FakeCloud) async throws -> World {
    let chipItems = [FeedItem(guid: "cw-9", title: "Who builds the next fab",
                              pubDate: "Wed, 02 Dec 2026 09:00:00 +0000", duration: "2800")]
    let world = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly", items: chipItems),
    ], cloud: cloud)
    _ = await world.run("add", feedUrl)
    _ = await world.run("add", chipsUrl)
    try world.store.write(ShowState(showId: modelId, sort: .newestFirst, episodes: [
        EpisodeState(guid: "ep-213", title: "Small models keep winning",
                     durationSec: 3260, positionSec: 1872,
                     lastPlayedAt: date("2026-12-03T09:00:00Z")),
    ]))
    try world.store.write(ShowState(showId: chipsId, sort: .newestFirst, episodes: [
        EpisodeState(guid: "cw-8", title: "The lithography race", durationSec: 2700,
                     positionSec: 2700, lastPlayedAt: date("2026-12-02T20:00:00Z"),
                     finishedAt: date("2026-12-02T21:00:00Z")),
    ]))
    return world
}

@Suite struct FetchBeforeReadTests {
    @Test func everyCommandThatReadsPhoneFilesFetchesOnce() async throws {
        let cloud = FakeCloud()
        let world = try await worldWithHistory(cloud)
        #expect(cloud.fetches == 0)
        for command in [["list"], ["history"], ["new"], ["episodes", "model"]] {
            let before = cloud.fetches
            let result = await CLI.run(command, env: world.env)
            #expect(result.exitCode == 0)
            #expect(cloud.fetches == before + 1)
        }
    }

    @Test func theFetchFlagReachesTheFetch() async throws {
        let cloud = FakeCloud()
        let world = try await worldWithHistory(cloud)
        _ = await world.run("history")
        _ = await world.run("history", "--fetch")
        _ = await world.run("list", "--fetch", "--json")
        #expect(cloud.forces == [false, true, true])
        #expect(try Arguments.parse(["history", "--fetch"]).fetch)
    }

    @Test func addAndRemoveDoNotFetch() async throws {
        let cloud = FakeCloud()
        let world = try await worldWithHistory(cloud)
        _ = await world.run("remove", "chip")
        #expect(cloud.fetches == 0)
    }

    @Test func aMissingFolderExitsWithTwoBeforeAnyFetch() async throws {
        let cloud = FakeCloud()
        let world = try makeWorld(createFolder: false, cloud: cloud)
        #expect(await world.run("history").exitCode == 2)
        #expect(cloud.fetches == 0)
    }

    @Test func aFileThatArrivesDuringTheFetchIsRead() async throws {
        let path = "state/\(modelId).json"
        let cloud = FakeCloud(placeholders: [path], arriveOnFetch: [path])
        let world = try await worldWithHistory(cloud)
        let result = await world.run("history", "--json")
        #expect(result.stderr.isEmpty)
        #expect(try decode([CLI.HistoryRow].self, result).map(\.guid) == ["ep-213", "cw-8"])
    }

    @Test func historySaysWhichShowIsMissingInOneLine() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let result = await world.run("history")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "2026-12-02  finished  Chip Wars Weekly — The lithography race")
        #expect(result.stderr == note)
    }

    @Test func historyJsonCarriesTheMissingShowAsARow() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let rows = try decode([CLI.HistoryRow].self, await world.run("history", "--json"))
        #expect(rows.map(\.guid) == ["cw-8", ""])
        #expect(rows[1] == CLI.HistoryRow(
            showId: modelId, showTitle: "Model Talk", guid: "", title: "",
            status: "notDownloaded", positionSec: 0, durationSec: nil,
            lastPlayedAt: nil, finishedAt: nil))
        let other = try decode([CLI.HistoryRow].self,
                               await world.run("history", "--show", "chip", "--json"))
        #expect(other.map(\.status) == ["finished"])
    }

    @Test func listMarksTheShowWhoseStateFileIsMissing() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let result = await world.run("list", "--json")
        #expect(result.stderr == note)
        let rows = try decode([CLI.ListRow].self, result)
        #expect(rows.first { $0.id == modelId }?.stateNotDownloaded == true)
        #expect(rows.first { $0.id == chipsId }?.stateNotDownloaded == nil)
    }

    @Test func aCardStillInICloudIsNamedByIdAndNotRead() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["shows/\(chipsId).json"]))
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(!result.stdout.contains("Chip Wars Weekly"))
        #expect(result.stderr == "note: not downloaded from iCloud yet: show \(chipsId). "
            + "This answer may be old; run the command again in a minute.")
    }

    @Test func episodesMarksProgressThatMayBeOld() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let result = await world.run("episodes", "model", "--json")
        #expect(result.stderr == note)
        let rows = try decode([CLI.EpisodeRow].self, result)
        #expect(rows.map(\.stateNotDownloaded) == [true, true, true])
        #expect(rows.map(\.positionSec) == [0, 0, 0])
    }

    @Test func newNamesTheShowsWithMissingFiles() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let result = await world.run("new", "--json")
        #expect(result.stderr == note)
        let output = try decode(CLI.NewOutput.self, result)
        #expect(output.notDownloaded == [modelId])
        #expect(output.episodes.map(\.guid) == ["ep-214", "cw-9"])
    }

    @Test func withEverythingHereTheJsonHasNoNewFields() async throws {
        let world = try await worldWithHistory(FakeCloud())
        for command in [["list", "--json"], ["history", "--json"], ["new", "--json"],
                        ["episodes", "model", "--json"]] {
            let result = await CLI.run(command, env: world.env)
            #expect(result.stderr.isEmpty)
            #expect(!result.stdout.contains("otDownloaded"))
        }
    }
}
