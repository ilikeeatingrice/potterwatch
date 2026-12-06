import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private func entry(_ id: String, title: String = "Model Talk") -> JournalEntry {
    JournalEntry(
        id: id, title: title, feedUrl: "https://example.com/\(id).xml", addedBy: .agent,
        firstSeenAt: date("2026-12-03T12:00:00Z"))
}

@Suite struct JournalTests {
    @Test func homeIsTheOverrideOrApplicationSupport() {
        let override = PotterwatchHome.resolve(
            environment: ["POTTERWATCH_HOME": "/tmp/pw-home"],
            home: URL(fileURLWithPath: "/home/someone"))
        #expect(override.root.path == "/tmp/pw-home")
        let standard = PotterwatchHome.resolve(
            environment: ["POTTERWATCH_HOME": ""], home: URL(fileURLWithPath: "/home/someone"))
        #expect(standard.root.path
            == "/home/someone/Library/Application Support/app.potterwatch.cli")
        #expect(standard.journal.lastPathComponent == "journal.json")
        #expect(standard.taste.lastPathComponent == "TASTE.md")
        #expect(standard.weekly.lastPathComponent == "weekly")
    }

    @Test func aMissingJournalIsEmpty() throws {
        let store = JournalStore(home: PotterwatchHome(root: try tempFolder()))
        #expect(try store.load() == Journal())
    }

    @Test func saveThenLoadRoundTripsAndCreatesTheFolder() throws {
        let root = try tempFolder().appendingPathComponent("not-yet", isDirectory: true)
        let store = JournalStore(home: PotterwatchHome(root: root))
        var removed = entry("bbbbbbbbbbbb", title: "Chip Wars Weekly")
        removed.suggestion = Suggestion(
            route: .weekly, reason: "Like Model Talk.", likeId: "aaaaaaaaaaaa",
            suggestedAt: date("2026-12-03T12:00:00Z"))
        removed.removals = [Removal(removedAt: date("2026-12-05T08:00:00Z"))]
        let journal = Journal(shows: [entry("aaaaaaaaaaaa"), removed])
        try store.save(journal)
        #expect(try store.load() == journal)
        let text = try String(contentsOf: store.home.journal, encoding: .utf8)
        #expect(text.contains("\"v\" : 1"))
        #expect(text.contains("\"route\" : \"weekly\""))
        #expect(!text.contains("isOnList"))
    }

    @Test func removedAtIsTheOpenRemovalOnly() {
        var show = entry("aaaaaaaaaaaa")
        #expect(show.isOnList && !show.wasEverRemoved && show.removedAt == nil)
        show.removals = [Removal(removedAt: date("2026-12-05T08:00:00Z"))]
        #expect(show.removedAt == date("2026-12-05T08:00:00Z"))
        #expect(!show.isOnList && show.wasEverRemoved)
        show.removals[0].returnedAt = date("2026-12-06T08:00:00Z")
        #expect(show.isOnList && show.wasEverRemoved && show.removedAt == nil)
    }

    @Test func findsAnEntryByIdOrByTheSameFeed() {
        let journal = Journal(shows: [entry("aaaaaaaaaaaa")])
        #expect(journal.entry(id: "aaaaaaaaaaaa")?.title == "Model Talk")
        #expect(journal.entry(id: "ffffffffffff", feedUrl: "HTTPS://EXAMPLE.com/aaaaaaaaaaaa.xml/")?.id
            == "aaaaaaaaaaaa")
        #expect(journal.entry(id: "ffffffffffff", feedUrl: "https://example.com/other.xml") == nil)
    }

    @Test func aDamagedJournalIsReportedAndLeftAsItIs() throws {
        let store = JournalStore(home: PotterwatchHome(root: try tempFolder()))
        let bytes = Data("{ nope".utf8)
        try bytes.write(to: store.home.journal)
        #expect(throws: JournalDamaged.self) { _ = try store.load() }
        #expect(try Data(contentsOf: store.home.journal) == bytes)
    }

    @Test func anUnknownVersionIsReported() throws {
        let store = JournalStore(home: PotterwatchHome(root: try tempFolder()))
        try Data(#"{"v": 2, "shows": []}"#.utf8).write(to: store.home.journal)
        #expect(throws: JournalDamaged(path: store.home.journal.path, reason: "unknown version 2")) {
            _ = try store.load()
        }
    }

    @Test func theDamagedMessageSaysWhatToDo() {
        let damaged = JournalDamaged(path: "/x/journal.json", reason: "unknown version 2")
        #expect(damaged.message == "the journal at /x/journal.json cannot be used (unknown "
            + "version 2). It was left as it is and is not being updated, so suggestions and "
            + "removals are not recorded. Move the file away to start a new journal.")
    }
}
