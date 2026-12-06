import Foundation
import GRDB
import Testing
@testable import PotterwatchAppCore

@Suite struct HistoryTests {
    let now = date("2026-12-05T04:00:00Z")

    @Test func historyNeedsThirtySecondsOrAFinishAndATime() throws {
        let world = try World()
        try world.insertShow(showA)
        for (guid, position) in [("thirty", 30.0), ("twenty-nine", 29.0), ("untouched", 0.0), ("manual", 0.0)] {
            try world.insertEpisode(showA, guid, published: "2026-12-01T00:00:00Z", position: position)
        }
        for guid in ["thirty", "twenty-nine"] {
            try world.library.savePosition(.init(showId: showA, guid: guid),
                                          seconds: guid == "thirty" ? 30 : 29, now: now)
        }
        try world.insertEpisode(showA, "finished", published: "2026-12-01T00:00:00Z",
                                position: 10, lastPlayed: "2026-12-04T12:00:00Z",
                                finished: "2026-12-04T12:00:00Z")
        try world.insertEpisode(showA, "no-time", published: "2026-12-01T00:00:00Z", position: 30)
        let manual = EpisodeKey(showId: showA, guid: "manual")
        try world.library.markPlayed(manual, now: now)
        let page = try world.library.history(limit: 100)
        #expect(page.entries.map(\.id.guid) == ["manual", "thirty", "finished"])
        #expect(page.entries.first?.listenedAt == now)
        #expect(page.entries.first?.listenedAt == page.entries.first?.item.episode.finishedAt)
        try world.library.markUnplayed(manual)
        #expect(try world.library.history(limit: 100).entries.map(\.id.guid) == ["thirty", "finished"])
    }

    @Test func playingKeepsAnEpisodeDuringItsFirstThirtySeconds() throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "replay", published: "2026-12-01T00:00:00Z",
                                position: 5, lastPlayed: "2026-12-05T03:00:00Z")
        try world.insertEpisode(showA, "untouched", published: "2026-12-01T00:00:00Z")
        let key = EpisodeKey(showId: showA, guid: "replay")
        #expect(try world.library.history(limit: 100).entries.isEmpty)
        #expect(try world.library.history(limit: 100, playing: key).entries.map(\.id) == [key])
        #expect(try world.library.history(limit: 100, playing: .init(showId: showA, guid: "untouched")).entries.isEmpty)
    }

    @Test func historyOrdersByListeningTimeThenShowAndGuid() throws {
        let world = try World()
        for show in [showB, showA] {
            try world.insertShow(show)
            for guid in ["z", "a"] {
                try world.insertEpisode(show, guid, published: "2026-12-01T00:00:00Z",
                                        position: 30, lastPlayed: "2026-12-04T00:00:00Z")
            }
        }
        try world.insertEpisode(showB, "newest", published: "2026-12-01T00:00:00Z",
                                position: 30, lastPlayed: "2026-12-05T00:00:00Z")
        try world.insertEpisode(showA, "oldest", published: "2026-12-01T00:00:00Z",
                                position: 5, lastPlayed: "2026-12-02T00:00:00Z")
        try world.library.markPlayed(.init(showId: showA, guid: "oldest"), now: now)
        let entries = try world.library.history(limit: 100).entries
        #expect(entries.map(\.id) == [
            EpisodeKey(showId: showB, guid: "newest"),
            EpisodeKey(showId: showA, guid: "a"), EpisodeKey(showId: showA, guid: "z"),
            EpisodeKey(showId: showB, guid: "a"), EpisodeKey(showId: showB, guid: "z"),
            EpisodeKey(showId: showA, guid: "oldest")])
        #expect(entries.last?.listenedAt == date("2026-12-02T00:00:00Z"))
    }

    @Test func removedShowsAndEpisodesWithoutAudioAreLeftOut() throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertShow(showB) { $0.removedAt = now }
        for show in [showA, showB] {
            try world.insertEpisode(show, "ep", published: "2026-12-01T00:00:00Z",
                                    position: 30, lastPlayed: "2026-12-04T00:00:00Z")
        }
        try world.database.writer.write { db in
            try db.execute(sql: "UPDATE episode SET audioUrl = '' WHERE showId = ?", arguments: [showA])
        }
        for show in [showA, showB] {
            #expect(try world.library.history(limit: 100, playing: .init(showId: show, guid: "ep")).entries.isEmpty)
        }
    }

    @Test func historyLoadsStablePagesOfOneHundred() throws {
        let world = try World()
        try world.insertShow(showA)
        #expect(Library.historyPageSize == 100)
        for index in 0..<250 {
            try world.insertEpisode(showA, String(format: "%03d", index), published: "2026-12-01T00:00:00Z",
                                    position: 30, lastPlayed: "2026-12-04T00:00:00Z")
            if index == 99 {
                let exact = try world.library.history(limit: 100)
                #expect(exact.entries.count == 100)
                #expect(!exact.hasMore)
            }
        }
        let first = try world.library.history(limit: 100)
        let second = try world.library.history(limit: 200)
        let all = try world.library.history(limit: 300)
        #expect(first.entries.count == 100)
        #expect(first.hasMore)
        #expect(second.entries.count == 200)
        #expect(second.hasMore)
        #expect(Array(second.entries.prefix(100)) == first.entries)
        #expect(all.entries.count == 250)
        #expect(!all.hasMore)
        for limit in [0, -1] {
            let empty = try world.library.history(limit: limit)
            #expect(empty.entries.isEmpty)
            #expect(empty.hasMore)
        }
        let emptyWorld = try World()
        #expect(try emptyWorld.library.history(limit: 0) == HistoryPage(entries: [], hasMore: false))
    }

    private var shanghai: Calendar {
        var calendar = utc
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    private func entry(_ guid: String, at time: String) -> HistoryEntry {
        let episode = EpisodeRecord(showId: showA, guid: guid, title: guid, audioUrl: "audio",
                                    firstSeenAt: now)
        return HistoryEntry(item: EpisodeItem(episode: episode, showTitle: "Show", showArtworkUrl: nil),
                            listenedAt: date(time))
    }

    @Test func daysUseThePhoneCalendarAndKeepEntryOrder() {
        let entries = [entry("late", at: "2026-12-04T16:30:00Z"),
                       entry("early", at: "2026-12-04T15:30:00Z"),
                       entry("earlier", at: "2026-12-04T15:00:00Z")]
        let utcDays = History.days(entries, calendar: utc)
        #expect(utcDays.count == 1)
        #expect(utcDays.first?.entries == entries)
        let days = History.days(entries, calendar: shanghai)
        #expect(days.map(\.day) == [date("2026-12-04T16:00:00Z"), date("2026-12-03T16:00:00Z")])
        #expect(days.map(\.id) == days.map(\.day))
        #expect(days.first?.entries == Array(entries.prefix(1)))
        #expect(days.last?.entries == Array(entries.dropFirst()))
        #expect(days.allSatisfy { $0.day == shanghai.startOfDay(for: $0.entries[0].listenedAt) })
        #expect(History.days([], calendar: shanghai).isEmpty)
    }

    /// The approved mockup (`History.dc.html`): "Today", "Yesterday", then "Tue, Dec 1".
    @Test func dayHeadingsSayTodayYesterdayThenTheWeekdayAndDate() {
        let entries = [entry("today", at: "2026-12-04T16:30:00Z"),
                       entry("yesterday", at: "2026-12-04T15:30:00Z"),
                       entry("older", at: "2026-12-02T04:00:00Z"),
                       entry("last-year", at: "2025-12-30T04:00:00Z")]
        #expect(History.days(entries, calendar: shanghai).map {
            Formats.historyDay($0.day, now: now, calendar: shanghai)
        } == ["Today", "Yesterday", "Wed, Dec 2", "Tue, Dec 30, 2025"])
    }

    @Test func listenedSaysPlayedOrMinutesLeftOrNothing() {
        var episode = entry("ep", at: "2026-12-04T16:30:00Z").item.episode
        #expect(Formats.listened(episode) == nil)
        episode.durationSec = 2000
        episode.positionSec = 100
        #expect(Formats.listened(episode) == "31 min left")
        episode.durationSec = 0
        #expect(Formats.listened(episode) == nil)
        episode.finishedAt = now
        #expect(Formats.listened(episode) == "Played")
        episode.durationSec = nil
        #expect(Formats.listened(episode) == "Played")
    }
}
