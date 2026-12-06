import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let modelId = ShowID.make(feedUrl: feedUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!
private let noon = date("2026-12-03T12:00:00Z")

/// Model Talk and Chip Wars Weekly on the list.
private func worldWithTwoShows(
    cloud: any CloudAccess = LocalFolderAccess(), journal: Bool = true
) async throws -> World {
    let world = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly"),
    ], cloud: cloud, journal: journal)
    _ = await world.run("add", feedUrl)
    _ = await world.run("add", chipsUrl)
    return world
}

/// The same folder and home, with the clock at `now`.
private func later(_ world: World, _ now: String) -> World {
    var env = world.env
    let moment = date(now)
    env.now = { moment }
    return World(root: world.root, env: env)
}

@Suite struct JournalReconcileTests {
    @Test func everyShowOnTheListIsRecorded() async throws {
        let world = try await worldWithTwoShows()
        let journal = try world.journal
        #expect(journal.shows.map(\.id) == [modelId, chipsId])
        #expect(journal.shows[0] == JournalEntry(
            id: modelId, title: "Model Talk", feedUrl: feedUrl, addedBy: .agent, firstSeenAt: noon))
        #expect(journal.shows.allSatisfy { $0.suggestion == nil && $0.removals.isEmpty })
    }

    @Test func aCardThePhoneAddedIsRecordedAsThePhones() async throws {
        let world = try makeWorld()
        try world.store.write(ShowCard(
            id: "cccccccccccc", feedUrl: "https://example.com/c.xml", title: "Phone Show",
            addedAt: date("2026-12-02T08:00:00Z"), addedBy: .phone))
        _ = await world.run("list")
        #expect(try world.journal.entry(id: "cccccccccccc")?.addedBy == .phone)
    }

    @Test func removeMarksTheShowRemovedNow() async throws {
        let world = try await worldWithTwoShows()
        _ = await later(world, "2026-12-05T09:30:00Z").run("remove", "chip")
        let show = try #require(try world.journal.entry(id: chipsId))
        #expect(show.removedAt == date("2026-12-05T09:30:00Z"))
        #expect(try world.journal.entry(id: modelId)?.isOnList == true)
    }

    @Test func aCardRemovedOnThePhoneIsMarkedAtTheNextRead() async throws {
        let world = try await worldWithTwoShows()
        try FileManager.default.removeItem(
            at: world.env.folder.shows.appendingPathComponent("\(chipsId).json"))
        _ = await later(world, "2026-12-06T07:00:00Z").run("history")
        #expect(try world.journal.entry(id: chipsId)?.removedAt == date("2026-12-06T07:00:00Z"))
    }

    @Test func nothingIsMarkedWhileACardIsStillInICloud() async throws {
        let cloud = FakeCloud(placeholders: ["shows/\(modelId).json"])
        let world = try await worldWithTwoShows(cloud: cloud)
        try FileManager.default.removeItem(
            at: world.env.folder.shows.appendingPathComponent("\(chipsId).json"))
        _ = await world.run("list")
        #expect(try world.journal.entry(id: chipsId)?.isOnList == true)
        // A placeholder is never read, so Model Talk is not in the journal yet.
        #expect(try world.journal.entry(id: modelId) == nil)
    }

    @Test func aReturningCardClearsTheMarkAndKeepsTheHistory() async throws {
        let world = try await worldWithTwoShows()
        _ = await later(world, "2026-12-05T09:30:00Z").run("remove", "chip")
        _ = await later(world, "2026-12-07T10:00:00Z").run("add", chipsUrl)
        let show = try #require(try world.journal.entry(id: chipsId))
        #expect(show.isOnList)
        #expect(show.removals == [Removal(
            removedAt: date("2026-12-05T09:30:00Z"), returnedAt: date("2026-12-07T10:00:00Z"))])
    }

    @Test func aDamagedJournalIsNeverOverwritten() async throws {
        let world = try await worldWithTwoShows()
        let file = try #require(world.env.home).journal
        let bytes = Data("{ nope".utf8)
        try bytes.write(to: file)
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("Chip Wars Weekly"))
        #expect(result.stderr.hasPrefix("warning: the journal at \(file.path) cannot be used ("))
        #expect(result.stderr.hasSuffix("Move the file away to start a new journal."))
        _ = await world.run("remove", "chip")
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func theOutputIsTheSameWithAndWithoutAJournal() async throws {
        let with = try await worldWithTwoShows()
        let without = try await worldWithTwoShows(journal: false)
        for world in [with, without] {
            try world.store.write(ShowState(showId: modelId, sort: .newestFirst, episodes: [
                EpisodeState(guid: "ep-213", title: "Small models keep winning",
                             durationSec: 3260, positionSec: 1872,
                             lastPlayedAt: date("2026-12-03T09:00:00Z")),
            ]))
        }
        for command in [["list"], ["list", "--json"], ["history"], ["history", "--json"],
                        ["new", "--json"], ["episodes", "model"], ["remove", "chip", "--json"]] {
            let one = await CLI.run(command, env: with.env)
            let other = await CLI.run(command, env: without.env)
            #expect(one == other, "\(command)")
        }
        let doctorWith = await with.run("doctor")
        let doctorWithout = await without.run("doctor")
        #expect(doctorWith.stdout.replacingOccurrences(of: with.root.path, with: "<folder>")
            == doctorWithout.stdout.replacingOccurrences(of: without.root.path, with: "<folder>"))
    }

    @Test func aMissingFolderWritesNoJournal() async throws {
        let world = try makeWorld(createFolder: false)
        #expect(await world.run("list").exitCode == 2)
        #expect(await world.run("doctor").exitCode == 2)
        let home = try #require(world.env.home)
        #expect(!FileManager.default.fileExists(atPath: home.journal.path))
    }
}
