import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private func card(_ id: String, _ title: String, addedAt: String = "2026-12-03T12:00:00Z") -> ShowCard {
    ShowCard(id: id, feedUrl: "https://example.com/\(id).xml", title: title,
             addedAt: date(addedAt), addedBy: .agent)
}

private let model = card("aaaaaaaaaaaa", "Model Talk", addedAt: "2026-12-01T12:00:00Z")
private let chips = card("bbbbbbbbbbbb", "Chip Wars Weekly")
private let monday = date("2026-12-07T12:00:00Z")
private let tuesday = date("2026-12-08T12:00:00Z")

/// Runs `reconcile` with every card present unless `present` says otherwise, and returns
/// whether it changed anything. (`#expect` cannot call a mutating method itself.)
private func reconcile(
    _ journal: inout Journal, _ cards: [ShowCard], present: Set<String>? = nil,
    complete: Bool = true, at now: Date
) -> Bool {
    journal.reconcile(
        cards: cards, presentIds: present ?? Set(cards.map(\.id)), listingIsComplete: complete,
        now: now)
}

@Suite struct ReconcileTests {
    @Test func recordsEveryNewCardOldestFirst() {
        var journal = Journal()
        let changed = reconcile(&journal, [chips, model], at: monday)
        #expect(changed)
        #expect(journal.shows.map(\.id) == ["aaaaaaaaaaaa", "bbbbbbbbbbbb"])
        #expect(journal.shows[0] == JournalEntry(
            id: "aaaaaaaaaaaa", title: "Model Talk", feedUrl: "https://example.com/aaaaaaaaaaaa.xml",
            addedBy: .agent, firstSeenAt: monday))
    }

    @Test func nothingChangesTheSecondTime() {
        var journal = Journal()
        _ = reconcile(&journal, [model], at: monday)
        let before = journal
        let changed = reconcile(&journal, [model], at: tuesday)
        #expect(!changed)
        #expect(journal == before)
    }

    @Test func aMissingCardIsMarkedRemovedToday() {
        var journal = Journal()
        _ = reconcile(&journal, [model, chips], at: monday)
        let changed = reconcile(&journal, [model], at: tuesday)
        #expect(changed)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.removals == [Removal(removedAt: tuesday)])
        #expect(journal.entry(id: "aaaaaaaaaaaa")?.removals == [])
        // Still gone the next day: still one removal, with its first date.
        let again = reconcile(&journal, [model], at: date("2026-12-09T12:00:00Z"))
        #expect(!again)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.removals == [Removal(removedAt: tuesday)])
    }

    @Test func nothingIsMarkedRemovedWhileTheListingIsIncomplete() {
        var journal = Journal()
        _ = reconcile(&journal, [model, chips], at: monday)
        let changed = reconcile(&journal, [model], complete: false, at: tuesday)
        #expect(!changed)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.isOnList == true)
    }

    @Test func aDamagedOrPlaceholderCardCountsAsPresent() {
        var journal = Journal()
        _ = reconcile(&journal, [model, chips], at: monday)
        let changed = reconcile(
            &journal, [model], present: ["aaaaaaaaaaaa", "bbbbbbbbbbbb"], at: tuesday)
        #expect(!changed)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.isOnList == true)
    }

    @Test func anEmptyFolderMarksNothing() {
        var journal = Journal()
        _ = reconcile(&journal, [model], at: monday)
        let changed = reconcile(&journal, [], at: tuesday)
        #expect(!changed)
        #expect(journal.entry(id: "aaaaaaaaaaaa")?.isOnList == true)
    }

    @Test func aReturningCardClosesTheRemovalAndKeepsIt() throws {
        var journal = Journal()
        _ = reconcile(&journal, [model, chips], at: monday)
        _ = reconcile(&journal, [model], at: tuesday)
        let thursday = date("2026-12-10T12:00:00Z")
        let changed = reconcile(&journal, [model, chips], at: thursday)
        #expect(changed)
        let show = try #require(journal.entry(id: "bbbbbbbbbbbb"))
        #expect(show.isOnList && show.wasEverRemoved)
        #expect(show.removals == [Removal(removedAt: tuesday, returnedAt: thursday)])
    }

    @Test func aNewTitleOrFeedIsKept() {
        var journal = Journal()
        _ = reconcile(&journal, [model], at: monday)
        var moved = model
        moved.feedUrl = "https://new.example.com/feed.xml"
        moved.title = "Model Talk Weekly"
        let changed = reconcile(&journal, [moved], at: tuesday)
        #expect(changed)
        #expect(journal.shows[0].feedUrl == "https://new.example.com/feed.xml")
        #expect(journal.shows[0].title == "Model Talk Weekly")
        #expect(journal.shows[0].firstSeenAt == monday)
    }

    @Test func recordSuggestionAddsOrUpdatesTheEntry() {
        var journal = Journal()
        let first = Suggestion(route: .weekly, reason: "Calm.", suggestedAt: monday)
        journal.recordSuggestion(first, for: chips, now: monday)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.suggestion == first)
        journal.shows[0].removals = [Removal(removedAt: tuesday)]
        let again = Suggestion(route: .onDemand, reason: "Asked again.", suggestedAt: monday)
        let thursday = date("2026-12-10T12:00:00Z")
        journal.recordSuggestion(again, for: chips, now: thursday)
        #expect(journal.shows.count == 1)
        #expect(journal.shows[0].suggestion == again)
        #expect(journal.shows[0].removals == [Removal(removedAt: tuesday, returnedAt: thursday)])
    }
}

@Suite struct SuggestionRuleTests {
    @Test func theNumbers() {
        #expect(SuggestionRules.maxUntried == 5)
        #expect(SuggestionRules.finishedForListened == 2)
        #expect(SuggestionRules.staleAfterDays == 365)
        #expect(SuggestionRules.weeklyMayAdd(untried: 0) == 5)
        #expect(SuggestionRules.weeklyMayAdd(untried: 3) == 2)
        #expect(SuggestionRules.weeklyMayAdd(untried: 7) == 0)
    }

    @Test func outcomes() {
        #expect(SuggestionOutcome.of(onList: true, started: 2, finished: 2) == .keptListened)
        #expect(SuggestionOutcome.of(onList: true, started: 3, finished: 1) == .keptStarted)
        #expect(SuggestionOutcome.of(onList: true, started: 0, finished: 0) == .untried)
        #expect(SuggestionOutcome.of(onList: false, started: 1, finished: 0) == .removedAfterTrying)
        #expect(SuggestionOutcome.of(onList: false, started: 4, finished: 3) == .removedAfterTrying)
        #expect(SuggestionOutcome.of(onList: false, started: 0, finished: 0) == .removedUntried)
    }

    @Test func playCountsCountStartedAndFinishedSinceTheSuggestion() {
        let state = ShowState(showId: "bbbbbbbbbbbb", sort: .newestFirst, episodes: [
            EpisodeState(guid: "a", title: "Old play", positionSec: 600,
                         lastPlayedAt: date("2026-11-01T10:00:00Z")),
            EpisodeState(guid: "b", title: "Finished", positionSec: 3000,
                         lastPlayedAt: date("2026-12-08T10:00:00Z"),
                         finishedAt: date("2026-12-08T11:00:00Z")),
            EpisodeState(guid: "c", title: "Started", positionSec: 120,
                         lastPlayedAt: date("2026-12-09T10:00:00Z")),
            EpisodeState(guid: "d", title: "Marked unplayed", positionSec: 0),
            EpisodeState(guid: "e", title: "No date", positionSec: 60),
        ])
        #expect(PlayCounts.count(state, since: monday) == PlayCounts(
            started: 3, finished: 1, lastPlayedAt: date("2026-12-09T10:00:00Z")))
        #expect(PlayCounts.count(state).started == 4)
        #expect(PlayCounts.count(nil) == PlayCounts())
    }
}
