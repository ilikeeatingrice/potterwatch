import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct ShowCoverAddressesTests {
    @Test func onlyDistinctNonemptyCoversOfShowsOnTheListAreReturned() throws {
        let world = try World()
        defer { try? FileManager.default.removeItem(at: world.cloudRoot) }
        try world.insertShow(showA) { $0.artworkUrl = "https://example.com/a.jpg" }
        try world.insertShow(showB) { $0.artworkUrl = "https://example.com/a.jpg" }
        try world.insertShow("removed") {
            $0.artworkUrl = "https://example.com/removed.jpg"
            $0.removedAt = world.clock.now
        }
        try world.insertShow("nil")
        try world.insertShow("empty") { $0.artworkUrl = "" }
        #expect(try Library(database: world.database).showCoverAddresses() == ["https://example.com/a.jpg"])
    }
}
