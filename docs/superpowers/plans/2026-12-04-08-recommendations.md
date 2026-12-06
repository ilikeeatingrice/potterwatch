# Recommendations: Journal, Suggestions and the Weekly Run Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the two recommendation routes of design section 9.1. The `potterwatch` tool keeps a journal of every show it has seen on the list (who added it, whether it was a suggestion and by which route, why, and when it left), adds a show as a suggestion with `add --suggest`, refuses to suggest a show twice or a show that was ever removed, and reports what became of each suggestion (`suggestions`) and every show that ever left (`removed`). The skill gets two separate routes, on demand and weekly. The owner's taste notes move out of the repository. A LaunchAgent runs Claude Code headless once every Sunday at 09:00 to follow the weekly route, allowed to run only `potterwatch` commands and to write only the taste notes and its summary file.

**Architecture:** Everything new lives in `PotterwatchCLI`, the scripts and the skill; `PotterwatchCore` does not change. `PotterwatchHome` is the tool's own folder, `~/Library/Application Support/app.potterwatch.cli/` (or `POTTERWATCH_HOME`), with `journal.json`, `TASTE.md` and `weekly/<date>.md`. `Journal` is a small versioned JSON file written with an atomic replace; a damaged or unknown-version journal is never overwritten. `Journal.reconcile` is a pure rule: new cards are recorded, a returning card closes its open removal, a missing card is marked removed only when the listing is complete (iCloud folder there, no card still a placeholder, folder not empty). `CLI.run` calls it after every command that loads the cards (`add`, `remove`, `list`, `episodes`, `new`, `history`, `doctor`); `suggestions`, `removed` and `mark-suggestion` call it first. `CLIEnvironment` gains `home: PotterwatchHome?` (default `nil`: no journal) and `input` (standard input, for the hook). `scripts/weekly-run.sh` starts `claude -p` with `--restricted`, a narrow allow list, `dontAsk`, and a PreToolUse hook that runs `potterwatch weekly-guard`, a tested Swift rule that refuses any command but `potterwatch` reads and `add --suggest weekly`, and any file but the taste notes and the summaries. `scripts/install-weekly.sh` installs the LaunchAgent `app.potterwatch.weekly`.

**Tech Stack:** Swift 6 (language mode 6, swift-tools-version 6.0), Foundation, `PotterwatchCore` and `PotterwatchCLI` from plans 02, 03 and 07, Swift Testing, bash, `launchd`/`launchctl`, Claude Code 2.1.336 (`claude -p`), `/usr/bin/perl` (only for a time limit), `/usr/bin/python3` (only in check steps).

**Spec:** `docs/superpowers/specs/2026-12-03-potterwatch-design.md` section 9.1 (the specification of this plan), and sections 4, 5, 8, 9 and 11.

**Depends on:** plans 02, 03 and 07 are done, and the time zone change in `deviations-04.md` is in (`Format.day(_:in:)`, `CLIEnvironment.timeZone`). This plan uses, with exactly these names: `PotterwatchFolder`, `CardStore` (`loadCards()`, `loadStates()`, `notDownloaded()`, `isAvailable`, `write(_:)`, `removeCard(id:)`), `CardProblem.file`, `ShowCard`, `ShowState`, `EpisodeState`, `AddedBy`, `ShowID`, `PotterwatchJSON`, `FeedShow`, `CLIEnvironment`, `CLIResult`, `CLI.run`, `CLI.emit`, `CLI.openStore`, `CLI.openFetchedStore`, `CLI.notDownloadedNote`, `CLI.lines`, `CLI.resolveShow`, `UserError`, `Arguments`, `ArgumentError`, `Format.day(_:in:)`, `CLI.AddOutput`, `FakeCloud`, `LocalFolderAccess`, and the test helpers `World`, `makeWorld`, `feedResponse`, `FeedItem`, `tempFolder`, `date`, `utcZone`.

## Contract changes this plan needs

None. `PotterwatchCore` and `docs/superpowers/plans/app-architecture.md` do not change. The card and state formats do not change: a suggestion is an ordinary card with `addedBy: "agent"` and a note. The phone app needs nothing from this plan.

## Global Constraints

- Other sessions are building the iPhone app in this repository at the same time. This plan touches only `Sources/PotterwatchCLI/`, `Sources/potterwatch/main.swift`, `Tests/PotterwatchCLITests/`, `scripts/`, `skill/`, `README.md`, design section 8 and 9.1, and the plans index. Never `Sources/PotterwatchCore/`, `Sources/PotterwatchAppCore/`, `App/`, or `Package.swift`.
- Only Apple system frameworks. No new dependency.
- Tests never use the network, never touch the real iCloud folder or the real Application Support folder, and never use real time. `makeWorld` gives every test world a new temporary home (`journal: true`, the default); an environment built without `home:` keeps no journal at all, so a test can never reach the real folder by accident. Clocks are injected (`env.now`); days print in `env.timeZone` (UTC in tests).
- Existing behaviour and existing output stay exactly as they are when the new flags are not used and the journal is healthy: reconciling writes only into the tool's home and adds a stderr line only when the journal is damaged. A test (`theOutputIsTheSameWithAndWithoutAJournal`) checks `list`, `history`, `new`, `episodes`, `remove` and `doctor` byte for byte. No existing test is edited. `Tests/PotterwatchCLITests/Support.swift` gains two parameters with defaults and one computed property, so every existing call still compiles.
- New JSON fields on existing outputs are optionals: `AddOutput.suggestion` is left out of a plain `add`. The new commands have new shapes: `suggestions --json` is an object, `removed --json` an array, `home --json` an object.
- Constants, each defined once in `SuggestionRules`: `maxUntried = 5` (the weekly run never leaves more than 5 suggestions untried and adds at most 5), `finishedForListened = 2` (a kept suggestion with 2 finished episodes was listened to), `staleAfterDays = 365` (a weekly suggestion needs an episode from the last 365 days). `weeklyMayAdd(untried:) = max(0, 5 - untried)`. Untried suggestions of both routes count.
- Outcomes (`SuggestionOutcome`): on the list with at least 2 finished: `keptListened`; on the list with something started: `keptStarted`; on the list with nothing started: `untried`; removed with something started: `removedAfterTrying`; removed with nothing started: `removedUntried`. "Started" means an episode with progress above 0 or finished; "Mark as unplayed" leaves an episode with neither, and it does not count. `suggestions` counts only plays from the moment of the suggestion (so a show suggested again with `--again` starts fresh); `removed` counts everything ever played.
- The journal is personal data. It lives only in the tool's home on the Mac: never in iCloud, never in the repository. Only the tool writes it. The weekly run cannot edit it (the hook refuses it, and a deny rule names it).
- How "told" is recorded: each weekly summary starts with the line `Told: no`. The agent that tells the owner changes that line to `Told: <date>`. Nothing else records it.
- Facts about Claude Code on this Mac (`claude --version`: 2.1.336), from `claude --help`, the documentation pages `cli-reference`, `permissions` and `memory` on code.claude.com, and three trial runs on 2026-12-04 in a scratch folder:
  - `--restricted` loads only managed settings and `--settings`. The user's `~/.claude/settings.json` (its permission mode, its hooks and its plugins) does not reach the weekly run. It also keeps the file tools inside the working folder and refuses `bypassPermissions`. Named in `--tools`, Bash stays available.
  - `--permission-mode dontAsk` refuses any call no rule allows; `--permission-prompts none` makes sure nothing waits for an answer.
  - Bash rules match the command text; `Bash(potterwatch list *)` also matches the bare `potterwatch list`; a compound command (`&&`, `;`, `|`, ...) needs every part allowed. Without a hook, commands Claude Code treats as read-only (`cat`, `ls`, `grep`, `echo`) still run inside the working folder in every mode: a trial run without the hook ran `cat TASTE.md` and `potterwatch help; echo done`. With the hook (`potterwatch weekly-guard`, exit code 2) they were refused.
  - Edit rules use gitignore patterns; `//path` is an absolute path. A rule with a space in the path (`Edit(//.../pw home/TASTE.md)`) matched in a trial run. Edit rules also cover Write.
  - `claudeMdExcludes` in `--settings` kept the user-level `~/.claude/CLAUDE.md` out of the run (the trial run's model reported no CLAUDE.md text). `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1` and `"autoMemoryEnabled": false` keep auto memory out.
  - With `env -i` (only `HOME`, `USER`, `LOGNAME`, `LANG`, `PATH`), no terminal and standard input from `/dev/null`, `claude -p` signed in and ran: the Claude Code sign-in is found without the shell environment.
  - A full real run of this plan's `weekly-run.sh` against a temporary folder and home (model `haiku`, chosen with `ANTHROPIC_MODEL` for the trial only) read the outcomes, wrote two dated lessons into the taste notes, added 2 shows because 3 were untried, wrote `weekly/<date>.md`, and stopped. A dry run added nothing and wrote nothing.
- Facts about `launchd` on this Mac (`man launchd.plist`): with `StartCalendarInterval`, "launchd will start the job the next time the computer wakes up" when the Mac was sleeping, and several missed times are coalesced into one run. A per-user LaunchAgent runs only while the owner is logged in; if the Mac is off or logged out at 09:00 on Sunday, that week is skipped. `Weekday` 0 is Sunday. A per-user LaunchAgent can run a script inside `~/Documents`, so it can reach this repository.
- Foundation's path standardizing drops a leading `/private` only from a path that exists (so `/private/tmp/x/weekly` became `/tmp/x/weekly` while a new file in it kept `/private`). The guard therefore compares paths by their parts and never calls `standardizedFileURL`. A trial run found this; `aHomeUnderPrivateStillMatches` guards it.
- `URLSession` in the tool fetches a plain `http://127.0.0.1:<port>/` feed (checked with this plan's build), so the end-to-end check serves its feeds from a local Python server and needs no internet.
- Some sandboxes make `NSFileCoordinator` fail with Cocoa error 512 (`deviations-02-03.md`), and every CLI test writes cards through it. Run `swift test` outside that sandbox.
- `swift test` prints one summary line per test target. Before this plan: `Test run with 95 tests` (core), `Test run with 97 tests in 13 suites` (tool) and the app core line (182 at commit f8c6d6c; the app sessions change it, this plan does not). After: 95, 165, and the app core line unchanged.
- Run all commands from the repository root. Only Tasks 8 and 10 touch real data: Task 8 copies the taste notes into the real home, Task 10 runs read-only commands and `mark-suggestion` on the real list and installs the LaunchAgent. Nothing in this plan writes, rewrites or removes a card in the real iCloud folder; Task 10 proves it with checksums.

## File map

| File | Responsibility |
| --- | --- |
| `Sources/PotterwatchCLI/Journal.swift` (new) | `PotterwatchHome`, `SuggestionRoute`, `Suggestion`, `Removal`, `JournalEntry`, `Journal`, `JournalDamaged`, `JournalStore`; the reconcile rule, `SuggestionRules`, `SuggestionOutcome`, `PlayCounts` |
| `Sources/PotterwatchCLI/JournalAccess.swift` (new) | `CLI.wholeSecond`, `CLI.reconciledJournal`, `CLI.reconcileAfterCommand` |
| `Sources/PotterwatchCLI/SuggestionCommands.swift` (new) | `--suggest` options, the repeat and staleness refusals, `mark-suggestion` |
| `Sources/PotterwatchCLI/JournalCommands.swift` (new) | `suggestions`, `removed` |
| `Sources/PotterwatchCLI/HomeCommands.swift` (new) | `home`, `weekly-guard` |
| `Sources/PotterwatchCLI/WeeklyGuard.swift` (new) | What the weekly run may run and write |
| `Sources/PotterwatchCLI/CLI.swift` | `CLIEnvironment.home` and `.input`; reconcile after card-loading commands; new commands, option checks, usage lines |
| `Sources/PotterwatchCLI/Arguments.swift` | `--suggest`, `--reason`, `--like`, `--again`, `--dry-run` |
| `Sources/PotterwatchCLI/ListCommands.swift` | `add --suggest` |
| `Sources/potterwatch/main.swift` | Passes `PotterwatchHome.resolve()` |
| `Tests/PotterwatchCLITests/Support.swift` | `makeWorld(journal:input:)`, `World.journal` |
| `Tests/PotterwatchCLITests/JournalTests.swift` (new) | 8 tests |
| `Tests/PotterwatchCLITests/JournalRulesTests.swift` (new) | 12 tests |
| `Tests/PotterwatchCLITests/JournalReconcileTests.swift` (new) | 9 tests |
| `Tests/PotterwatchCLITests/SuggestAddTests.swift` (new) | 14 tests |
| `Tests/PotterwatchCLITests/SuggestionsCommandTests.swift` (new) | 12 tests |
| `Tests/PotterwatchCLITests/WeeklyGuardTests.swift` (new) | 13 tests |
| `scripts/weekly-run.sh`, `scripts/install-weekly.sh`, `scripts/uninstall-weekly.sh` (new) | The weekly run, its LaunchAgent, turning it off |
| `skill/SKILL.md` | Two routes, the "told" rule, the new commands |
| `skill/TASTE.md` | A pointer; the notes move to the tool's home |
| `README.md`, design sections 8 and 9.1, `docs/superpowers/plans/README.md` | Text |

---

### Task 1: The tool's home and the journal file

**Files:**
- Create: `Sources/PotterwatchCLI/Journal.swift`
- Test: `Tests/PotterwatchCLITests/JournalTests.swift`

**Interfaces:**
- Consumes: `AddedBy`, `ShowID.normalize(_:)`, `PotterwatchJSON.encoder()` and `.decoder()` from `PotterwatchCore`.
- Produces:
  - `public struct PotterwatchHome: Equatable, Sendable { public let root: URL; public init(root: URL); public var journal: URL; public var taste: URL; public var weekly: URL; public static let relativePath: String; public static func resolve(environment: [String: String] = ProcessInfo.processInfo.environment, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> PotterwatchHome }`
  - `public enum SuggestionRoute: String, Codable, Sendable, CaseIterable { case onDemand, weekly }` with internal `var words: String` (`"on demand"`, `"weekly"`)
  - `public struct Suggestion: Codable, Equatable, Sendable { route: SuggestionRoute; reason: String; likeId: String?; suggestedAt: Date }`
  - `public struct Removal: Codable, Equatable, Sendable { removedAt: Date; returnedAt: Date? }`
  - `public struct JournalEntry: Codable, Equatable, Sendable { id, title, feedUrl: String; addedBy: AddedBy; firstSeenAt: Date; suggestion: Suggestion?; removals: [Removal]; var removedAt: Date? { get }; var isOnList: Bool { get }; var wasEverRemoved: Bool { get } }`
  - `public struct Journal: Codable, Equatable, Sendable { static let currentVersion = 1; var v: Int; var shows: [JournalEntry]; func entry(id:) -> JournalEntry?; func entry(id:feedUrl:) -> JournalEntry? }`
  - `public struct JournalDamaged: Error, Equatable, Sendable { path: String; reason: String; var message: String { get } }`
  - `public struct JournalStore: Sendable { let home: PotterwatchHome; func load() throws -> Journal; func save(_ journal: Journal) throws }`

The journal file, `journal.json`:

```json
{
  "shows" : [
    {
      "addedBy" : "agent",
      "feedUrl" : "https://example.com/chips.xml",
      "firstSeenAt" : "2026-12-03T12:00:00Z",
      "id" : "bbbbbbbbbbbb",
      "removals" : [ { "removedAt" : "2026-12-05T08:00:00Z" } ],
      "suggestion" : {
        "likeId" : "aaaaaaaaaaaa",
        "reason" : "Like Model Talk.",
        "route" : "weekly",
        "suggestedAt" : "2026-12-03T12:00:00Z"
      },
      "title" : "Chip Wars Weekly"
    }
  ],
  "v" : 1
}
```

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCLITests/JournalTests.swift` (new)

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private func entry(_ id: String, title: String = "Model Talk") -> JournalEntry {
    JournalEntry(
        id: id, title: title, feedUrl: "https://example.com/\(id).xml", addedBy: .agent,
        firstSeenAt: date("2026-12-03T12:00:00Z"))
}

@Suite struct JournalTests {
    @Test func homeIsTheOverrideOrApplicationSupport() {
        let override = PotterwatchHome.resolve(
            environment: ["POTTERWATCH_HOME": "/tmp/pw-home"],
            home: URL(fileURLWithPath: "/home/someone"))
        #expect(override.root.path == "/tmp/pw-home")
        let standard = PotterwatchHome.resolve(
            environment: ["POTTERWATCH_HOME": ""], home: URL(fileURLWithPath: "/home/someone"))
        #expect(standard.root.path
            == "/home/someone/Library/Application Support/app.potterwatch.cli")
        #expect(standard.journal.lastPathComponent == "journal.json")
        #expect(standard.taste.lastPathComponent == "TASTE.md")
        #expect(standard.weekly.lastPathComponent == "weekly")
    }

    @Test func aMissingJournalIsEmpty() throws {
        let store = JournalStore(home: PotterwatchHome(root: try tempFolder()))
        #expect(try store.load() == Journal())
    }

    @Test func saveThenLoadRoundTripsAndCreatesTheFolder() throws {
        let root = try tempFolder().appendingPathComponent("not-yet", isDirectory: true)
        let store = JournalStore(home: PotterwatchHome(root: root))
        var removed = entry("bbbbbbbbbbbb", title: "Chip Wars Weekly")
        removed.suggestion = Suggestion(
            route: .weekly, reason: "Like Model Talk.", likeId: "aaaaaaaaaaaa",
            suggestedAt: date("2026-12-03T12:00:00Z"))
        removed.removals = [Removal(removedAt: date("2026-12-05T08:00:00Z"))]
        let journal = Journal(shows: [entry("aaaaaaaaaaaa"), removed])
        try store.save(journal)
        #expect(try store.load() == journal)
        let text = try String(contentsOf: store.home.journal, encoding: .utf8)
        #expect(text.contains("\"v\" : 1"))
        #expect(text.contains("\"route\" : \"weekly\""))
        #expect(!text.contains("isOnList"))
    }

    @Test func removedAtIsTheOpenRemovalOnly() {
        var show = entry("aaaaaaaaaaaa")
        #expect(show.isOnList && !show.wasEverRemoved && show.removedAt == nil)
        show.removals = [Removal(removedAt: date("2026-12-05T08:00:00Z"))]
        #expect(show.removedAt == date("2026-12-05T08:00:00Z"))
        #expect(!show.isOnList && show.wasEverRemoved)
        show.removals[0].returnedAt = date("2026-12-06T08:00:00Z")
        #expect(show.isOnList && show.wasEverRemoved && show.removedAt == nil)
    }

    @Test func findsAnEntryByIdOrByTheSameFeed() {
        let journal = Journal(shows: [entry("aaaaaaaaaaaa")])
        #expect(journal.entry(id: "aaaaaaaaaaaa")?.title == "Model Talk")
        #expect(journal.entry(id: "ffffffffffff", feedUrl: "HTTPS://EXAMPLE.com/aaaaaaaaaaaa.xml/")?.id
            == "aaaaaaaaaaaa")
        #expect(journal.entry(id: "ffffffffffff", feedUrl: "https://example.com/other.xml") == nil)
    }

    @Test func aDamagedJournalIsReportedAndLeftAsItIs() throws {
        let store = JournalStore(home: PotterwatchHome(root: try tempFolder()))
        let bytes = Data("{ nope".utf8)
        try bytes.write(to: store.home.journal)
        #expect(throws: JournalDamaged.self) { _ = try store.load() }
        #expect(try Data(contentsOf: store.home.journal) == bytes)
    }

    @Test func anUnknownVersionIsReported() throws {
        let store = JournalStore(home: PotterwatchHome(root: try tempFolder()))
        try Data(#"{"v": 2, "shows": []}"#.utf8).write(to: store.home.journal)
        #expect(throws: JournalDamaged(path: store.home.journal.path, reason: "unknown version 2")) {
            _ = try store.load()
        }
    }

    @Test func theDamagedMessageSaysWhatToDo() {
        let damaged = JournalDamaged(path: "/x/journal.json", reason: "unknown version 2")
        #expect(damaged.message == "the journal at /x/journal.json cannot be used (unknown "
            + "version 2). It was left as it is and is not being updated, so suggestions and "
            + "removals are not recorded. Move the file away to start a new journal.")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift build --build-tests 2>&1 | grep -c "cannot find type 'JournalEntry' in scope"`
Expected: a number above 0. The tests do not build yet: `cannot find type 'JournalEntry' in scope`.

- [ ] **Step 3: Write the implementation**

File: `Sources/PotterwatchCLI/Journal.swift` (new)

```swift
import Foundation
import PotterwatchCore

/// The tool's own folder on this Mac: the journal, the owner's taste notes and the weekly
/// summaries. Never in iCloud and never in the repository.
public struct PotterwatchHome: Equatable, Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var journal: URL { root.appendingPathComponent("journal.json") }
    public var taste: URL { root.appendingPathComponent("TASTE.md") }
    public var weekly: URL { root.appendingPathComponent("weekly", isDirectory: true) }

    public static let relativePath = "Library/Application Support/app.potterwatch.cli"

    /// `POTTERWATCH_HOME` wins. Otherwise `~/Library/Application Support/app.potterwatch.cli/`.
    public static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> PotterwatchHome {
        if let override = environment["POTTERWATCH_HOME"], !override.isEmpty {
            return PotterwatchHome(root: URL(fileURLWithPath: override, isDirectory: true))
        }
        return PotterwatchHome(root: home.appendingPathComponent(relativePath, isDirectory: true))
    }
}

/// How a suggested show reached the list.
public enum SuggestionRoute: String, Codable, Sendable, CaseIterable {
    /// The owner asked for shows like one of his.
    case onDemand
    /// The scheduled Sunday run added it by itself.
    case weekly

    /// "on demand" or "weekly", for text output and card notes.
    var words: String { self == .onDemand ? "on demand" : "weekly" }
}

public struct Suggestion: Codable, Equatable, Sendable {
    public var route: SuggestionRoute
    public var reason: String
    /// The show it resembles, by id, when that show was known to the journal.
    public var likeId: String?
    /// The card's `addedAt`. Only plays from this moment on count for the outcome.
    public var suggestedAt: Date

    public init(route: SuggestionRoute, reason: String, likeId: String? = nil, suggestedAt: Date) {
        self.route = route
        self.reason = reason
        self.likeId = likeId
        self.suggestedAt = suggestedAt
    }
}

/// One time the show's card was found gone from the list, and when it came back, if it did.
public struct Removal: Codable, Equatable, Sendable {
    public var removedAt: Date
    public var returnedAt: Date?

    public init(removedAt: Date, returnedAt: Date? = nil) {
        self.removedAt = removedAt
        self.returnedAt = returnedAt
    }
}

/// Every show the tool has seen on the list.
public struct JournalEntry: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var feedUrl: String
    public var addedBy: AddedBy
    public var firstSeenAt: Date
    public var suggestion: Suggestion?
    /// Oldest first. Never shortened: a returning show keeps its past removals.
    public var removals: [Removal]

    public init(
        id: String, title: String, feedUrl: String, addedBy: AddedBy, firstSeenAt: Date,
        suggestion: Suggestion? = nil, removals: [Removal] = []
    ) {
        self.id = id
        self.title = title
        self.feedUrl = feedUrl
        self.addedBy = addedBy
        self.firstSeenAt = firstSeenAt
        self.suggestion = suggestion
        self.removals = removals
    }

    /// When the card went missing, while it is still missing. `nil` while it is on the list.
    public var removedAt: Date? {
        guard let last = removals.last, last.returnedAt == nil else { return nil }
        return last.removedAt
    }

    public var isOnList: Bool { removedAt == nil }
    public var wasEverRemoved: Bool { !removals.isEmpty }
}

/// `journal.json` in the tool's home folder.
public struct Journal: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var v: Int
    public var shows: [JournalEntry]

    public init(v: Int = Journal.currentVersion, shows: [JournalEntry] = []) {
        self.v = v
        self.shows = shows
    }

    public func entry(id: String) -> JournalEntry? {
        shows.first { $0.id == id }
    }

    /// The entry with this id, or with the same feed address once normalised.
    public func entry(id: String, feedUrl: String) -> JournalEntry? {
        let normalized = ShowID.normalize(feedUrl)
        return shows.first {
            $0.id == id || (normalized != nil && ShowID.normalize($0.feedUrl) == normalized)
        }
    }
}

/// The journal file exists but cannot be used. It is left exactly as it is.
public struct JournalDamaged: Error, Equatable, Sendable {
    public let path: String
    public let reason: String

    public var message: String {
        "the journal at \(path) cannot be used (\(reason)). It was left as it is and is not "
            + "being updated, so suggestions and removals are not recorded. Move the file away "
            + "to start a new journal."
    }
}

public struct JournalStore: Sendable {
    public let home: PotterwatchHome

    public init(home: PotterwatchHome) {
        self.home = home
    }

    /// An empty journal when the file does not exist yet. Throws `JournalDamaged` for a file
    /// that cannot be read or decoded, or that has a version this tool does not know.
    public func load() throws -> Journal {
        let url = home.journal
        guard FileManager.default.fileExists(atPath: url.path) else { return Journal() }
        let decoder = PotterwatchJSON.decoder()
        do {
            let data = try Data(contentsOf: url)
            let probe = try decoder.decode(JournalVersionProbe.self, from: data)
            guard probe.v == Journal.currentVersion else {
                throw JournalDamaged(path: url.path, reason: "unknown version \(probe.v)")
            }
            return try decoder.decode(Journal.self, from: data)
        } catch let damaged as JournalDamaged {
            throw damaged
        } catch {
            throw JournalDamaged(path: url.path, reason: error.localizedDescription)
        }
    }

    /// Writes through a temporary file and a rename, so a reader never sees half a journal.
    public func save(_ journal: Journal) throws {
        try FileManager.default.createDirectory(at: home.root, withIntermediateDirectories: true)
        let data = try PotterwatchJSON.encoder().encode(journal)
        try data.write(to: home.journal, options: .atomic)
    }
}

private struct JournalVersionProbe: Decodable {
    let v: Int
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter JournalTests 2>&1 | grep "Test run with"`
Expected: `Test run with 8 tests in 1 suite passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCLI/Journal.swift Tests/PotterwatchCLITests/JournalTests.swift
git commit -m "feat(tool): the tool's home folder and the journal file"
```

---

### Task 2: The reconcile rule, the outcome rule and the numbers

**Files:**
- Modify: `Sources/PotterwatchCLI/Journal.swift` (append at the end)
- Test: `Tests/PotterwatchCLITests/JournalRulesTests.swift`

**Interfaces:**
- Consumes: Task 1; `ShowCard`, `ShowState`, `EpisodeState` from `PotterwatchCore`.
- Produces:
  - `extension Journal { public mutating func reconcile(cards: [ShowCard], presentIds: Set<String>, listingIsComplete: Bool, now: Date) -> Bool; public mutating func recordSuggestion(_ suggestion: Suggestion, for card: ShowCard, now: Date) }`
  - `public enum SuggestionRules { static let maxUntried = 5; static let finishedForListened = 2; static let staleAfterDays = 365; static func weeklyMayAdd(untried: Int) -> Int }`
  - `public enum SuggestionOutcome: String, Codable, Sendable, CaseIterable { case keptListened, keptStarted, untried, removedAfterTrying, removedUntried; static func of(onList: Bool, started: Int, finished: Int) -> SuggestionOutcome }`
  - `public struct PlayCounts: Codable, Equatable, Sendable { started: Int; finished: Int; lastPlayedAt: Date?; static func count(_ state: ShowState?, since: Date? = nil) -> PlayCounts }`

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCLITests/JournalRulesTests.swift` (new)

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private func card(_ id: String, _ title: String, addedAt: String = "2026-12-03T12:00:00Z") -> ShowCard {
    ShowCard(id: id, feedUrl: "https://example.com/\(id).xml", title: title,
             addedAt: date(addedAt), addedBy: .agent)
}

private let model = card("aaaaaaaaaaaa", "Model Talk", addedAt: "2026-12-01T12:00:00Z")
private let chips = card("bbbbbbbbbbbb", "Chip Wars Weekly")
private let monday = date("2026-12-07T12:00:00Z")
private let tuesday = date("2026-12-08T12:00:00Z")

/// Runs `reconcile` with every card present unless `present` says otherwise, and returns
/// whether it changed anything. (`#expect` cannot call a mutating method itself.)
private func reconcile(
    _ journal: inout Journal, _ cards: [ShowCard], present: Set<String>? = nil,
    complete: Bool = true, at now: Date
) -> Bool {
    journal.reconcile(
        cards: cards, presentIds: present ?? Set(cards.map(\.id)), listingIsComplete: complete,
        now: now)
}

@Suite struct ReconcileTests {
    @Test func recordsEveryNewCardOldestFirst() {
        var journal = Journal()
        let changed = reconcile(&journal, [chips, model], at: monday)
        #expect(changed)
        #expect(journal.shows.map(\.id) == ["aaaaaaaaaaaa", "bbbbbbbbbbbb"])
        #expect(journal.shows[0] == JournalEntry(
            id: "aaaaaaaaaaaa", title: "Model Talk", feedUrl: "https://example.com/aaaaaaaaaaaa.xml",
            addedBy: .agent, firstSeenAt: monday))
    }

    @Test func nothingChangesTheSecondTime() {
        var journal = Journal()
        _ = reconcile(&journal, [model], at: monday)
        let before = journal
        let changed = reconcile(&journal, [model], at: tuesday)
        #expect(!changed)
        #expect(journal == before)
    }

    @Test func aMissingCardIsMarkedRemovedToday() {
        var journal = Journal()
        _ = reconcile(&journal, [model, chips], at: monday)
        let changed = reconcile(&journal, [model], at: tuesday)
        #expect(changed)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.removals == [Removal(removedAt: tuesday)])
        #expect(journal.entry(id: "aaaaaaaaaaaa")?.removals == [])
        // Still gone the next day: still one removal, with its first date.
        let again = reconcile(&journal, [model], at: date("2026-12-09T12:00:00Z"))
        #expect(!again)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.removals == [Removal(removedAt: tuesday)])
    }

    @Test func nothingIsMarkedRemovedWhileTheListingIsIncomplete() {
        var journal = Journal()
        _ = reconcile(&journal, [model, chips], at: monday)
        let changed = reconcile(&journal, [model], complete: false, at: tuesday)
        #expect(!changed)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.isOnList == true)
    }

    @Test func aDamagedOrPlaceholderCardCountsAsPresent() {
        var journal = Journal()
        _ = reconcile(&journal, [model, chips], at: monday)
        let changed = reconcile(
            &journal, [model], present: ["aaaaaaaaaaaa", "bbbbbbbbbbbb"], at: tuesday)
        #expect(!changed)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.isOnList == true)
    }

    @Test func anEmptyFolderMarksNothing() {
        var journal = Journal()
        _ = reconcile(&journal, [model], at: monday)
        let changed = reconcile(&journal, [], at: tuesday)
        #expect(!changed)
        #expect(journal.entry(id: "aaaaaaaaaaaa")?.isOnList == true)
    }

    @Test func aReturningCardClosesTheRemovalAndKeepsIt() throws {
        var journal = Journal()
        _ = reconcile(&journal, [model, chips], at: monday)
        _ = reconcile(&journal, [model], at: tuesday)
        let thursday = date("2026-12-10T12:00:00Z")
        let changed = reconcile(&journal, [model, chips], at: thursday)
        #expect(changed)
        let show = try #require(journal.entry(id: "bbbbbbbbbbbb"))
        #expect(show.isOnList && show.wasEverRemoved)
        #expect(show.removals == [Removal(removedAt: tuesday, returnedAt: thursday)])
    }

    @Test func aNewTitleOrFeedIsKept() {
        var journal = Journal()
        _ = reconcile(&journal, [model], at: monday)
        var moved = model
        moved.feedUrl = "https://new.example.com/feed.xml"
        moved.title = "Model Talk Weekly"
        let changed = reconcile(&journal, [moved], at: tuesday)
        #expect(changed)
        #expect(journal.shows[0].feedUrl == "https://new.example.com/feed.xml")
        #expect(journal.shows[0].title == "Model Talk Weekly")
        #expect(journal.shows[0].firstSeenAt == monday)
    }

    @Test func recordSuggestionAddsOrUpdatesTheEntry() {
        var journal = Journal()
        let first = Suggestion(route: .weekly, reason: "Calm.", suggestedAt: monday)
        journal.recordSuggestion(first, for: chips, now: monday)
        #expect(journal.entry(id: "bbbbbbbbbbbb")?.suggestion == first)
        journal.shows[0].removals = [Removal(removedAt: tuesday)]
        let again = Suggestion(route: .onDemand, reason: "Asked again.", suggestedAt: monday)
        let thursday = date("2026-12-10T12:00:00Z")
        journal.recordSuggestion(again, for: chips, now: thursday)
        #expect(journal.shows.count == 1)
        #expect(journal.shows[0].suggestion == again)
        #expect(journal.shows[0].removals == [Removal(removedAt: tuesday, returnedAt: thursday)])
    }
}

@Suite struct SuggestionRuleTests {
    @Test func theNumbers() {
        #expect(SuggestionRules.maxUntried == 5)
        #expect(SuggestionRules.finishedForListened == 2)
        #expect(SuggestionRules.staleAfterDays == 365)
        #expect(SuggestionRules.weeklyMayAdd(untried: 0) == 5)
        #expect(SuggestionRules.weeklyMayAdd(untried: 3) == 2)
        #expect(SuggestionRules.weeklyMayAdd(untried: 7) == 0)
    }

    @Test func outcomes() {
        #expect(SuggestionOutcome.of(onList: true, started: 2, finished: 2) == .keptListened)
        #expect(SuggestionOutcome.of(onList: true, started: 3, finished: 1) == .keptStarted)
        #expect(SuggestionOutcome.of(onList: true, started: 0, finished: 0) == .untried)
        #expect(SuggestionOutcome.of(onList: false, started: 1, finished: 0) == .removedAfterTrying)
        #expect(SuggestionOutcome.of(onList: false, started: 4, finished: 3) == .removedAfterTrying)
        #expect(SuggestionOutcome.of(onList: false, started: 0, finished: 0) == .removedUntried)
    }

    @Test func playCountsCountStartedAndFinishedSinceTheSuggestion() {
        let state = ShowState(showId: "bbbbbbbbbbbb", sort: .newestFirst, episodes: [
            EpisodeState(guid: "a", title: "Old play", positionSec: 600,
                         lastPlayedAt: date("2026-11-01T10:00:00Z")),
            EpisodeState(guid: "b", title: "Finished", positionSec: 3000,
                         lastPlayedAt: date("2026-12-08T10:00:00Z"),
                         finishedAt: date("2026-12-08T11:00:00Z")),
            EpisodeState(guid: "c", title: "Started", positionSec: 120,
                         lastPlayedAt: date("2026-12-09T10:00:00Z")),
            EpisodeState(guid: "d", title: "Marked unplayed", positionSec: 0),
            EpisodeState(guid: "e", title: "No date", positionSec: 60),
        ])
        #expect(PlayCounts.count(state, since: monday) == PlayCounts(
            started: 3, finished: 1, lastPlayedAt: date("2026-12-09T10:00:00Z")))
        #expect(PlayCounts.count(state).started == 4)
        #expect(PlayCounts.count(nil) == PlayCounts())
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift build --build-tests 2>&1 | grep -c "value of type 'Journal' has no member 'reconcile'"`
Expected: a number above 0. The tests do not build yet: `value of type 'Journal' has no member 'reconcile'`.

- [ ] **Step 3: Write the implementation**

Append to `Sources/PotterwatchCLI/Journal.swift`:

```swift
extension Journal {
    /// Brings the journal up to date with the cards on the list now. Returns true when anything
    /// changed.
    ///
    /// - A card the journal has not seen is recorded, first seen `now`.
    /// - A recorded show whose card is back gets its open removal closed (`returnedAt = now`);
    ///   the removal itself stays.
    /// - A recorded show on the list whose id is not in `presentIds` is marked removed `now`,
    ///   but only when `listingIsComplete` (iCloud available, no card still a placeholder) and
    ///   the folder is not empty. An empty `shows/` folder while the journal has shows on the
    ///   list looks like an unfinished sync (design 5.3), so nothing is marked then.
    ///
    /// `presentIds` holds every id with a file in `shows/`: readable cards, damaged cards and
    /// placeholders. A damaged card is still on the list.
    public mutating func reconcile(
        cards: [ShowCard], presentIds: Set<String>, listingIsComplete: Bool, now: Date
    ) -> Bool {
        var changed = false
        let ordered = cards.sorted {
            $0.addedAt != $1.addedAt ? $0.addedAt < $1.addedAt : $0.id < $1.id
        }
        for card in ordered {
            if let index = shows.firstIndex(where: { $0.id == card.id }) {
                if shows[index].removedAt != nil {
                    shows[index].removals[shows[index].removals.count - 1].returnedAt = now
                    changed = true
                }
                if shows[index].title != card.title || shows[index].feedUrl != card.feedUrl {
                    shows[index].title = card.title
                    shows[index].feedUrl = card.feedUrl
                    changed = true
                }
            } else {
                shows.append(JournalEntry(
                    id: card.id, title: card.title, feedUrl: card.feedUrl,
                    addedBy: card.addedBy, firstSeenAt: now))
                changed = true
            }
        }
        guard listingIsComplete, !presentIds.isEmpty else { return changed }
        for index in shows.indices where shows[index].isOnList && !presentIds.contains(shows[index].id) {
            shows[index].removals.append(Removal(removedAt: now))
            changed = true
        }
        return changed
    }

    /// Records that `card`, just written, is a suggestion. A show the journal already has (one
    /// that was removed and is suggested again with `--again`) keeps its history; its open
    /// removal is closed.
    public mutating func recordSuggestion(_ suggestion: Suggestion, for card: ShowCard, now: Date) {
        if let index = shows.firstIndex(where: { $0.id == card.id }) {
            if shows[index].removedAt != nil {
                shows[index].removals[shows[index].removals.count - 1].returnedAt = now
            }
            shows[index].title = card.title
            shows[index].feedUrl = card.feedUrl
            shows[index].suggestion = suggestion
        } else {
            shows.append(JournalEntry(
                id: card.id, title: card.title, feedUrl: card.feedUrl,
                addedBy: card.addedBy, firstSeenAt: now, suggestion: suggestion))
        }
    }
}

/// The numbers behind the two recommendation routes (design 9.1). The owner can change them.
public enum SuggestionRules {
    /// The weekly run never leaves more than this many suggestions untried on the list, and
    /// adds at most this many in one run.
    public static let maxUntried = 5
    /// A kept suggestion with at least this many finished episodes was listened to.
    public static let finishedForListened = 2
    /// A weekly suggestion's newest episode must be younger than this many days.
    public static let staleAfterDays = 365

    /// How many shows the weekly run may add: `maxUntried` minus the untried ones, never below 0.
    public static func weeklyMayAdd(untried: Int) -> Int {
        max(0, maxUntried - untried)
    }
}

/// What became of a suggestion, from the journal and the listening state.
public enum SuggestionOutcome: String, Codable, Sendable, CaseIterable {
    /// On the list, at least `finishedForListened` episodes finished: the style was right.
    case keptListened
    /// On the list, something started: some signal, not yet clear.
    case keptStarted
    /// On the list, nothing started: no signal yet.
    case untried
    /// Removed after an episode was started: the style was wrong.
    case removedAfterTrying
    /// Removed with nothing started: the idea was wrong.
    case removedUntried

    public static func of(onList: Bool, started: Int, finished: Int) -> SuggestionOutcome {
        if onList {
            if finished >= SuggestionRules.finishedForListened { return .keptListened }
            return started > 0 ? .keptStarted : .untried
        }
        return started > 0 ? .removedAfterTrying : .removedUntried
    }
}

/// What the owner played of one show, counted from its state file.
public struct PlayCounts: Codable, Equatable, Sendable {
    /// Episodes with some progress or finished.
    public var started: Int
    public var finished: Int
    public var lastPlayedAt: Date?

    public init(started: Int = 0, finished: Int = 0, lastPlayedAt: Date? = nil) {
        self.started = started
        self.finished = finished
        self.lastPlayedAt = lastPlayedAt
    }

    /// Counts the episodes touched at or after `since`; an episode with no date counts too.
    /// "Mark as unplayed" leaves an episode with no progress and not finished: it does not count.
    public static func count(_ state: ShowState?, since: Date? = nil) -> PlayCounts {
        var counts = PlayCounts()
        for episode in state?.episodes ?? [] {
            guard episode.positionSec > 0 || episode.finishedAt != nil else { continue }
            let touched = [episode.lastPlayedAt, episode.finishedAt].compactMap { $0 }.max()
            if let since, let touched, touched < since { continue }
            counts.started += 1
            if episode.finishedAt != nil { counts.finished += 1 }
            if let touched, touched > (counts.lastPlayedAt ?? .distantPast) {
                counts.lastPlayedAt = touched
            }
        }
        return counts
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter "ReconcileTests|SuggestionRuleTests" 2>&1 | grep "Test run with"`
Expected: `Test run with 12 tests in 2 suites passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCLI/Journal.swift Tests/PotterwatchCLITests/JournalRulesTests.swift
git commit -m "feat(tool): reconcile the journal with the list; suggestion outcomes and limits"
```

---

### Task 3: Every command that loads the cards keeps the journal up to date

**Files:**
- Create: `Sources/PotterwatchCLI/JournalAccess.swift`
- Modify: `Sources/PotterwatchCLI/CLI.swift`, `Sources/potterwatch/main.swift`
- Modify: `Tests/PotterwatchCLITests/Support.swift`
- Test: `Tests/PotterwatchCLITests/JournalReconcileTests.swift`

**Interfaces:**
- Consumes: Tasks 1 and 2; `CardStore.loadCards()`, `.notDownloaded()`, `.isAvailable`; `CardProblem.file`; `CLI.lines`.
- Produces:
  - `CLIEnvironment`: `public var home: PotterwatchHome?`, `public var input: @Sendable () -> Data`; `init(folder:transport:now:cloud:timeZone:home:input:)` with `home: PotterwatchHome? = nil` and `input` defaulting to reading standard input. Every existing call still compiles. `input` is read only by `weekly-guard` (Task 6).
  - `CLI.wholeSecond(_ env: CLIEnvironment) -> Date`
  - `CLI.reconciledJournal(_ store: CardStore, _ env: CLIEnvironment) throws -> Journal`: throws `UserError` with no home, `JournalDamaged` for a damaged journal (`CLI.run` maps it to exit 1 with `error: ` before the message).
  - `CLI.reconcileAfterCommand(_ env: CLIEnvironment) -> String?`: after `add`, `remove`, `list`, `episodes`, `new`, `history`, `doctor`; returns a `warning: ` line only when the journal could not be updated.
  - Test helpers: `makeWorld(routes:createFolder:cloud:timeZone:journal: Bool = true, input: Data = Data())`, `World.journal: Journal { get throws }`.

- [ ] **Step 1: Write the failing test**

Edit `Tests/PotterwatchCLITests/Support.swift`. Replace:

```swift
struct World {
    let root: URL
    let env: CLIEnvironment
    var store: CardStore { CardStore(folder: env.folder) }
```

With:

```swift
struct World {
    let root: URL
    let env: CLIEnvironment
    var store: CardStore { CardStore(folder: env.folder) }
    /// The journal as it is on disk now. Empty when the world has no home.
    var journal: Journal {
        get throws {
            guard let home = env.home else { return Journal() }
            return try JournalStore(home: home).load()
        }
    }
```

Edit `Tests/PotterwatchCLITests/Support.swift`. Replace:

```swift
/// `cloud` stands in for iCloud; the default is a plain folder with nothing to fetch.
func makeWorld(
    routes: [String: HTTPResponse] = [:], createFolder: Bool = true,
    cloud: any CloudAccess = LocalFolderAccess(), timeZone: TimeZone = utcZone
) throws -> World {
```

With:

```swift
/// `cloud` stands in for iCloud; the default is a plain folder with nothing to fetch.
/// With `journal: true` (the default) the tool's home is a new temporary folder, never the
/// real Application Support folder; with `false` there is no home and no journal.
/// `input` is what `weekly-guard` reads as standard input.
func makeWorld(
    routes: [String: HTTPResponse] = [:], createFolder: Bool = true,
    cloud: any CloudAccess = LocalFolderAccess(), timeZone: TimeZone = utcZone,
    journal: Bool = true, input: Data = Data()
) throws -> World {
```

Edit `Tests/PotterwatchCLITests/Support.swift`. Replace:

```swift
        cloud: cloud,
        timeZone: timeZone
    )
    return World(root: root, env: env)
```

With:

```swift
        cloud: cloud,
        timeZone: timeZone,
        home: journal ? PotterwatchHome(root: try tempFolder()) : nil,
        input: { input }
    )
    return World(root: root, env: env)
```

File: `Tests/PotterwatchCLITests/JournalReconcileTests.swift` (new)

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let modelId = ShowID.make(feedUrl: feedUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!
private let noon = date("2026-12-03T12:00:00Z")

/// Model Talk and Chip Wars Weekly on the list.
private func worldWithTwoShows(
    cloud: any CloudAccess = LocalFolderAccess(), journal: Bool = true
) async throws -> World {
    let world = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly"),
    ], cloud: cloud, journal: journal)
    _ = await world.run("add", feedUrl)
    _ = await world.run("add", chipsUrl)
    return world
}

/// The same folder and home, with the clock at `now`.
private func later(_ world: World, _ now: String) -> World {
    var env = world.env
    let moment = date(now)
    env.now = { moment }
    return World(root: world.root, env: env)
}

@Suite struct JournalReconcileTests {
    @Test func everyShowOnTheListIsRecorded() async throws {
        let world = try await worldWithTwoShows()
        let journal = try world.journal
        #expect(journal.shows.map(\.id) == [modelId, chipsId])
        #expect(journal.shows[0] == JournalEntry(
            id: modelId, title: "Model Talk", feedUrl: feedUrl, addedBy: .agent, firstSeenAt: noon))
        #expect(journal.shows.allSatisfy { $0.suggestion == nil && $0.removals.isEmpty })
    }

    @Test func aCardThePhoneAddedIsRecordedAsThePhones() async throws {
        let world = try makeWorld()
        try world.store.write(ShowCard(
            id: "cccccccccccc", feedUrl: "https://example.com/c.xml", title: "Phone Show",
            addedAt: date("2026-12-02T08:00:00Z"), addedBy: .phone))
        _ = await world.run("list")
        #expect(try world.journal.entry(id: "cccccccccccc")?.addedBy == .phone)
    }

    @Test func removeMarksTheShowRemovedNow() async throws {
        let world = try await worldWithTwoShows()
        _ = await later(world, "2026-12-05T09:30:00Z").run("remove", "chip")
        let show = try #require(try world.journal.entry(id: chipsId))
        #expect(show.removedAt == date("2026-12-05T09:30:00Z"))
        #expect(try world.journal.entry(id: modelId)?.isOnList == true)
    }

    @Test func aCardRemovedOnThePhoneIsMarkedAtTheNextRead() async throws {
        let world = try await worldWithTwoShows()
        try FileManager.default.removeItem(
            at: world.env.folder.shows.appendingPathComponent("\(chipsId).json"))
        _ = await later(world, "2026-12-06T07:00:00Z").run("history")
        #expect(try world.journal.entry(id: chipsId)?.removedAt == date("2026-12-06T07:00:00Z"))
    }

    @Test func nothingIsMarkedWhileACardIsStillInICloud() async throws {
        let cloud = FakeCloud(placeholders: ["shows/\(modelId).json"])
        let world = try await worldWithTwoShows(cloud: cloud)
        try FileManager.default.removeItem(
            at: world.env.folder.shows.appendingPathComponent("\(chipsId).json"))
        _ = await world.run("list")
        #expect(try world.journal.entry(id: chipsId)?.isOnList == true)
        // A placeholder is never read, so Model Talk is not in the journal yet.
        #expect(try world.journal.entry(id: modelId) == nil)
    }

    @Test func aReturningCardClearsTheMarkAndKeepsTheHistory() async throws {
        let world = try await worldWithTwoShows()
        _ = await later(world, "2026-12-05T09:30:00Z").run("remove", "chip")
        _ = await later(world, "2026-12-07T10:00:00Z").run("add", chipsUrl)
        let show = try #require(try world.journal.entry(id: chipsId))
        #expect(show.isOnList)
        #expect(show.removals == [Removal(
            removedAt: date("2026-12-05T09:30:00Z"), returnedAt: date("2026-12-07T10:00:00Z"))])
    }

    @Test func aDamagedJournalIsNeverOverwritten() async throws {
        let world = try await worldWithTwoShows()
        let file = try #require(world.env.home).journal
        let bytes = Data("{ nope".utf8)
        try bytes.write(to: file)
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("Chip Wars Weekly"))
        #expect(result.stderr.hasPrefix("warning: the journal at \(file.path) cannot be used ("))
        #expect(result.stderr.hasSuffix("Move the file away to start a new journal."))
        _ = await world.run("remove", "chip")
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func theOutputIsTheSameWithAndWithoutAJournal() async throws {
        let with = try await worldWithTwoShows()
        let without = try await worldWithTwoShows(journal: false)
        for world in [with, without] {
            try world.store.write(ShowState(showId: modelId, sort: .newestFirst, episodes: [
                EpisodeState(guid: "ep-213", title: "Small models keep winning",
                             durationSec: 3260, positionSec: 1872,
                             lastPlayedAt: date("2026-12-03T09:00:00Z")),
            ]))
        }
        for command in [["list"], ["list", "--json"], ["history"], ["history", "--json"],
                        ["new", "--json"], ["episodes", "model"], ["remove", "chip", "--json"]] {
            let one = await CLI.run(command, env: with.env)
            let other = await CLI.run(command, env: without.env)
            #expect(one == other, "\(command)")
        }
        let doctorWith = await with.run("doctor")
        let doctorWithout = await without.run("doctor")
        #expect(doctorWith.stdout.replacingOccurrences(of: with.root.path, with: "<folder>")
            == doctorWithout.stdout.replacingOccurrences(of: without.root.path, with: "<folder>"))
    }

    @Test func aMissingFolderWritesNoJournal() async throws {
        let world = try makeWorld(createFolder: false)
        #expect(await world.run("list").exitCode == 2)
        #expect(await world.run("doctor").exitCode == 2)
        let home = try #require(world.env.home)
        #expect(!FileManager.default.fileExists(atPath: home.journal.path))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift build --build-tests 2>&1 | grep -c "value of type 'CLIEnvironment' has no member 'home'"`
Expected: a number above 0. The tests do not build yet: `value of type 'CLIEnvironment' has no member 'home'`.

- [ ] **Step 3: Write the implementation**

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
    /// The zone days are printed in. The Mac's own zone unless the caller says; tests pin UTC.
    public var timeZone: TimeZone

    public init(
        folder: PotterwatchFolder,
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date = { Date() },
        cloud: any CloudAccess = LocalFolderAccess(),
        timeZone: TimeZone = .current
    ) {
        self.folder = folder
        self.transport = transport
        self.now = now
        self.cloud = cloud
        self.timeZone = timeZone
    }
```

With:

```swift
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
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            switch command {
            case "help": return CLIResult(exitCode: 0, stdout: usage)
            case "search": return try await search(arguments, env)
            case "add": return try await add(arguments, env)
            case "remove": return try remove(arguments, env)
            case "list": return try await list(arguments, env)
            case "episodes": return try await episodes(arguments, env)
            case "new": return try await new(arguments, env)
            case "history": return try await history(arguments, env)
            case "doctor": return try await doctor(arguments, env)
            default:
                return CLIResult(exitCode: 1, stderr: "Unknown command '\(command)'.\n\n\(usage)")
            }
        } catch let error as ArgumentError {
            return CLIResult(exitCode: 1, stderr: error.message)
        } catch let error as UserError {
            return CLIResult(exitCode: 1, stderr: error.message)
        } catch is FolderUnavailable {
```

With:

```swift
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
```

File: `Sources/PotterwatchCLI/JournalAccess.swift` (new)

```swift
import Foundation
import PotterwatchCore

extension CLI {
    /// `env.now()` without the fraction, as `add` stores `addedAt`.
    static func wholeSecond(_ env: CLIEnvironment) -> Date {
        Date(timeIntervalSince1970: env.now().timeIntervalSince1970.rounded(.down))
    }

    /// Loads the journal, brings it up to date with the cards in the folder, saves it if that
    /// changed anything, and returns it. No home is a `UserError`; a damaged journal throws
    /// `JournalDamaged`, which `CLI.run` turns into exit code 1. Neither writes anything.
    static func reconciledJournal(_ store: CardStore, _ env: CLIEnvironment) throws -> Journal {
        guard let home = env.home else {
            throw UserError("This command needs the journal, and no journal folder is set.")
        }
        let journalStore = JournalStore(home: home)
        var journal = try journalStore.load()
        let loaded = try store.loadCards()
        let waiting = store.notDownloaded().cards
        let present = Set(loaded.cards.map(\.id))
            .union(loaded.problems.map { String($0.file.dropLast(".json".count)) })
            .union(waiting)
        if journal.reconcile(
            cards: loaded.cards, presentIds: present, listingIsComplete: waiting.isEmpty,
            now: wholeSecond(env)
        ) {
            try journalStore.save(journal)
        }
        return journal
    }

    /// Runs after `add`, `remove`, `list`, `episodes`, `new`, `history` and `doctor`. Returns a
    /// `warning:` line when the journal could not be updated, otherwise nil. Does nothing when
    /// there is no home or no folder, so those commands behave exactly as before.
    static func reconcileAfterCommand(_ env: CLIEnvironment) -> String? {
        guard env.home != nil else { return nil }
        let store = CardStore(folder: env.folder, status: env.cloud.status)
        guard store.isAvailable else { return nil }
        do {
            _ = try reconciledJournal(store, env)
            return nil
        } catch let damaged as JournalDamaged {
            return "warning: " + damaged.message
        } catch {
            return "warning: the journal could not be updated (\(error.localizedDescription))."
        }
    }
}
```

Edit `Sources/potterwatch/main.swift`. Replace:

```swift
    cloud: CLIEnvironment.cloudAccess(environment: ProcessInfo.processInfo.environment))
```

With:

```swift
    cloud: CLIEnvironment.cloudAccess(environment: ProcessInfo.processInfo.environment),
    home: .resolve())
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter JournalReconcileTests 2>&1 | grep "Test run with"`
Expected: `Test run with 9 tests in 1 suite passed`.

Run: `swift test --filter PotterwatchCLITests 2>&1 | grep "Test run with"`
Expected: `Test run with 126 tests in 17 suites passed`. Every existing tool test now runs with a journal in a temporary home and still passes unchanged.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCLI/CLI.swift Sources/PotterwatchCLI/JournalAccess.swift Sources/potterwatch/main.swift Tests/PotterwatchCLITests/Support.swift Tests/PotterwatchCLITests/JournalReconcileTests.swift
git commit -m "feat(tool): every command that loads the cards keeps the journal up to date"
```

---

### Task 4: `add --suggest` and `mark-suggestion`

**Files:**
- Create: `Sources/PotterwatchCLI/SuggestionCommands.swift`
- Modify: `Sources/PotterwatchCLI/Arguments.swift`, `Sources/PotterwatchCLI/CLI.swift`, `Sources/PotterwatchCLI/ListCommands.swift`
- Test: `Tests/PotterwatchCLITests/SuggestAddTests.swift`

**Interfaces:**
- Consumes: Tasks 1 to 3; `FeedShow.episodes[].publishedAt`; `CLI.resolveShow`; `Format.day(_:in:)`.
- Produces:
  - `Arguments.again: Bool` (`--again`); value options `--suggest`, `--reason`, `--like`.
  - `CLI.SuggestionRequest { route: SuggestionRoute; reason: String; like: String?; again: Bool }`, `CLI.suggestionRequest(_:) throws -> SuggestionRequest?`
  - `CLI.refuseRepeat(_ journal: Journal, id: String, feedUrl: String, _ env: CLIEnvironment) throws`, `CLI.refuseStale(_ show: FeedShow, title: String, _ env: CLIEnvironment) throws`, `CLI.saveJournal(_:_:) throws`
  - `CLI.AddOutput.suggestion: Suggestion?` (left out of a plain `add`).
  - `CLI.MarkOutput { status: String; id: String; title: String; suggestion: Suggestion }`, `CLI.markSuggestion(_:_:) throws -> CLIResult`
  - Behaviour: `add <target> --suggest <onDemand|weekly> --reason <text> [--like <show>] [--again]` writes the same card as today with `note` `Suggestion (<on demand|weekly>): <reason>`, and records the suggestion (`suggestedAt` = the card's `addedAt`). It refuses (exit 1) a show the journal says was ever removed, or was suggested before, unless `--again`; a weekly suggestion also needs an episode from the last 365 days. Text output gains ` Recorded as a suggestion (<route>).` Plain `add` is unchanged.

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCLITests/SuggestAddTests.swift` (new)

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let oldUrl = "https://example.com/old.xml"
private let modelId = ShowID.make(feedUrl: feedUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!
private let oldItems = [FeedItem(guid: "o-1", title: "The last one",
                                 pubDate: "Mon, 02 Dec 2024 10:00:00 +0000", duration: "3000")]

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

/// Model Talk on the list; Chip Wars Weekly and an old show can be added.
private func worldWithModelTalk(journal: Bool = true) async throws -> World {
    let world = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly"),
        oldUrl: feedResponse(title: "Old Times", items: oldItems),
    ], journal: journal)
    _ = await world.run("add", feedUrl)
    return world
}

private func later(_ world: World, _ now: String) -> World {
    var env = world.env
    let moment = date(now)
    env.now = { moment }
    return World(root: world.root, env: env)
}

@Suite struct SuggestAddTests {
    @Test func addsTheCardAndRecordsTheSuggestion() async throws {
        let world = try await worldWithModelTalk()
        let result = await world.run(
            "add", chipsUrl, "--suggest", "weekly", "--reason", "Calm and detailed, like Model Talk.",
            "--like", "model", "--json")
        #expect(result.exitCode == 0)
        let output = try decode(CLI.AddOutput.self, result)
        #expect(output.status == "added")
        #expect(output.card.note == "Suggestion (weekly): Calm and detailed, like Model Talk.")
        #expect(output.card.addedBy == .agent)
        let expected = Suggestion(
            route: .weekly, reason: "Calm and detailed, like Model Talk.", likeId: modelId,
            suggestedAt: date("2026-12-03T12:00:00Z"))
        #expect(output.suggestion == expected)
        #expect(try world.journal.entry(id: chipsId)?.suggestion == expected)
        #expect(try world.store.loadCards().cards.count == 2)
    }

    @Test func textSaysTheSuggestionWasRecorded() async throws {
        let world = try await worldWithModelTalk()
        let result = await world.run("add", chipsUrl, "--suggest", "onDemand", "--reason", "Asked.")
        #expect(result.stdout == "Added: Chip Wars Weekly (\(chipsId)), 3 episodes in the feed. "
            + "Recorded as a suggestion (on demand).")
    }

    @Test func plainAddIsUnchangedAndRecordsNoSuggestion() async throws {
        let world = try await worldWithModelTalk()
        let result = await world.run("add", chipsUrl, "--json")
        #expect(!result.stdout.contains("suggestion"))
        #expect(try world.journal.entry(id: chipsId)?.suggestion == nil)
        #expect(try world.journal.entry(id: chipsId)?.addedBy == .agent)
    }

    @Test func aShowThatWasRemovedIsRefused() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl)
        _ = await later(world, "2026-12-05T09:00:00Z").run("remove", "chip")
        let result = await later(world, "2026-12-07T09:00:00Z").run(
            "add", chipsUrl, "--suggest", "weekly", "--reason", "Calm.")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "Chip Wars Weekly was removed from the list on 2026-12-05. "
            + "A removed show is not suggested again; add --again only if the owner asked for it.")
        #expect(try world.store.loadCards().cards.map(\.id) == [modelId])
    }

    @Test func aShowSuggestedBeforeIsRefused() async throws {
        let world = try makeWorld(routes: [chipsUrl: feedResponse(title: "Chip Wars Weekly")])
        let home = try #require(world.env.home)
        try JournalStore(home: home).save(Journal(shows: [JournalEntry(
            id: chipsId, title: "Chip Wars Weekly", feedUrl: chipsUrl, addedBy: .agent,
            firstSeenAt: date("2026-12-01T12:00:00Z"),
            suggestion: Suggestion(route: .weekly, reason: "Calm.",
                                   suggestedAt: date("2026-12-01T12:00:00Z")))]))
        let result = await world.run("add", chipsUrl, "--suggest", "onDemand", "--reason", "Asked.")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "Chip Wars Weekly was already suggested on 2026-12-01 (weekly). "
            + "A show is suggested once; add --again only if the owner asked for it.")
        #expect(try world.store.loadCards().cards.isEmpty)
    }

    @Test func againAddsItAndKeepsTheHistory() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl)
        _ = await later(world, "2026-12-05T09:00:00Z").run("remove", "chip")
        let result = await later(world, "2026-12-07T09:00:00Z").run(
            "add", chipsUrl, "--suggest", "onDemand", "--reason", "He asked for it back.", "--again")
        #expect(result.exitCode == 0)
        let show = try #require(try world.journal.entry(id: chipsId))
        #expect(show.isOnList)
        #expect(show.removals == [Removal(
            removedAt: date("2026-12-05T09:00:00Z"), returnedAt: date("2026-12-07T09:00:00Z"))])
        #expect(show.suggestion?.suggestedAt == date("2026-12-07T09:00:00Z"))
    }

    @Test func aPlainAddOfARemovedShowStillWorks() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl)
        _ = await world.run("remove", "chip")
        #expect(await world.run("add", chipsUrl).exitCode == 0)
    }

    @Test func aWeeklySuggestionMustHaveAnEpisodeFromTheLastYear() async throws {
        let world = try await worldWithModelTalk()
        let weekly = await world.run("add", oldUrl, "--suggest", "weekly", "--reason", "Calm.")
        #expect(weekly.exitCode == 1)
        #expect(weekly.stderr == "Old Times's newest episode is from 2024-12-02, more than 365 "
            + "days ago. The weekly run does not suggest it.")
        let onDemand = await world.run("add", oldUrl, "--suggest", "onDemand", "--reason", "Asked.")
        #expect(onDemand.exitCode == 0)
    }

    @Test func theOptionsMustFitTogether() async throws {
        let world = try await worldWithModelTalk()
        let cases: [([String], String)] = [
            (["add", chipsUrl, "--suggest", "monthly", "--reason", "x"],
             "--suggest is onDemand or weekly, not 'monthly'."),
            (["add", chipsUrl, "--suggest", "weekly"],
             "--suggest needs --reason \"<why it fits, and which of his shows it is like>\"."),
            (["add", chipsUrl, "--reason", "x"],
             "--reason, --like and --again work only together with --suggest."),
            (["add", chipsUrl, "--suggest", "weekly", "--reason", "x", "--note", "y"],
             "Use --reason with --suggest; the reason becomes the card's note."),
            (["add", chipsUrl, "--suggest", "weekly", "--reason", "x", "--like", "jazz"],
             "No show on the list matches 'jazz'. Run 'potterwatch list' to see the ids."),
            (["list", "--suggest", "weekly"],
             "--suggest, --reason, --like and --again work only with add and mark-suggestion."),
            (["history", "--again"],
             "--suggest, --reason, --like and --again work only with add and mark-suggestion."),
        ]
        for (arguments, message) in cases {
            let result = await CLI.run(arguments, env: world.env)
            #expect(result.exitCode == 1, "\(arguments)")
            #expect(result.stderr == message, "\(arguments)")
        }
        #expect(try world.store.loadCards().cards.map(\.id) == [modelId])
    }

    @Test func aDamagedJournalStopsASuggestionAndStaysAsItIs() async throws {
        let world = try await worldWithModelTalk()
        let file = try #require(world.env.home).journal
        let bytes = Data("{ nope".utf8)
        try bytes.write(to: file)
        let result = await world.run("add", chipsUrl, "--suggest", "weekly", "--reason", "Calm.")
        #expect(result.exitCode == 1)
        #expect(result.stderr.hasPrefix("error: the journal at \(file.path) cannot be used ("))
        #expect(try world.store.loadCards().cards.map(\.id) == [modelId])
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func aSuggestionNeedsAJournalFolder() async throws {
        let world = try await worldWithModelTalk(journal: false)
        let result = await world.run("add", chipsUrl, "--suggest", "weekly", "--reason", "Calm.")
        #expect(result.exitCode == 1)
        #expect(result.stderr == "This command needs the journal, and no journal folder is set.")
    }
}

@Suite struct MarkSuggestionTests {
    @Test func marksAShowOnTheListAndLeavesTheCard() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl, "--note", "Agent recommendation (2026-12-03).")
        let cardFile = world.env.folder.shows.appendingPathComponent("\(chipsId).json")
        let bytes = try Data(contentsOf: cardFile)
        let result = await later(world, "2026-12-04T08:00:00Z").run(
            "mark-suggestion", chipsId, "--suggest", "weekly",
            "--reason", "Agent recommendation (2026-12-03).", "--like", modelId)
        #expect(result.exitCode == 0)
        #expect(result.stdout == "Marked: Chip Wars Weekly (\(chipsId)) as a suggestion (weekly).")
        #expect(try world.journal.entry(id: chipsId)?.suggestion == Suggestion(
            route: .weekly, reason: "Agent recommendation (2026-12-03).", likeId: modelId,
            suggestedAt: date("2026-12-03T12:00:00Z")))
        #expect(try Data(contentsOf: cardFile) == bytes)
    }

    @Test func aSecondMarkNeedsAgain() async throws {
        let world = try await worldWithModelTalk()
        _ = await world.run("add", chipsUrl)
        _ = await world.run("mark-suggestion", "chip", "--suggest", "weekly", "--reason", "One.")
        let second = await world.run(
            "mark-suggestion", "chip", "--suggest", "onDemand", "--reason", "Two.")
        #expect(second.exitCode == 1)
        #expect(second.stderr == "Chip Wars Weekly is already recorded as a suggestion (weekly) "
            + "from 2026-12-03. Add --again to replace it.")
        let again = await world.run(
            "mark-suggestion", "chip", "--suggest", "onDemand", "--reason", "Two.", "--again",
            "--json")
        #expect(try decode(CLI.MarkOutput.self, again).suggestion.reason == "Two.")
        #expect(try world.journal.entry(id: chipsId)?.suggestion?.route == .onDemand)
    }

    @Test func needsAShowARouteAndAReason() async throws {
        let world = try await worldWithModelTalk()
        let none = await world.run("mark-suggestion", "--suggest", "weekly", "--reason", "x")
        #expect(none.stderr
            == "mark-suggestion needs one show: an id or a name that matches one show.")
        let bare = await world.run("mark-suggestion", "model")
        #expect(bare.exitCode == 1)
        #expect(bare.stderr
            == "mark-suggestion needs --suggest <onDemand|weekly> and --reason \"<text>\".")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift build --build-tests 2>&1 | grep -c "value of type 'CLI.AddOutput' has no member 'suggestion'"`
Expected: a number above 0. The tests do not build yet: `value of type 'CLI.AddOutput' has no member 'suggestion'`.

- [ ] **Step 3: Write the implementation**

Edit `Sources/PotterwatchCLI/Arguments.swift`. Replace:

```swift
    var repair = false

    /// Options that take a value. `--json`, `--fetch` and `--repair` are the flags without one.
    static let valueOptions: Set<String> = ["--limit", "--days", "--note", "--show"]
```

With:

```swift
    var repair = false
    var again = false

    /// Options that take a value. `--json`, `--fetch`, `--repair` and `--again` are the flags
    /// without one.
    static let valueOptions: Set<String> = [
        "--limit", "--days", "--note", "--show", "--suggest", "--reason", "--like",
    ]
```

Edit `Sources/PotterwatchCLI/Arguments.swift`. Replace:

```swift
            } else if token == "--repair" {
                arguments.repair = true
```

With:

```swift
            } else if token == "--repair" {
                arguments.repair = true
            } else if token == "--again" {
                arguments.again = true
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            if arguments.repair && command != "doctor" {
                throw ArgumentError(message: "--repair works only with doctor.")
            }
```

With:

```swift
            if arguments.repair && command != "doctor" {
                throw ArgumentError(message: "--repair works only with doctor.")
            }
            let suggestOptions = ["--suggest", "--reason", "--like"]
            if arguments.again || suggestOptions.contains(where: { arguments.options[$0] != nil }),
               command != "add" && command != "mark-suggestion" {
                throw ArgumentError(
                    message: "--suggest, --reason, --like and --again work only with add and mark-suggestion.")
            }
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            case "doctor": result = try await doctor(arguments, env)
```

With:

```swift
            case "doctor": result = try await doctor(arguments, env)
            case "mark-suggestion": result = try markSuggestion(arguments, env)
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
          potterwatch add <feed|apple-link|id> [--note <text>]   add a show to the list
```

With:

```swift
          potterwatch add <feed|apple-link|id> [--note <text>]   add a show to the list
          potterwatch add <feed|apple-link|id> --suggest <onDemand|weekly> --reason <text> [--like <show>] [--again]
                                                        add a show as a suggestion and record it in the journal;
                                                        --again allows a show that was removed or suggested before
          potterwatch mark-suggestion <show> --suggest <onDemand|weekly> --reason <text> [--like <show>] [--again]
                                                        record that a show already on the list was a suggestion
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
    struct AddOutput: Codable, Equatable {
        var status: String
        var card: ShowCard
    }
```

With:

```swift
    struct AddOutput: Codable, Equatable {
        var status: String
        var card: ShowCard
        /// With `--suggest`: the suggestion recorded in the journal. Left out otherwise.
        var suggestion: Suggestion?
    }
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
            throw UserError("add needs one feed address, Apple Podcasts link, or directory id.")
        }
        let store = try openStore(env)
```

With:

```swift
            throw UserError("add needs one feed address, Apple Podcasts link, or directory id.")
        }
        let request = try suggestionRequest(arguments)
        let store = try openStore(env)
        // A suggestion needs the journal before anything else: a damaged one stops here.
        let journal = try request.map { _ in try reconciledJournal(store, env) }
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
        let cards = try store.loadCards().cards
        if let existing = cards.first(where: {
            $0.id == directId || ShowID.normalize($0.feedUrl) == ShowID.normalize(feedUrl)
        }) {
            return try alreadyOnList(existing)
        }
```

With:

```swift
        let cards = try store.loadCards().cards
        let likeId = try request?.like.map { try resolveShow($0, in: cards).id }
        if let existing = cards.first(where: {
            $0.id == directId || ShowID.normalize($0.feedUrl) == ShowID.normalize(feedUrl)
        }) {
            return try alreadyOnList(existing)
        }
        if let request, let journal, !request.again {
            try refuseRepeat(journal, id: directId, feedUrl: feedUrl, env)
        }
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
        if let existing = cards.first(where: {
            $0.id == id || ShowID.normalize($0.feedUrl) == ShowID.normalize(finalUrl)
        }) {
            return try alreadyOnList(existing)
        }
```

With:

```swift
        if let existing = cards.first(where: {
            $0.id == id || ShowID.normalize($0.feedUrl) == ShowID.normalize(finalUrl)
        }) {
            return try alreadyOnList(existing)
        }
        if let request, let journal, !request.again {
            try refuseRepeat(journal, id: id, feedUrl: finalUrl, env)
        }
        if request?.route == .weekly {
            try refuseStale(show, title: show.title.isEmpty ? finalUrl : show.title, env)
        }
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
            note: arguments.options["--note"]
        )
        try store.write(card)
        return try emit(
            AddOutput(status: "added", card: card),
            text: "Added: \(card.title) (\(card.id)), \(show.episodes.count) episodes in the feed.",
            json: arguments.json)
```

With:

```swift
            note: request.map { "Suggestion (\($0.route.words)): \($0.reason)" }
                ?? arguments.options["--note"]
        )
        try store.write(card)
        var suggestion: Suggestion?
        var recorded = ""
        if let request, var updated = journal {
            let made = Suggestion(
                route: request.route, reason: request.reason, likeId: likeId,
                suggestedAt: card.addedAt)
            updated.recordSuggestion(made, for: card, now: wholeSecond)
            try saveJournal(updated, env)
            suggestion = made
            recorded = " Recorded as a suggestion (\(request.route.words))."
        }
        return try emit(
            AddOutput(status: "added", card: card, suggestion: suggestion),
            text: "Added: \(card.title) (\(card.id)), \(show.episodes.count) episodes in the feed."
                + recorded,
            json: arguments.json)
```

File: `Sources/PotterwatchCLI/SuggestionCommands.swift` (new)

```swift
import Foundation
import PotterwatchCore

extension CLI {
    /// What `--suggest`, `--reason`, `--like` and `--again` asked for.
    struct SuggestionRequest: Equatable {
        var route: SuggestionRoute
        var reason: String
        var like: String?
        var again: Bool
    }

    struct MarkOutput: Codable, Equatable {
        var status: String
        var id: String
        var title: String
        var suggestion: Suggestion
    }

    /// `nil` when the command has no `--suggest`. Throws when the options do not fit together.
    static func suggestionRequest(_ arguments: Arguments) throws -> SuggestionRequest? {
        guard let raw = arguments.options["--suggest"] else {
            if arguments.options["--reason"] != nil || arguments.options["--like"] != nil
                || arguments.again {
                throw UserError("--reason, --like and --again work only together with --suggest.")
            }
            return nil
        }
        guard let route = SuggestionRoute(rawValue: raw) else {
            throw UserError("--suggest is onDemand or weekly, not '\(raw)'.")
        }
        let reason = (arguments.options["--reason"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else {
            throw UserError(
                "--suggest needs --reason \"<why it fits, and which of his shows it is like>\".")
        }
        if arguments.options["--note"] != nil {
            throw UserError("Use --reason with --suggest; the reason becomes the card's note.")
        }
        return SuggestionRequest(
            route: route, reason: reason, like: arguments.options["--like"], again: arguments.again)
    }

    /// A show that was ever removed, or was suggested before, is not suggested again.
    static func refuseRepeat(
        _ journal: Journal, id: String, feedUrl: String, _ env: CLIEnvironment
    ) throws {
        guard let entry = journal.entry(id: id, feedUrl: feedUrl) else { return }
        if let last = entry.removals.last {
            throw UserError(
                "\(entry.title) was removed from the list on "
                    + "\(Format.day(last.removedAt, in: env.timeZone)). A removed show is not "
                    + "suggested again; add --again only if the owner asked for it.")
        }
        if let earlier = entry.suggestion {
            throw UserError(
                "\(entry.title) was already suggested on "
                    + "\(Format.day(earlier.suggestedAt, in: env.timeZone)) "
                    + "(\(earlier.route.words)). A show is suggested once; add --again only if "
                    + "the owner asked for it.")
        }
    }

    /// The weekly run never suggests a show whose newest episode is older than
    /// `SuggestionRules.staleAfterDays`.
    static func refuseStale(_ show: FeedShow, title: String, _ env: CLIEnvironment) throws {
        let cutoff = env.now().addingTimeInterval(-Double(SuggestionRules.staleAfterDays) * 86_400)
        guard let newest = show.episodes.compactMap(\.publishedAt).max() else {
            throw UserError("\(title) has no dated episode. The weekly run does not suggest it.")
        }
        if newest < cutoff {
            throw UserError(
                "\(title)'s newest episode is from \(Format.day(newest, in: env.timeZone)), more "
                    + "than \(SuggestionRules.staleAfterDays) days ago. The weekly run does not "
                    + "suggest it.")
        }
    }

    static func saveJournal(_ journal: Journal, _ env: CLIEnvironment) throws {
        guard let home = env.home else {
            throw UserError("This command needs the journal, and no journal folder is set.")
        }
        try JournalStore(home: home).save(journal)
    }

    // MARK: mark-suggestion

    /// Records that a show already on the list was a suggestion. The card does not change.
    static func markSuggestion(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        guard arguments.positionals.count == 1, let query = arguments.positionals.first else {
            throw UserError(
                "mark-suggestion needs one show: an id or a name that matches one show.")
        }
        guard let request = try suggestionRequest(arguments) else {
            throw UserError(
                "mark-suggestion needs --suggest <onDemand|weekly> and --reason \"<text>\".")
        }
        let store = try openStore(env)
        var journal = try reconciledJournal(store, env)
        let cards = try store.loadCards().cards
        let card = try resolveShow(query, in: cards)
        let likeId = try request.like.map { try resolveShow($0, in: cards).id }
        if let earlier = journal.entry(id: card.id)?.suggestion, !request.again {
            throw UserError(
                "\(card.title) is already recorded as a suggestion (\(earlier.route.words)) from "
                    + "\(Format.day(earlier.suggestedAt, in: env.timeZone)). Add --again to "
                    + "replace it.")
        }
        let suggestion = Suggestion(
            route: request.route, reason: request.reason, likeId: likeId,
            suggestedAt: card.addedAt)
        journal.recordSuggestion(suggestion, for: card, now: wholeSecond(env))
        try saveJournal(journal, env)
        return try emit(
            MarkOutput(status: "marked", id: card.id, title: card.title, suggestion: suggestion),
            text: "Marked: \(card.title) (\(card.id)) as a suggestion (\(request.route.words)).",
            json: arguments.json)
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter "SuggestAddTests|MarkSuggestionTests" 2>&1 | grep "Test run with"`
Expected: `Test run with 14 tests in 2 suites passed`.

Run: `swift test --filter PotterwatchCLITests 2>&1 | grep "Test run with"`
Expected: `Test run with 140 tests in 19 suites passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCLI/Arguments.swift Sources/PotterwatchCLI/CLI.swift Sources/PotterwatchCLI/ListCommands.swift Sources/PotterwatchCLI/SuggestionCommands.swift Tests/PotterwatchCLITests/SuggestAddTests.swift
git commit -m "feat(tool): add --suggest records a suggestion; mark-suggestion for shows already on the list"
```

---

### Task 5: `suggestions` and `removed`

**Files:**
- Create: `Sources/PotterwatchCLI/JournalCommands.swift`
- Modify: `Sources/PotterwatchCLI/CLI.swift`
- Test: `Tests/PotterwatchCLITests/SuggestionsCommandTests.swift`

**Interfaces:**
- Consumes: Tasks 1 to 4; `CLI.openFetchedStore` (fetch from iCloud first, like the other reading commands), `CLI.notDownloadedNote`, `CardStore.loadStates()`.
- Produces:
  - `CLI.SuggestionRow { id, title: String; route: SuggestionRoute; reason: String; likeId: String?; likeTitle: String?; suggestedAt: Date; outcome: SuggestionOutcome; started: Int; finished: Int; lastPlayedAt: Date?; removedAt: Date?; stateNotDownloaded: Bool? }`
  - `CLI.SuggestionsOutput { suggestions: [SuggestionRow]; untried: Int; maxUntried: Int; weeklyMayAdd: Int }`
  - `CLI.RemovedRow { id, title, feedUrl: String; addedBy: AddedBy; route: SuggestionRoute?; removedAt: Date; backOnListSince: Date?; timesRemoved: Int; started: Int; finished: Int; lastPlayedAt: Date?; stateNotDownloaded: Bool? }`
  - `CLI.suggestions(_:_:) async throws -> CLIResult`, `CLI.removed(_:_:) async throws -> CLIResult`, `CLI.counts(_ counts: PlayCounts, _ env: CLIEnvironment) -> String`
  - Text: one block per suggestion, newest first, then the line `untried: <n> of at most 5, so the weekly run may add <m>.`

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCLITests/SuggestionsCommandTests.swift` (new)

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let modelUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let jazzUrl = "https://example.com/jazz.xml"
private let radioUrl = "https://example.com/radio.xml"
private let deepUrl = "https://example.com/deep.xml"
private let newsUrl = "https://example.com/news.xml"
private let modelId = ShowID.make(feedUrl: modelUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!
private let jazzId = ShowID.make(feedUrl: jazzUrl)!
private let radioId = ShowID.make(feedUrl: radioUrl)!
private let deepId = ShowID.make(feedUrl: deepUrl)!
private let newsId = ShowID.make(feedUrl: newsUrl)!

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

private func at(_ world: World, _ now: String) -> World {
    var env = world.env
    let moment = date(now)
    env.now = { moment }
    return World(root: world.root, env: env)
}

/// What the phone writes after playing: `played` episodes with progress, the first `finished`
/// of them finished, all on `day`.
private func playState(_ id: String, played: Int, finished: Int, day: String) -> ShowState {
    ShowState(showId: id, sort: .newestFirst, episodes: (0..<played).map { index in
        EpisodeState(
            guid: "\(id)-\(index)", title: "Episode \(index)", durationSec: 3000,
            positionSec: index < finished ? 3000 : 600,
            lastPlayedAt: date("\(day)T20:00:00Z"),
            finishedAt: index < finished ? date("\(day)T21:00:00Z") : nil)
    })
}

/// Model Talk added by hand on 3 Dec; five suggestions on 4 Dec; the phone plays some; Jazz and
/// Deep are removed on 6 Dec. The clock ends at noon on 7 Dec.
private func storyWorld(cloud: any CloudAccess = LocalFolderAccess()) async throws -> World {
    let start = try makeWorld(routes: [
        modelUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly"),
        jazzUrl: feedResponse(title: "Jazz Hour"),
        radioUrl: feedResponse(title: "Radio Lab Notes"),
        deepUrl: feedResponse(title: "Deep Dives"),
        newsUrl: feedResponse(title: "News Desk"),
    ], cloud: cloud)
    _ = await start.run("add", modelUrl)
    let thursday = at(start, "2026-12-04T09:00:00Z")
    _ = await thursday.run("add", chipsUrl, "--suggest", "onDemand", "--reason",
                           "Dense like Model Talk.", "--like", "model")
    for (url, reason) in [(jazzUrl, "Calm host."), (radioUrl, "Slow stories."),
                          (deepUrl, "One narrator."), (newsUrl, "Short and dry.")] {
        _ = await thursday.run("add", url, "--suggest", "weekly", "--reason", reason)
    }
    try start.store.write(playState(chipsId, played: 2, finished: 2, day: "2026-12-05"))
    try start.store.write(playState(jazzId, played: 1, finished: 0, day: "2026-12-05"))
    try start.store.write(playState(newsId, played: 1, finished: 0, day: "2026-12-05"))
    let saturday = at(start, "2026-12-06T10:00:00Z")
    _ = await saturday.run("remove", "jazz")
    _ = await saturday.run("remove", "deep")
    return at(start, "2026-12-07T12:00:00Z")
}

@Suite struct SuggestionsCommandTests {
    @Test func everySuggestionHasItsOutcome() async throws {
        let world = try await storyWorld()
        let output = try decode(CLI.SuggestionsOutput.self, await world.run("suggestions", "--json"))
        let outcome = Dictionary(uniqueKeysWithValues: output.suggestions.map { ($0.id, $0.outcome) })
        #expect(outcome == [
            chipsId: .keptListened, newsId: .keptStarted, radioId: .untried,
            jazzId: .removedAfterTrying, deepId: .removedUntried,
        ])
        #expect(output.untried == 1)
        #expect(output.maxUntried == 5)
        #expect(output.weeklyMayAdd == 4)
    }

    @Test func aRowCarriesTheCountsTheReasonAndTheDays() async throws {
        let world = try await storyWorld()
        let output = try decode(CLI.SuggestionsOutput.self, await world.run("suggestions", "--json"))
        let chips = try #require(output.suggestions.first { $0.id == chipsId })
        #expect(chips == CLI.SuggestionRow(
            id: chipsId, title: "Chip Wars Weekly", route: .onDemand,
            reason: "Dense like Model Talk.", likeId: modelId, likeTitle: "Model Talk",
            suggestedAt: date("2026-12-04T09:00:00Z"), outcome: .keptListened,
            started: 2, finished: 2, lastPlayedAt: date("2026-12-05T21:00:00Z")))
        let jazz = try #require(output.suggestions.first { $0.id == jazzId })
        #expect(jazz.removedAt == date("2026-12-06T10:00:00Z"))
        #expect(jazz.started == 1 && jazz.finished == 0)
        #expect(!output.suggestions.contains { $0.id == modelId })
    }

    @Test func textHasOneBlockPerSuggestionAndTheCountLine() async throws {
        let world = try makeWorld(routes: [
            modelUrl: feedResponse(), jazzUrl: feedResponse(title: "Jazz Hour"),
        ])
        _ = await world.run("add", modelUrl)
        _ = await world.run("add", jazzUrl, "--suggest", "weekly", "--reason", "Calm host.",
                            "--like", "model")
        try world.store.write(playState(jazzId, played: 1, finished: 0, day: "2026-12-03"))
        _ = await world.run("remove", "jazz")
        let result = await world.run("suggestions")
        #expect(result.exitCode == 0)
        #expect(result.stdout == """
            Jazz Hour (\(jazzId))
              weekly, added 2026-12-03, like Model Talk
              reason: Calm host.
              outcome: removedAfterTrying; 1 started, 0 finished, last played 2026-12-03
              removed 2026-12-03

            untried: 0 of at most 5, so the weekly run may add 5.
            """)
    }

    @Test func noSuggestionsSaysSo() async throws {
        let result = try await makeWorld().run("suggestions")
        #expect(result.exitCode == 0)
        #expect(result.stdout == """
            No suggestions recorded yet.

            untried: 0 of at most 5, so the weekly run may add 5.
            """)
    }

    @Test func untriedSuggestionsLowerWhatTheWeeklyRunMayAdd() async throws {
        let routes = Dictionary(uniqueKeysWithValues: (1...6).map { index in
            ("https://example.com/s\(index).xml", feedResponse(title: "Show \(index)"))
        })
        let world = try makeWorld(routes: routes)
        for index in 1...6 {
            _ = await world.run("add", "https://example.com/s\(index).xml",
                                "--suggest", "weekly", "--reason", "Try it.")
        }
        let output = try decode(CLI.SuggestionsOutput.self, await world.run("suggestions", "--json"))
        #expect(output.untried == 6)
        #expect(output.weeklyMayAdd == 0)
    }

    @Test func itFetchesFirstAndNamesAStateStillInICloud() async throws {
        let cloud = FakeCloud(placeholders: ["state/\(chipsId).json"])
        let world = try await storyWorld(cloud: cloud)
        let before = cloud.fetches
        let result = await world.run("suggestions", "--json")
        #expect(cloud.fetches == before + 1)
        #expect(result.stderr == "note: not downloaded from iCloud yet: Chip Wars Weekly. "
            + "This answer may be old; run the command again in a minute.")
        let output = try decode(CLI.SuggestionsOutput.self, result)
        let chips = try #require(output.suggestions.first { $0.id == chipsId })
        #expect(chips.stateNotDownloaded == true)
        #expect(chips.outcome == .untried)
        #expect(output.suggestions.first { $0.id == radioId }?.stateNotDownloaded == nil)
    }

    @Test func aDamagedJournalStopsTheCommand() async throws {
        let world = try await storyWorld()
        try Data("{ nope".utf8).write(to: try #require(world.env.home).journal)
        let result = await world.run("suggestions")
        #expect(result.exitCode == 1)
        #expect(result.stderr.hasPrefix("error: the journal at "))
        #expect(result.stdout.isEmpty)
    }

    @Test func aMissingFolderExitsWithTwo() async throws {
        #expect(await (try makeWorld(createFolder: false)).run("suggestions").exitCode == 2)
        #expect(await (try makeWorld(createFolder: false)).run("removed").exitCode == 2)
    }
}

@Suite struct RemovedCommandTests {
    @Test func listsEveryShowThatLeftWithWhatWasPlayed() async throws {
        let world = try await storyWorld()
        try FileManager.default.removeItem(
            at: world.env.folder.shows.appendingPathComponent("\(modelId).json"))
        let rows = try decode([CLI.RemovedRow].self, await world.run("removed", "--json"))
        #expect(rows.map(\.id) == [modelId, deepId, jazzId])
        #expect(rows[0].route == nil)
        #expect(rows[0].addedBy == .agent)
        #expect(rows[0].removedAt == date("2026-12-07T12:00:00Z"))
        #expect(rows[2] == CLI.RemovedRow(
            id: jazzId, title: "Jazz Hour", feedUrl: jazzUrl, addedBy: .agent, route: .weekly,
            removedAt: date("2026-12-06T10:00:00Z"), timesRemoved: 1, started: 1, finished: 0,
            lastPlayedAt: date("2026-12-05T20:00:00Z")))
    }

    @Test func aShowThatCameBackIsStillListed() async throws {
        let world = try await storyWorld()
        _ = await world.run("add", deepUrl)
        let rows = try decode([CLI.RemovedRow].self, await world.run("removed", "--json"))
        let deep = try #require(rows.first { $0.id == deepId })
        #expect(deep.backOnListSince == date("2026-12-07T12:00:00Z"))
    }

    @Test func textOutput() async throws {
        let world = try await storyWorld()
        let result = await world.run("removed")
        #expect(result.stdout == """
            Deep Dives (\(deepId))
              removed 2026-12-06, added by agent, weekly suggestion
              listened before: 0 started, 0 finished

            Jazz Hour (\(jazzId))
              removed 2026-12-06, added by agent, weekly suggestion
              listened before: 1 started, 0 finished, last played 2026-12-05
            """)
    }

    @Test func nothingRemovedSaysSo() async throws {
        let result = try await makeWorld().run("removed")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "No show has left the list.")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift build --build-tests 2>&1 | grep -c "type 'CLI' has no member 'SuggestionsOutput'"`
Expected: a number above 0. The tests do not build yet: `type 'CLI' has no member 'SuggestionsOutput'`.

- [ ] **Step 3: Write the implementation**

File: `Sources/PotterwatchCLI/JournalCommands.swift` (new)

```swift
import Foundation
import PotterwatchCore

extension CLI {
    struct SuggestionRow: Codable, Equatable {
        var id: String
        var title: String
        var route: SuggestionRoute
        var reason: String
        var likeId: String?
        var likeTitle: String?
        var suggestedAt: Date
        var outcome: SuggestionOutcome
        /// Episodes started or finished since `suggestedAt`.
        var started: Int
        var finished: Int
        var lastPlayedAt: Date?
        /// When the card went missing, while it is still missing.
        var removedAt: Date?
        /// `true` when the show's state file is still only in iCloud: the counts may be old.
        var stateNotDownloaded: Bool?
    }

    struct SuggestionsOutput: Codable, Equatable {
        /// Newest suggestion first.
        var suggestions: [SuggestionRow]
        /// Suggestions on the list with nothing started, from both routes.
        var untried: Int
        var maxUntried: Int
        /// `maxUntried - untried`, never below 0.
        var weeklyMayAdd: Int
    }

    struct RemovedRow: Codable, Equatable {
        var id: String
        var title: String
        var feedUrl: String
        var addedBy: AddedBy
        /// The route when the show was a suggestion. Left out otherwise.
        var route: SuggestionRoute?
        /// The most recent time the card went missing.
        var removedAt: Date
        /// When the card came back after that, if it did.
        var backOnListSince: Date?
        var timesRemoved: Int
        /// Everything ever played of the show.
        var started: Int
        var finished: Int
        var lastPlayedAt: Date?
        var stateNotDownloaded: Bool?
    }

    static func counts(_ counts: PlayCounts, _ env: CLIEnvironment) -> String {
        var text = "\(counts.started) started, \(counts.finished) finished"
        if let last = counts.lastPlayedAt {
            text += ", last played \(Format.day(last, in: env.timeZone))"
        }
        return text
    }

    // MARK: suggestions

    static func suggestions(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = try await openFetchedStore(env, arguments)
        let journal = try reconciledJournal(store, env)
        let states = Dictionary(
            try store.loadStates().states.map { ($0.showId, $0) },
            uniquingKeysWith: { first, _ in first })
        let waiting = Set(store.notDownloaded().states)

        var rows: [SuggestionRow] = []
        for entry in journal.shows {
            guard let suggestion = entry.suggestion else { continue }
            let played = PlayCounts.count(states[entry.id], since: suggestion.suggestedAt)
            rows.append(SuggestionRow(
                id: entry.id, title: entry.title, route: suggestion.route,
                reason: suggestion.reason, likeId: suggestion.likeId,
                likeTitle: suggestion.likeId.flatMap { journal.entry(id: $0)?.title },
                suggestedAt: suggestion.suggestedAt,
                outcome: .of(onList: entry.isOnList, started: played.started,
                             finished: played.finished),
                started: played.started, finished: played.finished,
                lastPlayedAt: played.lastPlayedAt, removedAt: entry.removedAt,
                stateNotDownloaded: waiting.contains(entry.id) ? true : nil))
        }
        rows.sort {
            $0.suggestedAt != $1.suggestedAt ? $0.suggestedAt > $1.suggestedAt : $0.title < $1.title
        }
        let untried = rows.filter { $0.outcome == .untried }.count
        let output = SuggestionsOutput(
            suggestions: rows, untried: untried, maxUntried: SuggestionRules.maxUntried,
            weeklyMayAdd: SuggestionRules.weeklyMayAdd(untried: untried))

        let blocks = rows.map { row -> String in
            var head = "  \(row.route.words), added \(Format.day(row.suggestedAt, in: env.timeZone))"
            if let like = row.likeTitle { head += ", like \(like)" }
            var lines = ["\(row.title) (\(row.id))", head, "  reason: \(row.reason)"]
            let played = PlayCounts(
                started: row.started, finished: row.finished, lastPlayedAt: row.lastPlayedAt)
            lines.append("  outcome: \(row.outcome.rawValue); \(counts(played, env))")
            if let removed = row.removedAt {
                lines.append("  removed \(Format.day(removed, in: env.timeZone))")
            }
            return lines.joined(separator: "\n")
        }
        let summary = "untried: \(untried) of at most \(SuggestionRules.maxUntried), so the "
            + "weekly run may add \(output.weeklyMayAdd)."
        let text = (blocks.isEmpty ? ["No suggestions recorded yet."] : blocks)
            .joined(separator: "\n\n") + "\n\n" + summary
        let titles = Dictionary(
            journal.shows.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let note = notDownloadedNote(
            ([], rows.filter { $0.stateNotDownloaded == true }.map(\.id)), titles: titles)
        return try emit(output, text: text, json: arguments.json, stderr: note ?? "")
    }

    // MARK: removed

    static func removed(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = try await openFetchedStore(env, arguments)
        let journal = try reconciledJournal(store, env)
        let states = Dictionary(
            try store.loadStates().states.map { ($0.showId, $0) },
            uniquingKeysWith: { first, _ in first })
        let waiting = Set(store.notDownloaded().states)

        var rows: [RemovedRow] = []
        for entry in journal.shows {
            guard let last = entry.removals.last else { continue }
            let played = PlayCounts.count(states[entry.id])
            rows.append(RemovedRow(
                id: entry.id, title: entry.title, feedUrl: entry.feedUrl, addedBy: entry.addedBy,
                route: entry.suggestion?.route, removedAt: last.removedAt,
                backOnListSince: last.returnedAt, timesRemoved: entry.removals.count,
                started: played.started, finished: played.finished,
                lastPlayedAt: played.lastPlayedAt,
                stateNotDownloaded: waiting.contains(entry.id) ? true : nil))
        }
        rows.sort {
            $0.removedAt != $1.removedAt ? $0.removedAt > $1.removedAt : $0.title < $1.title
        }

        let blocks = rows.map { row -> String in
            var head = "  removed \(Format.day(row.removedAt, in: env.timeZone)), added by "
                + row.addedBy.rawValue
            if let route = row.route { head += ", \(route.words) suggestion" }
            var lines = ["\(row.title) (\(row.id))", head]
            let played = PlayCounts(
                started: row.started, finished: row.finished, lastPlayedAt: row.lastPlayedAt)
            lines.append("  listened before: \(counts(played, env))")
            if let back = row.backOnListSince {
                lines.append("  back on the list since \(Format.day(back, in: env.timeZone))")
            }
            return lines.joined(separator: "\n")
        }
        let text = blocks.isEmpty ? "No show has left the list." : blocks.joined(separator: "\n\n")
        let titles = Dictionary(
            journal.shows.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let note = notDownloadedNote(
            ([], rows.filter { $0.stateNotDownloaded == true }.map(\.id)), titles: titles)
        return try emit(rows, text: text, json: arguments.json, stderr: note ?? "")
    }
}
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            case "mark-suggestion": result = try markSuggestion(arguments, env)
```

With:

```swift
            case "mark-suggestion": result = try markSuggestion(arguments, env)
            case "suggestions": return try await suggestions(arguments, env)
            case "removed": return try await removed(arguments, env)
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
                                                        --repair writes cards iCloud did not upload again
```

With:

```swift
                                                        --repair writes cards iCloud did not upload again
          potterwatch suggestions                       every suggestion, what became of it, and how many
                                                        the weekly run may add
          potterwatch removed                           every show that ever left the list
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter "SuggestionsCommandTests|RemovedCommandTests" 2>&1 | grep "Test run with"`
Expected: `Test run with 12 tests in 2 suites passed`.

Run: `swift test --filter PotterwatchCLITests 2>&1 | grep "Test run with"`
Expected: `Test run with 152 tests in 21 suites passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCLI/JournalCommands.swift Sources/PotterwatchCLI/CLI.swift Tests/PotterwatchCLITests/SuggestionsCommandTests.swift
git commit -m "feat(tool): suggestions with their outcomes, and every show that left the list"
```

---

### Task 6: `home` and `weekly-guard`

**Files:**
- Create: `Sources/PotterwatchCLI/WeeklyGuard.swift`, `Sources/PotterwatchCLI/HomeCommands.swift`
- Modify: `Sources/PotterwatchCLI/Arguments.swift`, `Sources/PotterwatchCLI/CLI.swift`
- Test: `Tests/PotterwatchCLITests/WeeklyGuardTests.swift`

**Interfaces:**
- Consumes: Tasks 1 and 3 (`PotterwatchHome`, `CLIEnvironment.home`, `CLIEnvironment.input`).
- Produces:
  - `Arguments.dryRun: Bool` (`--dry-run`, accepted only by `weekly-guard`).
  - `public enum WeeklyGuard { static let readCommands: Set<String>; static func denial(input: Data, home: PotterwatchHome, dryRun: Bool) -> String?; static func denial(command: String, dryRun: Bool) -> String?; static func denial(file: String, home: PotterwatchHome, dryRun: Bool) -> String?; static func components(_ path: String) -> [String] }`. `nil` means the call may go on to the run's permission rules.
  - `CLI.HomeOutput { folder, journal, taste, weekly: String; newestWeekly: String? }`, `CLI.home(_:_:) throws -> CLIResult` (creates the folder and `weekly/`; needs no iCloud folder).
  - `CLI.weeklyGuard(_:_:) -> CLIResult`: reads the hook's JSON from `env.input()`; exit 0 and no output to let the call go on, exit 2 and the reason on stderr to stop it. Claude Code treats a PreToolUse hook's exit code 2 as "block this call" and shows stderr to the model.
  - The guard allows exactly: one `potterwatch` (or `/usr/local/bin/potterwatch`) command, no `; & | < > $ \` \\` or line break, whose command word is `help`, `home`, `list`, `history`, `episodes`, `search`, `suggestions` or `removed`; or `add ... --suggest weekly ...` without `--again` (never in a dry run). For Edit, Write, MultiEdit and NotebookEdit: only `<home>/TASTE.md` and `<home>/weekly/<name>.md` (nothing in a dry run). Every other tool passes (the run has only Bash, Read, Edit and Write, and `--restricted` keeps Read inside the home).

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCLITests/WeeklyGuardTests.swift` (new)

```swift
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
            "potterwatch add https://example.com/feed.xml --suggest \"weekly\" --reason 'It's calm.'",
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift build --build-tests 2>&1 | grep -c "cannot find 'WeeklyGuard' in scope"`
Expected: a number above 0. The tests do not build yet: `cannot find 'WeeklyGuard' in scope`.

- [ ] **Step 3: Write the implementation**

File: `Sources/PotterwatchCLI/WeeklyGuard.swift` (new)

```swift
import Foundation

/// What the weekly job may do. Claude Code calls `potterwatch weekly-guard` before every Bash,
/// Edit and Write call of the job (a PreToolUse hook). A call the guard refuses never runs,
/// whatever the job's other permissions say.
public enum WeeklyGuard {
    /// Commands that only read (or, for `home`, create the tool's own folder).
    public static let readCommands: Set<String> = [
        "help", "home", "list", "history", "episodes", "search", "suggestions", "removed",
    ]
    /// Characters that let one shell command start another, or substitute output.
    static let shellCharacters: Set<Character> = [";", "&", "|", "<", ">", "`", "$", "\\", "\n", "\r"]
    static let programs: Set<String> = ["potterwatch", "/usr/local/bin/potterwatch"]

    /// Why the call described by `input` (the hook's JSON on standard input) may not run, or nil
    /// when it may. Input that cannot be read is refused.
    public static func denial(input: Data, home: PotterwatchHome, dryRun: Bool) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let tool = object["tool_name"] as? String
        else { return "The weekly guard could not read the tool call, so it may not run." }
        let toolInput = object["tool_input"] as? [String: Any] ?? [:]
        switch tool {
        case "Bash":
            return denial(command: toolInput["command"] as? String ?? "", dryRun: dryRun)
        case "Edit", "Write", "MultiEdit", "NotebookEdit":
            let path = (toolInput["file_path"] ?? toolInput["notebook_path"]) as? String ?? ""
            return denial(file: path, home: home, dryRun: dryRun)
        default:
            // Reads stay inside the working folder: the job runs with --restricted.
            return nil
        }
    }

    /// Only one plain `potterwatch` command: a read command, or `add --suggest weekly` without
    /// `--again`. A dry run may not add.
    public static func denial(command: String, dryRun: Bool) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        if let bad = trimmed.first(where: { shellCharacters.contains($0) }) {
            let shown = bad == "\n" || bad == "\r" ? "a line break" : "'\(bad)'"
            return "The weekly job runs one plain potterwatch command at a time: no \(shown)."
        }
        let words = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        guard let program = words.first, programs.contains(program) else {
            return "The weekly job runs only potterwatch commands."
        }
        guard words.count > 1 else { return "potterwatch needs a command." }
        let command = words[1]
        if readCommands.contains(command) { return nil }
        guard command == "add" else {
            return "The weekly job may not run 'potterwatch \(command)'."
        }
        if dryRun { return "This is a dry run: nothing is added. Print the add command instead." }
        guard let flag = words.firstIndex(of: "--suggest"), flag + 1 < words.count,
              words[flag + 1] == "weekly"
        else { return "The weekly job adds a show only with --suggest weekly." }
        if words.contains("--again") {
            return "The weekly job never suggests a show again: no --again."
        }
        return nil
    }

    /// Only the taste notes and Markdown files directly in the weekly folder. A dry run writes
    /// nothing.
    public static func denial(file: String, home: PotterwatchHome, dryRun: Bool) -> String? {
        if dryRun { return "This is a dry run: no file is written. Print the text instead." }
        let target = components(URL(fileURLWithPath: file).path)
        if target == components(home.taste.path) { return nil }
        if Array(target.dropLast()) == components(home.weekly.path),
           let name = target.last, name.hasSuffix(".md"), name != ".md" {
            return nil
        }
        return "The weekly job may write only \(home.taste.path) and .md files in "
            + "\(home.weekly.path)."
    }

    /// The parts of an absolute path with `.` and `..` worked out by hand. Foundation's
    /// standardizing is not used: it drops a leading `/private` only for paths that exist.
    static func components(_ path: String) -> [String] {
        var parts: [String] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." { _ = parts.popLast(); continue }
            parts.append(String(part))
        }
        return parts
    }
}
```

File: `Sources/PotterwatchCLI/HomeCommands.swift` (new)

```swift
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
```

Edit `Sources/PotterwatchCLI/Arguments.swift`. Replace:

```swift
    var again = false

    /// Options that take a value. `--json`, `--fetch`, `--repair` and `--again` are the flags
    /// without one.
```

With:

```swift
    var again = false
    var dryRun = false

    /// Options that take a value. `--json`, `--fetch`, `--repair`, `--again` and `--dry-run` are
    /// the flags without one.
```

Edit `Sources/PotterwatchCLI/Arguments.swift`. Replace:

```swift
            } else if token == "--again" {
                arguments.again = true
```

With:

```swift
            } else if token == "--again" {
                arguments.again = true
            } else if token == "--dry-run" {
                arguments.dryRun = true
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            let suggestOptions = ["--suggest", "--reason", "--like"]
```

With:

```swift
            if arguments.dryRun && command != "weekly-guard" {
                throw ArgumentError(message: "--dry-run works only with weekly-guard. For a dry run "
                    + "of the weekly job, run scripts/weekly-run.sh --dry-run.")
            }
            let suggestOptions = ["--suggest", "--reason", "--like"]
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            case "removed": return try await removed(arguments, env)
```

With:

```swift
            case "removed": return try await removed(arguments, env)
            case "home": return try home(arguments, env)
            case "weekly-guard": return weeklyGuard(arguments, env)
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
          potterwatch removed                           every show that ever left the list
```

With:

```swift
          potterwatch removed                           every show that ever left the list
          potterwatch home                              where the journal, the taste notes and the
                                                        weekly summaries live (creates the folder)
          potterwatch weekly-guard [--dry-run]          used by the weekly job: reads a Claude Code
                                                        hook call on stdin, exit 2 refuses it
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter "HomeCommandTests|WeeklyGuardTests" 2>&1 | grep "Test run with"`
Expected: `Test run with 13 tests in 2 suites passed`.

Run: `swift test 2>&1 | grep "Test run with"`
Expected: `Test run with 95 tests` (core), `Test run with 165 tests in 23 suites passed` (tool), and the app core line as it was before this plan.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCLI/WeeklyGuard.swift Sources/PotterwatchCLI/HomeCommands.swift Sources/PotterwatchCLI/Arguments.swift Sources/PotterwatchCLI/CLI.swift Tests/PotterwatchCLITests/WeeklyGuardTests.swift
git commit -m "feat(tool): home prints the tool's folder; weekly-guard limits the weekly run"
```

---

### Task 7: The weekly run and its LaunchAgent

**Files:**
- Create: `scripts/weekly-run.sh`, `scripts/install-weekly.sh`, `scripts/uninstall-weekly.sh`

**Interfaces:**
- Consumes: the installed `potterwatch` with `home` and `weekly-guard` (Task 6), `skill/SKILL.md` "Route 2: weekly" (Task 8), `claude` on `PATH`.
- Produces:
  - `scripts/weekly-run.sh [--dry-run]`: one headless run; prints a `== potterwatch weekly run, <mode>, <time>` line, the agent's final message, and `== done, <time>, exit <status>`. Constants `MAX_SECONDS=1800` and `MAX_BUDGET_USD=5`.
  - `scripts/install-weekly.sh`: writes `~/Library/LaunchAgents/app.potterwatch.weekly.plist` (Sunday 09:00, log `~/Library/Logs/Potterwatch/weekly.log`) and loads it with `launchctl bootstrap gui/<uid>`; prints how to turn it off.
  - `scripts/uninstall-weekly.sh`: `launchctl bootout` and removes the plist.

What the weekly run is allowed to do, and what enforces it:

| Allowed | Enforced by |
| --- | --- |
| Run `potterwatch home`, `suggestions`, `removed`, `list`, `history`, `episodes`, `search` | `permissions.allow` rules `Bash(potterwatch <command> *)`; the hook allows only these words |
| Run `potterwatch add ... --suggest weekly ...` (not in a dry run) | `Bash(potterwatch add *)` in the real run only; the hook requires `--suggest weekly` and refuses `--again` |
| Read files in the tool's home | `--restricted` keeps the file tools in the working folder (the home), `blockReadsOutsideWorkingDirectories` |
| Edit `TASTE.md`, write `weekly/<date>.md` (not in a dry run) | `Edit(//<home>/TASTE.md)` and `Edit(//<home>/weekly/*.md)` in the real run only; the hook checks the path; `Edit(//<home>/journal.json)` is denied |
| Nothing else: no other command, no `cat`/`ls`, no shell operators, no `remove`, no web, no agents, no MCP servers, no owner settings, hooks, plugins, CLAUDE.md or auto memory | `--tools "Bash,Read,Edit,Write"`, `--strict-mcp-config`, `--disable-slash-commands`, `--restricted`, `--permission-mode dontAsk`, `--permission-prompts none`, the hook, `claudeMdExcludes`, `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1` |

The run cannot be talked out of these limits by its prompt or the skill: Claude Code applies them before a tool call runs.

- [ ] **Step 1: The run**

File: `scripts/weekly-run.sh` (new)

```bash
#!/bin/bash
# The weekly Potterwatch run (design 9.1, Route 2): Claude Code runs once, headless, follows
# "Route 2: weekly" in skill/SKILL.md, and exits. The LaunchAgent app.potterwatch.weekly runs
# this on Sunday at 09:00. Run it by hand with --dry-run to see what it would add: a dry run
# adds no show and writes no file.
#
# What the run may do is enforced by Claude Code, not by the prompt:
#   --restricted        the owner's settings files are not loaded (so neither his permission
#                       mode nor his hooks and plugins), and the file tools stay inside the
#                       working folder, which is the tool's home folder
#   --tools             only Bash, Read, Edit and Write; --strict-mcp-config: no MCP servers
#   --permission-mode dontAsk, --permission-prompts none
#                       a call no rule allows is refused, never asked
#   permissions.allow   potterwatch read commands, potterwatch add, edits of TASTE.md and of
#                       weekly/*.md (a dry run: the read commands only)
#   PreToolUse hook     `potterwatch weekly-guard` refuses every other command, including the
#                       ones Claude Code treats as read-only (cat, ls, grep), every shell
#                       operator, remove, add without --suggest weekly, --again, and every
#                       other file
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
MODE=real
case "${1:-}" in
  "") ;;
  --dry-run) MODE=dry-run ;;
  *) echo "usage: scripts/weekly-run.sh [--dry-run]" >&2; exit 1 ;;
esac

# The run is stopped after this many seconds.
MAX_SECONDS=1800
# The run stops once Claude Code estimates it has spent this much.
MAX_BUDGET_USD=5

export PATH="${PATH:+$PATH:}$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export CLAUDE_CODE_DISABLE_AUTO_MEMORY=1
POTTERWATCH="$(command -v potterwatch)" || { echo "potterwatch is not installed: run scripts/install.sh" >&2; exit 1; }
CLAUDE="$(command -v claude)" || { echo "claude is not on PATH" >&2; exit 1; }
HOME_DIR="$("$POTTERWATCH" home | sed -n 's/^folder: //p')"
[ -d "$HOME_DIR" ] || { echo "potterwatch home gave no folder" >&2; exit 1; }
case "$HOME_DIR$POTTERWATCH" in
  *'"'* | *\\*) echo "a path holds a quote or a backslash: $HOME_DIR $POTTERWATCH" >&2; exit 1 ;;
esac
TODAY="$(date +%Y-%m-%d)"
ABS="${HOME_DIR#/}"   # a permission rule writes an absolute path as //path

ALLOW='"Bash(potterwatch home *)", "Bash(potterwatch suggestions *)", "Bash(potterwatch removed *)", "Bash(potterwatch list *)", "Bash(potterwatch history *)", "Bash(potterwatch episodes *)", "Bash(potterwatch search *)"'
GUARD="'$POTTERWATCH' weekly-guard"
if [ "$MODE" = real ]; then
  ALLOW="$ALLOW, \"Bash(potterwatch add *)\", \"Edit(//$ABS/TASTE.md)\", \"Edit(//$ABS/weekly/*.md)\""
  PROMPT="Today is $TODAY. Run the weekly Potterwatch suggestions now: follow \"Route 2: weekly\" in the potterwatch skill text you were given, every step, in order. Nobody is watching and nobody can answer a question, so do not ask any. Your working folder is the tool's home folder."
else
  GUARD="$GUARD --dry-run"
  PROMPT="Today is $TODAY. This is a DRY RUN of the weekly Potterwatch suggestions. Follow \"Route 2: weekly\" in the potterwatch skill text you were given, with these changes: do every reading step and every potterwatch search, but do not run potterwatch add, do not edit the taste notes and do not write the summary file; those calls are refused. Instead print, in this order: what you would write into the taste notes, how many shows you may add, each show you would add with the exact potterwatch add command, and the summary file you would write. Nobody can answer a question, so do not ask any."
fi

SETTINGS="$(mktemp -t potterwatch-weekly)"
trap 'rm -f "$SETTINGS"' EXIT
cat > "$SETTINGS" <<EOF
{
  "permissions": {
    "allow": [$ALLOW],
    "deny": ["Edit(//$ABS/journal.json)"],
    "blockReadsOutsideWorkingDirectories": true
  },
  "claudeMdExcludes": ["**/CLAUDE.md", "**/CLAUDE.local.md", "**/AGENTS.md"],
  "autoMemoryEnabled": false,
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash|Edit|Write|NotebookEdit", "hooks": [{"type": "command", "command": "$GUARD"}]}
    ]
  }
}
EOF

cd "$HOME_DIR"
echo "== potterwatch weekly run, $MODE, $(date '+%Y-%m-%d %H:%M:%S %Z')"
STATUS=0
/usr/bin/perl -e 'alarm shift @ARGV; exec @ARGV' "$MAX_SECONDS" \
  "$CLAUDE" -p "$PROMPT" \
  --restricted --tools "Bash,Read,Edit,Write" --settings "$SETTINGS" \
  --permission-mode dontAsk --permission-prompts none \
  --strict-mcp-config --disable-slash-commands --no-session-persistence \
  --append-system-prompt-file "$REPO/skill/SKILL.md" \
  --max-budget-usd "$MAX_BUDGET_USD" < /dev/null || STATUS=$?
echo "== done, $(date '+%Y-%m-%d %H:%M:%S %Z'), exit $STATUS"
exit "$STATUS"
```

- [ ] **Step 2: Install and uninstall**

File: `scripts/install-weekly.sh` (new)

```bash
#!/bin/bash
# Installs the weekly Potterwatch run: a LaunchAgent (label app.potterwatch.weekly) that runs
# scripts/weekly-run.sh once every Sunday at 09:00 local time. If the Mac is sleeping then, launchd
# runs it when the Mac wakes; if the Mac is off or nobody is logged in, that week is skipped.
# Run scripts/install.sh first. Turn the job off with scripts/uninstall-weekly.sh.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
LABEL=app.potterwatch.weekly
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOGS="$HOME/Library/Logs/Potterwatch"
DOMAIN="gui/$(id -u)"

CLAUDE="$(command -v claude)" || { echo "claude is not on PATH. Install Claude Code first." >&2; exit 1; }
POTTERWATCH="$(command -v potterwatch)" || { echo "potterwatch is not installed. Run scripts/install.sh first." >&2; exit 1; }
"$POTTERWATCH" weekly-guard < /dev/null > /dev/null 2>&1 && status=0 || status=$?
if [ "$status" -ne 2 ]; then
  echo "The installed potterwatch has no weekly-guard. Run scripts/install.sh first." >&2
  exit 1
fi
case "$REPO$HOME$CLAUDE$POTTERWATCH" in
  *'&'* | *'<'* | *'>'*) echo "a path holds &, < or >, which this script does not write into a plist" >&2; exit 1 ;;
esac
"$POTTERWATCH" home > /dev/null
mkdir -p "$LOGS" "$(dirname "$PLIST")"
JOB_PATH="$(dirname "$CLAUDE"):$(dirname "$POTTERWATCH"):/usr/bin:/bin:/usr/sbin:/sbin"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/bash</string>
		<string>$REPO/scripts/weekly-run.sh</string>
	</array>
	<key>EnvironmentVariables</key>
	<dict>
		<key>HOME</key>
		<string>$HOME</string>
		<key>PATH</key>
		<string>$JOB_PATH</string>
		<key>LANG</key>
		<string>en_US.UTF-8</string>
	</dict>
	<key>StartCalendarInterval</key>
	<dict>
		<key>Weekday</key>
		<integer>0</integer>
		<key>Hour</key>
		<integer>9</integer>
		<key>Minute</key>
		<integer>0</integer>
	</dict>
	<key>RunAtLoad</key>
	<false/>
	<key>StandardOutPath</key>
	<string>$LOGS/weekly.log</string>
	<key>StandardErrorPath</key>
	<string>$LOGS/weekly.log</string>
</dict>
</plist>
EOF
plutil -lint "$PLIST"
launchctl bootout "$DOMAIN/$LABEL" 2> /dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Installed $LABEL: every Sunday at 09:00, log in $LOGS/weekly.log."
echo "Run it by hand without adding anything: scripts/weekly-run.sh --dry-run"
echo "Turn it off: scripts/uninstall-weekly.sh"
```

File: `scripts/uninstall-weekly.sh` (new)

```bash
#!/bin/bash
# Turns the weekly Potterwatch run off. Route 1 (suggestions on demand) keeps working, and the
# journal, the taste notes and the weekly summaries stay where they are.
set -euo pipefail
LABEL=app.potterwatch.weekly
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$(id -u)/$LABEL" 2> /dev/null || true
rm -f "$PLIST"
echo "The weekly run is off: $LABEL is unloaded and $PLIST is gone."
echo "Turn it on again: scripts/install-weekly.sh"
```

Run: `chmod +x scripts/weekly-run.sh scripts/install-weekly.sh scripts/uninstall-weekly.sh && bash -n scripts/weekly-run.sh && bash -n scripts/install-weekly.sh && bash -n scripts/uninstall-weekly.sh && echo SYNTAX_OK`
Expected: `SYNTAX_OK`.

- [ ] **Step 3: Check the install script without installing anything**

A fake `launchctl` and a temporary `HOME` catch what the script would do. The real LaunchAgent is installed only in Task 10.

```bash
swift build --product potterwatch 2>&1 | tail -1
T="$(mktemp -d)"; mkdir -p "$T/home" "$T/bin"
printf '#!/bin/bash\necho "launchctl $*" >> "%s/launchctl.log"\n' "$T" > "$T/bin/launchctl"; chmod +x "$T/bin/launchctl"
HOME="$T/home" POTTERWATCH_HOME="$T/home/pw" PATH="$T/bin:$PWD/.build/debug:$(dirname "$(command -v claude)"):/usr/bin:/bin:/usr/sbin:/sbin" bash scripts/install-weekly.sh; echo "exit=$?"
cat "$T/launchctl.log"
plutil -p "$T/home/Library/LaunchAgents/app.potterwatch.weekly.plist"
HOME="$T/home" PATH="$T/bin:/usr/bin:/bin" bash scripts/uninstall-weekly.sh
ls "$T/home/Library/LaunchAgents/"; launchctl list | grep -c app.potterwatch.weekly; rm -rf "$T"
```

Expected, in order: `Build complete!`; `<plist path>: OK`; the three `Installed ...`, `Run it by hand ...` and `Turn it off: scripts/uninstall-weekly.sh` lines; `exit=0`; `launchctl bootout gui/<uid>/app.potterwatch.weekly` and `launchctl bootstrap gui/<uid> <T>/home/Library/LaunchAgents/app.potterwatch.weekly.plist`; the plist with `ProgramArguments` `/bin/bash` and `<repo>/scripts/weekly-run.sh`, `StartCalendarInterval` `Hour 9`, `Minute 0`, `Weekday 0`, `RunAtLoad false`, both log paths `<T>/home/Library/Logs/Potterwatch/weekly.log`, and a `PATH` that starts with the folder of `claude`; then the two `The weekly run is off ...` lines; an empty `ls`; and `0` (nothing was loaded into the real `launchd`).

- [ ] **Step 4: Commit**

```bash
git add scripts/weekly-run.sh scripts/install-weekly.sh scripts/uninstall-weekly.sh
git commit -m "feat(scripts): the weekly suggestions run and its LaunchAgent"
```

---

### Task 8: The skill's two routes, and the taste notes move

**Files:**
- Modify: `skill/SKILL.md` (whole file)
- Modify: `skill/TASTE.md` (whole file, becomes a pointer)
- Real data: creates `~/Library/Application Support/app.potterwatch.cli/` and copies the taste notes into it

**Interfaces:**
- Consumes: Tasks 1 to 7; `scripts/install.sh` from plan 03.
- Produces: the skill text that both routes and `scripts/weekly-run.sh` follow; `TASTE.md` in the tool's home, byte for byte the current `skill/TASTE.md`.

- [ ] **Step 1: Install the new tool**

Run: `scripts/install.sh`
Expected: the last two lines are `tool:  /usr/local/bin/potterwatch` and `skill: <home>/.claude/skills/potterwatch -> <repo>/skill`.

Run: `potterwatch home`
Expected: five lines, starting `folder: ~/Library/Application Support/app.potterwatch.cli` (with `~` written out) and ending `newest weekly summary: none`. The folder and its `weekly/` now exist. (`POTTERWATCH_HOME` must be unset in this shell.)

- [ ] **Step 2: Move the taste notes without losing a line**

```bash
unset POTTERWATCH_HOME
HOME_DIR="$(potterwatch home | sed -n 's/^folder: //p')"
if [ -e "$HOME_DIR/TASTE.md" ]; then echo "STOP: $HOME_DIR/TASTE.md already exists"; else
  cp -p skill/TASTE.md "$HOME_DIR/TASTE.md" && cmp skill/TASTE.md "$HOME_DIR/TASTE.md" && echo SAME
  wc -l skill/TASTE.md "$HOME_DIR/TASTE.md"
fi
```

Expected: `SAME`, and the same line count for both files. If it says `STOP`, compare the two files and ask the planning session before going on; never overwrite the home copy.

- [ ] **Step 3: Replace the repository file with a pointer**

File: `skill/TASTE.md` (whole file)

```markdown
# The owner's taste notes have moved

They are personal, so they no longer live in this repository. They are on the owner's Mac, in the
tool's own folder, next to the journal and the weekly summaries:

    ~/Library/Application Support/app.potterwatch.cli/TASTE.md

`potterwatch home` prints the exact path (it follows `POTTERWATCH_HOME` when that is set). Read and
edit them there. Plan 08 (`docs/superpowers/plans/2026-12-04-08-recommendations.md`) moved them on
2026-12-04; the earlier lines are still in this file's git history.
```

- [ ] **Step 4: The skill**

File: `skill/SKILL.md` (whole file)

````markdown
---
name: potterwatch
description: Curate the owner's personal podcast list with the potterwatch command-line tool. Use when the owner asks to add, remove or list podcasts, asks what is new in their podcasts, asks what to listen to next, asks for shows like one he likes, asks what the weekly suggestions added, or asks to find a show about a topic. Not for playing audio; the iPhone app does that.
---

# Potterwatch: the owner's podcast list

The owner listens in the Potterwatch iPhone app. The list of shows lives in a small iCloud
folder that the app and this Mac share. You change the list only through the `potterwatch`
tool. Never edit the files in that folder by hand, and never write into its `state/` folder.

A change you make reaches the phone in about a minute.

The tool also keeps its own folder on this Mac, outside iCloud and outside any repository:
`potterwatch home --json` prints where. It holds the journal (`journal.json`, written only by
the tool; never edit it), the owner's taste notes (`TASTE.md`) and the weekly summaries
(`weekly/<date>.md`).

## Commands

Add `--json` to any command to get structured output. Prefer `--json` and summarise for the owner.

| You want to | Run |
| --- | --- |
| Find shows about a topic | `potterwatch search <words> --limit 8 --json` |
| Add a show the owner asked for | `potterwatch add <feed-address or directory-id> --note "<why, in the owner's words>" --json` |
| Add a show you suggested | `potterwatch add <directory-id or feed-address> --suggest <onDemand or weekly> --reason "<why it fits: which of his shows it is like, and in what way>" --like <id of that show> --json` |
| Remove a show | `potterwatch remove <id or name> --json` |
| See the list | `potterwatch list --json` |
| See a show's episodes | `potterwatch episodes <id or name> --limit 20 --json` |
| See what is new | `potterwatch new --days 2 --json` |
| See what the owner played | `potterwatch history --days 30 --json` |
| See every suggestion and what became of it | `potterwatch suggestions --json` |
| See every show that ever left the list | `potterwatch removed --json` |
| Record that a show already on the list was your suggestion | `potterwatch mark-suggestion <id> --suggest <onDemand or weekly> --reason "<why>" --json` |
| Find the taste notes and the weekly summaries | `potterwatch home --json` |
| Check that everything is healthy | `potterwatch doctor --json` |
| Send cards iCloud did not upload again | `potterwatch doctor --repair --json` |
| Ask iCloud for the phone's files again now | add `--fetch`, for example `potterwatch history --days 7 --fetch --json` |

`<id>` is the 12-character id from `list`. A name works when it matches exactly one show.

## First, in every conversation about podcasts

Run `potterwatch home --json`. If it gives `newestWeekly`, read that file. If its first line is
`Told: no`, tell the owner in a few plain lines what the weekly run added and why, and what it
learned. Then use the Edit tool to change that first line to `Told: <today as YYYY-MM-DD>`. That
line is the only record of what he has heard. If the first line is already a date, say nothing
about the summary unless he asks. Then do what he asked. (The weekly run itself skips this.)

## Rules

1. **Show candidates before adding.** When the owner asks for shows on a topic, search, then
   present at most 5 candidates. For each: the name, who makes it, how many episodes, when the
   last one came out, and one line on why it fits. Add only the ones the owner picks.
2. **Add directly only when the owner named the show or gave a link.** If the search has one
   clear match for that name, add it and say which one you added.
3. **Ask before removing a show.** One short question, then remove.
4. **Never invent a feed address.** An address comes from `search` or from the owner.
   `add` checks that it is a real feed.
5. **Read the taste notes before you suggest a show.** They are the file `taste` from
   `potterwatch home --json`. They hold what the owner said about his taste, in his words: match
   the style of a show, not only its genre. When he states a preference, or keeps or removes a
   show you suggested, write it there with the date.
5a. **Use the listening history for taste.** Before you suggest shows, read
   `potterwatch history --days 90 --json`. Episodes with status `finished` are what the owner
   likes. Episodes left `inProgress` weeks ago are what the owner dropped.
6. **Skip stale shows.** Do not suggest a show whose last episode is more than a year old,
   unless the owner asks for a finished series.
7. **Say how you came to a show when you add it.** A show the owner asked for gets `--note`. A
   show you suggested gets `--suggest` and `--reason` instead, so the journal can tell later
   whether the suggestion worked; the reason also becomes the card's note.
8. **Never suggest a show again.** Not one on the list, not one in `potterwatch removed`, not one
   in `potterwatch suggestions`. The tool refuses such a suggestion with exit code 1. Add
   `--again` only when the owner himself asks for that show back.

## Learning from what the owner does

`potterwatch suggestions --json` gives each suggestion an `outcome`, worked out from the journal
and the phone's listening files:

| `outcome` | Meaning | What it teaches |
| --- | --- | --- |
| `keptListened` | On the list, 2 or more episodes finished | The style was right. |
| `keptStarted` | On the list, something started, fewer than 2 finished | Not clear yet. |
| `untried` | On the list, nothing started | No signal yet. Write nothing. |
| `removedAfterTrying` | Removed after an episode was started | The style was wrong. |
| `removedUntried` | Removed with nothing started | The idea (the topic) was wrong. |

A removal on the phone counts the same as a removal through you. Write each lesson into the taste
notes as one plain sentence under the heading `## What the suggestions taught` (add the heading at
the end of the file if it is missing), starting with today's date, for example:
`- 2026-12-13: Night Desk was removed after one episode, so a loose chat between two hosts did
not work, even on a topic from the list.` Write a lesson for a show only once: before
you write, check whether the notes already have a line about that show and that outcome. Never
delete a line the owner wrote.

## Route 1: on demand

The owner names a show he likes and asks for more like it, or asks for suggestions.

1. Read the taste notes, `potterwatch suggestions --json`, `potterwatch removed --json` and
   `potterwatch history --days 90 --json`.
2. Write what the outcomes teach into the taste notes (see "Learning from what the owner does").
3. Find candidates with `potterwatch search <words> --limit 8 --json`, several searches if
   needed. Leave out every show rule 8 names and every show whose last episode is more than a
   year old.
4. Present at most 5. For each: the name, who makes it, how many episodes, when the last one came
   out, and which of his shows it resembles and in what way: the host's manner, the pace, how a
   story is told. Style, not only the genre.
5. Add the ones he picks, or all of them when he says so:
   `potterwatch add <directoryId from search> --suggest onDemand --reason "<one line: which of his shows it is like, and in what way>" --like <id of that show> --json`.
   Then say what you added.

## Route 2: weekly

Once a week, on Sunday at 09:00, the LaunchAgent `app.potterwatch.weekly` runs
`scripts/weekly-run.sh`, which starts you once with this skill and the words "Route 2, weekly".
The owner asked for exactly this: you add up to 5 shows without asking, he tries them on the
phone, and he removes what he does not like. Nobody is watching the run: never ask a question.
In this run you can run only `potterwatch` commands and write only the taste notes and one file
in `weekly/`; everything else is refused.

Follow these steps in order.

1. Run `potterwatch home --json`. Read the taste notes (`taste`).
2. Run `potterwatch suggestions --json`, `potterwatch removed --json`, `potterwatch list --json`
   and `potterwatch history --days 90 --json`. If a command reports a file not downloaded from
   iCloud yet, run that command once more with `--fetch` added.
3. Learn: write what the outcomes teach into the taste notes (see "Learning from what the owner
   does").
4. How many: `weeklyMayAdd` from `potterwatch suggestions --json`. It is 5 minus the suggestions
   still untried, never below 0. If it is 0, add nothing and go to step 7.
5. Choose that many candidates, or fewer if fewer fit. Work from the whole list (every show on
   it, not only the newest) and the taste notes: for a show he keeps and listens to, look for
   another with the same style (the host's manner, the pace, how a story is told), not only the
   same genre. Spread the picks over several of his shows. Search with
   `potterwatch search <words> --limit 8 --json`. Keep a candidate only when all of these hold:
   - it came from `search` (never invent or change a feed address; use its `directoryId`);
   - its `lastReleaseAt` is within the last 365 days;
   - it is not on the list, not in `removed`, and not in `suggestions` (compare names and
     directory ids);
   - you can say which of his shows it resembles and in what way;
   - it is in the language of the shows on his list, unless the taste notes say otherwise.
6. Add each one:
   `potterwatch add <directoryId> --suggest weekly --reason "<which of his shows it is like, and in what way>" --like <id of that show> --json`.
   If the tool refuses one (exit code 1), skip it and take the next candidate. Never pass
   `--again`.
7. Write the summary to `<weekly>/<today as YYYY-MM-DD>.md` (`weekly` from
   `potterwatch home --json`), in exactly this shape:

   ```markdown
   Told: no

   # Weekly suggestions, <today>

   ## What I learned
   - <one line per lesson written in step 3, or: Nothing new since last week.>

   ## What I added
   - <name> (<id>), like <his show>: <the reason>
   (or: Nothing. <n> suggestions are still untried, and at most 5 may be untried at once.)

   ## Still untried
   - <name of each untried suggestion, or: None.>
   ```

8. Print the summary, then stop.

## Exit codes

- `0`: fine.
- `1`: a mistake you can fix. Read the message on stderr; it says what to do.
- `2`: the iCloud folder is not there yet. Tell the owner to open the Potterwatch app on the
  iPhone once. Do not create the folder yourself.

## Reading the output

- `search` leaves out member-only shows, because they have no public feed.
- `episodes` marks `isShortPreview: true` for trailers and for episodes under 5 minutes.
- `episodes` gives `transcriptUrl` when the maker publishes a transcript. The tool does not
  download or create transcripts.
- `new` leaves short previews out, and lists any show whose feed could not be checked under
  `failed`. Mention those to the owner.
- `list` shows `lastCheckedAt`: the last time the phone checked that feed. If it is more than
  3 days old for every show, the phone has not opened the app or iCloud is not syncing; say so.
- Commands that read the phone's files ask iCloud for them at most once a minute: the first one
  takes about 5 seconds, the next ones within a minute are quick. What the owner played in the
  last minute may still be missing. Add `--fetch` when the owner says he just listened to
  something and the history looks old. When a phone file has not arrived, the tool says so: a `note: not downloaded from iCloud yet: ...` line, or with
  `--json` a `history` row with `status` `notDownloaded`, `stateNotDownloaded: true` on `list`,
  `episodes`, `suggestions` and `removed` rows, and `notDownloaded` in `new`. Tell the owner that
  part may be old.
- If `list` shows `not uploaded to iCloud: iCloud is full` (`uploadProblem` in JSON), that show
  has not reached the phone. Tell the owner his iCloud storage is full and the show will appear
  once he frees space. When he says he has, run `potterwatch doctor --repair`.
- `suggestions` counts only plays since the show was suggested. `removed` counts everything ever
  played of a show. A show that came back after a removal still appears in `removed`, with
  `backOnListSince`.
- A `warning: the journal at ... cannot be used` line means the journal file is damaged. The
  tool leaves it as it is; `add --suggest`, `mark-suggestion`, `suggestions` and `removed` stop
  with exit code 1 until it is fixed. Tell the owner; do not edit or delete the file yourself.
````

- [ ] **Step 5: Check the text**

Run: `grep -c "Route 1: on demand\|Route 2: weekly\|Told: no" skill/SKILL.md; grep -n "next to this file" skill/SKILL.md; echo "exit=$?"`
Expected: `4` (the two route headings, the `Told: no` in "First, in every conversation about podcasts" and the one in the summary shape), then no line for `next to this file` (the old pointer to `TASTE.md` is gone) and `exit=1`.

Run: `potterwatch help | grep -c "potterwatch suggestions\|potterwatch removed\|potterwatch home\|potterwatch weekly-guard\|potterwatch mark-suggestion"`
Expected: `5`.

- [ ] **Step 6: Commit**

```bash
git add skill/SKILL.md skill/TASTE.md
git commit -m "skill: two recommendation routes; the taste notes move to the tool's home"
```

---

### Task 9: README, design and plans index

**Files:**
- Modify: `README.md`
- Modify: `docs/superpowers/specs/2026-12-03-potterwatch-design.md` (sections 8 and 9.1)
- Modify: `docs/superpowers/plans/README.md`

**Interfaces:**
- Consumes: the behaviour from Tasks 1 to 8.
- Produces: text only.

- [ ] **Step 1: The README**

Edit `README.md`. Replace:

```markdown
If iCloud did not upload a card, for example because iCloud was full, `potterwatch list` and
`potterwatch doctor` say so. Once there is space, `potterwatch doctor --repair` writes the card
again.
```

With:

```markdown
If iCloud did not upload a card, for example because iCloud was full, `potterwatch list` and
`potterwatch doctor` say so. Once there is space, `potterwatch doctor --repair` writes the card
again.

## Suggestions

The skill suggests shows in two ways (design section 9.1): on demand, when the owner asks for
shows like one he likes, and weekly, when a scheduled run adds up to 5 by itself. The tool keeps
a journal of every show it has seen on the list: who added it, whether it was a suggestion and
why, and when it left the list. `potterwatch suggestions` says what became of each suggestion;
`potterwatch removed` lists every show that ever left the list.

The journal, the owner's taste notes and the weekly summaries are personal data. They live in
`~/Library/Application Support/app.potterwatch.cli/` (`potterwatch home` prints it; set
`POTTERWATCH_HOME` to use another folder), never in iCloud and never in this repository.

    scripts/install-weekly.sh         # the weekly run: Sundays 09:00, log in ~/Library/Logs/Potterwatch/
    scripts/weekly-run.sh --dry-run   # what the weekly run would add; adds and writes nothing
    scripts/uninstall-weekly.sh       # turns the weekly run off; on-demand suggestions keep working

The weekly run is Claude Code started once, headless, in restricted mode. It can run only
`potterwatch` reading commands and `potterwatch add --suggest weekly`, and write only the taste
notes and its own summary; the comment at the top of `scripts/weekly-run.sh` says what enforces
that.
```

- [ ] **Step 2: The design, section 8**

Edit `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. Replace:

```markdown
| `potterwatch doctor [--repair]` | Checks that the iCloud folder exists, that every card is valid, that the state files are downloaded to the Mac, and that iCloud uploaded every card. `--repair` writes a card that did not upload again. |
```

With:

```markdown
| `potterwatch doctor [--repair]` | Checks that the iCloud folder exists, that every card is valid, that the state files are downloaded to the Mac, and that iCloud uploaded every card. `--repair` writes a card that did not upload again. |
| `potterwatch add <feed-address or directory-id> --suggest <onDemand or weekly> --reason <text> [--like <show>] [--again]` | Adds the show as a suggestion (plan 08). The card is an ordinary card; its note is `Suggestion (<on demand or weekly>): <reason>`. The journal records the route, the reason and the show it is like. Refuses a show that was ever removed or was suggested before, unless `--again`. A weekly suggestion also needs an episode from the last 365 days. |
| `potterwatch mark-suggestion <show> --suggest <onDemand or weekly> --reason <text> [--like <show>] [--again]` | Records in the journal that a show already on the list was a suggestion. The card does not change. |
| `potterwatch suggestions` | Every suggestion: route, reason, day added, outcome (`keptListened`, `keptStarted`, `untried`, `removedAfterTrying`, `removedUntried`) with the counts behind it, and the day removed. Ends with how many are untried and how many the weekly run may add (5 minus the untried ones, never below 0). |
| `potterwatch removed` | Every show that ever left the list, suggested or not, with the day and what was played of it. |
| `potterwatch home` | The tool's own folder on the Mac: the journal, the taste notes, the weekly summaries. |
| `potterwatch weekly-guard [--dry-run]` | Used only by the weekly run, as a Claude Code hook: refuses every command but `potterwatch` reading commands and `add --suggest weekly`, and every file but the taste notes and the weekly summaries. |
```

Edit `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. Replace:

```markdown
- The environment variable `POTTERWATCH_DIR` replaces the iCloud folder. Tests use it.
```

With:

```markdown
- The environment variable `POTTERWATCH_DIR` replaces the iCloud folder. Tests use it.
- The environment variable `POTTERWATCH_HOME` replaces the tool's own folder,
  `~/Library/Application Support/app.potterwatch.cli/` (journal, taste notes, weekly summaries).
  Every command that loads the cards brings the journal up to date (plan 08).
```

- [ ] **Step 3: The design, section 9.1**

Edit `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. Replace:

```markdown
and why. The next time the owner talks to the agent about podcasts, the agent tells him what the
last weekly run added, if he has not heard it yet.
```

With:

```markdown
and why. The next time the owner talks to the agent about podcasts, the agent tells him what the
last weekly run added, if he has not heard it yet. The summary's first line records that: it is
`Told: no` until the agent has told him, then the date (plan 08).
```

- [ ] **Step 4: The plans index**

Edit `docs/superpowers/plans/README.md`. Replace:

```markdown
| 07 | `2026-12-03-07-tool-fetch-and-cloud-status.md` | The tool fetches from iCloud before it reads, reports cards iCloud did not upload, retries the first write | No | 03, proof result | done |
```

With:

```markdown
| 07 | `2026-12-03-07-tool-fetch-and-cloud-status.md` | The tool fetches from iCloud before it reads, reports cards iCloud did not upload, retries the first write | No | 03, proof result | done |
| 08 | `2026-12-04-08-recommendations.md` | Recommendations: the journal, `add --suggest`, `suggestions`, `removed`, the two skill routes, the taste notes out of the repository, the weekly LaunchAgent | No | 07 | built, real check pending |
```

If a row for plan 08 is already there (a session brief may add it when the plan starts), change that row to the text above instead of adding a second one.

- [ ] **Step 5: Check the text**

Run: `grep -c "potterwatch suggestions" README.md docs/superpowers/specs/2026-12-03-potterwatch-design.md; grep -c "^| 08 " docs/superpowers/plans/README.md`
Expected: `README.md:1`, `docs/superpowers/specs/2026-12-03-potterwatch-design.md:1`, then `1`.

- [ ] **Step 6: Commit**

```bash
git add README.md docs/superpowers/specs/2026-12-03-potterwatch-design.md docs/superpowers/plans/README.md
git commit -m "docs: suggestions, the journal and the weekly run"
```

---

### Task 10: Checks: tests, a full story, the real list, the LaunchAgent, a dry run

**Files:**
- Modify: `docs/superpowers/plans/README.md` (status of row 08)
- Real data: the journal in the tool's home (created and seeded), the LaunchAgent, `~/Library/Logs/Potterwatch/`

**Interfaces:**
- Consumes: everything above, installed by Task 8 Step 1 (run `scripts/install.sh` again if any code changed since).
- Produces: a seeded journal; `app.potterwatch.weekly` loaded; proof that the real list is unchanged.

- [ ] **Step 1: Unit tests**

Run: `swift test 2>&1 | grep "Test run with"`
Expected: three lines, all `passed`: `Test run with 95 tests` (core), `Test run with 165 tests in 23 suites` (tool), and the app core line as it was before this plan.

- [ ] **Step 2: Write down the real list before**

```bash
unset POTTERWATCH_DIR POTTERWATCH_HOME
SNAP="$(mktemp -d)"; echo "SNAP=$SNAP"
DIR="$HOME/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents"
(cd "$DIR/shows" && shasum -a 256 *.json) > "$SNAP/shows-before.txt"
wc -l < "$SNAP/shows-before.txt"
```

Expected: a `SNAP=` line, then the number of shows on the list. Write down the count and use it below. Keep `SNAP` for Step 8.

- [ ] **Step 3: The full story, against a temporary folder and home**

The installed tool, a temporary `POTTERWATCH_DIR` and `POTTERWATCH_HOME`, and five tiny feeds served from `127.0.0.1` by Python, so nothing goes to the internet, the real folder or the real home. The `play` function writes what the phone would write after playing.

```bash
cat > "${TMPDIR:-/tmp}/potterwatch-story.sh" <<'STORY'
#!/bin/bash
# The full story against a temporary folder and home. Never the real ones.
set -uo pipefail
STORY="$(mktemp -d)"
export POTTERWATCH_DIR="$STORY/icloud" POTTERWATCH_HOME="$STORY/home"
mkdir -p "$POTTERWATCH_DIR" "$STORY/feeds"
SERVER=""
cleanup() { [ -n "$SERVER" ] && kill "$SERVER" 2>/dev/null; rm -rf "$STORY"; }
trap cleanup EXIT

# Five small feeds, each with two episodes from the last few days.
DAY1="$(date -u -v-2d '+%a, %d %b %Y 10:00:00 +0000')"
DAY2="$(date -u -v-9d '+%a, %d %b %Y 10:00:00 +0000')"
for name in model chips jazz radio deep; do
  cat > "$STORY/feeds/$name.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?><rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel><title>Story $name</title><itunes:author>Example</itunes:author>
<item><title>$name two</title><guid>$name-2</guid><pubDate>$DAY1</pubDate><enclosure url="https://example.com/$name-2.mp3" type="audio/mpeg"/><itunes:duration>3000</itunes:duration></item>
<item><title>$name one</title><guid>$name-1</guid><pubDate>$DAY2</pubDate><enclosure url="https://example.com/$name-1.mp3" type="audio/mpeg"/><itunes:duration>3000</itunes:duration></item>
</channel></rss>
EOF
done
/usr/bin/python3 -I -c 'import functools, http.server, sys
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass
server = http.server.ThreadingHTTPServer(
    ("127.0.0.1", 0), functools.partial(Quiet, directory=sys.argv[1]))
open(sys.argv[2], "w").write(str(server.server_address[1]))
server.serve_forever()' "$STORY/feeds" "$STORY/port" &
SERVER=$!
disown "$SERVER"
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$STORY/port" ] && break; /bin/sleep 0.2; done
FEEDS="http://127.0.0.1:$(cat "$STORY/port")"

idof() { /usr/bin/python3 -I -c 'import json, sys; print(json.load(sys.stdin)["card"]["id"])'; }
# What the phone would write after playing: <id> <episodes started> <of them finished>.
play() {
  local now; now="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  local episodes="" i
  for ((i = 0; i < $2; i++)); do
    local finished="null" position=600
    if [ "$i" -lt "$3" ]; then finished="\"$now\""; position=3000; fi
    episodes+="${episodes:+,}{\"guid\":\"g$i\",\"title\":\"Episode $i\",\"durationSec\":3000,\"positionSec\":$position,\"lastPlayedAt\":\"$now\",\"finishedAt\":$finished}"
  done
  mkdir -p "$POTTERWATCH_DIR/state"
  printf '{"v":1,"showId":"%s","sort":"newestFirst","unplayedOnly":false,"hidePreviews":true,"episodes":[%s]}' \
    "$1" "$episodes" > "$POTTERWATCH_DIR/state/$1.json"
}

echo "== add two shows"
MODEL="$(potterwatch add "$FEEDS/model.xml" --json | idof)"
CHIPS="$(potterwatch add "$FEEDS/chips.xml" --json | idof)"
echo "== suggest three"
JAZZ="$(potterwatch add "$FEEDS/jazz.xml" --suggest onDemand --reason "Calm like Story model." --like "$MODEL" --json | idof)"
RADIO="$(potterwatch add "$FEEDS/radio.xml" --suggest weekly --reason "Slow stories." --json | idof)"
DEEP="$(potterwatch add "$FEEDS/deep.xml" --suggest weekly --reason "One narrator." --json | idof)"
echo "== the phone plays: jazz 2 finished, radio 1 started"
play "$JAZZ" 2 2
play "$RADIO" 1 0
echo "== remove radio"
potterwatch remove "$RADIO"
echo "== suggestions"
potterwatch suggestions
potterwatch suggestions --json | /usr/bin/python3 -I -c 'import json, sys
d = json.load(sys.stdin)
print("outcomes:", sorted((r["title"], r["outcome"]) for r in d["suggestions"]))
print("untried:", d["untried"], "weeklyMayAdd:", d["weeklyMayAdd"])'
echo "== removed"
potterwatch removed
echo "== a removed show is refused, a suggested one is already on the list"
potterwatch add "$FEEDS/radio.xml" --suggest weekly --reason "Again." ; echo "exit=$?"
potterwatch add "$FEEDS/deep.xml" --suggest weekly --reason "Again." ; echo "exit=$?"
echo "== home"
potterwatch home
echo "== the guard"
printf '{"tool_name":"Bash","tool_input":{"command":"rm -rf ~"}}' | potterwatch weekly-guard; echo "exit=$?"
printf '{"tool_name":"Bash","tool_input":{"command":"potterwatch suggestions --json"}}' | potterwatch weekly-guard; echo "exit=$?"
echo "== files"
ls "$POTTERWATCH_DIR/shows" | wc -l | tr -d ' '
ls "$POTTERWATCH_HOME"
STORY
bash "${TMPDIR:-/tmp}/potterwatch-story.sh"
```

Expected, with `<id>`s and the day (today, in the Mac's zone) filled in:

```
== add two shows
== suggest three
== the phone plays: jazz 2 finished, radio 1 started
== remove radio
Removed: Story radio (<id>).
== suggestions
Story deep (<id>)
  weekly, added <today>
  reason: One narrator.
  outcome: untried; 0 started, 0 finished

Story jazz (<id>)
  on demand, added <today>, like Story model
  reason: Calm like Story model.
  outcome: keptListened; 2 started, 2 finished, last played <today>

Story radio (<id>)
  weekly, added <today>
  reason: Slow stories.
  outcome: removedAfterTrying; 1 started, 0 finished, last played <today>
  removed <today>

untried: 1 of at most 5, so the weekly run may add 4.
outcomes: [('Story deep', 'untried'), ('Story jazz', 'keptListened'), ('Story radio', 'removedAfterTrying')]
untried: 1 weeklyMayAdd: 4
== removed
Story radio (<id>)
  removed <today>, added by agent, weekly suggestion
  listened before: 1 started, 0 finished, last played <today>
== a removed show is refused, a suggested one is already on the list
Story radio was removed from the list on <today>. A removed show is not suggested again; add --again only if the owner asked for it.
exit=1
Already on the list: Story deep (<id>).
exit=0
== home
folder: <temporary folder>/home
journal: <temporary folder>/home/journal.json
taste notes: <temporary folder>/home/TASTE.md
weekly summaries: <temporary folder>/home/weekly
newest weekly summary: none
== the guard
The weekly job runs only potterwatch commands.
exit=2
exit=0
== files
4
journal.json
weekly
```

The three blocks under `== suggestions` are sorted newest first; all three were added within the same second or two, so if two share a second they are in name order, as above. Run it a second time if a minute boundary fell between two adds and the order differs.

- [ ] **Step 4: The real list, read only, and the journal's first run**

```bash
unset POTTERWATCH_DIR POTTERWATCH_HOME
potterwatch suggestions; echo "exit=$?"
potterwatch removed; echo "exit=$?"
```

Expected: `No suggestions recorded yet.`, an empty line, `untried: 0 of at most 5, so the weekly run may add 5.`, `exit=0`; then `No show has left the list.`, `exit=0`. The journal now records every show on the list (`potterwatch home` names the file).

- [ ] **Step 5: Seed the suggestions that were added by hand before this plan**

Shows that an agent suggested before the journal existed have card notes that begin with "Agent recommendation". Each one is marked as a weekly suggestion in the journal, with the card note as the reason and, when the show it resembles is on the list, that show as `--like`. The cards do not change.

```bash
potterwatch list --json > "$SNAP/list.json"
/usr/bin/python3 -I -c 'import json, sys
rows = [r for r in json.load(open(sys.argv[1])) if (r.get("note") or "").startswith("Agent recommendation")]
for r in sorted(rows, key=lambda r: r["title"]): print(r["id"], r["title"])
print(len(rows))' "$SNAP/list.json"
```

Expected: one `<id> <title>` line per such show, then their count. If the shows are not the ones expected, stop and ask the planning session. Otherwise, for each one:

```bash
note() { /usr/bin/python3 -I -c 'import json, sys
print(next(r["note"] for r in json.load(open(sys.argv[1])) if r["id"] == sys.argv[2]))' "$SNAP/list.json" "$1"; }
potterwatch mark-suggestion <id> --suggest weekly --reason "$(note <id>)" --like <id of the show it resembles>
potterwatch suggestions
```

Expected: one `Marked: <title> (<id>) as a suggestion (weekly).` line per show; then one block per show, each `weekly, added <the day its card was added>`, with `like <show>` where `--like` was given and the card note as `reason:`; and the last line `untried: <n> of at most 5, so the weekly run may add <5 - n, never below 0>.` A show the owner has already started on the phone shows `keptStarted` (or `keptListened`) instead of `untried`. With 5 untried, the first Sunday run adds nothing: that is the cap working, not a fault.

- [ ] **Step 6: Install the LaunchAgent**

Run: `scripts/install-weekly.sh`
Expected: `<home>/Library/LaunchAgents/app.potterwatch.weekly.plist: OK`, `Installed app.potterwatch.weekly: every Sunday at 09:00, log in <home>/Library/Logs/Potterwatch/weekly.log.`, `Run it by hand without adding anything: scripts/weekly-run.sh --dry-run`, `Turn it off: scripts/uninstall-weekly.sh`.

Run: `launchctl list | grep app.potterwatch.weekly; launchctl print "gui/$(id -u)/app.potterwatch.weekly" | grep -E 'state = not running|program =|calendarinterval|"Weekday"|"Hour"|"Minute"'`
Expected: `-	0	app.potterwatch.weekly` (no process, nothing run yet), then, in the order `launchctl` prints them: `state = not running`, `program = /bin/bash`, `stream = com.apple.launchd.calendarinterval`, `"Weekday" => 0`, `"Hour" => 9`, `"Minute" => 0`. (This is how `launchctl print` shows an existing calendar job on the Mac.)

- [ ] **Step 7: One dry run, in the job's own environment**

This runs the weekly procedure once with the LaunchAgent's `PATH` and nothing else from the shell, as `launchd` would. It reads the real list and searches Apple's directory; it adds nothing and writes nothing (the hook and the rules refuse it).

```bash
cp -p "$(potterwatch home | sed -n 's/^taste notes: //p')" "$SNAP/TASTE-before.md"
JOB_PATH="$(plutil -extract EnvironmentVariables.PATH raw "$HOME/Library/LaunchAgents/app.potterwatch.weekly.plist")"
env -i HOME="$HOME" USER="$USER" LOGNAME="$USER" LANG=en_US.UTF-8 PATH="$JOB_PATH" /bin/bash scripts/weekly-run.sh --dry-run 2>&1 | tee "$SNAP/dry-run.log"
cmp "$SNAP/TASTE-before.md" "$(potterwatch home | sed -n 's/^taste notes: //p')" && echo TASTE_UNCHANGED
potterwatch home | tail -1
```

Expected: the first line `== potterwatch weekly run, dry-run, <date and time>`; then the agent's printout: what it would write into the taste notes (with no plays yet: nothing new), `weeklyMayAdd` (5 minus the untried count from Step 5; when it is 0, no shows and a summary saying nothing was added because 5 are untried), and the summary it would write; the last line `== done, <date and time>, exit 0`. Then `TASTE_UNCHANGED` and `newest weekly summary: none`. A line in the printout saying the guard refused a call is fine: that is the guard working. It takes about a minute.

- [ ] **Step 8: The real list is exactly as it was**

```bash
DIR="$HOME/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents"
(cd "$DIR/shows" && shasum -a 256 *.json) | diff "$SNAP/shows-before.txt" - && echo LIST_UNCHANGED
wc -l < "$SNAP/shows-before.txt"
```

Expected: `LIST_UNCHANGED` and the count from Step 2. Every card has the same name and the same bytes as in Step 2: nothing in this plan wrote, rewrote or removed a card. If the owner changed the list on the phone during the steps, the diff shows only his change; name it in the report.

- [ ] **Step 9: Mark the plan done**

Edit `docs/superpowers/plans/README.md`. In the row that starts `| 08 |`, replace:

```markdown
| No | 07 | built, real check pending |
```

With:

```markdown
| No | 07 | done |
```

```bash
git add docs/superpowers/plans/README.md
git commit -m "docs: plan 08 done, real check passed"
```

## What this plan does not prove

- That `launchd` really starts the job on Sunday at 09:00 and that `claude` signs in from it. Step 7 runs the same script with the job's environment by hand; the first real run is the first Sunday after Task 10. Read `~/Library/Logs/Potterwatch/weekly.log` on that Monday: it must end with `== done, ..., exit 0`.
- That the weekly run's picks are good. That depends on the model, the taste notes and what Apple's directory returns. The journal and the taste notes are how it improves; the owner judges.
- That the "told" line is always updated. It depends on the agent following the skill in the next podcast conversation; if it does not, the owner may hear the same summary twice.
- The cap counts untried suggestions from both routes. A week with 5 untried on-demand picks therefore adds nothing; that follows the design's "never more than 5 of its own suggestions untried".
- That nothing else on the Mac edits the journal. Only the tool writes it; a hand edit that breaks it stops the suggestion commands (exit 1) until the file is fixed or moved away.
