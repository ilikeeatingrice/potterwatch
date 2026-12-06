import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadFormatsTests {
    let now = date("2026-12-04T12:00:00Z")

    @Test func hiddenLineNamesWhatEachFilterHides() {
        #expect(Formats.hiddenLine(HiddenCounts(played: 210, previews: 3))
            == "Hidden by your filters: 210 played episodes and 3 short previews.")
        #expect(Formats.hiddenLine(HiddenCounts(played: 1, previews: 0))
            == "Hidden by your filters: 1 played episode.")
        #expect(Formats.hiddenLine(HiddenCounts(played: 0, previews: 1))
            == "Hidden by your filters: 1 short preview.")
        #expect(Formats.hiddenLine(HiddenCounts(played: 0, previews: 0)) == nil)
    }

    @Test func storageInMegabytesAndGigabytes() {
        #expect(Formats.storage(0) == "0 MB")
        #expect(Formats.storage(300_000) == "1 MB")
        #expect(Formats.storage(142_400_000) == "142 MB")
        #expect(Formats.storage(1_234_000_000) == "1.2 GB")
    }

    @Test func savedLineCountsEpisodesAndBytes() {
        #expect(Formats.savedLine(count: 0, bytes: 0) == "Nothing saved on the phone")
        #expect(Formats.savedLine(count: 1, bytes: 52_000_000) == "1 episode · 52 MB")
        #expect(Formats.savedLine(count: 3, bytes: 142_400_000) == "3 episodes · 142 MB")
    }

    @Test func backgroundCheckLine() {
        #expect(Formats.backgroundCheckLine(nil, now: now, calendar: utc)
            == "No background check yet")
        #expect(Formats.backgroundCheckLine(date("2026-12-04T06:12:00Z"), now: now, calendar: utc)
            == "Last background check today at 6:12")
        #expect(Formats.backgroundCheckLine(date("2026-12-02T23:05:00Z"), now: now, calendar: utc)
            == "Last background check Dec 2 at 23:05")
    }
}
