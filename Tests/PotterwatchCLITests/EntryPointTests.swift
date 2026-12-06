import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

@Suite struct EntryPointTests {
    @Test func noCommandPrintsUsageAndFails() async throws {
        let result = try await makeWorld().run()
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("usage: potterwatch"))
        #expect(result.stdout.isEmpty)
    }

    @Test func helpPrintsUsageAndSucceeds() async throws {
        let result = try await makeWorld().run("help")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("usage: potterwatch"))
        for command in ["search", "add", "remove", "list", "episodes", "new", "history", "doctor"] {
            #expect(result.stdout.contains("potterwatch \(command)"))
        }
    }

    @Test func anUnknownCommandFails() async throws {
        let result = try await makeWorld().run("dance")
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("Unknown command 'dance'."))
    }

    @Test func aBadOptionFailsWithItsMessage() async throws {
        let result = try await makeWorld().run("list", "--loud")
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("Unknown option --loud."))
    }

    @Test func aMissingFolderExitsWithTwoAndSaysWhatToDo() async throws {
        let world = try makeWorld(createFolder: false)
        let result = await world.run("list")
        #expect(result.exitCode == 2)
        #expect(result.stderr.contains("Open the Potterwatch app on the iPhone once"))
        #expect(result.stderr.contains(world.root.path))
    }

    @Test func resolveShowFindsByIdExactTitleAndUniquePart() throws {
        let cards = [
            ShowCard(id: "aaaaaaaaaaaa", feedUrl: "https://example.com/a.xml", title: "Model Talk",
                     addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent),
            ShowCard(id: "bbbbbbbbbbbb", feedUrl: "https://example.com/b.xml", title: "Model Talk Daily",
                     addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent),
            ShowCard(id: "cccccccccccc", feedUrl: "https://example.com/c.xml", title: "Chip Wars Weekly",
                     addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent),
        ]
        #expect(try CLI.resolveShow("bbbbbbbbbbbb", in: cards).title == "Model Talk Daily")
        #expect(try CLI.resolveShow("model talk", in: cards).id == "aaaaaaaaaaaa")
        #expect(try CLI.resolveShow("chip", in: cards).id == "cccccccccccc")
    }

    @Test func resolveShowExplainsNoMatchAndSeveralMatches() throws {
        let cards = [
            ShowCard(id: "aaaaaaaaaaaa", feedUrl: "https://example.com/a.xml", title: "Model Talk",
                     addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent),
            ShowCard(id: "bbbbbbbbbbbb", feedUrl: "https://example.com/b.xml", title: "Model Talk Daily",
                     addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent),
        ]
        #expect(throws: UserError("No show on the list matches 'jazz'. Run 'potterwatch list' to see the ids.")) {
            _ = try CLI.resolveShow("jazz", in: cards)
        }
        #expect(throws: UserError("'talk' matches more than one show: Model Talk (aaaaaaaaaaaa), Model Talk Daily (bbbbbbbbbbbb). Use the id.")) {
            _ = try CLI.resolveShow("talk", in: cards)
        }
    }

    @Test func formatHelpers() {
        #expect(Format.day(date("2026-12-03T23:59:00Z"), in: utcZone) == "2026-12-03")
        #expect(Format.day(nil, in: utcZone) == "no date")
        #expect(Format.length(3120) == "52 min")
        #expect(Format.length(20) == "1 min")
        #expect(Format.length(nil) == "unknown length")
    }
}
