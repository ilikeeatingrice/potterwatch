import Foundation
import PotterwatchCore
@testable import PotterwatchCLI

/// `date("2026-12-03T10:00:00Z")`
func date(_ iso: String) -> Date {
    ISO8601DateFormatter().date(from: iso)!
}

func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("potterwatch-cli-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// The time zone every tool test prints days in, so expected lines do not depend on the Mac.
let utcZone = TimeZone(identifier: "UTC")!

/// A temporary Potterwatch folder plus a scripted network. "Now" is noon UTC on 3 Dec 2026.
/// Days print in UTC unless a test passes another `timeZone`.
struct World {
    let root: URL
    let env: CLIEnvironment
    var store: CardStore { CardStore(folder: env.folder) }
    /// The journal as it is on disk now. Empty when the world has no home.
    var journal: Journal {
        get throws {
            guard let home = env.home else { return Journal() }
            return try JournalStore(home: home).load()
        }
    }

    func run(_ arguments: String...) async -> CLIResult {
        await CLI.run(arguments, env: env)
    }
}

/// `routes` maps an exact address to its answer. Any other address answers 404.
/// With `createFolder: false` the folder does not exist, like before the app's first launch.
/// `cloud` stands in for iCloud; the default is a plain folder with nothing to fetch.
/// With `journal: true` (the default) the tool's home is a new temporary folder, never the
/// real Application Support folder; with `false` there is no home and no journal.
/// `input` is what `weekly-guard` reads as standard input.
func makeWorld(
    routes: [String: HTTPResponse] = [:], createFolder: Bool = true,
    cloud: any CloudAccess = LocalFolderAccess(), timeZone: TimeZone = utcZone,
    journal: Bool = true, input: Data = Data()
) throws -> World {
    let root: URL
    if createFolder {
        root = try tempFolder()
    } else {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("potterwatch-cli-missing-\(UUID().uuidString)")
    }
    let transport = ScriptedTransport { url, _ in
        guard let response = routes[url] else { throw FeedFetchError.http(404) }
        return response
    }
    let env = CLIEnvironment(
        folder: PotterwatchFolder(root: root),
        transport: transport,
        now: { date("2026-12-03T12:00:00Z") },
        cloud: cloud,
        timeZone: timeZone,
        home: journal ? PotterwatchHome(root: try tempFolder()) : nil,
        input: { input }
    )
    return World(root: root, env: env)
}

/// Stands in for iCloud in tool tests. Paths are relative to the Potterwatch folder, for
/// example "state/3f9a1c0b7e2d.json". A path in `placeholders` is not downloaded; a path also
/// in `arriveOnFetch` is downloaded once `fetch` has run. Records each fetch's `force`.
final class FakeCloud: CloudAccess, @unchecked Sendable {
    private let lock = NSLock()
    private var placeholders: Set<String>
    private let arriveOnFetch: Set<String>
    private let uploadProblems: [String: CloudUploadProblem]
    private var _forces: [Bool] = []

    init(
        placeholders: Set<String> = [], arriveOnFetch: Set<String> = [],
        uploadProblems: [String: CloudUploadProblem] = [:]
    ) {
        self.placeholders = placeholders
        self.arriveOnFetch = arriveOnFetch
        self.uploadProblems = uploadProblems
    }

    var fetches: Int { lock.withLock { _forces.count } }
    /// One entry per fetch: true when the command had `--fetch`.
    var forces: [Bool] { lock.withLock { _forces } }

    func fetch(_ folder: PotterwatchFolder, force: Bool) async {
        lock.withLock {
            _forces.append(force)
            placeholders.subtract(arriveOnFetch)
        }
    }

    var status: CloudStatusReader {
        CloudStatusReader(
            isDownloaded: { [self] url in
                lock.withLock { !placeholders.contains(FakeCloud.relative(url)) }
            },
            uploadProblem: { [self] url in uploadProblems[FakeCloud.relative(url)] })
    }

    static func relative(_ url: URL) -> String {
        url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
    }
}

struct FeedItem {
    var guid: String
    var title: String
    var pubDate: String
    var duration: String
    var type: String? = nil
    /// `<podcast:transcript>` tags, in order: (url, type).
    var transcripts: [(url: String, type: String)] = []
}

/// Three episodes: one from today, one a week old, and one trailer from yesterday.
let standardItems = [
    FeedItem(guid: "ep-214", title: "Agents that write their own tools",
             pubDate: "Thu, 03 Dec 2026 10:00:00 +0000", duration: "3120"),
    FeedItem(guid: "trailer-1", title: "Coming next week",
             pubDate: "Wed, 02 Dec 2026 10:00:00 +0000", duration: "90", type: "trailer"),
    FeedItem(guid: "ep-213", title: "Small models keep winning",
             pubDate: "Thu, 26 Nov 2026 10:00:00 +0000", duration: "54:20"),
]

func feedXML(
    title: String = "Model Talk", newFeedUrl: String? = nil, items: [FeedItem] = standardItems
) -> Data {
    var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
    xml += "<rss version=\"2.0\" xmlns:itunes=\"http://www.itunes.com/dtds/podcast-1.0.dtd\""
    xml += " xmlns:podcast=\"https://podcastindex.org/namespace/1.0\"><channel>"
    xml += "<title>\(title)</title><itunes:author>Example Media</itunes:author>"
    xml += "<itunes:image href=\"https://example.com/cover.jpg\"/>"
    if let newFeedUrl { xml += "<itunes:new-feed-url>\(newFeedUrl)</itunes:new-feed-url>" }
    for item in items {
        xml += "<item><title>\(item.title)</title><guid>\(item.guid)</guid>"
        xml += "<pubDate>\(item.pubDate)</pubDate>"
        xml += "<enclosure url=\"https://example.com/audio/\(item.guid).mp3\" type=\"audio/mpeg\"/>"
        xml += "<itunes:duration>\(item.duration)</itunes:duration>"
        if let type = item.type { xml += "<itunes:episodeType>\(type)</itunes:episodeType>" }
        for transcript in item.transcripts {
            xml += "<podcast:transcript url=\"\(transcript.url)\" type=\"\(transcript.type)\"/>"
        }
        xml += "</item>"
    }
    xml += "</channel></rss>"
    return Data(xml.utf8)
}

func feedResponse(
    title: String = "Model Talk", newFeedUrl: String? = nil, items: [FeedItem] = standardItems
) -> HTTPResponse {
    HTTPResponse(status: 200, body: feedXML(title: title, newFeedUrl: newFeedUrl, items: items))
}
