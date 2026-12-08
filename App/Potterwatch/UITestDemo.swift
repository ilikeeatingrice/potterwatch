import Foundation
import GRDB
import PotterwatchAppCore
import PotterwatchCore
import UIKit

/// A demo library for the README screenshots (launch arguments `-uiTestWorld -uiTestDemo`):
/// six invented shows with invented episodes and covers drawn here (a flat colour field with one
/// simple shape, like the mockups' stand-in covers). Every name in it is made up. Like the UI test
/// world it touches neither the network nor iCloud: feeds and covers are served from memory, and
/// every episode plays a silent file of its own length. `-uiTestReset` starts it from empty.
///
/// The listening state is put in the database before the model starts: three episodes in
/// Continue listening, five in New, and a few finished ones on earlier days for History.
/// `DemoScreenshotsTests` walks through the screens and keeps the screenshots.
enum UITestDemo {
    static let audioPrefix = "https://demo.potterwatch.invalid/audio/"
    static let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("uitest-demo", isDirectory: true)

    enum Shape { case sun, quarter, half, triangle, square, ring }

    struct Show {
        var slug: String
        var title: String
        var author: String
        var background: UInt32
        var shape: UInt32
        var figure: Shape
        /// Newest first: title, minutes, days before now it was published.
        var episodes: [(title: String, minutes: Int, daysAgo: Double)]

        var feedUrl: String { "https://demo.potterwatch.invalid/\(slug)/feed.xml" }
        var coverUrl: String { "https://demo.potterwatch.invalid/\(slug)/cover.png" }
        var id: String { ShowID.make(feedUrl: feedUrl) ?? "000000000000" }
    }

    static let shows: [Show] = [
        Show(slug: "night-shift-physics", title: "Night Shift Physics", author: "Ines Calder",
             background: 0x1D3C5C, shape: 0xF2B544, figure: .sun, episodes: [
                ("Why the night sky is dark", 52, 2.2), ("Ice that burns", 44, 9.2),
                ("The sound of a black hole", 47, 16.2), ("How a magnet forgets", 39, 23.2),
                ("Clocks on mountains run fast", 50, 30.2), ("Rainbows you cannot see", 41, 37.2)]),
        Show(slug: "lantern-archive", title: "The Lantern Archive", author: "Tomas Oyelaran",
             background: 0x47326F, shape: 0xE7DFF3, figure: .quarter, episodes: [
                ("The clockmakers of the valley", 58, 3.4), ("A map drawn from memory", 46, 10.4),
                ("The last lighthouse keeper", 61, 17.4), ("Letters that arrived ninety years late", 49, 24.4),
                ("The salt road", 55, 31.4), ("A town that moved uphill", 52, 38.4)]),
        Show(slug: "copper-kettle-hour", title: "Copper Kettle Hour", author: "Maren Vos",
             background: 0x96303B, shape: 0xF4D2C2, figure: .half, episodes: [
                ("Bread, slowly", 37, 0.15), ("A week of soup", 33, 7.15), ("The pickle question", 29, 14.15),
                ("Cooking for one", 35, 21.15), ("What the market had on Tuesday", 31, 28.15)]),
        Show(slug: "tidewater-notes", title: "Tidewater Notes", author: "Ade Lindqvist",
             background: 0x0F5A52, shape: 0xD2E5DE, figure: .triangle, episodes: [
                ("Birds that sleep while flying", 26, 0.6), ("The life of a sandbar", 31, 7.6),
                ("Moss, up close", 24, 14.6), ("When the eels leave", 28, 21.6), ("Salt marsh in winter", 27, 28.6)]),
        Show(slug: "small-engine-club", title: "Small Engine Club", author: "Ruth Achebe-Lund",
             background: 0x6F3A12, shape: 0xC97B32, figure: .square, episodes: [
                ("Fixing a radio from 1962", 42, 1.1), ("The perfect hinge", 38, 8.1), ("Workshop lights", 36, 15.1),
                ("Glue, ranked", 40, 22.1), ("A bench that lasts", 37, 29.1)]),
        Show(slug: "footnote-hour", title: "The Footnote Hour", author: "Paz Okafor",
             background: 0x4B4A45, shape: 0xEDEDE8, figure: .ring, episodes: [
                ("Books that end too soon", 48, 1.8), ("Reading on trains", 44, 5.8), ("Translators we like", 51, 12.8),
                ("The second-hand shop", 45, 19.8), ("Long letters", 47, 26.8)]),
    ]

    /// Listening state by show slug and episode title.
    enum Listening {
        case new
        /// Minutes in, hours before now it was last played.
        case started(minutes: Double, hoursAgo: Double)
        /// Hours before now it was finished.
        case finished(hoursAgo: Double)
    }

    static let listening: [String: [String: Listening]] = [
        "night-shift-physics": ["Why the night sky is dark": .new,
                                "Ice that burns": .started(minutes: 18.3, hoursAgo: 0.4),
                                "The sound of a black hole": .finished(hoursAgo: 3)],
        "lantern-archive": ["The clockmakers of the valley": .started(minutes: 21, hoursAgo: 20),
                            "A map drawn from memory": .finished(hoursAgo: 98)],
        "copper-kettle-hour": ["Bread, slowly": .new, "A week of soup": .finished(hoursAgo: 26)],
        "tidewater-notes": ["Birds that sleep while flying": .new, "The life of a sandbar": .finished(hoursAgo: 30)],
        "small-engine-club": ["Fixing a radio from 1962": .new, "The perfect hinge": .finished(hoursAgo: 75)],
        "footnote-hour": ["Books that end too soon": .new, "Reading on trains": .started(minutes: 30, hoursAgo: 50)],
    ]

    static func audioAddress(seconds: Int) -> String { "\(audioPrefix)silence-\(seconds).wav" }

    /// The local silent file behind one of the demo's audio addresses.
    static func localFile(for address: String) -> URL? {
        guard address.hasPrefix(audioPrefix) else { return nil }
        let name = String(address.dropFirst(audioPrefix.count))
        guard name.hasPrefix("silence-"), name.hasSuffix(".wav"), !name.contains("/") else { return nil }
        return base.appendingPathComponent(name)
    }

    @MainActor
    static func makeModel() -> AppModel {
        if ProcessInfo.processInfo.arguments.contains("-uiTestReset") {
            try? FileManager.default.removeItem(at: base)
        }
        let now = Date()
        let cloudRoot = base.appendingPathComponent("cloud", isDirectory: true)
        let store = CardStore(folder: PotterwatchFolder(root: cloudRoot))
        try? FileManager.default.createDirectory(at: store.folder.shows, withIntermediateDirectories: true)

        var feeds: [String: Data] = [:]
        var covers: [String: Data] = [:]
        for (n, show) in shows.enumerated() {
            if store.card(id: show.id) == nil {
                try? store.write(ShowCard(
                    id: show.id, feedUrl: show.feedUrl, title: show.title, author: show.author,
                    artworkUrl: show.coverUrl,
                    addedAt: now.addingTimeInterval(-Double(90 - n * 10) * 86_400), addedBy: .agent))
            }
            feeds[show.feedUrl] = feed(for: show, now: now)
            covers[show.coverUrl] = cover(for: show)
            for episode in show.episodes {
                let seconds = episode.minutes * 60
                let file = base.appendingPathComponent("silence-\(seconds).wav")
                if !FileManager.default.fileExists(atPath: file.path) {
                    // 2 000 samples a second keeps an hour of silence near 14 MB.
                    try? UITestWorld.silentWAV(seconds: seconds, sampleRate: 2000).write(to: file)
                }
            }
        }
        let bodies = feeds.merging(covers) { first, _ in first }
        let transport = ScriptedTransport { url, _ in
            if let body = bodies[url] { return HTTPResponse(status: 200, body: body) }
            return HTTPResponse(status: 404)
        }
        let database = (try? AppDatabase(path: base.appendingPathComponent("demo.sqlite").path))
            ?? (try! AppDatabase.inMemory())
        insertLibrary(store: store, into: database, now: now)
        let downloadsRoot = base.appendingPathComponent("downloads", isDirectory: true)
        let downloader = UITestDownloader(
            store: DownloadStore(root: downloadsRoot), seconds: 1, source: { localFile(for: $0) })
        return AppModel(
            database: database, cloud: AppModel.debugCloud(DirectoryCloudFolder(root: cloudRoot)),
            engine: AVPlayerEngine(), transport: transport, now: { Date() },
            downloader: downloader, downloadsRoot: downloadsRoot,
            coversRoot: base.appendingPathComponent("covers", isDirectory: true),
            freeSpace: { nil }, network: NetworkWatch(fixed: true),
            streamFile: { localFile(for: $0.audioUrl) })
    }

    private static func published(_ daysAgo: Double, now: Date) -> Date {
        Date(timeIntervalSince1970: now.addingTimeInterval(-daysAgo * 86_400).timeIntervalSince1970.rounded())
    }

    private static func guid(_ show: Show, _ index: Int) -> String { "\(show.slug)-\(index)" }

    private static func feed(for show: Show, now: Date) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let items = show.episodes.enumerated().map { index, episode in
            """
            <item><title>\(episode.title)</title><guid>\(guid(show, index))</guid>
            <pubDate>\(formatter.string(from: published(episode.daysAgo, now: now)))</pubDate>
            <enclosure url="\(audioAddress(seconds: episode.minutes * 60))" type="audio/wav"/>
            <itunes:duration>\(episode.minutes * 60)</itunes:duration></item>
            """
        }
        return Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
            <title>\(show.title)</title><itunes:author>\(show.author)</itunes:author>
            <itunes:image href="\(show.coverUrl)"/>
            \(items.joined(separator: "\n"))
            </channel></rss>
            """.utf8)
    }

    /// The show rows and every episode, the way a first card sync and feed check would leave
    /// them, plus the listening state. A second launch without `-uiTestReset` keeps what is there.
    private static func insertLibrary(store: CardStore, into database: AppDatabase, now: Date) {
        try? database.writer.write { db in
            for show in shows {
                guard let card = store.card(id: show.id) else { continue }
                if try ShowRecord.fetchOne(db, key: card.id) == nil {
                    var record = ShowRecord(card: card)
                    record.lastCheckedAt = now
                    try record.insert(db)
                }
                for (index, item) in show.episodes.enumerated() {
                    let key = guid(show, index)
                    guard try EpisodeRecord.fetchOne(db, key: ["showId": card.id, "guid": key]) == nil
                    else { continue }
                    let seconds = item.minutes * 60
                    var episode = EpisodeRecord(
                        showId: card.id, guid: key, title: item.title,
                        publishedAt: published(item.daysAgo, now: now),
                        audioUrl: audioAddress(seconds: seconds), durationSec: seconds,
                        firstSeenAt: published(item.daysAgo, now: now), isNew: false)
                    episode.audioType = "audio/wav"
                    switch listening[show.slug]?[item.title] {
                    case .new:
                        episode.isNew = true
                    case let .started(minutes, hoursAgo):
                        episode.positionSec = minutes * 60
                        episode.lastPlayedAt = now.addingTimeInterval(-hoursAgo * 3600)
                    case let .finished(hoursAgo):
                        let at = now.addingTimeInterval(-hoursAgo * 3600)
                        episode.positionSec = Double(seconds)
                        episode.lastPlayedAt = at
                        episode.finishedAt = at
                    case nil:
                        break
                    }
                    try episode.insert(db)
                }
            }
        }
    }

    /// A 600-pixel cover: a flat colour field with one simple shape.
    @MainActor
    private static func cover(for show: Show) -> Data {
        let side: CGFloat = 600
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { context in
            let cg = context.cgContext
            color(show.background).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: side, height: side))
            color(show.shape).setFill()
            color(show.shape).setStroke()
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
                CGRect(x: (x - r) * side, y: (y - r) * side, width: 2 * r * side, height: 2 * r * side)
            }
            switch show.figure {
            case .sun:
                cg.fillEllipse(in: circle(0.68, 0.34, 0.26))
            case .quarter:
                cg.fillEllipse(in: circle(0, 1, 0.62))
            case .half:
                cg.fillEllipse(in: circle(0.5, 1, 0.48))
            case .triangle:
                cg.move(to: CGPoint(x: 0.16 * side, y: 0.80 * side))
                cg.addLine(to: CGPoint(x: 0.84 * side, y: 0.80 * side))
                cg.addLine(to: CGPoint(x: 0.50 * side, y: 0.24 * side))
                cg.closePath()
                cg.fillPath()
            case .square:
                cg.fill(CGRect(x: 0.24 * side, y: 0.24 * side, width: 0.40 * side, height: 0.40 * side))
                color(show.background).setFill()
                cg.fill(CGRect(x: 0.44 * side, y: 0.44 * side, width: 0.32 * side, height: 0.32 * side))
                color(show.shape).withAlphaComponent(0.55).setFill()
                cg.fill(CGRect(x: 0.44 * side, y: 0.44 * side, width: 0.32 * side, height: 0.32 * side))
            case .ring:
                cg.setLineWidth(0.09 * side)
                cg.strokeEllipse(in: circle(0.5, 0.5, 0.27))
            }
        }
    }

    private static func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
