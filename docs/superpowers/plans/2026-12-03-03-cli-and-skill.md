# Command-Line Tool and Skill Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the `potterwatch` command-line tool that any agent on the Mac can call to curate the owner's podcast list, and the Claude Code skill that teaches an agent to use it.

**Architecture:** All logic sits in a library target, `PotterwatchCLI`, whose single entry point takes the arguments and an environment (folder, network transport, clock) and returns exit code, stdout and stderr. The executable target is a few lines that call it with the real folder and the real network. Tests call the entry point with a temporary folder and a scripted transport.

**Tech Stack:** Swift 6, Foundation, `PotterwatchCore` (from plan 02), Swift Testing, bash.

**Spec:** `docs/superpowers/specs/2026-12-03-potterwatch-design.md` (sections 8 and 9).

**Depends on:** `docs/superpowers/plans/2026-12-03-02-core-package.md` must be finished. This plan uses, with exactly these names: `ShowCard`, `ShowState`, `EpisodeState`, `AddedBy`, `PotterwatchJSON`, `ShowID`, `PotterwatchFolder`, `CardStore`, `CardProblem`, `FolderUnavailable`, `FeedShow`, `FeedEpisode`, `FeedError`, `PreviewRule`, `HTTPTransport`, `HTTPResponse`, `ScriptedTransport`, `URLSessionTransport`, `FeedClient`, `FeedFetchResult`, `FeedFetchError`, `DirectoryShow`, `DirectorySearch`.

## Global Constraints

- Binary name: `potterwatch`. Installed as a link at `/usr/local/bin/potterwatch` (that folder is writable and on the PATH on this Mac).
- Every command accepts `--json`. Without it, output is plain text for a person.
- Exit codes: `0` success, `1` user error or a problem found, `2` the iCloud folder is not available.
- The environment variable `POTTERWATCH_DIR` replaces the iCloud folder.
- Cards written by the tool have `addedBy: "agent"`.
- The tool never writes into `state/`. Only the phone does.
- The tool needs no key and no account.
- Only Apple system frameworks. No third-party packages.
- Tests never use the network and never touch the real iCloud folder.
- The skill is installed at `~/.claude/skills/potterwatch/`.
- Run all commands from the repository root.

## File map

| File | Responsibility |
| --- | --- |
| `Package.swift` | Adds the `PotterwatchCLI`, `potterwatch` and `PotterwatchCLITests` targets |
| `Sources/PotterwatchCLI/Arguments.swift` | Turns the raw argument list into command, positionals, options |
| `Sources/PotterwatchCLI/CLI.swift` | `CLIEnvironment`, `CLIResult`, `CLI.run`, shared helpers, usage text |
| `Sources/PotterwatchCLI/ListCommands.swift` | `search`, `add`, `remove`, `list` |
| `Sources/PotterwatchCLI/ListeningCommands.swift` | `episodes`, `new`, `history`, `doctor` |
| `Sources/potterwatch/main.swift` | The executable: real folder, real network |
| `Tests/PotterwatchCLITests/Support.swift` | `World`, `makeWorld`, `feedXML`, `date`, `tempFolder` |
| `Tests/PotterwatchCLITests/*.swift` | One test file per source file |
| `scripts/install.sh` | Builds, links the binary, links the skill |
| `skill/SKILL.md` | The Claude Code skill |

---

### Task 1: Argument parsing and the entry point

**Files:**
- Modify: `Package.swift`
- Create: `Sources/PotterwatchCLI/Arguments.swift`
- Create: `Sources/PotterwatchCLI/CLI.swift`
- Create: `Sources/PotterwatchCLI/ListCommands.swift` (stubs replaced in Task 2)
- Create: `Sources/PotterwatchCLI/ListeningCommands.swift` (stubs replaced in Task 3)
- Create: `Sources/potterwatch/main.swift`
- Create: `Tests/PotterwatchCLITests/Support.swift`
- Test: `Tests/PotterwatchCLITests/ArgumentsTests.swift`
- Test: `Tests/PotterwatchCLITests/EntryPointTests.swift`

**Interfaces:**
- Consumes: `PotterwatchFolder`, `HTTPTransport`, `ScriptedTransport`, `URLSessionTransport`, `FolderUnavailable`, `FeedFetchError`, `FeedError`, `CardStore`, `PotterwatchJSON` from plan 02.
- Produces:
  - `struct ArgumentError: Error, Equatable { let message: String }`
  - `struct Arguments { var command: String?; var positionals: [String]; var options: [String: String]; var json: Bool }` with `static func parse(_ raw: [String]) throws -> Arguments` and `func int(_ name: String, default fallback: Int) throws -> Int`
  - `public struct CLIEnvironment { folder: PotterwatchFolder; transport: any HTTPTransport; now: @Sendable () -> Date }`
  - `public struct CLIResult: Equatable { exitCode: Int32; stdout: String; stderr: String }`
  - `public enum CLI { public static func run(_ rawArguments: [String], env: CLIEnvironment) async -> CLIResult }`
  - Internal helpers used by Tasks 2 and 3: `struct UserError: Error { let message: String; init(_ message: String) }`, `CLI.emit(_:text:json:exitCode:stderr:)`, `CLI.openStore(_:)`, `CLI.resolveShow(_:in:)`, `enum Format { static func day(_ date: Date?) -> String; static func length(_ seconds: Int?) -> String }`
  - Test helpers: `struct World { root: URL; env: CLIEnvironment; store: CardStore }`, `makeWorld(routes: [String: HTTPResponse] = [:], createFolder: Bool = true) throws -> World`, `feedXML(title:newFeedUrl:items:) -> Data`, `date(_:)`, `standardItems`

- [ ] **Step 1: Add the targets to `Package.swift`**

Replace the whole file with:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Potterwatch",
    platforms: [.macOS("14.0"), .iOS("26.0")],
    products: [
        .library(name: "PotterwatchCore", targets: ["PotterwatchCore"]),
        .executable(name: "potterwatch", targets: ["potterwatch"]),
    ],
    targets: [
        .target(name: "PotterwatchCore"),
        .target(name: "PotterwatchCLI", dependencies: ["PotterwatchCore"]),
        .executableTarget(name: "potterwatch", dependencies: ["PotterwatchCLI", "PotterwatchCore"]),
        .testTarget(
            name: "PotterwatchCoreTests",
            dependencies: ["PotterwatchCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "PotterwatchCLITests",
            dependencies: ["PotterwatchCLI", "PotterwatchCore"]
        ),
    ]
)
```

- [ ] **Step 2: Write the test helpers**

`Tests/PotterwatchCLITests/Support.swift`:

```swift
import Foundation
import PotterwatchCore
@testable import PotterwatchCLI

/// `date("2026-12-03T10:00:00Z")`
func date(_ iso: String) -> Date {
    ISO8601DateFormatter().date(from: iso)!
}

func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("potterwatch-cli-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A temporary Potterwatch folder plus a scripted network. "Now" is noon UTC on 3 Dec 2026.
struct World {
    let root: URL
    let env: CLIEnvironment
    var store: CardStore { CardStore(folder: env.folder) }

    func run(_ arguments: String...) async -> CLIResult {
        await CLI.run(arguments, env: env)
    }
}

/// `routes` maps an exact address to its answer. Any other address answers 404.
/// With `createFolder: false` the folder does not exist, like before the app's first launch.
func makeWorld(routes: [String: HTTPResponse] = [:], createFolder: Bool = true) throws -> World {
    let root: URL
    if createFolder {
        root = try tempFolder()
    } else {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("potterwatch-cli-missing-\(UUID().uuidString)")
    }
    let transport = ScriptedTransport { url, _ in
        guard let response = routes[url] else { throw FeedFetchError.http(404) }
        return response
    }
    let env = CLIEnvironment(
        folder: PotterwatchFolder(root: root),
        transport: transport,
        now: { date("2026-12-03T12:00:00Z") }
    )
    return World(root: root, env: env)
}

struct FeedItem {
    var guid: String
    var title: String
    var pubDate: String
    var duration: String
    var type: String? = nil
}

/// Three episodes: one from today, one a week old, and one trailer from yesterday.
let standardItems = [
    FeedItem(guid: "ep-214", title: "Agents that write their own tools",
             pubDate: "Thu, 03 Dec 2026 10:00:00 +0000", duration: "3120"),
    FeedItem(guid: "trailer-1", title: "Coming next week",
             pubDate: "Wed, 02 Dec 2026 10:00:00 +0000", duration: "90", type: "trailer"),
    FeedItem(guid: "ep-213", title: "Small models keep winning",
             pubDate: "Thu, 26 Nov 2026 10:00:00 +0000", duration: "54:20"),
]

func feedXML(
    title: String = "Model Talk", newFeedUrl: String? = nil, items: [FeedItem] = standardItems
) -> Data {
    var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
    xml += "<rss version=\"2.0\" xmlns:itunes=\"http://www.itunes.com/dtds/podcast-1.0.dtd\"><channel>"
    xml += "<title>\(title)</title><itunes:author>Example Media</itunes:author>"
    xml += "<itunes:image href=\"https://example.com/cover.jpg\"/>"
    if let newFeedUrl { xml += "<itunes:new-feed-url>\(newFeedUrl)</itunes:new-feed-url>" }
    for item in items {
        xml += "<item><title>\(item.title)</title><guid>\(item.guid)</guid>"
        xml += "<pubDate>\(item.pubDate)</pubDate>"
        xml += "<enclosure url=\"https://example.com/audio/\(item.guid).mp3\" type=\"audio/mpeg\"/>"
        xml += "<itunes:duration>\(item.duration)</itunes:duration>"
        if let type = item.type { xml += "<itunes:episodeType>\(type)</itunes:episodeType>" }
        xml += "</item>"
    }
    xml += "</channel></rss>"
    return Data(xml.utf8)
}

func feedResponse(
    title: String = "Model Talk", newFeedUrl: String? = nil, items: [FeedItem] = standardItems
) -> HTTPResponse {
    HTTPResponse(status: 200, body: feedXML(title: title, newFeedUrl: newFeedUrl, items: items))
}
```

- [ ] **Step 3: Write the failing tests**

`Tests/PotterwatchCLITests/ArgumentsTests.swift`:

```swift
import Testing
@testable import PotterwatchCLI

@Suite struct ArgumentsTests {
    @Test func splitsCommandPositionalsOptionsAndTheJsonFlag() throws {
        let arguments = try Arguments.parse(
            ["search", "chip", "design", "--limit", "5", "--json"])
        #expect(arguments.command == "search")
        #expect(arguments.positionals == ["chip", "design"])
        #expect(arguments.options == ["--limit": "5"])
        #expect(arguments.json)
    }

    @Test func optionsMayComeBeforeTheCommand() throws {
        let arguments = try Arguments.parse(["--json", "list"])
        #expect(arguments.command == "list")
        #expect(arguments.positionals.isEmpty)
        #expect(arguments.json)
    }

    @Test func noArgumentsMeansNoCommand() throws {
        #expect(try Arguments.parse([]).command == nil)
    }

    @Test func anOptionWithoutItsValueIsAnError() {
        #expect(throws: ArgumentError(message: "--note needs a value.")) {
            _ = try Arguments.parse(["add", "https://example.com/feed.xml", "--note"])
        }
    }

    @Test func anUnknownOptionIsAnError() {
        #expect(throws: ArgumentError(message: "Unknown option --loud.")) {
            _ = try Arguments.parse(["list", "--loud"])
        }
    }

    @Test func intReadsAPositiveNumberOrFallsBack() throws {
        let arguments = try Arguments.parse(["new", "--days", "7"])
        #expect(try arguments.int("--days", default: 2) == 7)
        #expect(try arguments.int("--limit", default: 10) == 10)
    }

    @Test func intRejectsTextAndZero() throws {
        let text = try Arguments.parse(["new", "--days", "soon"])
        #expect(throws: ArgumentError(message: "--days needs a whole number above 0.")) {
            _ = try text.int("--days", default: 2)
        }
        let zero = try Arguments.parse(["new", "--days", "0"])
        #expect(throws: ArgumentError(message: "--days needs a whole number above 0.")) {
            _ = try zero.int("--days", default: 2)
        }
    }
}
```

`Tests/PotterwatchCLITests/EntryPointTests.swift`:

```swift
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
        #expect(Format.day(date("2026-12-03T23:59:00Z")) == "2026-12-03")
        #expect(Format.day(nil) == "no date")
        #expect(Format.length(3120) == "52 min")
        #expect(Format.length(20) == "1 min")
        #expect(Format.length(nil) == "unknown length")
    }
}
```

- [ ] **Step 4: Run the tests to verify they fail**

Run: `swift test --filter "ArgumentsTests|EntryPointTests" 2>&1 | tail -20`
Expected: a build error, because the `PotterwatchCLI` target has no sources yet.

A note for every test file in this plan: the tests write `await` inside `#expect(...)`. If the compiler rejects that in one place, move the call into a `let` on the line before and expect on the value. Do not change what is expected.

- [ ] **Step 5: Write `Sources/PotterwatchCLI/Arguments.swift`**

```swift
import Foundation

struct ArgumentError: Error, Equatable {
    let message: String
}

struct Arguments: Equatable {
    var command: String?
    var positionals: [String] = []
    var options: [String: String] = [:]
    var json = false

    /// Options that take a value. `--json` is the only flag without one.
    static let valueOptions: Set<String> = ["--limit", "--days", "--note", "--show"]

    static func parse(_ raw: [String]) throws -> Arguments {
        var arguments = Arguments()
        var index = 0
        while index < raw.count {
            let token = raw[index]
            if token == "--json" {
                arguments.json = true
            } else if valueOptions.contains(token) {
                guard index + 1 < raw.count else {
                    throw ArgumentError(message: "\(token) needs a value.")
                }
                arguments.options[token] = raw[index + 1]
                index += 1
            } else if token.hasPrefix("--") {
                throw ArgumentError(message: "Unknown option \(token).")
            } else if arguments.command == nil {
                arguments.command = token
            } else {
                arguments.positionals.append(token)
            }
            index += 1
        }
        return arguments
    }

    func int(_ name: String, default fallback: Int) throws -> Int {
        guard let raw = options[name] else { return fallback }
        guard let value = Int(raw), value > 0 else {
            throw ArgumentError(message: "\(name) needs a whole number above 0.")
        }
        return value
    }
}
```

- [ ] **Step 6: Write `Sources/PotterwatchCLI/CLI.swift`**

```swift
import Foundation
import PotterwatchCore

public struct CLIEnvironment: Sendable {
    public var folder: PotterwatchFolder
    public var transport: any HTTPTransport
    public var now: @Sendable () -> Date

    public init(
        folder: PotterwatchFolder,
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.folder = folder
        self.transport = transport
        self.now = now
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
    /// `2026-12-03` in UTC, or `no date`.
    static func day(_ date: Date?) -> String {
        guard let date else { return "no date" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter.string(from: date)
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
          potterwatch remove <show>                     remove a show from the list
          potterwatch list                              the shows on the list
          potterwatch episodes <show> [--limit N]       a show's episodes, fetched now
          potterwatch new [--days N]                    episodes published in the last N days (default 2)
          potterwatch history [--show <show>] [--days N]   what was played on the phone
          potterwatch doctor                            check the folder and every file in it
          potterwatch help                              this text

        <show> is an id from 'potterwatch list' or a name that matches exactly one show.
        Add --json to any command for structured output.
        Exit codes: 0 ok, 1 error, 2 the Potterwatch folder is not in iCloud Drive yet.
        """

    public static func run(_ rawArguments: [String], env: CLIEnvironment) async -> CLIResult {
        do {
            let arguments = try Arguments.parse(rawArguments)
            guard let command = arguments.command else {
                return CLIResult(exitCode: 1, stderr: usage)
            }
            switch command {
            case "help": return CLIResult(exitCode: 0, stdout: usage)
            case "search": return try await search(arguments, env)
            case "add": return try await add(arguments, env)
            case "remove": return try remove(arguments, env)
            case "list": return try list(arguments, env)
            case "episodes": return try await episodes(arguments, env)
            case "new": return try await new(arguments, env)
            case "history": return try history(arguments, env)
            case "doctor": return try doctor(arguments, env)
            default:
                return CLIResult(exitCode: 1, stderr: "Unknown command '\(command)'.\n\n\(usage)")
            }
        } catch let error as ArgumentError {
            return CLIResult(exitCode: 1, stderr: error.message)
        } catch let error as UserError {
            return CLIResult(exitCode: 1, stderr: error.message)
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
        let store = CardStore(folder: env.folder)
        guard store.isAvailable else { throw FolderUnavailable() }
        return store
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
```

- [ ] **Step 7: Write the command stubs**

Tasks 2 and 3 replace these files. The stubs exist so this task builds and its tests run.

`Sources/PotterwatchCLI/ListCommands.swift`:

```swift
import Foundation
import PotterwatchCore

extension CLI {
    static func search(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        throw UserError("search is not built yet.")
    }

    static func add(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        throw UserError("add is not built yet.")
    }

    static func remove(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        throw UserError("remove is not built yet.")
    }

    static func list(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        _ = try openStore(env)
        throw UserError("list is not built yet.")
    }
}
```

`Sources/PotterwatchCLI/ListeningCommands.swift`:

```swift
import Foundation
import PotterwatchCore

extension CLI {
    static func episodes(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        throw UserError("episodes is not built yet.")
    }

    static func new(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        throw UserError("new is not built yet.")
    }

    static func history(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        throw UserError("history is not built yet.")
    }

    static func doctor(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        throw UserError("doctor is not built yet.")
    }
}
```

- [ ] **Step 8: Write `Sources/potterwatch/main.swift`**

```swift
import Foundation
import PotterwatchCLI
import PotterwatchCore

let environment = CLIEnvironment(folder: .resolve(), transport: URLSessionTransport())
let result = await CLI.run(Array(CommandLine.arguments.dropFirst()), env: environment)
if !result.stdout.isEmpty {
    print(result.stdout)
}
if !result.stderr.isEmpty {
    FileHandle.standardError.write(Data((result.stderr + "\n").utf8))
}
exit(result.exitCode)
```

- [ ] **Step 9: Run the tests to verify they pass**

Run: `swift test --filter "ArgumentsTests|EntryPointTests" 2>&1 | tail -20`
Expected: `Test run with 15 tests passed`.

Run: `swift run potterwatch help | head -3`
Expected: the first line is `usage: potterwatch <command> [options]`.

- [ ] **Step 10: Commit**

```bash
git add Package.swift Sources/PotterwatchCLI Sources/potterwatch Tests/PotterwatchCLITests
git commit -m "feat(cli): argument parsing and the potterwatch entry point"
```

---

### Task 2: `search`, `add`, `remove`, `list`

**Files:**
- Modify: `Sources/PotterwatchCLI/ListCommands.swift` (replace the whole file)
- Test: `Tests/PotterwatchCLITests/ListCommandsTests.swift`

**Interfaces:**
- Consumes: from Task 1, `Arguments`, `CLIEnvironment`, `CLIResult`, `UserError`, `CLI.emit`, `CLI.openStore`, `CLI.resolveShow`, `Format`; test helpers `makeWorld`, `feedResponse`, `feedXML`, `standardItems`, `date`. From plan 02, `DirectorySearch`, `DirectoryShow`, `FeedClient`, `FeedFetchResult`, `FeedError`, `ShowID`, `ShowCard`, `CardStore`, `ShowState`.
- Produces (JSON output shapes, all `Codable`):
  - `search --json`: `[DirectoryShow]`
  - `add --json`: `CLI.AddOutput { status: String; card: ShowCard }`, `status` is `"added"` or `"alreadyOnList"`
  - `remove --json`: `CLI.RemoveOutput { status: String; id: String; title: String }`, `status` is `"removed"`
  - `list --json`: `[CLI.ListRow]`, `ListRow { id, title, feedUrl, addedAt, addedBy, note?, lastCheckedAt?, lastCheckError? }`, newest added first

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchCLITests/ListCommandsTests.swift`:

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let searchUrl =
    "https://itunes.apple.com/search?term=chip%20design&media=podcast&entity=podcast&limit=10"
private let lookupUrl = "https://itunes.apple.com/lookup?id=1234567890&entity=podcast"
private let directoryJSON = Data("""
    {"resultCount":1,"results":[{"collectionId":1234567890,"collectionName":"Model Talk",
    "artistName":"Example Media","feedUrl":"https://example.com/feed.xml",
    "artworkUrl600":"https://example.com/cover600.jpg","primaryGenreName":"Technology",
    "trackCount":214,"releaseDate":"2026-12-03T10:00:00Z"}]}
    """.utf8)

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

@Suite struct SearchCommandTests {
    @Test func printsEachShowWithItsFeedAndId() async throws {
        let world = try makeWorld(routes: [searchUrl: HTTPResponse(status: 200, body: directoryJSON)])
        let result = await world.run("search", "chip", "design")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("Model Talk — Example Media"))
        #expect(result.stdout.contains("Technology · 214 episodes · last episode 2026-12-03"))
        #expect(result.stdout.contains("feed: https://example.com/feed.xml"))
        #expect(result.stdout.contains("directory id: 1234567890"))
    }

    @Test func jsonIsTheListOfDirectoryShows() async throws {
        let world = try makeWorld(routes: [searchUrl: HTTPResponse(status: 200, body: directoryJSON)])
        let shows = try decode([DirectoryShow].self, await world.run("search", "chip", "design", "--json"))
        #expect(shows.map(\.directoryId) == [1234567890])
    }

    @Test func needsWords() async throws {
        let result = try await makeWorld().run("search")
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("search needs words"))
    }

    @Test func worksBeforeTheFolderExists() async throws {
        let world = try makeWorld(
            routes: [searchUrl: HTTPResponse(status: 200, body: directoryJSON)], createFolder: false)
        #expect(await world.run("search", "chip", "design").exitCode == 0)
    }
}

@Suite struct AddCommandTests {
    @Test func addsAShowByFeedAddress() async throws {
        let world = try makeWorld(routes: [feedUrl: feedResponse()])
        let result = await world.run("add", feedUrl, "--note", "Asked for small models.", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.AddOutput.self, result)
        #expect(output.status == "added")

        let cards = try world.store.loadCards().cards
        #expect(cards.count == 1)
        #expect(cards[0] == output.card)
        #expect(cards[0].id == ShowID.make(feedUrl: feedUrl))
        #expect(cards[0].feedUrl == feedUrl)
        #expect(cards[0].title == "Model Talk")
        #expect(cards[0].author == "Example Media")
        #expect(cards[0].artworkUrl == "https://example.com/cover.jpg")
        #expect(cards[0].addedBy == .agent)
        #expect(cards[0].addedAt == date("2026-12-03T12:00:00Z"))
        #expect(cards[0].note == "Asked for small models.")
        #expect(cards[0].directoryId == nil)
    }

    @Test func textOutputNamesTheShowAndCountsEpisodes() async throws {
        let world = try makeWorld(routes: [feedUrl: feedResponse()])
        let result = await world.run("add", feedUrl)
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        #expect(result.stdout == "Added: Model Talk (\(id)), 3 episodes in the feed.")
    }

    @Test func addingTwiceChangesNothing() async throws {
        let world = try makeWorld(routes: [feedUrl: feedResponse()])
        _ = await world.run("add", feedUrl, "--note", "first")
        let second = await world.run("add", "HTTPS://EXAMPLE.com/feed.xml", "--note", "second", "--json")
        #expect(second.exitCode == 0)
        #expect(try decode(CLI.AddOutput.self, second).status == "alreadyOnList")
        let cards = try world.store.loadCards().cards
        #expect(cards.count == 1)
        #expect(cards[0].note == "first")
    }

    @Test func addsByDirectoryIdAndByAppleLink() async throws {
        let routes = [
            lookupUrl: HTTPResponse(status: 200, body: directoryJSON),
            feedUrl: feedResponse(),
        ]
        let byId = try makeWorld(routes: routes)
        #expect(await byId.run("add", "1234567890").exitCode == 0)
        #expect(try byId.store.loadCards().cards.first?.directoryId == 1234567890)

        let byLink = try makeWorld(routes: routes)
        let link = "https://podcasts.apple.com/us/podcast/model-talk/id1234567890"
        #expect(await byLink.run("add", link).exitCode == 0)
        #expect(try byLink.store.loadCards().cards.first?.feedUrl == feedUrl)
    }

    @Test func storesTheNewAddressWhenTheFeedMoved() async throws {
        let oldUrl = "https://old.example.com/feed.xml"
        let newUrl = "https://new.example.com/feed.xml"
        let world = try makeWorld(routes: [oldUrl: feedResponse(newFeedUrl: newUrl)])
        #expect(await world.run("add", oldUrl).exitCode == 0)
        let card = try #require(try world.store.loadCards().cards.first)
        #expect(card.feedUrl == newUrl)
        #expect(card.id == ShowID.make(feedUrl: newUrl))
    }

    @Test func aWebPageIsRejectedAndNothingIsWritten() async throws {
        let page = HTTPResponse(status: 200, body: Data("<html><body>hi</body></html>".utf8))
        let world = try makeWorld(routes: [feedUrl: page])
        let result = await world.run("add", feedUrl)
        #expect(result.exitCode == 1)
        #expect(result.stderr == "\(feedUrl) is not a podcast feed.")
        #expect(try world.store.loadCards().cards.isEmpty)
    }

    @Test func garbageIsRejected() async throws {
        let result = try await makeWorld().run("add", "my favourite show")
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("is not a feed address, an Apple Podcasts link, or a directory id"))
    }

    @Test func aDeadFeedReportsTheStatus() async throws {
        let result = try await makeWorld().run("add", feedUrl)
        #expect(result.exitCode == 1)
        #expect(result.stderr == "The server answered with status 404.")
    }

    @Test func aMissingFolderExitsWithTwoBeforeAnyNetworkCall() async throws {
        let world = try makeWorld(routes: [feedUrl: feedResponse()], createFolder: false)
        #expect(await world.run("add", feedUrl).exitCode == 2)
    }
}

@Suite struct RemoveAndListCommandTests {
    private func worldWithTwoShows() async throws -> World {
        let secondUrl = "https://example.com/chips.xml"
        let world = try makeWorld(routes: [
            feedUrl: feedResponse(),
            secondUrl: feedResponse(title: "Chip Wars Weekly"),
        ])
        _ = await world.run("add", feedUrl)
        _ = await world.run("add", secondUrl, "--note", "Hardware news.")
        return world
    }

    @Test func removesByName() async throws {
        let world = try await worldWithTwoShows()
        let result = await world.run("remove", "chip", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.RemoveOutput.self, result)
        #expect(output.status == "removed")
        #expect(output.title == "Chip Wars Weekly")
        #expect(try world.store.loadCards().cards.map(\.title) == ["Model Talk"])
    }

    @Test func removeTextOutput() async throws {
        let world = try await worldWithTwoShows()
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        let result = await world.run("remove", id)
        #expect(result.stdout == "Removed: Model Talk (\(id)).")
    }

    @Test func removeOfAnUnknownShowFailsAndKeepsTheList() async throws {
        let world = try await worldWithTwoShows()
        let result = await world.run("remove", "jazz")
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("No show on the list matches 'jazz'."))
        #expect(try world.store.loadCards().cards.count == 2)
    }

    @Test func removeNeedsExactlyOneShow() async throws {
        let world = try await worldWithTwoShows()
        #expect(await world.run("remove").exitCode == 1)
        #expect(await world.run("remove", "a", "b").exitCode == 1)
    }

    @Test func listShowsEveryCardWithTheLastCheckFromThePhone() async throws {
        let world = try await worldWithTwoShows()
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        try world.store.write(ShowState(
            showId: id, sort: .newestFirst,
            lastCheckedAt: date("2026-12-03T07:02:00Z"), lastCheckError: "timed out"))

        let rows = try decode([CLI.ListRow].self, await world.run("list", "--json"))
        #expect(rows.count == 2)
        let row = try #require(rows.first { $0.id == id })
        #expect(row.title == "Model Talk")
        #expect(row.feedUrl == feedUrl)
        #expect(row.addedBy == .agent)
        #expect(row.lastCheckedAt == date("2026-12-03T07:02:00Z"))
        #expect(row.lastCheckError == "timed out")
        let other = try #require(rows.first { $0.id != id })
        #expect(other.note == "Hardware news.")
        #expect(other.lastCheckedAt == nil)
    }

    @Test func listTextHasOneBlockPerShow() async throws {
        let world = try await worldWithTwoShows()
        let id = try #require(ShowID.make(feedUrl: feedUrl))
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("\(id)  Model Talk"))
        #expect(result.stdout.contains("added 2026-12-03 by agent"))
        #expect(result.stdout.contains("note: Hardware news."))
    }

    @Test func anEmptyListSaysSo() async throws {
        let result = try await makeWorld().run("list")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "No shows on the list yet.")
    }

    @Test func listWarnsAboutDamagedCardsOnStderr() async throws {
        let world = try await worldWithTwoShows()
        try Data("{ nope".utf8).write(
            to: world.env.folder.shows.appendingPathComponent("ffffffffffff.json"))
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(result.stderr.contains("ffffffffffff.json"))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter "SearchCommandTests|AddCommandTests|RemoveAndListCommandTests" 2>&1 | tail -20`
Expected: compile error `type 'CLI' has no member 'AddOutput'`.

- [ ] **Step 3: Replace `Sources/PotterwatchCLI/ListCommands.swift`**

```swift
import Foundation
import PotterwatchCore

extension CLI {
    struct AddOutput: Codable, Equatable {
        var status: String
        var card: ShowCard
    }

    struct RemoveOutput: Codable, Equatable {
        var status: String
        var id: String
        var title: String
    }

    struct ListRow: Codable, Equatable {
        var id: String
        var title: String
        var feedUrl: String
        var addedAt: Date
        var addedBy: AddedBy
        var note: String?
        var lastCheckedAt: Date?
        var lastCheckError: String?
    }

    // MARK: search

    static func search(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let words = arguments.positionals.joined(separator: " ")
        guard !words.isEmpty else {
            throw UserError("search needs words, for example: potterwatch search chip design")
        }
        let limit = try arguments.int("--limit", default: 10)
        let shows = try await DirectorySearch(transport: env.transport).search(words, limit: limit)
        let blocks = shows.map { show -> String in
            let count = show.episodeCount.map { "\($0) episodes" } ?? "episode count unknown"
            return [
                "\(show.title) — \(show.author ?? "unknown author")",
                "  \(show.genre ?? "no genre") · \(count) · last episode \(Format.day(show.lastReleaseAt))",
                "  feed: \(show.feedUrl)",
                "  directory id: \(show.directoryId)",
            ].joined(separator: "\n")
        }
        let text = blocks.isEmpty
            ? "No shows found for '\(words)'."
            : blocks.joined(separator: "\n\n")
        return try emit(shows, text: text, json: arguments.json)
    }

    // MARK: add

    static func add(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        guard arguments.positionals.count == 1, let target = arguments.positionals.first else {
            throw UserError("add needs one feed address, Apple Podcasts link, or directory id.")
        }
        let store = try openStore(env)

        var directory: DirectoryShow?
        var feedUrl = target
        if let directoryId = Int(target) ?? DirectorySearch.directoryId(fromAppleLink: target) {
            let found = try await DirectorySearch(transport: env.transport).lookup(id: directoryId)
            guard let found else {
                throw UserError("Apple's directory has no public feed for id \(directoryId).")
            }
            directory = found
            feedUrl = found.feedUrl
        }
        guard let directId = ShowID.make(feedUrl: feedUrl) else {
            throw UserError(
                "'\(target)' is not a feed address, an Apple Podcasts link, or a directory id.")
        }

        func alreadyOnList(_ existing: ShowCard) throws -> CLIResult {
            try emit(
                AddOutput(status: "alreadyOnList", card: existing),
                text: "Already on the list: \(existing.title) (\(existing.id)).",
                json: arguments.json)
        }
        // Checked before any network call, so adding a show twice is quick and changes nothing.
        let cards = try store.loadCards().cards
        if let existing = cards.first(where: {
            $0.id == directId || ShowID.normalize($0.feedUrl) == ShowID.normalize(feedUrl)
        }) {
            return try alreadyOnList(existing)
        }

        let show: FeedShow
        let movedTo: String?
        do {
            let result = try await FeedClient(transport: env.transport).fetch(feedUrl: feedUrl)
            guard case .fetched(let fetched, _, let moved) = result else {
                throw UserError("The feed at \(feedUrl) returned nothing.")
            }
            show = fetched
            movedTo = moved
        } catch FeedError.notAFeed {
            throw UserError("\(feedUrl) is not a podcast feed.")
        } catch FeedError.malformed(let reason) {
            throw UserError("The feed at \(feedUrl) is broken: \(reason)")
        }

        let finalUrl = movedTo ?? feedUrl
        guard let id = ShowID.make(feedUrl: finalUrl) else {
            throw UserError("The feed's new address \(finalUrl) is not valid.")
        }
        // The feed may have moved to an address that is already on the list.
        if let existing = cards.first(where: {
            $0.id == id || ShowID.normalize($0.feedUrl) == ShowID.normalize(finalUrl)
        }) {
            return try alreadyOnList(existing)
        }

        let wholeSecond = Date(
            timeIntervalSince1970: env.now().timeIntervalSince1970.rounded(.down))
        let card = ShowCard(
            id: id,
            feedUrl: finalUrl,
            title: show.title.isEmpty ? (directory?.title ?? finalUrl) : show.title,
            author: show.author ?? directory?.author,
            artworkUrl: show.artworkUrl ?? directory?.artworkUrl,
            directoryId: directory?.directoryId,
            addedAt: wholeSecond,
            addedBy: .agent,
            note: arguments.options["--note"]
        )
        try store.write(card)
        return try emit(
            AddOutput(status: "added", card: card),
            text: "Added: \(card.title) (\(card.id)), \(show.episodes.count) episodes in the feed.",
            json: arguments.json)
    }

    // MARK: remove

    static func remove(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        guard arguments.positionals.count == 1, let query = arguments.positionals.first else {
            throw UserError("remove needs one show: an id or a name that matches one show.")
        }
        let store = try openStore(env)
        let card = try resolveShow(query, in: try store.loadCards().cards)
        _ = try store.removeCard(id: card.id)
        return try emit(
            RemoveOutput(status: "removed", id: card.id, title: card.title),
            text: "Removed: \(card.title) (\(card.id)).",
            json: arguments.json)
    }

    // MARK: list

    static func list(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        let store = try openStore(env)
        let loaded = try store.loadCards()
        let states = (try? store.loadStates().states) ?? []
        let stateById = Dictionary(states.map { ($0.showId, $0) }, uniquingKeysWith: { first, _ in first })

        let rows = loaded.cards
            .sorted { $0.addedAt > $1.addedAt }
            .map { card in
                ListRow(
                    id: card.id, title: card.title, feedUrl: card.feedUrl,
                    addedAt: card.addedAt, addedBy: card.addedBy, note: card.note,
                    lastCheckedAt: stateById[card.id]?.lastCheckedAt,
                    lastCheckError: stateById[card.id]?.lastCheckError)
            }

        let blocks = rows.map { row -> String in
            var lines = ["\(row.id)  \(row.title)"]
            lines.append("  added \(Format.day(row.addedAt)) by \(row.addedBy.rawValue)")
            if let note = row.note { lines.append("  note: \(note)") }
            if let checked = row.lastCheckedAt {
                lines.append("  last checked by the phone: \(Format.day(checked))")
            }
            if let error = row.lastCheckError { lines.append("  last check failed: \(error)") }
            return lines.joined(separator: "\n")
        }
        let text = blocks.isEmpty ? "No shows on the list yet." : blocks.joined(separator: "\n\n")
        let warnings = loaded.problems.map { "warning: \($0.message)" }.joined(separator: "\n")
        return try emit(rows, text: text, json: arguments.json, stderr: warnings)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter "SearchCommandTests|AddCommandTests|RemoveAndListCommandTests" 2>&1 | tail -20`
Expected: `Test run with 21 tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCLI/ListCommands.swift Tests/PotterwatchCLITests/ListCommandsTests.swift
git commit -m "feat(cli): search, add, remove and list"
```

---

### Task 3: `episodes`, `new`, `history`, `doctor`

**Files:**
- Modify: `Sources/PotterwatchCLI/ListeningCommands.swift` (replace the whole file)
- Test: `Tests/PotterwatchCLITests/ListeningCommandsTests.swift`

**Interfaces:**
- Consumes: from Task 1, the same helpers as Task 2. From plan 02, `FeedClient`, `FeedShow`, `FeedEpisode`, `PreviewRule`, `ShowState`, `EpisodeState`, `CardStore`, `CardProblem`.
- Produces (JSON output shapes, all `Codable`):
  - `episodes --json`: `[CLI.EpisodeRow]`, `EpisodeRow { guid, title, publishedAt?, durationSec?, isShortPreview, positionSec, finished }`, newest first
  - `new --json`: `CLI.NewOutput { episodes: [NewRow]; failed: [FailedRow] }`, `NewRow { showId, showTitle, guid, title, publishedAt, durationSec? }`, `FailedRow { showId, showTitle, error }`
  - `history --json`: `[CLI.HistoryRow]`, `HistoryRow { showId, showTitle, guid, title, status, positionSec, durationSec?, lastPlayedAt?, finishedAt? }`, `status` is `"finished"` or `"inProgress"`, most recent first
  - `doctor --json`: `CLI.DoctorOutput { folder: String; available: Bool; shows: Int; states: Int; problems: [String] }`

Rules:
- `new` leaves out short previews, except for a show whose state file has `hidePreviews: false`.
- `new` keeps going when one feed fails and lists that show under `failed`. Its exit code is 0 unless every feed failed.
- `history` keeps a show's history even after its card was removed; the title is then `removed show <id>`.
- `doctor` exits 0 when everything is fine, 1 when it found problems, 2 when the folder is missing. In all three cases it prints its report on stdout.

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchCLITests/ListeningCommandsTests.swift`:

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

/// Model Talk and Chip Wars Weekly are on the list. Chip Wars has one episode from yesterday.
private func worldWithTwoShows(chips: HTTPResponse? = nil) async throws -> (World, String, String) {
    let chipItems = [FeedItem(guid: "cw-9", title: "Who builds the next fab",
                              pubDate: "Wed, 02 Dec 2026 09:00:00 +0000", duration: "2800")]
    let setup = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly", items: chipItems),
    ])
    _ = await setup.run("add", feedUrl)
    _ = await setup.run("add", chipsUrl)
    // Same folder, but the network may now answer differently for the second show.
    let transport = ScriptedTransport { url, _ in
        if url == feedUrl { return feedResponse() }
        if url == chipsUrl {
            return chips ?? feedResponse(title: "Chip Wars Weekly", items: chipItems)
        }
        throw FeedFetchError.http(404)
    }
    let env = CLIEnvironment(
        folder: setup.env.folder, transport: transport, now: { date("2026-12-03T12:00:00Z") })
    let world = World(root: setup.root, env: env)
    return (world, try #require(ShowID.make(feedUrl: feedUrl)), try #require(ShowID.make(feedUrl: chipsUrl)))
}

@Suite struct EpisodesCommandTests {
    @Test func listsNewestFirstWithPreviewsAndProgressMarked() async throws {
        let (world, id, _) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst, episodes: [
            EpisodeState(guid: "ep-213", title: "Small models keep winning", positionSec: 1872),
            EpisodeState(guid: "ep-214", title: "Agents that write their own tools",
                         positionSec: 3120, finishedAt: date("2026-12-03T11:00:00Z")),
        ]))
        let rows = try decode([CLI.EpisodeRow].self, await world.run("episodes", "model", "--json"))
        #expect(rows.map(\.guid) == ["ep-214", "trailer-1", "ep-213"])
        #expect(rows.map(\.isShortPreview) == [false, true, false])
        #expect(rows.map(\.finished) == [true, false, false])
        #expect(rows.map(\.positionSec) == [3120, 0, 1872])
        #expect(rows[2].durationSec == 3260)
        #expect(rows[0].publishedAt == date("2026-12-03T10:00:00Z"))
    }

    @Test func limitCutsTheList() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        let rows = try decode([CLI.EpisodeRow].self,
                              await world.run("episodes", "model", "--limit", "1", "--json"))
        #expect(rows.map(\.guid) == ["ep-214"])
    }

    @Test func textMarksPreviewFinishedAndPosition() async throws {
        let (world, id, _) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst, episodes: [
            EpisodeState(guid: "ep-213", title: "Small models keep winning", positionSec: 1872),
            EpisodeState(guid: "ep-214", title: "Agents that write their own tools",
                         positionSec: 3120, finishedAt: date("2026-12-03T11:00:00Z")),
        ]))
        let result = await world.run("episodes", id)
        let lines = result.stdout.split(separator: "\n").map(String.init)
        #expect(lines == [
            "Model Talk",
            "2026-12-03  52 min  Agents that write their own tools  [finished]",
            "2026-12-02  1 min  Coming next week  [short preview]",
            "2026-11-26  54 min  Small models keep winning  [at 31 min]",
        ])
    }

    @Test func needsOneShow() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        #expect(await world.run("episodes").exitCode == 1)
    }
}

@Suite struct NewCommandTests {
    @Test func listsRecentEpisodesWithoutShortPreviews() async throws {
        let (world, id, chipsId) = try await worldWithTwoShows()
        let output = try decode(CLI.NewOutput.self, await world.run("new", "--json"))
        #expect(output.failed.isEmpty)
        #expect(output.episodes.map(\.guid) == ["ep-214", "cw-9"])
        #expect(output.episodes.map(\.showId) == [id, chipsId])
        #expect(output.episodes[1].showTitle == "Chip Wars Weekly")
        #expect(output.episodes[0].durationSec == 3120)
    }

    @Test func daysWidensTheWindow() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        let output = try decode(CLI.NewOutput.self, await world.run("new", "--days", "10", "--json"))
        #expect(output.episodes.map(\.guid) == ["ep-214", "cw-9", "ep-213"])
    }

    @Test func showsWithThePreviewFilterOffKeepTheirShortEpisodes() async throws {
        let (world, id, _) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst, hidePreviews: false))
        let output = try decode(CLI.NewOutput.self, await world.run("new", "--json"))
        #expect(output.episodes.map(\.guid) == ["ep-214", "trailer-1", "cw-9"])
    }

    @Test func aFailingFeedIsReportedAndTheRestStillListed() async throws {
        let (world, _, chipsId) = try await worldWithTwoShows(chips: HTTPResponse(status: 503))
        let result = await world.run("new", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.NewOutput.self, result)
        #expect(output.episodes.map(\.guid) == ["ep-214"])
        #expect(output.failed == [CLI.FailedRow(
            showId: chipsId, showTitle: "Chip Wars Weekly",
            error: "The server answered with status 503.")])
    }

    @Test func textGroupsByDayAndListsFailures() async throws {
        let (world, _, _) = try await worldWithTwoShows(chips: HTTPResponse(status: 503))
        let result = await world.run("new")
        #expect(result.stdout ==
            "2026-12-03  Model Talk — Agents that write their own tools (52 min)")
        #expect(result.stderr ==
            "warning: Chip Wars Weekly could not be checked: The server answered with status 503.")
    }

    @Test func nothingNewSaysSo() async throws {
        let world = try makeWorld()
        let result = await world.run("new")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "No new episodes in the last 2 days.")
    }
}

@Suite struct HistoryCommandTests {
    private func worldWithHistory() async throws -> (World, String, String) {
        let (world, id, chipsId) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst, episodes: [
            EpisodeState(guid: "ep-213", title: "Small models keep winning",
                         durationSec: 3260, positionSec: 1872,
                         lastPlayedAt: date("2026-12-03T09:00:00Z")),
            EpisodeState(guid: "ep-200", title: "An old one", durationSec: 3000, positionSec: 3000,
                         lastPlayedAt: date("2026-10-01T09:00:00Z"),
                         finishedAt: date("2026-10-01T10:00:00Z")),
        ]))
        try world.store.write(ShowState(showId: chipsId, sort: .newestFirst, episodes: [
            EpisodeState(guid: "cw-8", title: "The lithography race", durationSec: 2700,
                         positionSec: 2700, lastPlayedAt: date("2026-12-02T20:00:00Z"),
                         finishedAt: date("2026-12-02T21:00:00Z")),
        ]))
        return (world, id, chipsId)
    }

    @Test func listsEverythingMostRecentFirst() async throws {
        let (world, id, chipsId) = try await worldWithHistory()
        let rows = try decode([CLI.HistoryRow].self, await world.run("history", "--json"))
        #expect(rows.map(\.guid) == ["ep-213", "cw-8", "ep-200"])
        #expect(rows.map(\.status) == ["inProgress", "finished", "finished"])
        #expect(rows.map(\.showId) == [id, chipsId, id])
        #expect(rows[0].showTitle == "Model Talk")
        #expect(rows[0].positionSec == 1872)
        #expect(rows[1].finishedAt == date("2026-12-02T21:00:00Z"))
    }

    @Test func showAndDaysNarrowTheList() async throws {
        let (world, _, _) = try await worldWithHistory()
        let byShow = try decode([CLI.HistoryRow].self,
                                await world.run("history", "--show", "chip", "--json"))
        #expect(byShow.map(\.guid) == ["cw-8"])
        let recent = try decode([CLI.HistoryRow].self,
                                await world.run("history", "--days", "7", "--json"))
        #expect(recent.map(\.guid) == ["ep-213", "cw-8"])
    }

    @Test func keepsHistoryOfARemovedShow() async throws {
        let (world, _, chipsId) = try await worldWithHistory()
        _ = await world.run("remove", chipsId)
        let rows = try decode([CLI.HistoryRow].self, await world.run("history", "--json"))
        let row = try #require(rows.first { $0.guid == "cw-8" })
        #expect(row.showTitle == "removed show \(chipsId)")
    }

    @Test func textOutput() async throws {
        let (world, _, _) = try await worldWithHistory()
        let result = await world.run("history", "--days", "7")
        #expect(result.stdout == """
            2026-12-03  in progress, 31 of 54 min  Model Talk — Small models keep winning
            2026-12-02  finished  Chip Wars Weekly — The lithography race
            """)
    }

    @Test func noHistorySaysSo() async throws {
        let result = try await makeWorld().run("history")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "Nothing has been played yet.")
    }
}

@Suite struct DoctorCommandTests {
    @Test func aHealthyFolderPasses() async throws {
        let (world, id, _) = try await worldWithTwoShows()
        try world.store.write(ShowState(showId: id, sort: .newestFirst))
        let result = await world.run("doctor", "--json")
        #expect(result.exitCode == 0)
        #expect(try decode(CLI.DoctorOutput.self, result) == CLI.DoctorOutput(
            folder: world.root.path, available: true, shows: 2, states: 1, problems: []))
    }

    @Test func damagedFilesAreListedAndTheExitCodeIsOne() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        try Data("{ nope".utf8).write(
            to: world.env.folder.shows.appendingPathComponent("ffffffffffff.json"))
        try FileManager.default.createDirectory(
            at: world.env.folder.state, withIntermediateDirectories: true)
        try Data(#"{"v": 9, "showId": "eeeeeeeeeeee"}"#.utf8).write(
            to: world.env.folder.state.appendingPathComponent("eeeeeeeeeeee.json"))

        let result = await world.run("doctor", "--json")
        #expect(result.exitCode == 1)
        let output = try decode(CLI.DoctorOutput.self, result)
        #expect(output.shows == 2)
        #expect(output.problems.count == 2)
        #expect(output.problems.contains { $0.hasPrefix("shows/ffffffffffff.json") })
        #expect(output.problems.contains("state/eeeeeeeeeeee.json: unknown version 9"))
    }

    @Test func aMissingFolderExitsWithTwoAndStillReports() async throws {
        let world = try makeWorld(createFolder: false)
        let result = await world.run("doctor", "--json")
        #expect(result.exitCode == 2)
        #expect(try decode(CLI.DoctorOutput.self, result) == CLI.DoctorOutput(
            folder: world.root.path, available: false, shows: 0, states: 0,
            problems: ["The folder does not exist. Open the Potterwatch app on the iPhone once."]))
    }

    @Test func textOutput() async throws {
        let (world, _, _) = try await worldWithTwoShows()
        let result = await world.run("doctor")
        #expect(result.stdout == """
            folder: \(world.root.path)
            available: yes
            shows: 2
            state files: 0
            problems: none
            """)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter "EpisodesCommandTests|NewCommandTests|HistoryCommandTests|DoctorCommandTests" 2>&1 | tail -20`
Expected: compile error `type 'CLI' has no member 'EpisodeRow'`.

- [ ] **Step 3: Replace `Sources/PotterwatchCLI/ListeningCommands.swift`**

```swift
import Foundation
import PotterwatchCore

extension CLI {
    struct EpisodeRow: Codable, Equatable {
        var guid: String
        var title: String
        var publishedAt: Date?
        var durationSec: Int?
        var isShortPreview: Bool
        var positionSec: Int
        var finished: Bool
    }

    struct NewRow: Codable, Equatable {
        var showId: String
        var showTitle: String
        var guid: String
        var title: String
        var publishedAt: Date
        var durationSec: Int?
    }

    struct FailedRow: Codable, Equatable {
        var showId: String
        var showTitle: String
        var error: String
    }

    struct NewOutput: Codable, Equatable {
        var episodes: [NewRow]
        var failed: [FailedRow]
    }

    struct HistoryRow: Codable, Equatable {
        var showId: String
        var showTitle: String
        var guid: String
        var title: String
        var status: String
        var positionSec: Int
        var durationSec: Int?
        var lastPlayedAt: Date?
        var finishedAt: Date?

        /// The moment this row was last touched, for sorting and for the `--days` window.
        var touchedAt: Date {
            max(lastPlayedAt ?? .distantPast, finishedAt ?? .distantPast)
        }
    }

    struct DoctorOutput: Codable, Equatable {
        var folder: String
        var available: Bool
        var shows: Int
        var states: Int
        var problems: [String]
    }

    /// Newest first; equal or missing dates keep feed order, undated last.
    static func newestFirst(_ episodes: [FeedEpisode]) -> [FeedEpisode] {
        episodes.enumerated().sorted { left, right in
            let leftDate = left.element.publishedAt ?? .distantPast
            let rightDate = right.element.publishedAt ?? .distantPast
            if leftDate != rightDate { return leftDate > rightDate }
            return left.offset < right.offset
        }.map(\.element)
    }

    static func describe(_ error: Error) -> String {
        if let fetchError = error as? FeedFetchError {
            switch fetchError {
            case .http(let status): return "The server answered with status \(status)."
            case .badUrl: return "The feed address is not valid."
            }
        }
        if let feedError = error as? FeedError {
            switch feedError {
            case .notAFeed: return "The address no longer answers with a feed."
            case .malformed(let reason): return "The feed is broken: \(reason)"
            }
        }
        return error.localizedDescription
    }

    // MARK: episodes

    static func episodes(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        guard arguments.positionals.count == 1, let query = arguments.positionals.first else {
            throw UserError("episodes needs one show: an id or a name that matches one show.")
        }
        let limit = try arguments.int("--limit", default: 20)
        let store = try openStore(env)
        let card = try resolveShow(query, in: try store.loadCards().cards)

        let result = try await FeedClient(transport: env.transport).fetch(feedUrl: card.feedUrl)
        guard case .fetched(let show, _, _) = result else {
            throw UserError("The feed at \(card.feedUrl) returned nothing.")
        }
        let progress = Dictionary(
            (store.state(id: card.id)?.episodes ?? []).map { ($0.guid, $0) },
            uniquingKeysWith: { first, _ in first })

        let rows = newestFirst(show.episodes).prefix(limit).map { episode in
            EpisodeRow(
                guid: episode.guid,
                title: episode.title,
                publishedAt: episode.publishedAt,
                durationSec: episode.durationSec,
                isShortPreview: PreviewRule.isShortPreview(
                    episodeType: episode.episodeType, durationSec: episode.durationSec),
                positionSec: progress[episode.guid]?.positionSec ?? 0,
                finished: progress[episode.guid]?.finishedAt != nil)
        }

        var lines = [card.title]
        for row in rows {
            var line = "\(Format.day(row.publishedAt))  \(Format.length(row.durationSec))  \(row.title)"
            if row.isShortPreview { line += "  [short preview]" }
            if row.finished {
                line += "  [finished]"
            } else if row.positionSec > 0 {
                line += "  [at \(row.positionSec / 60) min]"
            }
            lines.append(line)
        }
        return try emit(Array(rows), text: lines.joined(separator: "\n"), json: arguments.json)
    }

    // MARK: new

    static func new(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let days = try arguments.int("--days", default: 2)
        let store = try openStore(env)
        let cards = try store.loadCards().cards
        let cutoff = env.now().addingTimeInterval(-Double(days) * 86_400)
        let client = FeedClient(transport: env.transport)

        let outcomes = await withTaskGroup(
            of: (ShowCard, Result<FeedShow, Error>).self
        ) { group -> [(ShowCard, Result<FeedShow, Error>)] in
            for card in cards {
                group.addTask {
                    do {
                        let result = try await client.fetch(feedUrl: card.feedUrl)
                        if case .fetched(let show, _, _) = result { return (card, .success(show)) }
                        return (card, .success(FeedShow(title: card.title)))
                    } catch {
                        return (card, .failure(error))
                    }
                }
            }
            var all: [(ShowCard, Result<FeedShow, Error>)] = []
            for await outcome in group { all.append(outcome) }
            return all
        }

        var rows: [NewRow] = []
        var failed: [FailedRow] = []
        for (card, outcome) in outcomes {
            switch outcome {
            case .failure(let error):
                failed.append(FailedRow(
                    showId: card.id, showTitle: card.title, error: describe(error)))
            case .success(let show):
                let hidePreviews = store.state(id: card.id)?.hidePreviews ?? true
                for episode in show.episodes {
                    guard let publishedAt = episode.publishedAt, publishedAt >= cutoff else { continue }
                    let isPreview = PreviewRule.isShortPreview(
                        episodeType: episode.episodeType, durationSec: episode.durationSec)
                    if hidePreviews && isPreview { continue }
                    rows.append(NewRow(
                        showId: card.id, showTitle: card.title, guid: episode.guid,
                        title: episode.title, publishedAt: publishedAt,
                        durationSec: episode.durationSec))
                }
            }
        }
        rows.sort { left, right in
            if left.publishedAt != right.publishedAt { return left.publishedAt > right.publishedAt }
            return left.showTitle < right.showTitle
        }
        failed.sort { $0.showTitle < $1.showTitle }

        let text = rows.isEmpty
            ? "No new episodes in the last \(days) days."
            : rows.map {
                "\(Format.day($0.publishedAt))  \($0.showTitle) — \($0.title) (\(Format.length($0.durationSec)))"
            }.joined(separator: "\n")
        let warnings = failed.map {
            "warning: \($0.showTitle) could not be checked: \($0.error)"
        }.joined(separator: "\n")
        let everyFeedFailed = !cards.isEmpty && failed.count == cards.count
        return try emit(
            NewOutput(episodes: rows, failed: failed), text: text, json: arguments.json,
            exitCode: everyFeedFailed ? 1 : 0, stderr: warnings)
    }

    // MARK: history

    static func history(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        let store = try openStore(env)
        let cards = try store.loadCards().cards
        let titleById = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var states = try store.loadStates().states

        if let query = arguments.options["--show"] {
            let card = try resolveShow(query, in: cards)
            states = states.filter { $0.showId == card.id }
        }
        var rows = states.flatMap { state in
            state.episodes.map { episode in
                HistoryRow(
                    showId: state.showId,
                    showTitle: titleById[state.showId] ?? "removed show \(state.showId)",
                    guid: episode.guid,
                    title: episode.title,
                    status: episode.finishedAt != nil ? "finished" : "inProgress",
                    positionSec: episode.positionSec,
                    durationSec: episode.durationSec,
                    lastPlayedAt: episode.lastPlayedAt,
                    finishedAt: episode.finishedAt)
            }
        }
        if arguments.options["--days"] != nil {
            let days = try arguments.int("--days", default: 30)
            let cutoff = env.now().addingTimeInterval(-Double(days) * 86_400)
            rows = rows.filter { $0.touchedAt >= cutoff }
        }
        rows.sort { $0.touchedAt > $1.touchedAt }

        let text = rows.isEmpty
            ? "Nothing has been played yet."
            : rows.map { row -> String in
                let status = row.status == "finished"
                    ? "finished"
                    : "in progress, \(row.positionSec / 60) of \((row.durationSec ?? 0) / 60) min"
                let touched = row.touchedAt == .distantPast ? nil : row.touchedAt
                return "\(Format.day(touched))  \(status)  \(row.showTitle) — \(row.title)"
            }.joined(separator: "\n")
        return try emit(rows, text: text, json: arguments.json)
    }

    // MARK: doctor

    static func doctor(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        let store = CardStore(folder: env.folder)
        var output = DoctorOutput(
            folder: env.folder.root.path, available: store.isAvailable,
            shows: 0, states: 0, problems: [])
        var exitCode: Int32 = 0

        if store.isAvailable {
            let cards = try store.loadCards()
            let states = try store.loadStates()
            output.shows = cards.cards.count
            output.states = states.states.count
            output.problems = cards.problems.map { "shows/\($0.message)" }
                + states.problems.map { "state/\($0.message)" }
            exitCode = output.problems.isEmpty ? 0 : 1
        } else {
            output.problems = [
                "The folder does not exist. Open the Potterwatch app on the iPhone once."
            ]
            exitCode = 2
        }

        let problems = output.problems.isEmpty
            ? "problems: none"
            : "problems:\n" + output.problems.map { "  \($0)" }.joined(separator: "\n")
        let text = """
            folder: \(output.folder)
            available: \(output.available ? "yes" : "no")
            shows: \(output.shows)
            state files: \(output.states)
            \(problems)
            """
        return try emit(output, text: text, json: arguments.json, exitCode: exitCode)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter "EpisodesCommandTests|NewCommandTests|HistoryCommandTests|DoctorCommandTests" 2>&1 | tail -20`
Expected: `Test run with 19 tests passed`.

- [ ] **Step 5: Run the whole suite**

Run: `swift test 2>&1 | tail -5`
Expected: `Test run with 122 tests passed` (67 from plan 02 plus 15 + 21 + 19 here).

- [ ] **Step 6: Commit**

```bash
git add Sources/PotterwatchCLI/ListeningCommands.swift Tests/PotterwatchCLITests/ListeningCommandsTests.swift
git commit -m "feat(cli): episodes, new, history and doctor"
```

---

### Task 4: Install script, skill, and a real run

**Files:**
- Create: `scripts/install.sh`
- Create: `skill/SKILL.md`
- Create: `README.md`

**Interfaces:**
- Consumes: the finished `potterwatch` executable from Tasks 1 to 3.
- Produces: `/usr/local/bin/potterwatch` (a link to the release build), `~/.claude/skills/potterwatch` (a link to `skill/`), and `README.md` with the install line. The app plans rely on nothing from this task.

- [ ] **Step 1: Write `scripts/install.sh`**

```bash
#!/bin/bash
# Builds the potterwatch tool and links it and the Claude Code skill into place.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product potterwatch
ln -sf "$PWD/.build/release/potterwatch" /usr/local/bin/potterwatch

mkdir -p "$HOME/.claude/skills"
ln -sfn "$PWD/skill" "$HOME/.claude/skills/potterwatch"

potterwatch help > /dev/null
echo "tool:  $(command -v potterwatch)"
echo "skill: $HOME/.claude/skills/potterwatch -> $PWD/skill"
```

```bash
chmod +x scripts/install.sh
```

- [ ] **Step 2: Write `skill/SKILL.md`**

````markdown
---
name: potterwatch
description: Curate the owner's personal podcast list with the potterwatch command-line tool. Use when the owner asks to add, remove or list podcasts, asks what is new in their podcasts, asks what to listen to next, or asks to find a show about a topic. Not for playing audio; the iPhone app does that.
---

# Potterwatch: the owner's podcast list

The owner listens in the Potterwatch iPhone app. The list of shows lives in a small iCloud
folder that the app and this Mac share. You change the list only through the `potterwatch`
tool. Never edit the files in that folder by hand, and never write into its `state/` folder.

A change you make reaches the phone in about a minute.

## Commands

Add `--json` to any command to get structured output. Prefer `--json` and summarise for the owner.

| You want to | Run |
| --- | --- |
| Find shows about a topic | `potterwatch search <words> --limit 8 --json` |
| Add a show | `potterwatch add <feed-address or directory-id> --note "<why, in the owner's words>" --json` |
| Remove a show | `potterwatch remove <id or name> --json` |
| See the list | `potterwatch list --json` |
| See a show's episodes | `potterwatch episodes <id or name> --limit 20 --json` |
| See what is new | `potterwatch new --days 2 --json` |
| See what the owner played | `potterwatch history --days 30 --json` |
| Check that everything is healthy | `potterwatch doctor --json` |

`<id>` is the 12-character id from `list`. A name works when it matches exactly one show.

## Rules

1. **Show candidates before adding.** When the owner asks for shows on a topic, search, then
   present at most 5 candidates. For each: the name, who makes it, how many episodes, when the
   last one came out, and one line on why it fits. Add only the ones the owner picks.
2. **Add directly only when the owner named the show or gave a link.** If the search has one
   clear match for that name, add it and say which one you added.
3. **Ask before removing a show.** One short question, then remove.
4. **Never invent a feed address.** An address comes from `search` or from the owner.
   `add` checks that it is a real feed.
5. **Use the listening history for taste.** Before you suggest shows, read
   `potterwatch history --days 90 --json`. Episodes with status `finished` are what the owner
   likes. Episodes left `inProgress` weeks ago are what the owner dropped.
6. **Skip stale shows.** Do not suggest a show whose last episode is more than a year old,
   unless the owner asks for a finished series.
7. **Always pass `--note` when you add.** One line: what the owner asked for.

## Exit codes

- `0`: fine.
- `1`: a mistake you can fix. Read the message on stderr; it says what to do.
- `2`: the iCloud folder is not there yet. Tell the owner to open the Potterwatch app on the
  iPhone once. Do not create the folder yourself.

## Reading the output

- `search` leaves out member-only shows, because they have no public feed.
- `episodes` marks `isShortPreview: true` for trailers and for episodes under 5 minutes.
- `new` leaves short previews out, and lists any show whose feed could not be checked under
  `failed`. Mention those to the owner.
- `list` shows `lastCheckedAt`: the last time the phone checked that feed. If it is more than
  3 days old for every show, the phone has not opened the app or iCloud is not syncing; say so.
````

- [ ] **Step 3: Write `README.md`**

```markdown
# Potterwatch

A personal podcast app: an iPhone app, a show list shared through iCloud Drive, a command-line
tool for agents, and a Claude Code skill.

- Design: `docs/superpowers/specs/2026-12-03-potterwatch-design.md`
- Plans: `docs/superpowers/plans/`

## The tool and the skill

    scripts/install.sh

This builds `potterwatch`, links it into `/usr/local/bin`, and links the skill into
`~/.claude/skills/potterwatch`. Run `potterwatch help` for the commands.

Set `POTTERWATCH_DIR` to use a folder other than the app's iCloud Drive folder.

## Tests

    swift test
```

- [ ] **Step 4: Install**

Run: `scripts/install.sh`
Expected: the last two lines are `tool:  /usr/local/bin/potterwatch` and `skill: ~/.claude/skills/potterwatch -> <repo>/skill`.

- [ ] **Step 5: Run the tool against the real network, in a temporary folder**

This uses the public internet and no account. It does not touch the iCloud folder.

```bash
export POTTERWATCH_DIR="$(mktemp -d)"
potterwatch search planet money --limit 3
```

Expected: up to three shows, each with a `feed:` line and a `directory id:` line.

```bash
ID="$(potterwatch search planet money --limit 1 --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["directoryId"])')"
potterwatch add "$ID" --note "Real-network check."
potterwatch add "$ID"
potterwatch list
potterwatch episodes planet --limit 5
potterwatch new --days 14
potterwatch history
potterwatch doctor
potterwatch remove planet
potterwatch list
```

Expected, in order: `Added: ...`; `Already on the list: ...`; one show with `note: Real-network check.`; five episode lines under the show's name, with plausible dates and lengths; at least one line, or `No new episodes in the last 14 days.`; `Nothing has been played yet.`; `problems: none`; `Removed: ...`; `No shows on the list yet.`

If a date or a length looks wrong for a real feed (for example every line says `no date`), that is a parser bug from plan 02: add a failing case to `Tests/PotterwatchCoreTests/Fixtures/quirks.xml` with its own assertion, fix `FeedParser`, and run `swift test` again.

- [ ] **Step 6: Check the tool against the missing iCloud folder**

```bash
unset POTTERWATCH_DIR
potterwatch list; echo "exit=$?"
```

Expected before the app has ever run on the phone: the message that starts with `The Potterwatch folder is not in iCloud Drive yet.` and `exit=2`. If the iCloud proof (plan 01) has already created the folder, expected instead: `No shows on the list yet.` and `exit=0`. Both are correct.

- [ ] **Step 7: Check that a fresh agent can use the skill**

Start a new Claude Code session in any folder with `POTTERWATCH_DIR` set to a new temporary folder, and give it this prompt:

```text
Use the potterwatch skill. Find me two podcasts about semiconductor manufacturing.
Do not add anything yet; just show me the candidates.
```

Expected: the agent runs `potterwatch search`, presents at most 5 candidates with name, maker, episode count, last episode date and a reason for each, and adds nothing. `potterwatch list` in that folder still says `No shows on the list yet.` If the agent adds a show without being told to, tighten rule 1 in `skill/SKILL.md` and try again in another fresh session.

- [ ] **Step 8: Commit**

```bash
git add scripts/install.sh skill/SKILL.md README.md
git commit -m "feat: install script and the potterwatch skill"
```
