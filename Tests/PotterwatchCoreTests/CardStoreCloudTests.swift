import Foundation
import Testing
@testable import PotterwatchCore

/// Counts calls from the store's seams. The store calls them on the test's own thread.
private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _writes = 0
    private var _pauses: [TimeInterval] = []
    var writes: Int { lock.withLock { _writes } }
    var pauses: [TimeInterval] { lock.withLock { _pauses } }
    /// Returns the number of this write, starting at 1.
    func countWrite() -> Int { lock.withLock { _writes += 1; return _writes } }
    func countPause(_ seconds: TimeInterval) { lock.withLock { _pauses.append(seconds) } }
}

private let deadlock = NSError(
    domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
    userInfo: [NSUnderlyingErrorKey: POSIXError(.EDEADLK) as NSError])

/// "state/aaaaaaaaaaaa.json" for a file in the Potterwatch folder.
private func relative(_ url: URL) -> String {
    url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
}

/// A status where the files named (relative paths) are placeholders or carry an upload problem.
private func fakeStatus(
    placeholders: Set<String> = [], uploadProblems: [String: CloudUploadProblem] = [:]
) -> CloudStatusReader {
    CloudStatusReader(
        isDownloaded: { !placeholders.contains(relative($0)) },
        uploadProblem: { uploadProblems[relative($0)] })
}

private func card(_ id: String, title: String) -> ShowCard {
    ShowCard(id: id, feedUrl: "https://example.com/\(id).xml", title: title,
             addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent)
}

@Suite struct CardStoreCloudTests {
    @Test func aPlaceholderStateFileIsSkippedAndNamed() throws {
        let root = try tempFolder()
        let writer = CardStore(folder: PotterwatchFolder(root: root))
        try writer.write(ShowState(showId: "aaaaaaaaaaaa", sort: .newestFirst))
        try writer.write(ShowState(showId: "bbbbbbbbbbbb", sort: .newestFirst))

        let store = CardStore(
            folder: PotterwatchFolder(root: root),
            status: fakeStatus(placeholders: ["state/bbbbbbbbbbbb.json"]))
        let loaded = try store.loadStates()
        #expect(loaded.states.map(\.showId) == ["aaaaaaaaaaaa"])
        #expect(loaded.problems.isEmpty)
        #expect(store.state(id: "bbbbbbbbbbbb") == nil)
        #expect(store.notDownloaded().states == ["bbbbbbbbbbbb"])
        #expect(store.notDownloaded().cards.isEmpty)
    }

    @Test func aPlaceholderCardIsSkippedAndNamed() throws {
        let root = try tempFolder()
        let writer = CardStore(folder: PotterwatchFolder(root: root))
        try writer.write(card("aaaaaaaaaaaa", title: "Here"))
        try writer.write(card("cccccccccccc", title: "Still in iCloud"))

        let store = CardStore(
            folder: PotterwatchFolder(root: root),
            status: fakeStatus(placeholders: ["shows/cccccccccccc.json"]))
        #expect(try store.loadCards().cards.map(\.title) == ["Here"])
        #expect(store.card(id: "cccccccccccc") == nil)
        #expect(store.notDownloaded().cards == ["cccccccccccc"])
    }

    @Test func aPlainFolderHasNothingWaiting() throws {
        let store = CardStore(folder: PotterwatchFolder(root: try tempFolder()))
        try store.write(card("aaaaaaaaaaaa", title: "Here"))
        #expect(store.notDownloaded().cards.isEmpty)
        #expect(store.notDownloaded().states.isEmpty)
        #expect(store.cardUploadProblems().isEmpty)
    }

    @Test func cardUploadProblemsAreKeyedByShowId() throws {
        let root = try tempFolder()
        let writer = CardStore(folder: PotterwatchFolder(root: root))
        try writer.write(card("aaaaaaaaaaaa", title: "Stuck"))
        try writer.write(card("bbbbbbbbbbbb", title: "Fine"))

        let store = CardStore(
            folder: PotterwatchFolder(root: root),
            status: fakeStatus(uploadProblems: ["shows/aaaaaaaaaaaa.json": .quotaExceeded]))
        #expect(store.cardUploadProblems() == ["aaaaaaaaaaaa": .quotaExceeded])
    }

    @Test func rewriteCardWritesTheSameBytesAsANewFile() throws {
        let store = CardStore(folder: PotterwatchFolder(root: try tempFolder()))
        try store.write(card("aaaaaaaaaaaa", title: "Stuck"))
        let url = store.folder.shows.appendingPathComponent("aaaaaaaaaaaa.json")
        let before = try Data(contentsOf: url)
        let inodeBefore = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber]
            as? Int

        #expect(try store.rewriteCard(id: "aaaaaaaaaaaa"))
        let inodeAfter = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber]
            as? Int
        #expect(try Data(contentsOf: url) == before)
        #expect(inodeAfter != inodeBefore)
        #expect(try store.rewriteCard(id: "bbbbbbbbbbbb") == false)
    }

    @Test func aDeadlockedWriteIsTriedAgainUntilItWorks() throws {
        let recorder = Recorder()
        let store = CardStore(
            folder: PotterwatchFolder(root: try tempFolder()), status: .live,
            writeFile: { data, url in
                if recorder.countWrite() <= 2 { throw deadlock }
                try data.write(to: url, options: .atomic)
            },
            pause: { recorder.countPause($0) })
        try store.write(card("aaaaaaaaaaaa", title: "Saved"))
        #expect(recorder.writes == 3)
        #expect(recorder.pauses == [1.0, 1.0])
        #expect(store.card(id: "aaaaaaaaaaaa")?.title == "Saved")
    }

    @Test func otherWriteErrorsAreNotTriedAgain() throws {
        let recorder = Recorder()
        let store = CardStore(
            folder: PotterwatchFolder(root: try tempFolder()), status: .live,
            writeFile: { _, _ in _ = recorder.countWrite(); throw POSIXError(.EACCES) },
            pause: { recorder.countPause($0) })
        #expect(throws: POSIXError(.EACCES)) {
            try store.write(card("aaaaaaaaaaaa", title: "Never"))
        }
        #expect(recorder.writes == 1)
        #expect(recorder.pauses.isEmpty)
    }

    @Test func aWriteThatKeepsDeadlockingGivesUpAfterFiveTries() throws {
        let recorder = Recorder()
        let store = CardStore(
            folder: PotterwatchFolder(root: try tempFolder()), status: .live,
            writeFile: { _, _ in _ = recorder.countWrite(); throw deadlock },
            pause: { recorder.countPause($0) })
        let error = #expect(throws: (any Error).self) {
            try store.write(card("aaaaaaaaaaaa", title: "Never"))
        }
        #expect(CardStore.isResourceDeadlock(try #require(error)))
        #expect(recorder.writes == CardStore.writeAttempts)
        #expect(recorder.pauses == Array(repeating: CardStore.writeRetryPause, count: 4))
    }

    @Test func isResourceDeadlockLooksUnderTheError() {
        #expect(CardStore.isResourceDeadlock(POSIXError(.EDEADLK)))
        #expect(CardStore.isResourceDeadlock(deadlock))
        #expect(!CardStore.isResourceDeadlock(POSIXError(.EACCES)))
        #expect(!CardStore.isResourceDeadlock(NSError(domain: "NSFileProviderErrorDomain", code: -1003)))
    }
}
