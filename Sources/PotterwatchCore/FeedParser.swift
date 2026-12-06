import Foundation

public struct FeedEpisode: Equatable, Sendable {
    public var guid: String
    public var title: String
    public var publishedAt: Date?
    public var audioUrl: String
    public var audioType: String?
    public var audioBytes: Int?
    public var durationSec: Int?
    public var episodeType: String?
    public var episodeNumber: Int?
    public var seasonNumber: Int?
    public var artworkUrl: String?
    public var summary: String?
    /// Transcript links in feed order. Empty when the feed has none.
    public var transcripts: [FeedTranscript]

    public init(
        guid: String,
        title: String,
        publishedAt: Date? = nil,
        audioUrl: String,
        audioType: String? = nil,
        audioBytes: Int? = nil,
        durationSec: Int? = nil,
        episodeType: String? = nil,
        episodeNumber: Int? = nil,
        seasonNumber: Int? = nil,
        artworkUrl: String? = nil,
        summary: String? = nil,
        transcripts: [FeedTranscript] = []
    ) {
        self.guid = guid
        self.title = title
        self.publishedAt = publishedAt
        self.audioUrl = audioUrl
        self.audioType = audioType
        self.audioBytes = audioBytes
        self.durationSec = durationSec
        self.episodeType = episodeType
        self.episodeNumber = episodeNumber
        self.seasonNumber = seasonNumber
        self.artworkUrl = artworkUrl
        self.summary = summary
        self.transcripts = transcripts
    }

    /// Transcript types in the order a reader prefers them. Types on one line rank the same.
    private static let transcriptPreference: [Set<String>] = [
        ["text/vtt"],
        ["application/x-subrip", "application/srt"],
        ["application/json"],
        ["text/html"],
        ["text/plain"],
    ]

    /// The transcript to use: by type (WebVTT, SubRip, JSON, HTML, plain text), else the first.
    public var preferredTranscript: FeedTranscript? {
        for types in Self.transcriptPreference {
            if let match = transcripts.first(where: {
                guard let type = $0.type?.lowercased() else { return false }
                return types.contains(type)
            }) {
                return match
            }
        }
        return transcripts.first
    }
}

/// A `<podcast:transcript>` link (Podcasting 2.0 namespace) that the maker publishes.
public struct FeedTranscript: Equatable, Sendable {
    public var url: String
    public var type: String?
    public var language: String?

    public init(url: String, type: String? = nil, language: String? = nil) {
        self.url = url
        self.type = type
        self.language = language
    }
}

public struct FeedShow: Equatable, Sendable {
    public var title: String
    public var author: String?
    public var artworkUrl: String?
    public var newFeedUrl: String?
    public var isSerial: Bool
    /// In the order the feed lists them.
    public var episodes: [FeedEpisode]

    public init(
        title: String,
        author: String? = nil,
        artworkUrl: String? = nil,
        newFeedUrl: String? = nil,
        isSerial: Bool = false,
        episodes: [FeedEpisode] = []
    ) {
        self.title = title
        self.author = author
        self.artworkUrl = artworkUrl
        self.newFeedUrl = newFeedUrl
        self.isSerial = isSerial
        self.episodes = episodes
    }
}

public enum FeedError: Error, Equatable, Sendable {
    /// The data has no `<channel>`: a web page, an error page, or empty.
    case notAFeed
    /// The data is a feed but the XML is broken.
    case malformed(String)
}

public enum FeedParser {
    public static func parse(_ data: Data) throws -> FeedShow {
        let delegate = FeedDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        let finished = parser.parse()
        guard delegate.sawChannel else { throw FeedError.notAFeed }
        guard finished else {
            throw FeedError.malformed(parser.parserError?.localizedDescription ?? "unknown XML error")
        }
        return delegate.show
    }
}

/// Turns the HTML of a description into one line of plain text.
enum PlainText {
    static func fromHTML(_ html: String, limit: Int = 500) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let entities = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "),
        ]
        for (entity, character) in entities {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > limit ? String(text.prefix(limit)) : text
    }
}

private final class FeedDelegate: NSObject, XMLParserDelegate {
    var show = FeedShow(title: "")
    var sawChannel = false

    private struct PartialItem {
        var guid = ""
        var title = ""
        var pubDate = ""
        var audioUrl = ""
        var audioType: String?
        var audioBytes: Int?
        var duration = ""
        var episodeType = ""
        var episodeNumber = ""
        var seasonNumber = ""
        var artworkUrl: String?
        var description = ""
        var summary = ""
        var transcripts: [FeedTranscript] = []
    }

    private var path: [String] = []
    private var text = ""
    private var item: PartialItem?
    private let dateFormatters: [DateFormatter] = [
        "EEE, dd MMM yyyy HH:mm:ss Z",
        "EEE, dd MMM yyyy HH:mm:ss zzz",
        "dd MMM yyyy HH:mm:ss Z",
        "EEE, dd MMM yyyy HH:mm Z",
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = format
        return formatter
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
        qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]
    ) {
        path.append(elementName)
        text = ""
        switch elementName {
        case "channel":
            sawChannel = true
        case "item":
            item = PartialItem()
        case "enclosure":
            if item != nil, item?.audioUrl.isEmpty == true, let url = attributeDict["url"] {
                item?.audioUrl = url
                item?.audioType = attributeDict["type"]
                item?.audioBytes = attributeDict["length"].flatMap { Int($0) }
            }
        case "itunes:image":
            if let href = attributeDict["href"] {
                if item != nil { item?.artworkUrl = href } else { show.artworkUrl = href }
            }
        case "podcast:transcript":
            let url = (attributeDict["url"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if item != nil, !url.isEmpty {
                item?.transcripts.append(FeedTranscript(
                    url: url, type: attributeDict["type"], language: attributeDict["language"]))
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(
        _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = path.dropLast().last
        if item != nil {
            switch elementName {
            case "title" where parent == "item": item?.title = value
            case "guid": item?.guid = value
            case "pubDate": item?.pubDate = value
            case "itunes:duration": item?.duration = value
            case "itunes:episodeType": item?.episodeType = value
            case "itunes:episode": item?.episodeNumber = value
            case "itunes:season": item?.seasonNumber = value
            case "description": item?.description = value
            case "itunes:summary": item?.summary = value
            case "item": finishItem()
            default: break
            }
        } else if parent == "channel" {
            switch elementName {
            case "title": show.title = value
            case "itunes:author": show.author = value.isEmpty ? nil : value
            case "itunes:new-feed-url": show.newFeedUrl = value.isEmpty ? nil : value
            case "itunes:type": show.isSerial = value.lowercased() == "serial"
            default: break
            }
        } else if elementName == "url", parent == "image", show.artworkUrl == nil, !value.isEmpty {
            show.artworkUrl = value
        }
        path.removeLast()
        text = ""
    }

    private func finishItem() {
        defer { item = nil }
        guard let item, !item.audioUrl.isEmpty else { return }
        let rawSummary = item.description.isEmpty ? item.summary : item.description
        let summary = PlainText.fromHTML(rawSummary)
        show.episodes.append(FeedEpisode(
            guid: item.guid.isEmpty ? item.audioUrl : item.guid,
            title: item.title,
            publishedAt: parseDate(item.pubDate),
            audioUrl: item.audioUrl,
            audioType: item.audioType,
            audioBytes: item.audioBytes,
            durationSec: DurationParser.seconds(from: item.duration),
            episodeType: item.episodeType.isEmpty ? nil : item.episodeType.lowercased(),
            episodeNumber: Int(item.episodeNumber),
            seasonNumber: Int(item.seasonNumber),
            artworkUrl: item.artworkUrl,
            summary: summary.isEmpty ? nil : summary,
            transcripts: item.transcripts
        ))
    }

    private func parseDate(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        for formatter in dateFormatters {
            if let date = formatter.date(from: raw) { return date }
        }
        return nil
    }
}
