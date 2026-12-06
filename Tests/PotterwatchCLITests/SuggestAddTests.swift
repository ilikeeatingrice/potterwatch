import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let oldUrl = "https://example.com/old.xml"
private let modelId = ShowID.make(feedUrl: feedUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!
private let oldItems = [FeedItem(guid: "o-1", title: "The last one",
                                 pubDate: "Mon, 02 Dec 2024 10:00:00 +0000", duration: "3000")]

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

/// Model Talk on the list; Chip Wars Weekly and an old show can be added.
private func worldWithModelTalk(journal: Bool = true) async throws -> World {
    let world = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly"),
        oldUrl: feedResponse(title: "Old Times", items: oldItems),
    ], journal: journal)
    _ = await world.run("add", feedUrl)
    return world
}

private func later(_ world: World, _ now: String) -> World {
    var env = world.env
    let moment = date(now)
    env.now = { moment }
    return World(root: world.root, env: env)
}

@Suite struct SuggestAddTests {
    @Test func addsTheCardAndRecordsTheSuggestion() async throws {
        let world = try await worldWithModelTalk()
        let result = await world.run(
            "add", chipsUrl, "--suggest", "weekly", "--reason", "Calm and detailed, like Model Talk.",
            "--like", "model", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.AddOutput.self, result)
        #expect(output.status == "added")
        #expect(output.card.note == "Suggestion (weekly): Calm and detailed, like Model Talk.")
        #expect(output.card.addedBy == .agent)
        let expected = Suggestion(
            route: .weekly, reason: "Calm and detailed, like Model Talk.", likeId: modelId,
            suggestedAt: date("2026-12-03T12:00:00Z"))
        #expect(output.suggestion == expected)
        #expect(try world.journal.entry(id: chipsId)?.suggestion == expected)
        #expect(try world.store.loadCards().cards.count == 2)
    }

    @Test func textSaysTheSuggestionWasRecorded() async throws {
        let world = try await worldWithModelTalk()
        let result = await world.run("add", chipsUrl, "--suggest", "onDemand", "--reason", "Asked.")
        #expect(result.stdout == "Added: Chip Wars Weekly (\(chipsId)), 3 episodes in the feed. "
            + "Recorded as a suggestion (on demand).")
    }

    @Test func plainAddIsUnchangedAndRecordsNoSuggestion() async throws {
        let world = try await worldWithModelTalk()
        let result = await world.run("add", chipsUrl, "--json")
        #expect(!result.stdout.contains("suggestion"))
        #expect(try world.journal.entry(id: chipsId)?.suggestion == nil)
        #expect(try world.journal.entry(id: chipsId)?.addedBy == .agent)
    }

    @Test func aShowThatWasRemovedIsRefused() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl)
        _ = await later(world, "2026-12-05T09:00:00Z").run("remove", "chip")
        let result = await later(world, "2026-12-07T09:00:00Z").run(
            "add", chipsUrl, "--suggest", "weekly", "--reason", "Calm.")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "Chip Wars Weekly was removed from the list on 2026-12-05. "
            + "A removed show is not suggested again; add --again only if the owner asked for it.")
        #expect(try world.store.loadCards().cards.map(\.id) == [modelId])
    }

    @Test func aShowSuggestedBeforeIsRefused() async throws {
        let world = try makeWorld(routes: [chipsUrl: feedResponse(title: "Chip Wars Weekly")])
        let home = try #require(world.env.home)
        try JournalStore(home: home).save(Journal(shows: [JournalEntry(
            id: chipsId, title: "Chip Wars Weekly", feedUrl: chipsUrl, addedBy: .agent,
            firstSeenAt: date("2026-12-01T12:00:00Z"),
            suggestion: Suggestion(route: .weekly, reason: "Calm.",
                                   suggestedAt: date("2026-12-01T12:00:00Z")))]))
        let result = await world.run("add", chipsUrl, "--suggest", "onDemand", "--reason", "Asked.")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "Chip Wars Weekly was already suggested on 2026-12-01 (weekly). "
            + "A show is suggested once; add --again only if the owner asked for it.")
        #expect(try world.store.loadCards().cards.isEmpty)
    }

    @Test func againAddsItAndKeepsTheHistory() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl)
        _ = await later(world, "2026-12-05T09:00:00Z").run("remove", "chip")
        let result = await later(world, "2026-12-07T09:00:00Z").run(
            "add", chipsUrl, "--suggest", "onDemand", "--reason", "He asked for it back.", "--again")
        #expect(result.exitCode == 0)
        let show = try #require(try world.journal.entry(id: chipsId))
        #expect(show.isOnList)
        #expect(show.removals == [Removal(
            removedAt: date("2026-12-05T09:00:00Z"), returnedAt: date("2026-12-07T09:00:00Z"))])
        #expect(show.suggestion?.suggestedAt == date("2026-12-07T09:00:00Z"))
    }

    @Test func aPlainAddOfARemovedShowStillWorks() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl)
        _ = await world.run("remove", "chip")
        #expect(await world.run("add", chipsUrl).exitCode == 0)
    }

    @Test func aWeeklySuggestionMustHaveAnEpisodeFromTheLastYear() async throws {
        let world = try await worldWithModelTalk()
        let weekly = await world.run("add", oldUrl, "--suggest", "weekly", "--reason", "Calm.")
        #expect(weekly.exitCode == 1)
        #expect(weekly.stderr == "Old Times's newest episode is from 2024-12-02, more than 365 "
            + "days ago. The weekly run does not suggest it.")
        let onDemand = await world.run("add", oldUrl, "--suggest", "onDemand", "--reason", "Asked.")
        #expect(onDemand.exitCode == 0)
    }

    @Test func theOptionsMustFitTogether() async throws {
        let world = try await worldWithModelTalk()
        let cases: [([String], String)] = [
            (["add", chipsUrl, "--suggest", "monthly", "--reason", "x"],
             "--suggest is onDemand or weekly, not 'monthly'."),
            (["add", chipsUrl, "--suggest", "weekly"],
             "--suggest needs --reason \"<why it fits, and which of his shows it is like>\"."),
            (["add", chipsUrl, "--reason", "x"],
             "--reason, --like and --again work only together with --suggest."),
            (["add", chipsUrl, "--suggest", "weekly", "--reason", "x", "--note", "y"],
             "Use --reason with --suggest; the reason becomes the card's note."),
            (["add", chipsUrl, "--suggest", "weekly", "--reason", "x", "--like", "jazz"],
             "No show on the list matches 'jazz'. Run 'potterwatch list' to see the ids."),
            (["list", "--suggest", "weekly"],
             "--suggest, --reason, --like and --again work only with add and mark-suggestion."),
            (["history", "--again"],
             "--suggest, --reason, --like and --again work only with add and mark-suggestion."),
        ]
        for (arguments, message) in cases {
            let result = await CLI.run(arguments, env: world.env)
            #expect(result.exitCode == 1, "\(arguments)")
            #expect(result.stderr == message, "\(arguments)")
        }
        #expect(try world.store.loadCards().cards.map(\.id) == [modelId])
    }

    @Test func aDamagedJournalStopsASuggestionAndStaysAsItIs() async throws {
        let world = try await worldWithModelTalk()
        let file = try #require(world.env.home).journal
        let bytes = Data("{ nope".utf8)
        try bytes.write(to: file)
        let result = await world.run("add", chipsUrl, "--suggest", "weekly", "--reason", "Calm.")
        #expect(result.exitCode == 1)
        #expect(result.stderr.hasPrefix("error: the journal at \(file.path) cannot be used ("))
        #expect(try world.store.loadCards().cards.map(\.id) == [modelId])
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func aSuggestionNeedsAJournalFolder() async throws {
        let world = try await worldWithModelTalk(journal: false)
        let result = await world.run("add", chipsUrl, "--suggest", "weekly", "--reason", "Calm.")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "This command needs the journal, and no journal folder is set.")
    }
}

@Suite struct MarkSuggestionTests {
    @Test func marksAShowOnTheListAndLeavesTheCard() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl, "--note", "Agent recommendation (2026-12-03).")
        let cardFile = world.env.folder.shows.appendingPathComponent("\(chipsId).json")
        let bytes = try Data(contentsOf: cardFile)
        let result = await later(world, "2026-12-04T08:00:00Z").run(
            "mark-suggestion", chipsId, "--suggest", "weekly",
            "--reason", "Agent recommendation (2026-12-03).", "--like", modelId)
        #expect(result.exitCode == 0)
        #expect(result.stdout == "Marked: Chip Wars Weekly (\(chipsId)) as a suggestion (weekly).")
        #expect(try world.journal.entry(id: chipsId)?.suggestion == Suggestion(
            route: .weekly, reason: "Agent recommendation (2026-12-03).", likeId: modelId,
            suggestedAt: date("2026-12-03T12:00:00Z")))
        #expect(try Data(contentsOf: cardFile) == bytes)
    }

    @Test func aSecondMarkNeedsAgain() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl)
        _ = await world.run("mark-suggestion", "chip", "--suggest", "weekly", "--reason", "One.")
        let second = await world.run(
            "mark-suggestion", "chip", "--suggest", "onDemand", "--reason", "Two.")
        #expect(second.exitCode == 1)
        #expect(second.stderr == "Chip Wars Weekly is already recorded as a suggestion (weekly) "
            + "from 2026-12-03. Add --again to replace it.")
        let again = await world.run(
            "mark-suggestion", "chip", "--suggest", "onDemand", "--reason", "Two.", "--again",
            "--json")
        #expect(try decode(CLI.MarkOutput.self, again).suggestion.reason == "Two.")
        #expect(try world.journal.entry(id: chipsId)?.suggestion?.route == .onDemand)
    }

    @Test func needsAShowARouteAndAReason() async throws {
        let world = try await worldWithModelTalk()
        let none = await world.run("mark-suggestion", "--suggest", "weekly", "--reason", "x")
        #expect(none.stderr
            == "mark-suggestion needs one show: an id or a name that matches one show.")
        let bare = await world.run("mark-suggestion", "model")
        #expect(bare.exitCode == 1)
        #expect(bare.stderr
            == "mark-suggestion needs --suggest <onDemand|weekly> and --reason \"<text>\".")
    }
}
