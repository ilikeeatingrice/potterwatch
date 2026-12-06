import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

extension World {
    func health(cloud: (any CloudFolder)? = nil) -> CloudHealth {
        CloudHealth(database: database, cloud: cloud ?? self.cloud, stateWriter: stateWriter)
    }

    /// The cloud folder over `cloudRoot` with a fake upload reader.
    func cloud(uploadProblem: CloudUploadProblem?) -> DirectoryCloudFolder {
        DirectoryCloudFolder(root: cloudRoot, status: CloudStatusReader(
            isDownloaded: { _ in true }, uploadProblem: { _ in uploadProblem }))
    }
}

@Suite struct CloudHealthTests {
    private func scripted(_ status: CloudStatus) -> ScriptedCloudFolder {
        var folder = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        folder.currentStatus = status
        return folder
    }

    @Test func aHealthyFolderGivesNoNotice() async throws {
        let world = try World()
        try world.insertShow(showA)
        let report = await world.health().report()
        #expect(report == CloudReport(status: .available))
        #expect(report.notice == nil)
        #expect(report.settingsLine == "On. Agent changes arrive in about a minute.")
    }

    @Test func signedOutAndOffForTheAppEachHaveTheirReason() async throws {
        let world = try World()
        let signedOut = await world.health(cloud: scripted(.signedOut)).report()
        #expect(signedOut.notice == .signedOut)
        #expect(signedOut.settingsLine == CloudNotice.signedOut.reason)
        #expect(await world.health(cloud: scripted(.offForApp)).report().notice == .offForApp)
        #expect(await world.health(cloud: scripted(.notReady)).report().notice == nil)
        #expect(await world.health(cloud: scripted(.notReady)).report().settingsLine
            == "Waiting for iCloud to answer.")
        #expect(CloudNotice.title == "Agent changes are not arriving")
        #expect(CloudNotice.full.reason
            == "iCloud is full. Free some space in iCloud. The app sends its changes again by itself.")
    }

    @Test func aFullICloudIsReportedFromTheUploadError() async throws {
        let world = try World()
        try world.insertShow(showA)
        let report = await world.health(cloud: world.cloud(uploadProblem: .quotaExceeded)).report()
        #expect(report.notice == .full)
    }

    @Test func anotherUploadErrorIsNamedInSettingsButIsNoNotice() async throws {
        let world = try World()
        try world.insertShow(showA)
        let report = await world.health(cloud: world.cloud(uploadProblem: .other("Server busy."))).report()
        #expect(report.notice == nil)
        #expect(report.settingsLine == "iCloud has not uploaded some of the app's files: Server busy.")
    }

    @Test func removedShowsAreNotAsked() async throws {
        let world = try World()
        try world.insertShow(showA) { $0.removedAt = date("2026-12-02T00:00:00Z") }
        #expect(await world.health(cloud: world.cloud(uploadProblem: .quotaExceeded)).report().notice == nil)
    }

    @Test func stuckFilesAreWrittenAgainAndAMissingCardIsNotMadeUp() async throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertShow(showB)
        try await world.cloud.write(card(showA))
        let stuck = world.cloud(uploadProblem: .quotaExceeded)
        #expect(await world.health(cloud: stuck).rewriteStuckFiles() == [showA, showB])
        #expect(world.cloud.store.state(id: showA) != nil)
        #expect(world.cloud.store.state(id: showB) != nil)
        #expect(world.cloud.store.card(id: showA) != nil)
        #expect(world.cloud.store.card(id: showB) == nil)
    }

    @Test func nothingIsWrittenAgainWhileICloudIsAway() async throws {
        let world = try World()
        try world.insertShow(showA)
        #expect(await world.health(cloud: scripted(.signedOut)).rewriteStuckFiles() == [])
    }

    @Test func theSimulatedFullFolderReportsFullButStillWrites() async throws {
        let world = try World()
        try world.insertShow(showA)
        let simulated = SimulatedFullCloudFolder(base: world.cloud)
        #expect(await simulated.uploadProblem(showId: showA) == .quotaExceeded)
        try await simulated.write(card(showA))
        #expect(world.cloud.store.card(id: showA) != nil)
        #expect(await world.health(cloud: simulated).report().notice == .full)
    }
}
