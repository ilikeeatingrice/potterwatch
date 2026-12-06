import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct ModelsTests {
    @Test func decodesTheSpecCard() throws {
        let card = try PotterwatchJSON.decoder().decode(ShowCard.self, from: fixture("card.json"))
        #expect(card.v == 1)
        #expect(card.id == "3f9a1c0b7e2d")
        #expect(card.feedUrl == "https://example.com/feed.xml")
        #expect(card.title == "Model Talk")
        #expect(card.author == "Example Media")
        #expect(card.directoryId == 1234567890)
        #expect(card.addedAt == date("2026-12-03T20:15:00Z"))
        #expect(card.addedBy == .agent)
        #expect(card.note == "Asked for a weekly show about small language models.")
    }

    @Test func decodesTheSpecState() throws {
        let state = try PotterwatchJSON.decoder().decode(ShowState.self, from: fixture("state.json"))
        #expect(state.showId == "3f9a1c0b7e2d")
        #expect(state.sort == .newestFirst)
        #expect(state.unplayedOnly)
        #expect(state.hidePreviews)
        #expect(state.lastCheckError == nil)
        #expect(state.episodes.count == 1)
        #expect(state.episodes[0].guid == "ep-213")
        #expect(state.episodes[0].positionSec == 1872)
        #expect(state.episodes[0].finishedAt == nil)
    }

    @Test func cardSurvivesARoundTrip() throws {
        let card = ShowCard(
            id: "0123456789ab", feedUrl: "https://example.com/a.xml", title: "A",
            addedAt: date("2026-12-01T00:00:00Z"), addedBy: .phone
        )
        let data = try PotterwatchJSON.encoder().encode(card)
        let back = try PotterwatchJSON.decoder().decode(ShowCard.self, from: data)
        #expect(back == card)
        #expect(back.v == 1)
        #expect(back.author == nil)
    }

    @Test func encodedCardUsesIsoDatesAndPlainSlashes() throws {
        let card = ShowCard(
            id: "0123456789ab", feedUrl: "https://example.com/a.xml", title: "A",
            addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent
        )
        let text = String(decoding: try PotterwatchJSON.encoder().encode(card), as: UTF8.self)
        #expect(text.contains("\"addedAt\" : \"2026-12-01T00:00:00Z\""))
        #expect(text.contains("https://example.com/a.xml"))
        #expect(text.contains("\"addedBy\" : \"agent\""))
    }
}
