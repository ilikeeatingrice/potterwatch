import Testing
@testable import PotterwatchCore

@Suite struct ShowIDTests {
    @Test func normalizeLowercasesSchemeAndHostOnly() {
        #expect(ShowID.normalize("HTTPS://Example.COM/Feed.XML") == "https://example.com/Feed.XML")
    }

    @Test func normalizeDropsFragmentTrailingSlashAndSpaces() {
        #expect(ShowID.normalize("  https://example.com/feed/#top \n") == "https://example.com/feed")
        #expect(ShowID.normalize("https://example.com/") == "https://example.com")
    }

    @Test func normalizeKeepsTheQuery() {
        #expect(ShowID.normalize("https://example.com/feed?id=7") == "https://example.com/feed?id=7")
    }

    @Test func normalizeRejectsOtherSchemesAndGarbage() {
        #expect(ShowID.normalize("ftp://example.com/feed.xml") == nil)
        #expect(ShowID.normalize("not an address") == nil)
        #expect(ShowID.normalize("") == nil)
    }

    @Test func sameFeedWrittenDifferentlyGetsTheSameId() throws {
        let a = try #require(ShowID.make(feedUrl: "https://example.com/feed.xml"))
        let b = try #require(ShowID.make(feedUrl: "HTTPS://EXAMPLE.com/feed.xml#x"))
        #expect(a == b)
    }

    @Test func differentFeedsGetDifferentIds() throws {
        let a = try #require(ShowID.make(feedUrl: "https://example.com/a.xml"))
        let b = try #require(ShowID.make(feedUrl: "https://example.com/b.xml"))
        #expect(a != b)
    }

    @Test func idIsTwelveLowercaseHexCharacters() throws {
        let id = try #require(ShowID.make(feedUrl: "https://example.com/feed.xml"))
        #expect(id.count == 12)
        #expect(ShowID.isValid(id))
    }

    @Test func isValidRejectsPathTricks() {
        #expect(!ShowID.isValid("../../etc/pw"))
        #expect(!ShowID.isValid("0123456789AB"))
        #expect(!ShowID.isValid("0123456789a"))
        #expect(ShowID.isValid("0123456789ab"))
    }

    @Test func makeIsNilForABadAddress() {
        #expect(ShowID.make(feedUrl: "nope") == nil)
    }
}
