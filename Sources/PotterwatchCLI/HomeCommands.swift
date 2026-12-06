import Foundation
import PotterwatchCore

extension CLI {
    struct HomeOutput: Codable, Equatable {
        var folder: String
        var journal: String
        var taste: String
        var weekly: String
        /// The weekly summary whose name sorts last (names are dates). Left out when none.
        var newestWeekly: String?
    }

    // MARK: home

    /// Prints where the tool keeps its own files, and creates the folder and `weekly/`.
    static func home(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        guard let home = env.home else { throw UserError("No journal folder is set.") }
        try FileManager.default.createDirectory(at: home.weekly, withIntermediateDirectories: true)
        let newest = ((try? FileManager.default.contentsOfDirectory(atPath: home.weekly.path)) ?? [])
            .filter { $0.hasSuffix(".md") && !$0.hasPrefix(".") }
            .sorted()
            .last
            .map { home.weekly.appendingPathComponent($0).path }
        let output = HomeOutput(
            folder: home.root.path, journal: home.journal.path, taste: home.taste.path,
            weekly: home.weekly.path, newestWeekly: newest)
        let text = """
            folder: \(output.folder)
            journal: \(output.journal)
            taste notes: \(output.taste)
            weekly summaries: \(output.weekly)
            newest weekly summary: \(newest ?? "none")
            """
        return try emit(output, text: text, json: arguments.json)
    }

    // MARK: weekly-guard

    /// The weekly job's PreToolUse hook. Reads the hook's JSON on standard input. Exit 0 with no
    /// output lets the call go on to the job's permission rules; exit 2 with a reason on stderr
    /// stops it (Claude Code's rule for hooks). `--dry-run` also refuses every add and write.
    static func weeklyGuard(_ arguments: Arguments, _ env: CLIEnvironment) -> CLIResult {
        guard let home = env.home else {
            return CLIResult(exitCode: 2, stderr: "No journal folder is set, so nothing may run.")
        }
        if let reason = WeeklyGuard.denial(input: env.input(), home: home, dryRun: arguments.dryRun) {
            return CLIResult(exitCode: 2, stderr: reason)
        }
        return CLIResult(exitCode: 0)
    }
}
