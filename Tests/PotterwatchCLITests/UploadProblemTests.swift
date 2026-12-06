import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let modelId = ShowID.make(feedUrl: feedUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

/// Model Talk and Chip Wars Weekly on the list, read through `cloud`.
private func worldWithTwoShows(_ cloud: FakeCloud) async throws -> World {
    let world = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly"),
    ], cloud: cloud)
    _ = await world.run("add", feedUrl)
    _ = await world.run("add", chipsUrl)
    return world
}

private func inode(_ url: URL) throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int
}

@Suite struct UploadProblemTests {
    @Test func doctorReportsAStuckCardAndSuggestsRepair() async throws {
        let world = try await worldWithTwoShows(
            FakeCloud(uploadProblems: ["shows/\(modelId).json": .quotaExceeded]))
        let result = await world.run("doctor")
        #expect(result.exitCode == 0)
        #expect(result.stdout == """
            folder: \(world.root.path)
            available: yes
            shows: 2
            state files: 0
            problems: none
            not uploaded to iCloud:
              Model Talk (\(modelId)): iCloud is full
            Free some iCloud space if it is full, then run 'potterwatch doctor --repair' to write these cards again.
            """)
    }

    @Test func doctorJsonCarriesTheStuckCards() async throws {
        let world = try await worldWithTwoShows(
            FakeCloud(uploadProblems: ["shows/\(modelId).json": .quotaExceeded]))
        let result = await world.run("doctor", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.DoctorOutput.self, result)
        #expect(output.problems.isEmpty)
        #expect(output.notUploaded == [CLI.NotUploadedRow(
            id: modelId, title: "Model Talk", kind: "quotaExceeded", message: "iCloud is full")])
        #expect(output.rewritten == nil)
    }

    @Test func doctorWithoutRepairWritesNothing() async throws {
        let world = try await worldWithTwoShows(
            FakeCloud(uploadProblems: ["shows/\(modelId).json": .quotaExceeded]))
        let card = world.env.folder.shows.appendingPathComponent("\(modelId).json")
        let before = try inode(card)
        _ = await world.run("doctor")
        #expect(try inode(card) == before)
    }

    @Test func doctorRepairWritesTheStuckCardAgain() async throws {
        let world = try await worldWithTwoShows(
            FakeCloud(uploadProblems: ["shows/\(modelId).json": .quotaExceeded]))
        let card = world.env.folder.shows.appendingPathComponent("\(modelId).json")
        let other = world.env.folder.shows.appendingPathComponent("\(chipsId).json")
        let bytes = try Data(contentsOf: card)
        let (cardBefore, otherBefore) = (try inode(card), try inode(other))

        let result = await world.run("doctor", "--repair", "--json")
        #expect(result.exitCode == 0)
        #expect(try decode(CLI.DoctorOutput.self, result).rewritten == [modelId])
        #expect(try inode(card) != cardBefore)
        #expect(try Data(contentsOf: card) == bytes)
        #expect(try inode(other) == otherBefore)
    }

    @Test func doctorRepairTextSaysWhatWasWritten() async throws {
        let world = try await worldWithTwoShows(
            FakeCloud(uploadProblems: ["shows/\(modelId).json": .quotaExceeded]))
        let result = await world.run("doctor", "--repair")
        #expect(result.stdout.hasSuffix("""
            not uploaded to iCloud:
              Model Talk (\(modelId)): iCloud is full
            wrote again: Model Talk (\(modelId)). Run 'potterwatch doctor' in a minute to see whether iCloud took them.
            """))
    }

    @Test func doctorNamesFilesStillInICloudAndFetchesFirst() async throws {
        let cloud = FakeCloud(placeholders: ["state/\(modelId).json"])
        let world = try await worldWithTwoShows(cloud)
        try world.store.write(ShowState(showId: modelId, sort: .newestFirst))
        let result = await world.run("doctor", "--json")
        #expect(result.exitCode == 0)
        #expect(cloud.fetches == 1)
        let output = try decode(CLI.DoctorOutput.self, result)
        #expect(output.states == 0)
        #expect(output.notDownloaded == ["state/\(modelId).json"])
        let text = await world.run("doctor")
        #expect(text.stdout.hasSuffix("""
            problems: none
            not downloaded from iCloud yet:
              state/\(modelId).json
            """))
        _ = await world.run("doctor", "--fetch")
        #expect(cloud.forces == [false, false, true])
    }

    @Test func aHealthyDoctorJsonHasNoNewFields() async throws {
        let world = try await worldWithTwoShows(FakeCloud())
        let result = await world.run("doctor", "--json")
        #expect(!result.stdout.contains("notDownloaded"))
        #expect(!result.stdout.contains("notUploaded"))
        #expect(!result.stdout.contains("rewritten"))
    }

    @Test func listSaysICloudIsFullForThatShow() async throws {
        let world = try await worldWithTwoShows(
            FakeCloud(uploadProblems: ["shows/\(modelId).json": .quotaExceeded]))
        let text = await world.run("list")
        #expect(text.exitCode == 0)
        #expect(text.stdout.contains("""
            \(modelId)  Model Talk
              added 2026-12-03 by agent
              not uploaded to iCloud: iCloud is full
            """))
        let rows = try decode([CLI.ListRow].self, await world.run("list", "--json"))
        #expect(rows.first { $0.id == modelId }?.uploadProblem == "iCloud is full")
        #expect(rows.first { $0.id == chipsId }?.uploadProblem == nil)
    }

    @Test func anotherUploadErrorKeepsItsReason() async throws {
        let world = try await worldWithTwoShows(FakeCloud(
            uploadProblems: ["shows/\(chipsId).json": .other("The server is unreachable.")]))
        let text = await world.run("list")
        #expect(text.stdout.contains("  not uploaded to iCloud: The server is unreachable."))
        let doctor = try decode(CLI.DoctorOutput.self, await world.run("doctor", "--json"))
        #expect(doctor.notUploaded?.map(\.kind) == ["other"])
    }

    @Test func repairWorksOnlyWithDoctor() async throws {
        let result = try await makeWorld().run("list", "--repair")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "--repair works only with doctor.")
        #expect(try Arguments.parse(["doctor", "--repair"]).repair)
    }
}
