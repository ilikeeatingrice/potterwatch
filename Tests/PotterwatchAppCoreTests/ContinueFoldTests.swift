import Testing
@testable import PotterwatchAppCore

@Suite struct ContinueFoldTests {
    @Test func smallListsShowEveryRowWithoutALine() {
        for total in [0, 1, 3] {
            for isOpen in [false, true] {
                #expect(ContinueFold.visibleCount(total: total, isOpen: isOpen) == total)
                #expect(ContinueFold.line(rows: total, count: total + 1, isOpen: isOpen) == nil)
            }
        }
    }

    @Test func largerListsOpenAndClose() {
        #expect(ContinueFold.rowsWhenClosed == 3)
        for total in [4, 19] {
            #expect(ContinueFold.visibleCount(total: total, isOpen: false) == 3)
            #expect(ContinueFold.visibleCount(total: total, isOpen: true) == total)
            #expect(ContinueFold.line(rows: total, count: total, isOpen: true) == "Show fewer")
        }
    }

    /// The approved mockup (`HomeMany.dc.html`): 20 started episodes are the large one and 19
    /// rows, and the line says "Show all 20".
    @Test func theLineCountsEveryStartedEpisodeTheLargeOneIncluded() {
        #expect(ContinueFold.line(rows: 19, count: 20, isOpen: false) == "Show all 20")
        // The large panel holds something that is not on the list: 20 rows, still 20.
        #expect(ContinueFold.line(rows: 20, count: 20, isOpen: false) == "Show all 20")
        #expect(ContinueFold.line(rows: 4, count: 5, isOpen: false) == "Show all 5")
        // Four started episodes are the large one and 3 rows: nothing is hidden, no line.
        #expect(ContinueFold.line(rows: 3, count: 4, isOpen: false) == nil)
    }
}
