import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

/// The JSON Claude Code sends a PreToolUse hook, cut to the fields the guard reads.
private func hookInput(_ tool: String, _ input: [String: String]) -> Data {
    try! JSONSerialization.data(withJSONObject: [
        "hook_event_name": "PreToolUse", "tool_name": tool, "tool_input": input,
    ])
}

private let home = PotterwatchHome(root: URL(fileURLWithPath: "/home/someone/pw-home"))

@Suite struct HomeCommandTests {
    @Test func printsThePathsAndCreatesTheFolder() async throws {
        let world = try makeWorld()
        let root = try #require(world.env.home).root
        try FileManager.default.removeItem(at: root)
        let result = await world.run("home")
        #expect(result.exitCode == 0)
        #expect(result.stdout == """
            folder: \(root.path)
            journal: \(root.path)/journal.json
            taste notes: \(root.path)/TASTE.md
            weekly summaries: \(root.path)/weekly
            newest weekly summary: none
            """)
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(
            atPath: root.appendingPathComponent("weekly").path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
    }

    @Test func jsonNamesTheNewestWeeklySummary() async throws {
        let world = try makeWorld()
        let home = try #require(world.env.home)
        _ = await world.run("home")
        for name in ["2026-12-06.md", "2026-12-13.md", "notes.txt"] {
            try Data("Told: no\n".utf8).write(to: home.weekly.appendingPathComponent(name))
        }
        let output = try decode(CLI.HomeOutput.self, await world.run("home", "--json"))
        #expect(output.folder == home.root.path)
        #expect(output.taste == home.taste.path)
        #expect(output.newestWeekly == home.weekly.appendingPathComponent("2026-12-13.md").path)
    }

    @Test func worksBeforeTheICloudFolderExists() async throws {
        #expect(await (try makeWorld(createFolder: false)).run("home").exitCode == 0)
    }

    @Test func needsAHome() async throws {
        let result = try await makeWorld(journal: false).run("home")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "No journal folder is set.")
    }
}

@Suite struct WeeklyGuardTests {
    @Test func allowsReadCommandsAndWeeklyAdds() {
        for command in [
            "potterwatch suggestions --json", "potterwatch removed --json", "potterwatch home --json",
            "potterwatch history --days 90 --json", "potterwatch list --json",
            "potterwatch search slow history --limit 8 --json",
            "potterwatch episodes 3f9a1c0b7e2d --limit 5 --json",
            "/usr/local/bin/potterwatch list",
            "potterwatch add 1234567890 --suggest weekly --reason \"Calm, like Case Notes (one narrator).\" --like 3f9a1c0b7e2d --json",
            "potterwatch add 1234567890 --suggest \"weekly\" --reason 'It's calm.'",
        ] {
            #expect(WeeklyGuard.denial(command: command, dryRun: false) == nil, "\(command)")
        }
    }

    @Test func refusesEverythingElse() {
        let cases: [(String, String)] = [
            ("rm -rf ~", "The weekly job runs only potterwatch commands."),
            ("cat TASTE.md", "The weekly job runs only potterwatch commands."),
            ("ls", "The weekly job runs only potterwatch commands."),
            ("/tmp/potterwatch list", "The weekly job runs only potterwatch commands."),
            ("potterwatch list; rm -rf ~",
             "The weekly job runs one plain potterwatch command at a time: no ';'."),
            ("potterwatch list && ls",
             "The weekly job runs one plain potterwatch command at a time: no '&'."),
            ("potterwatch list | sh",
             "The weekly job runs one plain potterwatch command at a time: no '|'."),
            ("potterwatch search $(cat ~/.ssh/id_rsa)",
             "The weekly job runs one plain potterwatch command at a time: no '$'."),
            ("potterwatch search `id`",
             "The weekly job runs one plain potterwatch command at a time: no '`'."),
            ("potterwatch list > TASTE.md",
             "The weekly job runs one plain potterwatch command at a time: no '>'."),
            ("potterwatch list\nrm x",
             "The weekly job runs one plain potterwatch command at a time: no a line break."),
            ("potterwatch", "potterwatch needs a command."),
            ("potterwatch remove 3f9a1c0b7e2d", "The weekly job may not run 'potterwatch remove'."),
            ("potterwatch doctor --repair", "The weekly job may not run 'potterwatch doctor'."),
            ("potterwatch mark-suggestion x --suggest weekly --reason y",
             "The weekly job may not run 'potterwatch mark-suggestion'."),
            ("potterwatch weekly-guard", "The weekly job may not run 'potterwatch weekly-guard'."),
            ("potterwatch add https://example.com/f.xml --note hi",
             "The weekly job adds a show only with --suggest weekly."),
            ("potterwatch add https://example.com/f.xml --suggest onDemand --reason x",
             "The weekly job adds a show only with --suggest weekly."),
            ("potterwatch add https://example.com/f.xml --suggest weekly --reason x --again",
             "The weekly job never suggests a show again: no --again."),
        ]
        for (command, reason) in cases {
            #expect(WeeklyGuard.denial(command: command, dryRun: false) == reason, "\(command)")
        }
    }

    /// Change 2 from the planning session (deviations-08.md): the weekly run adds a show only by the
    /// directory id `potterwatch search` returns, given right after `add`. A feed address or an
    /// Apple Podcasts link typed into the weekly run is refused.
    @Test func aWeeklyAddTakesOnlyADirectoryId() {
        for command in [
            "potterwatch add 1234567890 --suggest weekly --reason x",
            "potterwatch add \"1234567890\" --suggest weekly --reason x --like 3f9a1c0b7e2d --json",
        ] {
            #expect(WeeklyGuard.denial(command: command, dryRun: false) == nil, "\(command)")
        }
        let refused = [
            "potterwatch add https://example.com/feed.xml --suggest \"weekly\" --reason 'It's calm.'",
            "potterwatch add https://podcasts.apple.com/us/podcast/x/id1234567890 --suggest weekly --reason x",
            "potterwatch add id1234567890 --suggest weekly --reason x",
            "potterwatch add 12345abc --suggest weekly --reason x",
            "potterwatch add --suggest weekly --reason x 1234567890",
            "potterwatch add -1 --suggest weekly --reason x",
            "potterwatch add \u{0661}\u{0662}\u{0663} --suggest weekly --reason x",
        ]
        for command in refused {
            #expect(WeeklyGuard.denial(command: command, dryRun: false)
                == "The weekly job adds a show only by the directory id from potterwatch search: "
                + "potterwatch add <digits> --suggest weekly ...", "\(command)")
        }
    }

    @Test func aDryRunReadsButNeverAdds() {
        #expect(WeeklyGuard.denial(command: "potterwatch suggestions --json", dryRun: true) == nil)
        #expect(WeeklyGuard.denial(
            command: "potterwatch add 1 --suggest weekly --reason x", dryRun: true)
            == "This is a dry run: nothing is added. Print the add command instead.")
    }

    @Test func writesOnlyTheTasteNotesAndWeeklySummaries() {
        let allowed = [
            "/home/someone/pw-home/TASTE.md",
            "/home/someone/pw-home/weekly/2026-12-06.md",
            "/home/someone/pw-home/./weekly/2026-12-13.md",
        ]
        for path in allowed {
            #expect(WeeklyGuard.denial(file: path, home: home, dryRun: false) == nil, "\(path)")
        }
        let refused = [
            "/home/someone/pw-home/journal.json",
            "/home/someone/pw-home/weekly/../journal.json",
            "/home/someone/pw-home/weekly/notes.txt",
            "/home/someone/pw-home/weekly/old/2026-12-06.md",
            "/home/someone/.zshrc",
            "/home/someone/Library/LaunchAgents/evil.plist",
        ]
        for path in refused {
            #expect(WeeklyGuard.denial(file: path, home: home, dryRun: false)
                == "The weekly job may write only /home/someone/pw-home/TASTE.md and .md files "
                + "in /home/someone/pw-home/weekly.", "\(path)")
        }
        #expect(WeeklyGuard.denial(file: "/home/someone/pw-home/TASTE.md", home: home, dryRun: true)
            == "This is a dry run: no file is written. Print the text instead.")
    }

    /// `/private/var/...` is where macOS really keeps temporary folders. Foundation's path
    /// standardizing drops the `/private` of an existing folder but not of a file that does not
    /// exist yet; the guard must still match a new summary file there.
    @Test func aHomeUnderPrivateStillMatches() throws {
        let real = URL(fileURLWithPath: "/private" + (try tempFolder()).path, isDirectory: true)
        let home = PotterwatchHome(root: real)
        try FileManager.default.createDirectory(at: home.weekly, withIntermediateDirectories: true)
        try Data("# taste".utf8).write(to: home.taste)
        #expect(WeeklyGuard.denial(
            file: home.weekly.appendingPathComponent("2026-12-06.md").path, home: home,
            dryRun: false) == nil)
        #expect(WeeklyGuard.denial(file: home.taste.path, home: home, dryRun: false) == nil)
    }

    @Test func readsTheHookJson() {
        #expect(WeeklyGuard.denial(
            input: hookInput("Bash", ["command": "potterwatch list --json"]), home: home,
            dryRun: false) == nil)
        #expect(WeeklyGuard.denial(
            input: hookInput("Bash", ["command": "ls"]), home: home, dryRun: false)
            == "The weekly job runs only potterwatch commands.")
        #expect(WeeklyGuard.denial(
            input: hookInput("Write", ["file_path": "/home/someone/pw-home/journal.json"]),
            home: home, dryRun: false) != nil)
        #expect(WeeklyGuard.denial(
            input: hookInput("Edit", ["file_path": "/home/someone/pw-home/TASTE.md"]),
            home: home, dryRun: false) == nil)
        #expect(WeeklyGuard.denial(
            input: hookInput("Read", ["file_path": "/home/someone/pw-home/TASTE.md"]),
            home: home, dryRun: false) == nil)
        #expect(WeeklyGuard.denial(input: Data("not json".utf8), home: home, dryRun: false)
            == "The weekly guard could not read the tool call, so it may not run.")
    }

    @Test func theCommandExitsTwoToRefuse() async throws {
        let allowed = try makeWorld(input: hookInput("Bash", ["command": "potterwatch list"]))
        #expect(await allowed.run("weekly-guard") == CLIResult(exitCode: 0))
        let refused = try makeWorld(input: hookInput("Bash", ["command": "rm -rf ~"]))
        #expect(await refused.run("weekly-guard")
            == CLIResult(exitCode: 2, stderr: "The weekly job runs only potterwatch commands."))
        let dry = try makeWorld(
            input: hookInput("Bash", ["command": "potterwatch add 1 --suggest weekly --reason x"]))
        #expect(await dry.run("weekly-guard", "--dry-run").exitCode == 2)
        let noHome = try makeWorld(journal: false, input: hookInput("Bash", ["command": "ls"]))
        #expect(await noHome.run("weekly-guard").exitCode == 2)
    }

    @Test func dryRunWorksOnlyWithTheGuard() async throws {
        let result = try await makeWorld().run("list", "--dry-run")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "--dry-run works only with weekly-guard. For a dry run of the "
            + "weekly job, run scripts/weekly-run.sh --dry-run.")
    }

    @Test func helpNamesTheNewCommands() async throws {
        let result = try await makeWorld().run("help")
        for command in ["suggestions", "removed", "home", "weekly-guard", "mark-suggestion"] {
            #expect(result.stdout.contains("potterwatch \(command)"), "\(command)")
        }
        #expect(result.stdout.contains("--suggest <onDemand|weekly>"))
    }
}
