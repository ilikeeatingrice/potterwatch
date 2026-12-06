import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct CardStoreTests {
    private func makeStore() throws -> CardStore {
        CardStore(folder: PotterwatchFolder(root: try tempFolder()))
    }

    private func card(_ id: String, title: String = "A") -> ShowCard {
        ShowCard(id: id, feedUrl: "https://example.com/\(id).xml", title: title,
                 addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent)
    }

    @Test func emptyFolderHasNoCards() throws {
        let store = try makeStore()
        let result = try store.loadCards()
        #expect(result.cards.isEmpty)
        #expect(result.problems.isEmpty)
    }

    @Test func missingRootThrowsFolderUnavailable() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("potterwatch-missing-\(UUID().uuidString)")
        let store = CardStore(folder: PotterwatchFolder(root: missing))
        #expect(!store.isAvailable)
        #expect(throws: FolderUnavailable()) { _ = try store.loadCards() }
    }

    @Test func writeThenLoadReturnsTheCard() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa", title: "First"))
        try store.write(card("bbbbbbbbbbbb", title: "Second"))
        let result = try store.loadCards()
        #expect(result.cards.map(\.title) == ["First", "Second"])
        #expect(store.card(id: "bbbbbbbbbbbb")?.title == "Second")
        #expect(store.card(id: "cccccccccccc") == nil)
    }

    @Test func cardFileIsNamedAfterTheIdInsideShows() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa"))
        let path = store.folder.shows.appendingPathComponent("aaaaaaaaaaaa.json").path
        #expect(FileManager.default.fileExists(atPath: path))
    }

    @Test func writingTwiceReplacesTheCard() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa", title: "Old"))
        try store.write(card("aaaaaaaaaaaa", title: "New"))
        #expect(try store.loadCards().cards.map(\.title) == ["New"])
    }

    @Test func writeRejectsAnIdThatIsNotTwelveHexCharacters() throws {
        let store = try makeStore()
        #expect(throws: InvalidShowID(id: "../escape")) {
            try store.write(card("../escape"))
        }
    }

    @Test func removeDeletesTheCardAndReportsWhetherItExisted() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa"))
        #expect(try store.removeCard(id: "aaaaaaaaaaaa") == true)
        #expect(try store.removeCard(id: "aaaaaaaaaaaa") == false)
        #expect(try store.loadCards().cards.isEmpty)
    }

    @Test func damagedAndUnknownVersionFilesAreSkippedAndReported() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa", title: "Good"))
        try Data("{ not json".utf8)
            .write(to: store.folder.shows.appendingPathComponent("bbbbbbbbbbbb.json"))
        try Data(#"{"v": 2, "id": "cccccccccccc"}"#.utf8)
            .write(to: store.folder.shows.appendingPathComponent("cccccccccccc.json"))
        try Data("ignore me".utf8)
            .write(to: store.folder.shows.appendingPathComponent("notes.txt"))

        let result = try store.loadCards()
        #expect(result.cards.map(\.title) == ["Good"])
        #expect(result.problems.count == 2)
        #expect(result.problems.contains(.unknownVersion(file: "cccccccccccc.json", version: 2)))
        #expect(result.problems.contains { problem in
            if case .unreadable(let file, _) = problem { return file == "bbbbbbbbbbbb.json" }
            return false
        })
        #expect(result.problems.map(\.file).sorted() == ["bbbbbbbbbbbb.json", "cccccccccccc.json"])
    }

    @Test func statesRoundTrip() throws {
        let store = try makeStore()
        let state = ShowState(
            showId: "aaaaaaaaaaaa", sort: .oldestFirst, unplayedOnly: true,
            episodes: [EpisodeState(guid: "g1", title: "One", positionSec: 42)]
        )
        try store.write(state)
        #expect(try store.loadStates().states == [state])
        #expect(store.state(id: "aaaaaaaaaaaa") == state)
        #expect(FileManager.default.fileExists(
            atPath: store.folder.state.appendingPathComponent("aaaaaaaaaaaa.json").path))
    }

    #if os(macOS)
    @Test func resolveUsesTheOverrideWhenSet() {
        let folder = PotterwatchFolder.resolve(
            environment: ["POTTERWATCH_DIR": "/tmp/pw-override"],
            home: URL(fileURLWithPath: "/home/someone")
        )
        #expect(folder.root.path == "/tmp/pw-override")
    }

    @Test func resolveFallsBackToTheICloudFolder() {
        let folder = PotterwatchFolder.resolve(
            environment: [:], home: URL(fileURLWithPath: "/home/someone")
        )
        #expect(folder.root.path ==
            "/home/someone/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents")
    }
    #endif
}
