import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct PreviewRuleTests {
    @Test func trailersAreShortPreviewsWhateverTheirLength() {
        #expect(PreviewRule.isShortPreview(episodeType: "trailer", durationSec: 3600))
        #expect(PreviewRule.isShortPreview(episodeType: "Trailer", durationSec: nil))
    }

    @Test func episodesUnderFiveMinutesAreShortPreviews() {
        #expect(PreviewRule.isShortPreview(episodeType: nil, durationSec: 299))
        #expect(PreviewRule.isShortPreview(episodeType: "full", durationSec: 90))
    }

    @Test func fiveMinutesOrMoreIsANormalEpisode() {
        #expect(!PreviewRule.isShortPreview(episodeType: nil, durationSec: 300))
        #expect(!PreviewRule.isShortPreview(episodeType: "bonus", durationSec: 3000))
    }

    @Test func unknownOrZeroLengthIsNotAShortPreview() {
        #expect(!PreviewRule.isShortPreview(episodeType: nil, durationSec: nil))
        #expect(!PreviewRule.isShortPreview(episodeType: "full", durationSec: 0))
    }
}

@Suite struct PlayNextTests {
    /// Feed order is newest first: e4 (newest), e3, e2, e1 (oldest).
    private func show(
        finished: Set<String> = [], previews: Set<String> = []
    ) -> [PlayNextCandidate] {
        let days = ["e4": 4, "e3": 3, "e2": 2, "e1": 1]
        return ["e4", "e3", "e2", "e1"].map { guid in
            PlayNextCandidate(
                guid: guid,
                publishedAt: Date(timeIntervalSince1970: Double(days[guid]!) * 86_400),
                isShortPreview: previews.contains(guid),
                isFinished: finished.contains(guid)
            )
        }
    }

    @Test func playsTheNextNewerEpisode() {
        let next = PlayNext.next(after: "e3", in: show(),
                                 unplayedOnly: false, hidePreviews: false)
        #expect(next == "e4")
        #expect(PlayNext.next(after: "e1", in: show(),
                              unplayedOnly: false, hidePreviews: false) == "e2")
    }

    @Test func stopsAfterTheNewestEpisode() {
        #expect(PlayNext.next(after: "e4", in: show(),
                              unplayedOnly: false, hidePreviews: false) == nil)
    }

    @Test func unplayedOnlySkipsFinishedEpisodes() {
        let next = PlayNext.next(after: "e1", in: show(finished: ["e2", "e3"]),
                                 unplayedOnly: true, hidePreviews: false)
        #expect(next == "e4")
    }

    @Test func finishedEpisodesStillPlayWhenTheFilterIsOff() {
        let next = PlayNext.next(after: "e1", in: show(finished: ["e2"]),
                                 unplayedOnly: false, hidePreviews: false)
        #expect(next == "e2")
    }

    @Test func hidePreviewsSkipsShortPreviews() {
        let next = PlayNext.next(after: "e1", in: show(previews: ["e2"]),
                                 unplayedOnly: false, hidePreviews: true)
        #expect(next == "e3")
    }

    @Test func theCurrentEpisodeMayItselfBeFinishedOrHidden() {
        let next = PlayNext.next(after: "e2", in: show(finished: ["e2"], previews: ["e2"]),
                                 unplayedOnly: true, hidePreviews: true)
        #expect(next == "e3")
    }

    @Test func nothingLeftAfterFiltersMeansStop() {
        let next = PlayNext.next(after: "e3", in: show(finished: ["e4"]),
                                 unplayedOnly: true, hidePreviews: false)
        #expect(next == nil)
    }

    @Test func unknownCurrentEpisodeMeansStop() {
        #expect(PlayNext.next(after: "nope", in: show(),
                              unplayedOnly: false, hidePreviews: false) == nil)
    }

    @Test func orderingsAreMirrorImages() {
        let newest = PlayNext.ordered(show(), by: .newestFirst).map(\.guid)
        let oldest = PlayNext.ordered(show(), by: .oldestFirst).map(\.guid)
        #expect(newest == ["e4", "e3", "e2", "e1"])
        #expect(oldest == ["e1", "e2", "e3", "e4"])
    }

    @Test func sameDateUsesTheOldestFirstOrder() {
        let sameDay = Date(timeIntervalSince1970: 86_400)
        let episodes = [
            PlayNextCandidate(guid: "a", publishedAt: sameDay, isShortPreview: false, isFinished: false),
            PlayNextCandidate(guid: "b", publishedAt: sameDay, isShortPreview: false, isFinished: false),
            PlayNextCandidate(guid: "older", publishedAt: .init(timeIntervalSince1970: 1), isShortPreview: false, isFinished: false),
            PlayNextCandidate(guid: "undated", publishedAt: nil, isShortPreview: false, isFinished: false),
        ]
        #expect(PlayNext.next(after: "b", in: episodes,
                              unplayedOnly: false, hidePreviews: false) == "a")
        #expect(PlayNext.next(after: "a", in: episodes,
                              unplayedOnly: false, hidePreviews: false) == nil)
        #expect(PlayNext.next(after: "undated", in: episodes,
                              unplayedOnly: false, hidePreviews: false) == "older")
        #expect(PlayNext.next(after: "older", in: episodes,
                              unplayedOnly: false, hidePreviews: false) == "b")
    }

    @Test func sameDateKeepsFeedOrderAndUndatedEpisodesCountAsOldest() {
        let sameDay = Date(timeIntervalSince1970: 86_400)
        let episodes = [
            PlayNextCandidate(guid: "a", publishedAt: sameDay, isShortPreview: false, isFinished: false),
            PlayNextCandidate(guid: "b", publishedAt: sameDay, isShortPreview: false, isFinished: false),
            PlayNextCandidate(guid: "undated", publishedAt: nil, isShortPreview: false, isFinished: false),
        ]
        #expect(PlayNext.ordered(episodes, by: .newestFirst).map(\.guid) == ["a", "b", "undated"])
        #expect(PlayNext.ordered(episodes, by: .oldestFirst).map(\.guid) == ["undated", "b", "a"])
    }
}
