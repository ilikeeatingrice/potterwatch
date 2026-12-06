import Foundation
import PotterwatchCore
@testable import PotterwatchAppCore

/// `date("2026-12-03T10:00:00Z")`
func date(_ iso: String) -> Date {
    ISO8601DateFormatter().date(from: iso)!
}

func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("potterwatch-app-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A clock the test moves by hand. Starts at noon UTC on 3 Dec 2026.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = date("2026-12-03T12:00:00Z")) {
        current = start
    }

    var now: Date { lock.withLock { current } }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }

    var closure: @Sendable () -> Date { { [self] in self.now } }
}

let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

let showA = "aaaaaaaaaaaa"
let showB = "bbbbbbbbbbbb"

func card(_ id: String, title: String = "Model Talk", feedUrl: String? = nil,
          addedAt: String = "2026-12-01T00:00:00Z") -> ShowCard {
    ShowCard(id: id, feedUrl: feedUrl ?? "https://example.com/\(id).xml", title: title,
             addedAt: date(addedAt), addedBy: .agent)
}

/// An in-memory database, a temporary cloud folder, a test clock and scripted feeds.
/// Later tasks add `library`, `cloud`, `stateWriter`, `refresher` and `cardSync` in extensions.
struct World {
    let database: AppDatabase
    let clock: TestClock
    let cloudRoot: URL
    let routes: [String: HTTPResponse]

    init(routes: [String: HTTPResponse] = [:], clock: TestClock = TestClock()) throws {
        database = try AppDatabase.inMemory()
        self.clock = clock
        cloudRoot = try tempFolder()
        self.routes = routes
    }

    /// Puts a show straight into the database, as if its card had arrived.
    func insertShow(_ id: String, title: String = "Model Talk", addedAt: String = "2026-12-01T00:00:00Z",
                    edit: (inout ShowRecord) -> Void = { _ in }) throws {
        var show = ShowRecord(card: card(id, title: title, addedAt: addedAt))
        edit(&show)
        try database.writer.write { db in try show.insert(db) }
    }

    /// Puts an episode straight into the database.
    func insertEpisode(
        _ showId: String, _ guid: String, published: String, duration: Int? = 3000,
        type: String? = nil, isNew: Bool = false, position: Double = 0,
        lastPlayed: String? = nil, finished: String? = nil
    ) throws {
        let episode = EpisodeRecord(
            showId: showId, guid: guid, title: "Episode \(guid)", publishedAt: date(published),
            audioUrl: "https://example.com/audio/\(guid).mp3", durationSec: duration,
            episodeType: type, firstSeenAt: date("2026-12-01T00:00:00Z"), isNew: isNew,
            positionSec: position, lastPlayedAt: lastPlayed.map(date),
            finishedAt: finished.map(date))
        try database.writer.write { db in try episode.insert(db) }
    }

    func episode(_ showId: String, _ guid: String) throws -> EpisodeRecord? {
        try database.writer.read { db in
            try EpisodeRecord.fetchOne(db, key: ["showId": showId, "guid": guid])
        }
    }

    func show(_ id: String) throws -> ShowRecord? {
        try database.writer.read { db in try ShowRecord.fetchOne(db, key: id) }
    }
}
