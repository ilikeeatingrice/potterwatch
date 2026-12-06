import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct DurationParserTests {
    @Test func parsesPlainSeconds() {
        #expect(DurationParser.seconds(from: "3260") == 3260)
        #expect(DurationParser.seconds(from: " 90 ") == 90)
        #expect(DurationParser.seconds(from: "3260.7") == 3260)
    }

    @Test func parsesClockForms() {
        #expect(DurationParser.seconds(from: "54:20") == 3260)
        #expect(DurationParser.seconds(from: "1:02:03") == 3723)
        #expect(DurationParser.seconds(from: "00:00:45") == 45)
    }

    @Test func rejectsGarbage() {
        #expect(DurationParser.seconds(from: "") == nil)
        #expect(DurationParser.seconds(from: "abc") == nil)
        #expect(DurationParser.seconds(from: "1:2:3:4") == nil)
        #expect(DurationParser.seconds(from: "-5") == nil)
    }
}

@Suite struct FeedParserTests {
    @Test func parsesShowFields() throws {
        let show = try FeedParser.parse(fixture("basic.xml"))
        #expect(show.title == "Model Talk")
        #expect(show.author == "Example Media")
        #expect(show.artworkUrl == "https://example.com/cover.jpg")
        #expect(show.newFeedUrl == nil)
        #expect(show.isSerial == false)
        #expect(show.episodes.count == 2)
    }

    @Test func parsesEpisodeFields() throws {
        let episode = try FeedParser.parse(fixture("basic.xml")).episodes[0]
        #expect(episode.guid == "ep-214")
        #expect(episode.title == "Agents that write their own tools")
        #expect(episode.publishedAt == date("2026-12-03T10:00:00Z"))
        #expect(episode.audioUrl == "https://example.com/audio/214.mp3")
        #expect(episode.audioType == "audio/mpeg")
        #expect(episode.audioBytes == 50_000_000)
        #expect(episode.durationSec == 3120)
        #expect(episode.episodeType == "full")
        #expect(episode.episodeNumber == 214)
        #expect(episode.seasonNumber == 3)
        #expect(episode.summary == "Tools that build tools.")
    }

    @Test func parsesClockDurationAndKeepsFeedOrder() throws {
        let episodes = try FeedParser.parse(fixture("basic.xml")).episodes
        #expect(episodes.map(\.guid) == ["ep-214", "ep-213"])
        #expect(episodes[1].durationSec == 3260)
        #expect(episodes[1].episodeType == nil)
    }

    @Test func fallsBackToTheChannelImageUrl() throws {
        let show = try FeedParser.parse(fixture("quirks.xml"))
        #expect(show.title == "硅谷早知道")
        #expect(show.artworkUrl == "https://example.cn/fallback.jpg")
        #expect(show.author == nil)
    }

    @Test func usesTheAudioAddressWhenThereIsNoGuid() throws {
        let episode = try FeedParser.parse(fixture("quirks.xml")).episodes[0]
        #expect(episode.guid == "https://example.cn/audio/88.m4a")
        #expect(episode.title == "芯片战争：谁来建下一座晶圆厂")
        #expect(episode.durationSec == 3723)
        #expect(episode.publishedAt == date("2026-11-25T08:30:00Z"))
        #expect(episode.artworkUrl == "https://example.cn/ep88.jpg")
    }

    @Test func readsTrailersAndOffsetDates() throws {
        let episode = try FeedParser.parse(fixture("quirks.xml")).episodes[1]
        #expect(episode.guid == "trailer-1")
        #expect(episode.episodeType == "trailer")
        #expect(episode.durationSec == 90)
        #expect(episode.publishedAt == date("2026-11-02T00:30:00Z"))
    }

    @Test func skipsItemsWithoutAudioAndToleratesMissingFields() throws {
        let episodes = try FeedParser.parse(fixture("quirks.xml")).episodes
        #expect(episodes.map(\.guid) ==
            ["https://example.cn/audio/88.m4a", "trailer-1", "ep-undated"])
        #expect(episodes[2].publishedAt == nil)
        #expect(episodes[2].durationSec == nil)
        #expect(episodes[2].audioBytes == nil)
    }

    @Test func readsMovedAddressAndSerialType() throws {
        let show = try FeedParser.parse(fixture("moved.xml"))
        #expect(show.newFeedUrl == "https://new.example.com/long-build.xml")
        #expect(show.isSerial == true)
    }

    @Test func readsTranscriptLinksInFeedOrderAndSkipsOnesWithoutAnAddress() throws {
        let episodes = try FeedParser.parse(fixture("transcripts.xml")).episodes
        #expect(episodes[0].transcripts == [
            FeedTranscript(url: "https://example.com/tr-2.html", type: "text/html", language: nil),
            FeedTranscript(url: "https://example.com/tr-2.vtt", type: "text/vtt", language: "en"),
        ])
        #expect(episodes[0].preferredTranscript?.url == "https://example.com/tr-2.vtt")
    }

    @Test func anEpisodeWithoutTranscriptTagsHasNone() throws {
        let episodes = try FeedParser.parse(fixture("transcripts.xml")).episodes
        #expect(episodes[1].guid == "tr-1")
        #expect(episodes[1].transcripts == [])
        #expect(episodes[1].preferredTranscript == nil)
    }

    @Test func preferredTranscriptPicksByTypeThenFallsBackToTheFirst() {
        func episode(_ types: [String?]) -> FeedEpisode {
            FeedEpisode(
                guid: "g", title: "t", audioUrl: "https://example.com/a.mp3",
                transcripts: types.enumerated().map { index, type in
                    FeedTranscript(url: "https://example.com/\(index)", type: type)
                })
        }
        #expect(episode(["text/plain", "application/json"]).preferredTranscript?.type
            == "application/json")
        #expect(episode(["text/html", "application/x-subrip"]).preferredTranscript?.type
            == "application/x-subrip")
        #expect(episode(["text/html", "application/srt"]).preferredTranscript?.type
            == "application/srt")
        #expect(episode(["text/plain", "Text/HTML"]).preferredTranscript?.type == "Text/HTML")
        #expect(episode(["TEXT/VTT", "application/x-subrip"]).preferredTranscript?.type == "TEXT/VTT")
        #expect(episode(["application/pdf", nil]).preferredTranscript?.url == "https://example.com/0")
        #expect(episode([]).preferredTranscript == nil)
    }

    @Test func brokenXmlIsMalformed() throws {
        let data = try fixture("broken.xml")
        #expect {
            try FeedParser.parse(data)
        } throws: { error in
            if case FeedError.malformed = error { return true }
            return false
        }
    }

    @Test func aWebPageIsNotAFeed() throws {
        let data = try fixture("notfeed.html")
        #expect(throws: FeedError.notAFeed) { try FeedParser.parse(data) }
        #expect(throws: FeedError.notAFeed) { try FeedParser.parse(Data("hello".utf8)) }
    }

    @Test func parsesTwoThousandFiveHundredEpisodesQuickly() throws {
        var xml = "<?xml version=\"1.0\"?><rss version=\"2.0\"><channel><title>Big</title>"
        for index in 0..<2500 {
            xml += "<item><title>Episode \(index)</title><guid>big-\(index)</guid>"
            xml += "<enclosure url=\"https://example.com/\(index).mp3\" type=\"audio/mpeg\"/></item>"
        }
        xml += "</channel></rss>"
        let data = Data(xml.utf8)
        var count = 0
        let elapsed = try ContinuousClock().measure {
            count = try FeedParser.parse(data).episodes.count
        }
        #expect(count == 2500)
        #expect(elapsed < .seconds(5))
    }

    /// Runs only when real feeds are saved in `Fixtures/real/` (see the README there). The public
    /// repository ships none.
    @Test(.enabled(if: !savedRealFeeds.isEmpty,
                   "No saved real feeds: put your own .xml feed files in Fixtures/real/."))
    func parsesTheSavedRealFeeds() throws {
        for url in savedRealFeeds {
            let file = url.lastPathComponent
            let show = try FeedParser.parse(Data(contentsOf: url))
            #expect(!show.title.isEmpty, "\(file): empty show title")
            #expect(!show.episodes.isEmpty, "\(file): no episodes")
            #expect(show.episodes.allSatisfy { !$0.guid.isEmpty && !$0.audioUrl.isEmpty },
                    "\(file): an episode has no guid or no audio address")
            let dated = show.episodes.filter { $0.publishedAt != nil }.count
            #expect(dated * 10 >= show.episodes.count * 9, "\(file): fewer than 90% of dates parsed")
            #expect(Set(show.episodes.map(\.guid)).count == show.episodes.count,
                    "\(file): duplicate guids")
        }
    }
}

/// The `.xml` files in `Fixtures/real/`, sorted by name; empty when there are none.
private let savedRealFeeds: [URL] = {
    guard let fixtures = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
        return []
    }
    let real = fixtures.appendingPathComponent("real")
    let names = (try? FileManager.default.contentsOfDirectory(atPath: real.path)) ?? []
    return names.filter { $0.hasSuffix(".xml") }.sorted().map { real.appendingPathComponent($0) }
}()
