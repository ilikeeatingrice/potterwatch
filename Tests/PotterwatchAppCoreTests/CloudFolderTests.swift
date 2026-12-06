import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct DirectoryCloudFolderTests {
    @Test func anExistingFolderIsAvailableAndAMissingOneIsNotReady() async throws {
        let folder = DirectoryCloudFolder(root: try tempFolder())
        #expect(await folder.status == .available)
        let missing = DirectoryCloudFolder(
            root: FileManager.default.temporaryDirectory.appendingPathComponent("pw-missing-\(UUID())"))
        #expect(await missing.status == .notReady)
    }

    @Test func listsWhatWasWrittenAndIsComplete() async throws {
        let folder = DirectoryCloudFolder(root: try tempFolder())
        try await folder.write(card(showA))
        try await folder.write(card(showB))
        let listing = try await folder.listCards()
        #expect(listing.cards.map(\.id) == [showA, showB])
        #expect(listing.isComplete)
        #expect(listing.unreadableIds.isEmpty)
    }

    @Test func aDamagedCardIsReportedAsUnreadableNotMissing() async throws {
        let root = try tempFolder()
        let folder = DirectoryCloudFolder(root: root)
        try await folder.write(card(showA))
        try Data("{ broken".utf8).write(to: root.appendingPathComponent("shows/\(showB).json"))
        let listing = try await folder.listCards()
        #expect(listing.cards.map(\.id) == [showA])
        #expect(listing.unreadableIds == [showB])
    }

    @Test func removeCardAndStatesRoundTrip() async throws {
        let folder = DirectoryCloudFolder(root: try tempFolder())
        try await folder.write(card(showA))
        try await folder.removeCard(id: showA)
        #expect(try await folder.listCards().cards.isEmpty)
        try await folder.write(ShowState(showId: showA, sort: .oldestFirst))
        #expect(try await folder.loadStates().map(\.sort) == [.oldestFirst])
        #expect(await folder.uploadProblem(showId: showA) == nil)
    }

    @Test func aPlaceholderCardCountsAsPresentAndUploadProblemsAreRead() async throws {
        let root = try tempFolder()
        let plain = DirectoryCloudFolder(root: root)
        try await plain.write(card(showA))
        try await plain.write(card(showB))
        try await plain.write(ShowState(showId: showB, sort: .newestFirst))
        let placeholder = "\(showB).json"
        let fake = CloudStatusReader(
            isDownloaded: { $0.lastPathComponent != placeholder || $0.path.contains("/state/") },
            uploadProblem: { url in
                url.path.contains("/state/") ? .quotaExceeded : nil
            })
        let folder = DirectoryCloudFolder(root: root, status: fake)
        let listing = try await folder.listCards()
        #expect(listing.cards.map(\.id) == [showA])
        #expect(listing.unreadableIds == [showB])
        #expect(await folder.uploadProblem(showId: showB) == .quotaExceeded)
    }
}
