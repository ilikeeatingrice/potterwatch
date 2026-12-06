import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct FormatsTests {
    let now = date("2026-12-03T12:00:00Z")

    @Test func clockShowsMinutesAndSeconds() {
        #expect(Formats.clock(1872.9) == "31:12")
        #expect(Formats.clock(5) == "0:05")
        #expect(Formats.clock(3723) == "1:02:03")
        #expect(Formats.clock(-4) == "0:00")
    }

    @Test func timeLeftInBothStyles() {
        #expect(Formats.clockLeft(position: 1872, duration: 3260) == "23:08 left")
        #expect(Formats.minutesLeft(position: 1872, duration: 3260) == "23 min left")
        #expect(Formats.minutesLeft(position: 3250, duration: 3260) == "1 min left")
    }

    @Test func lengthInMinutesAndHours() {
        #expect(Formats.length(3120) == "52 min")
        #expect(Formats.length(3900) == "1 h 5 min")
        #expect(Formats.length(7200) == "2 h")
        #expect(Formats.length(nil) == nil)
    }

    @Test func relativeDays() {
        #expect(Formats.relativeDay(date("2026-12-03T01:00:00Z"), now: now, calendar: utc) == "Today")
        #expect(Formats.relativeDay(date("2026-12-02T23:00:00Z"), now: now, calendar: utc) == "Yesterday")
        #expect(Formats.relativeDay(date("2026-11-26T10:00:00Z"), now: now, calendar: utc) == "Nov 26")
        #expect(Formats.relativeDay(date("2025-11-26T10:00:00Z"), now: now, calendar: utc) == "Nov 26, 2025")
    }

    @Test func dayNumberAndMonth() {
        #expect(Formats.dayNumber(date("2026-12-03T10:00:00Z"), calendar: utc) == "03")
        #expect(Formats.monthLabel(date("2026-12-03T10:00:00Z"), calendar: utc) == "DEC")
        #expect(Formats.dayNumber(nil, calendar: utc) == "--")
    }

    @Test func checkedLine() {
        #expect(Formats.checkedLine(date("2026-12-03T07:02:00Z"), now: now, calendar: utc) == "Feeds checked 7:02")
        #expect(Formats.checkedLine(date("2026-11-26T07:02:00Z"), now: now, calendar: utc) == "Feeds checked Nov 26")
        #expect(Formats.checkedLine(nil, now: now, calendar: utc) == "Feeds not checked yet")
    }

    @Test func countsAndSpeed() {
        #expect(Formats.episodes(1) == "1 episode")
        #expect(Formats.episodes(3) == "3 episodes")
        #expect(Formats.showsLine(shows: 5, new: 4) == "5 shows · 4 new")
        #expect(Formats.showsLine(shows: 1, new: 0) == "1 show")
        #expect(Formats.speed(1.2) == "1.2×")
        #expect(Formats.speed(2) == "2.0×")
    }

    @Test func cadenceFromEpisodeDates() {
        let weekly = (0..<6).map { now.addingTimeInterval(-Double($0) * 7 * 86_400) }
        #expect(Formats.cadence(weekly) == "Weekly")
        let daily = (0..<6).map { now.addingTimeInterval(-Double($0) * 86_400) }
        #expect(Formats.cadence(daily) == "Daily")
        #expect(Formats.cadence([now, now]) == nil)
        #expect(Formats.showLine(cadence: "Weekly", episodeCount: 214) == "Weekly · 214 episodes")
        #expect(Formats.showLine(cadence: nil, episodeCount: 1) == "1 episode")
    }
}
