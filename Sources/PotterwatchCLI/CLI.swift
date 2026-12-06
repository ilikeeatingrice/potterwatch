import Foundation
import PotterwatchCore

public struct CLIEnvironment: Sendable {
    public var folder: PotterwatchFolder
    public var transport: any HTTPTransport
    public var now: @Sendable () -> Date
    /// How phone files are fetched and checked. `LocalFolderAccess` unless the caller says.
    public var cloud: any CloudAccess
    /// The zone days are printed in. The Mac's own zone unless the caller says; tests pin UTC.
    public var timeZone: TimeZone
    /// The tool's own folder (journal, taste notes, weekly summaries). `nil` means no journal:
    /// the commands that need it say so, the others keep none. `main.swift` passes
    /// `PotterwatchHome.resolve()`; tests pass a temporary folder or nothing.
    public var home: PotterwatchHome?
    /// Standard input, read only by `weekly-guard`.
    public var input: @Sendable () -> Data

    public init(
        folder: PotterwatchFolder,
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date = { Date() },
        cloud: any CloudAccess = LocalFolderAccess(),
        timeZone: TimeZone = .current,
        home: PotterwatchHome? = nil,
        input: @escaping @Sendable () -> Data = { FileHandle.standardInput.readDataToEndOfFile() }
    ) {
        self.folder = folder
        self.transport = transport
        self.now = now
        self.cloud = cloud
        self.timeZone = timeZone
        self.home = home
        self.input = input
    }
}

public struct CLIResult: Equatable, Sendable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// A mistake the person or agent can fix. Printed as is, exit code 1.
struct UserError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

enum Format {
    /// `2026-12-03` in `timeZone` (the environment's, normally the Mac's), or `no date`.
    static func day(_ date: Date?, in timeZone: TimeZone) -> String {
        guard let date else { return "no date" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    /// `iCloud is full`, or the system's reason for any other upload problem.
    static func upload(_ problem: CloudUploadProblem) -> String {
        switch problem {
        case .quotaExceeded: return "iCloud is full"
        case .other(let reason): return reason
        }
    }

    /// `52 min`, at least `1 min`, or `unknown length`.
    static func length(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "unknown length" }
        return "\(max(1, seconds / 60)) min"
    }
}

public enum CLI {
    static let usage = """
        usage: potterwatch <command> [options]

          potterwatch search <words> [--limit N]        search Apple's podcast directory
          potterwatch add <feed|apple-link|id> [--note <text>]   add a show to the list
          potterwatch add <feed|apple-link|id> --suggest <onDemand|weekly> --reason <text> [--like <show>] [--again]
                                                        add a show as a suggestion and record it in the journal;
                                                        --again allows a show that was removed or suggested before
          potterwatch mark-suggestion <show> --suggest <onDemand|weekly> --reason <text> [--like <show>] [--again]
                                                        record that a show already on the list was a suggestion
          potterwatch remove <show>                     remove a show from the list
          potterwatch list                              the shows on the list
          potterwatch episodes <show> [--limit N]       a show's episodes, fetched now
          potterwatch new [--days N]                    episodes published in the last N days (default 2)
          potterwatch history [--show <show>] [--days N]   what was played on the phone
          potterwatch doctor [--repair]                 check the folder and every file in it;
                                                        --repair writes cards iCloud did not upload again
          potterwatch suggestions                       every suggestion, what became of it, and how many
                                                        the weekly run may add
          potterwatch removed                           every show that ever left the list
          potterwatch home                              where the journal, the taste notes and the
                                                        weekly summaries live (creates the folder)
          potterwatch weekly-guard [--dry-run]          used by the weekly job: reads a Claude Code
                                                        hook call on stdin, exit 2 refuses it
          potterwatch help                              this text

        <show> is an id from 'potterwatch list' or a name that matches exactly one show.
        Add --json to any command for structured output.
        Commands that read the phone's files ask iCloud for them at most once a minute. Add --fetch
        to ask again now: use it when the owner says he just listened to something and the
        history looks old.
        Exit codes: 0 ok, 1 error, 2 the Potterwatch folder is not in iCloud Drive yet.
        """

    public static func run(_ rawArguments: [String], env: CLIEnvironment) async -> CLIResult {
        do {
            let arguments = try Arguments.parse(rawArguments)
            guard let command = arguments.command else {
                return CLIResult(exitCode: 1, stderr: usage)
            }
            if arguments.repair && command != "doctor" {
                throw ArgumentError(message: "--repair works only with doctor.")
            }
            if arguments.dryRun && command != "weekly-guard" {
                throw ArgumentError(message: "--dry-run works only with weekly-guard. For a dry run "
                    + "of the weekly job, run scripts/weekly-run.sh --dry-run.")
            }
            let suggestOptions = ["--suggest", "--reason", "--like"]
            if arguments.again || suggestOptions.contains(where: { arguments.options[$0] != nil }),
               command != "add" && command != "mark-suggestion" {
                throw ArgumentError(
                    message: "--suggest, --reason, --like and --again work only with add and mark-suggestion.")
            }
            var result: CLIResult
            switch command {
            case "help": return CLIResult(exitCode: 0, stdout: usage)
            case "search": return try await search(arguments, env)
            case "add": result = try await add(arguments, env)
            case "remove": result = try remove(arguments, env)
            case "list": result = try await list(arguments, env)
            case "episodes": result = try await episodes(arguments, env)
            case "new": result = try await new(arguments, env)
            case "history": result = try await history(arguments, env)
            case "doctor": result = try await doctor(arguments, env)
            case "mark-suggestion": result = try markSuggestion(arguments, env)
            case "suggestions": return try await suggestions(arguments, env)
            case "removed": return try await removed(arguments, env)
            case "home": return try home(arguments, env)
            case "weekly-guard": return weeklyGuard(arguments, env)
            default:
                return CLIResult(exitCode: 1, stderr: "Unknown command '\(command)'.\n\n\(usage)")
            }
            if let warning = reconcileAfterCommand(env) {
                result.stderr = lines([result.stderr, warning])
            }
            return result
        } catch let error as ArgumentError {
            return CLIResult(exitCode: 1, stderr: error.message)
        } catch let error as UserError {
            return CLIResult(exitCode: 1, stderr: error.message)
        } catch let damaged as JournalDamaged {
            return CLIResult(exitCode: 1, stderr: "error: " + damaged.message)
        } catch is FolderUnavailable {
            return CLIResult(exitCode: 2, stderr: """
                The Potterwatch folder is not in iCloud Drive yet.
                Open the Potterwatch app on the iPhone once, wait a minute, then try again.
                Expected at: \(env.folder.root.path)
                """)
        } catch FeedFetchError.http(let status) {
            return CLIResult(exitCode: 1, stderr: "The server answered with status \(status).")
        } catch {
            return CLIResult(exitCode: 1, stderr: "Error: \(error.localizedDescription)")
        }
    }

    // MARK: Helpers shared by the commands

    /// JSON when asked, otherwise the text.
    static func emit<T: Encodable>(
        _ value: T, text: String, json: Bool, exitCode: Int32 = 0, stderr: String = ""
    ) throws -> CLIResult {
        guard json else { return CLIResult(exitCode: exitCode, stdout: text, stderr: stderr) }
        let data = try PotterwatchJSON.encoder().encode(value)
        return CLIResult(
            exitCode: exitCode, stdout: String(decoding: data, as: UTF8.self), stderr: stderr)
    }

    /// Throws `FolderUnavailable` when the folder does not exist.
    static func openStore(_ env: CLIEnvironment) throws -> CardStore {
        let store = CardStore(folder: env.folder, status: env.cloud.status)
        guard store.isAvailable else { throw FolderUnavailable() }
        return store
    }

    /// For commands that read what the phone wrote: checks the folder, asks iCloud to fetch,
    /// then returns the store. A missing folder throws `FolderUnavailable` before any fetch.
    static func openFetchedStore(
        _ env: CLIEnvironment, _ arguments: Arguments
    ) async throws -> CardStore {
        let store = try openStore(env)
        await env.cloud.fetch(env.folder, force: arguments.fetch)
        return store
    }

    /// One line naming the shows whose files iCloud has not downloaded yet, or nil when there
    /// are none. `waiting` comes from `CardStore.notDownloaded()`; `titles` maps id to title.
    static func notDownloadedNote(
        _ waiting: (cards: [String], states: [String]), titles: [String: String]
    ) -> String? {
        var ids = waiting.states
        ids += waiting.cards.filter { !ids.contains($0) }
        guard !ids.isEmpty else { return nil }
        let names = ids.map { titles[$0] ?? "show \($0)" }.joined(separator: ", ")
        return "note: not downloaded from iCloud yet: \(names). "
            + "This answer may be old; run the command again in a minute."
    }

    /// Stderr lines joined by newlines, empty ones left out.
    static func lines(_ items: [String?]) -> String {
        items.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// By id, then by exact title, then by a part of the title that matches one show.
    static func resolveShow(_ query: String, in cards: [ShowCard]) throws -> ShowCard {
        if let byId = cards.first(where: { $0.id == query }) { return byId }
        let lowered = query.lowercased()
        let exact = cards.filter { $0.title.lowercased() == lowered }
        if exact.count == 1 { return exact[0] }
        let partial = cards.filter { $0.title.lowercased().contains(lowered) }
        if partial.count == 1 { return partial[0] }
        if partial.isEmpty {
            throw UserError(
                "No show on the list matches '\(query)'. Run 'potterwatch list' to see the ids.")
        }
        let names = partial.map { "\($0.title) (\($0.id))" }.joined(separator: ", ")
        throw UserError("'\(query)' matches more than one show: \(names). Use the id.")
    }
}
