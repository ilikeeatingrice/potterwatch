import Foundation
import GRDB
import PotterwatchAppCore
import PotterwatchCore
import UIKit

/// The world of the resume UI test (launch argument `-uiTestWorld`): one show whose feed is
/// served from memory and whose two episodes are six-minute silent audio files on disk (longer
/// than five minutes, so the short-preview filter keeps them). Nothing touches
/// the network or iCloud. `-uiTestReset` starts from an empty database.
///
/// Task 09: the world can download. The feed lists the episodes at web addresses
/// (`https://potterwatch.invalid/silence-N.wav`, since the download rules fetch only web
/// addresses); `UITestDownloader` "downloads" one by copying its silent file into place, and an
/// episode that is not downloaded plays its silent file directly (`streamFile`). Launch
/// arguments: `-uiTestDownloadSeconds <n>`, `-simulateNoWiFi`, `-simulateFreeSpaceGB <n>`.
///
/// Task 10: two more launch arguments add listened episodes (`seeds(...)`). `-uiTestContinue <n>`
/// adds n episodes in Continue listening ("Continue episode 1" ... "n", guid `cont-1` ...; number
/// 1 played most recently). `-uiTestHistory` adds listened episodes on three days (two today, two
/// yesterday, one five days ago) plus one in-progress episode last played 61 days ago, which is
/// in History and not in Continue listening. Without them the world is what it always was.
///
/// Task 10b: `-uiTestNew <n>` adds n more episodes to New ("New episode 1" ... "n", guid `new-1`
/// ..., published one hour apart before now, number 1 newest; unplayed, six minutes, `isNew` with
/// `firstSeenAt` now); "Silent episode two" stays in New below them. Without the argument, New
/// holds the one episode it always had, "Silent episode two".
enum UITestWorld {
    static let showId = "0123456789ab"
    static let feedUrl = "https://potterwatch.invalid/feed.xml"
    static let audioPrefix = "https://potterwatch.invalid/"
    static let coverURL = "https://potterwatch.invalid/cover.png"
    private static let coverPixels: CGFloat = 1200
    static let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("uitest-world", isDirectory: true)

    /// The local silent file behind one of the world's audio addresses.
    static func localFile(for address: String) -> URL? {
        guard address.hasPrefix(audioPrefix) else { return nil }
        let name = String(address.dropFirst(audioPrefix.count))
        guard name.hasPrefix("silence-"), name.hasSuffix(".wav"), !name.contains("/") else { return nil }
        return base.appendingPathComponent(name)
    }

    @MainActor
    static func makeModel() -> AppModel {
        // The README screenshots' demo library (`UITestDemo`), in place of the one test show.
        if ProcessInfo.processInfo.arguments.contains("-uiTestDemo") {
            return UITestDemo.makeModel()
        }
        if ProcessInfo.processInfo.arguments.contains("-uiTestReset") {
            try? FileManager.default.removeItem(at: base)
        }
        let cloudRoot = base.appendingPathComponent("cloud", isDirectory: true)
        let store = CardStore(folder: PotterwatchFolder(root: cloudRoot))
        try? FileManager.default.createDirectory(at: store.folder.shows, withIntermediateDirectories: true)
        let arguments = ProcessInfo.processInfo.arguments
        let withCovers = arguments.contains("-uiTestCovers")
        if var card = store.card(id: showId) {
            if withCovers, card.artworkUrl == nil {
                card.artworkUrl = coverURL
                try? store.write(card)
            }
        } else {
            try? store.write(ShowCard(
                id: showId, feedUrl: feedUrl, title: "Quiet Test Show",
                artworkUrl: withCovers ? coverURL : nil,
                addedAt: Date(timeIntervalSince1970: 1_764_000_000), addedBy: .agent))
        }
        let seeds = seeds(arguments: ProcessInfo.processInfo.arguments, now: Date(), calendar: .current)
        let one = base.appendingPathComponent("silence-1.wav")
        let two = base.appendingPathComponent("silence-2.wav")
        for file in [one, two] where !FileManager.default.fileExists(atPath: file.path) {
            try? silentWAV(seconds: 360).write(to: file)
        }
        let feed = Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
            <title>Quiet Test Show</title>
            <item><title>Silent episode two</title><guid>silent-2</guid>
            <pubDate>Thu, 03 Dec 2026 10:00:00 +0000</pubDate>
            <enclosure url="\(audioPrefix)\(two.lastPathComponent)" type="audio/wav"/>
            <itunes:duration>360</itunes:duration></item>
            <item><title>Silent episode one</title><guid>silent-1</guid>
            <pubDate>Thu, 26 Nov 2026 10:00:00 +0000</pubDate>
            <enclosure url="\(audioPrefix)\(one.lastPathComponent)" type="audio/wav"/>
            <itunes:duration>360</itunes:duration></item>
            \(seeds.map(\.feedItem).joined(separator: "\n"))
            </channel></rss>
            """.utf8)
        let coverData: Data? = withCovers ? coverPNG() : nil
        let coverNetworkOff = arguments.contains("-uiTestCoverNetworkOff")
        let transport = ScriptedTransport { url, _ in
            if url == coverURL, let coverData {
                if coverNetworkOff { throw URLError(.notConnectedToInternet) }
                return HTTPResponse(status: 200, body: coverData)
            }
            return url == feedUrl ? HTTPResponse(status: 200, body: feed) : HTTPResponse(status: 404)
        }
        let database = (try? AppDatabase(path: base.appendingPathComponent("test.sqlite").path))
            ?? (try! AppDatabase.inMemory())
        insert(seeds, card: store.card(id: showId), into: database)
        let downloadsRoot = base.appendingPathComponent("downloads", isDirectory: true)
        let downloader = UITestDownloader(
            store: DownloadStore(root: downloadsRoot),
            seconds: UITestDownloader.secondsFromArguments(),
            source: { localFile(for: $0) })
        return AppModel(
            database: database, cloud: AppModel.debugCloud(DirectoryCloudFolder(root: cloudRoot)),
            engine: AVPlayerEngine(), transport: transport, now: { Date() },
            downloader: downloader, downloadsRoot: downloadsRoot,
            coversRoot: base.appendingPathComponent("covers", isDirectory: true),
            freeSpace: AppModel.debugFreeSpace() ?? { nil },
            // Wi-Fi unless `-simulateNoWiFi`: the world does not depend on the Mac's network.
            network: NetworkWatch(fixed: NetworkWatch.debugNoWiFi() ?? true),
            streamFile: { localFile(for: $0.audioUrl) })
    }

    @MainActor
    private static func coverPNG() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(
            size: CGSize(width: coverPixels, height: coverPixels), format: format
        ).pngData { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: coverPixels, height: coverPixels))
        }
    }

    /// One listened episode the world adds on request. Every one plays one of the two silent files.
    struct Seed {
        var guid: String
        var title: String
        /// 1 or 2: which silent file the feed's audio address points at.
        var file: Int
        var publishedAt: Date
        var position: Double
        /// Nil: never played (the New seeds).
        var lastPlayedAt: Date?
        var finished: Bool
        /// In New, as a feed check that found it would leave it.
        var isNew = false

        static let duration = 360

        var audioUrl: String { "\(UITestWorld.audioPrefix)silence-\(file).wav" }

        /// Older than the world's own episodes (26 Nov and 3 Dec 2026), so that "Silent episode
        /// two" stays the one new episode of the first feed check (the New seeds are the one
        /// exception: they are already in the database, so the check leaves them alone).
        var feedItem: String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "GMT")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
            return """
                <item><title>\(title)</title><guid>\(guid)</guid>
                <pubDate>\(formatter.string(from: publishedAt))</pubDate>
                <enclosure url="\(audioUrl)" type="audio/wav"/>
                <itunes:duration>\(Self.duration)</itunes:duration></item>
                """
        }
    }

    /// The seeded episodes for the launch arguments, times computed from the real clock and
    /// `calendar` so they land on the right days at any time of day.
    static func seeds(arguments: [String], now: Date, calendar: Calendar) -> [Seed] {
        var seeds: [Seed] = []
        // Fixed publication dates, 20 Nov 2026 10:00 GMT and earlier (before both world episodes).
        let published = Date(timeIntervalSince1970: 1_795_168_800)
        func publication(_ n: Int) -> Date { published.addingTimeInterval(-Double(n) * 86_400) }

        if let index = arguments.firstIndex(of: "-uiTestContinue"), index + 1 < arguments.count,
           let count = Int(arguments[index + 1]), count > 0 {
            for n in 1...count {
                seeds.append(Seed(
                    guid: "cont-\(n)", title: "Continue episode \(n)", file: n % 2 + 1,
                    publishedAt: publication(n), position: 120,
                    lastPlayedAt: now.addingTimeInterval(-Double(n) * 60), finished: false))
            }
        }

        if let index = arguments.firstIndex(of: "-uiTestNew"), index + 1 < arguments.count,
           let count = Int(arguments[index + 1]), count > 0 {
            for n in 1...count {
                seeds.append(Seed(
                    guid: "new-\(n)", title: "New episode \(n)", file: n % 2 + 1,
                    publishedAt: now.addingTimeInterval(-Double(n) * 3600), position: 0,
                    lastPlayedAt: nil, finished: false, isNew: true))
            }
        }

        if arguments.contains("-uiTestHistory") {
            let today = calendar.startOfDay(for: now)
            let sinceMidnight = now.timeIntervalSince(today)
            func at(daysAgo: Int, hour: Int) -> Date {
                let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
                return calendar.date(byAdding: .hour, value: hour, to: day) ?? day
            }
            let sixtyOneDaysAgo = calendar.date(byAdding: .day, value: -61, to: now)
                ?? now.addingTimeInterval(-61 * 86_400)
            let history: [(guid: String, title: String, played: Date, finished: Bool)] = [
                ("hist-today-1", "Today in progress", today.addingTimeInterval(sinceMidnight * 0.6), false),
                ("hist-today-2", "Today finished", today.addingTimeInterval(sinceMidnight * 0.3), true),
                ("hist-yday-1", "Yesterday in progress", at(daysAgo: 1, hour: 14), false),
                ("hist-yday-2", "Yesterday finished", at(daysAgo: 1, hour: 9), true),
                ("hist-5d", "Five days ago", at(daysAgo: 5, hour: 12), false),
                ("hist-61d", "Sixty-one days ago", sixtyOneDaysAgo, false),
            ]
            for (n, entry) in history.enumerated() {
                seeds.append(Seed(
                    guid: entry.guid, title: entry.title, file: n % 2 + 1,
                    publishedAt: publication(40 + n),
                    position: entry.finished ? Double(Seed.duration) : 100,
                    lastPlayedAt: entry.played, finished: entry.finished))
            }
        }
        return seeds
    }

    /// Puts the seeded show rows and episodes into the database before the model starts, the
    /// way the first card sync and feed check would leave them: the show row is the one the card
    /// makes, and the feed lists every seeded episode, so its check only copies the feed's fields
    /// (`update(from:)` keeps the listening progress). An episode already there (a second launch
    /// without `-uiTestReset`) is left as it is.
    private static func insert(_ seeds: [Seed], card: ShowCard?, into database: AppDatabase) {
        guard !seeds.isEmpty, let card else { return }
        let stamp = Date()
        try? database.writer.write { db in
            if try ShowRecord.fetchOne(db, key: card.id) == nil {
                try ShowRecord(card: card).insert(db)
            }
            // The feed's first check makes only its newest episode new, and with the New seeds
            // that is "New episode 1". So the world's own New episode is put in the same way.
            if seeds.contains(where: \.isNew),
               try EpisodeRecord.fetchOne(db, key: ["showId": card.id, "guid": "silent-2"]) == nil {
                var two = EpisodeRecord(
                    showId: card.id, guid: "silent-2", title: "Silent episode two",
                    publishedAt: Date(timeIntervalSince1970: 1_796_292_000),  // 3 Dec 2026 10:00 GMT
                    audioUrl: "\(audioPrefix)silence-2.wav", durationSec: Seed.duration,
                    firstSeenAt: stamp, isNew: true)
                two.audioType = "audio/wav"
                try two.insert(db)
            }
            for seed in seeds where try EpisodeRecord.fetchOne(db, key: ["showId": card.id, "guid": seed.guid]) == nil {
                var episode = EpisodeRecord(
                    showId: card.id, guid: seed.guid, title: seed.title,
                    publishedAt: Date(timeIntervalSince1970: seed.publishedAt.timeIntervalSince1970.rounded()),
                    audioUrl: seed.audioUrl, durationSec: Seed.duration, firstSeenAt: stamp,
                    isNew: seed.isNew, positionSec: seed.position, lastPlayedAt: seed.lastPlayedAt,
                    finishedAt: seed.finished ? seed.lastPlayedAt : nil)
                episode.audioType = "audio/wav"
                try episode.insert(db)
            }
        }
    }

    /// A mono 16-bit WAV file of silence.
    static func silentWAV(seconds: Int, sampleRate: Int = 8000) -> Data {
        let dataBytes = seconds * sampleRate * 2
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: Array(value.utf8)) }
        func u32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        text("RIFF"); u32(36 + dataBytes); text("WAVE")
        text("fmt "); u32(16); u16(1); u16(1); u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
        text("data"); u32(dataBytes)
        data.append(Data(count: dataBytes))
        return data
    }
}
