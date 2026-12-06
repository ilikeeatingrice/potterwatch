# Tool Fetch and Cloud Status Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the `potterwatch` tool safe on the real iCloud folder: it asks iCloud for the phone's files before it reads them, never reads a placeholder, says when an answer may be old, reports cards that iCloud did not upload ("iCloud is full"), can write such a card again with `doctor --repair`, asks iCloud with `brctl` at most once a minute unless told `--fetch`, and retries a write that fails with `EDEADLK`.

**Architecture:** `PotterwatchCore` gains `CloudFileStatus` (the contract API: upload problem, downloaded or not, request a download) and a small `CloudStatusReader` seam that `CardStore` uses to skip placeholders and to report upload problems. `CardStore` retries `EDEADLK` writes through an injectable writer and pause. `PotterwatchCLI` gains a `CloudAccess` protocol on `CLIEnvironment`: `fetch(folder, force:)` plus a `status` reader. The real one, `ICloudAccess`, runs `brctl monitor -t 5 iCloud.app.potterwatch.player` as a short subprocess, unless its last run ended less than 60 s ago (an empty marker file under `~/Library/Caches/app.potterwatch.cli/`) and the command has no `--fetch`. Then, every time, it asks for each placeholder with `startDownloadingUbiquitousItem`, waiting a bounded time. `POTTERWATCH_DIR` runs and the default in tests use `LocalFolderAccess`, which fetches nothing. Tests inject `FakeCloud`. All new JSON fields are optionals, so the output is byte for byte the same as today when nothing is wrong.

**Tech Stack:** Swift 6 (language mode 6, swift-tools-version 6.0), Foundation, `PotterwatchCore` and `PotterwatchCLI` from plans 02 and 03, Swift Testing, `/usr/bin/brctl`, bash.

**Spec:** `docs/superpowers/specs/2026-12-03-potterwatch-design.md` (sections 8 and 11), `docs/proof-result.md` ("Notes", "When iCloud is full", "What the Mac tool must do before it reads"), `docs/superpowers/plans/app-architecture.md` (sections 1, 4 and 7).

**Depends on:** plans 02 and 03 are done (`swift test` passes 128 tests). This plan uses, with exactly these names: `PotterwatchFolder`, `CardStore`, `CardProblem`, `FolderUnavailable`, `InvalidShowID`, `ShowCard`, `ShowState`, `EpisodeState`, `ShowID`, `PotterwatchJSON`, `ScriptedTransport`, `HTTPResponse`, `CLIEnvironment`, `CLIResult`, `CLI.run`, `CLI.emit`, `CLI.openStore`, `CLI.resolveShow`, `Arguments`, `ArgumentError`, `Format`, the JSON types `CLI.ListRow`, `CLI.EpisodeRow`, `CLI.NewOutput`, `CLI.HistoryRow`, `CLI.DoctorOutput`, and the test helpers `World`, `makeWorld`, `feedResponse`, `FeedItem`, `tempFolder`, `date`.

## Contract changes this plan needs

None. `CloudUploadProblem` and `CloudFileStatus` are built with exactly the names and signatures in `app-architecture.md` section 4:

```swift
public enum CloudUploadProblem: Equatable, Sendable { case quotaExceeded, other(String) }
public enum CloudFileStatus {
    public static func uploadProblem(at url: URL) -> CloudUploadProblem?
    public static func isDownloaded(at url: URL) -> Bool
    public static func requestDownload(at url: URL) throws
}
```

Additions only (no existing name or signature changes; the contract does not need editing, but plans 04 and 05 may use them):

- `public struct CloudStatusReader: Sendable { isDownloaded: @Sendable (URL) -> Bool; uploadProblem: @Sendable (URL) -> CloudUploadProblem?; static let live }` in `PotterwatchCore`.
- `CardStore.init(folder: PotterwatchFolder, status: CloudStatusReader = .live)` replaces `init(folder:)`; every existing call `CardStore(folder:)` still compiles.
- `CardStore.status`, `CardStore.notDownloaded() -> (cards: [String], states: [String])`, `CardStore.cardUploadProblems() -> [String: CloudUploadProblem]`, `CardStore.rewriteCard(id:) throws -> Bool`, `CardStore.writeAttempts`, `CardStore.writeRetryPause`.
- `CardStore.loadCards()`, `loadStates()`, `card(id:)` and `state(id:)` now skip a placeholder instead of reading it. Their signatures do not change.

## Global Constraints

- Only Apple system frameworks. No new dependency. `Package.swift` does not change.
- Tests never use the network, never touch the real iCloud folder, and never sleep for real: every wait goes through an injected `sleep` or `pause`, every clock through an injected `now`, and every iCloud answer through `CloudStatusReader` or `CloudAccess`. The freshness marker in tests is a path in a temporary folder, never the real caches directory.
- Existing behaviour and existing expected output stay exactly as they are when nothing is wrong. No existing test is edited. `Tests/PotterwatchCLITests/Support.swift` only gains a parameter with a default and a new class, so every existing call still compiles.
- New JSON fields are optionals. Swift's synthesized `Codable` leaves a `nil` optional out of the output, so `--json` output with nothing wrong is byte for byte what it is today. A test checks this for every changed command.
- JSON top-level shapes do not change: `list`, `episodes` and `history` stay arrays; `new` and `doctor` stay objects. Therefore:
  - `list` and `episodes` mark a row with `stateNotDownloaded: true`.
  - `history` adds one row per show whose state file has not arrived, with `status` `"notDownloaded"`, `guid` and `title` `""`, `positionSec` 0.
  - `new` gains `notDownloaded: [String]` (show ids). `doctor` gains `notDownloaded`, `notUploaded`, `rewritten`.
  - Known gap: `list --json` cannot name a card that is itself still a placeholder (there is no title or date to put in a row). The text note names it by id, and `doctor --json` lists it under `notDownloaded`.
- The one-line note goes to stderr, after any existing `warning:` lines, in exactly this form:
  `note: not downloaded from iCloud yet: <names>. This answer may be old; run the command again in a minute.`
  `<names>` are show titles, or `show <id>` when the card is not here either.
- Constants, each defined once:
  - `ICloudAccess.monitorSeconds = 5` (passed to `brctl monitor -t`).
  - `ICloudAccess.monitorGrace = 1 s` (brctl is stopped by the tool if still running after 5 + 1 s; then SIGKILL after 1 more second). The brief asked for a wait of at most 5 s; `brctl monitor -t 5` itself takes about 5.09 s before it stops, so a hard cap of exactly 5 s would kill it on every run. The grace lets it stop by itself; the cap is 6 s.
  - `ICloudAccess.downloadWait = 3 s` (longest wait for placeholders after the monitor), checked every `ICloudAccess.pollInterval = 100 ms`.
  - `ICloudAccess.freshFor = 60` seconds: after a monitor run, later commands skip the monitor step for this long. The placeholder step (download requests and the bounded wait) still runs every time. `--fetch` (a global flag) forces the monitor step inside the window.
  - `ICloudAccess.defaultMarker = ~/Library/Caches/app.potterwatch.cli/last-fetch`: an empty file whose modification time is the end of the last monitor run. Created on demand, never inside the iCloud folder or the repository. If it cannot be written, the tool simply runs the monitor every time. It is the tool's normal cache; nothing removes it.
  - `CardStore.writeAttempts = 5` tries in all, `CardStore.writeRetryPause = 1.0` s between tries (at most 4 s added).
  - Longest added time for a reading command: 5 + 1 + 3 = 9 s. The first reading command (or one with `--fetch`) adds about 5 s. Later commands within 60 s add only the placeholder wait: nothing when no file is waiting, at most 3 s. A trial build of this plan's code on the real, empty folder on 2026-12-03: `doctor` 5.26 s, then `list` 0.01 s and `history` 0.02 s, then `history --fetch` 5.12 s.
- Facts about `brctl` on this Mac (macOS 27.2.1), checked with `brctl help` and trial runs: `monitor [options] [<container> ...]`; `-t` is "amount of time in seconds to run the query, the query will stop after the specified time"; `-i` is "dump changes incrementally". `brctl monitor -t 5 iCloud.app.potterwatch.player` ran 5.09 s and **exited with status 1** after "Stopping the query since the timeout has elapsed", so the tool ignores brctl's exit status. `brctl help` does not list `download` (the man page does); this plan uses `FileManager.startDownloadingUbiquitousItem` instead.
- Facts about placeholders on this Mac, checked on other iCloud Drive files with a plain unsigned program: a placeholder has the `dataless` file flag (`SF_DATALESS`), `isUbiquitousItem == true` and `ubiquitousItemDownloadingStatus == .notDownloaded`. A plain temporary file and a missing file give `nil` for all three resource values. `startDownloadingUbiquitousItem` on a plain file throws Cocoa error 512 ("No valid file provider found"), so `requestDownload` skips files that are not in iCloud.
- Quota errors: `NSFileProviderErrorDomain` is defined in the FileProvider framework, not Foundation; `NSFileProviderError.Code.insufficientQuota` is -1003. The core spells the domain out as a string and a test checks it against the framework. `NSUbiquitousFileNotUploadedDueToQuotaError` is 4354 in `NSCocoaErrorDomain`.
- The tool never writes into `state/`. `doctor --repair` rewrites cards only.
- Nothing the tool starts keeps running after the command ends.
- Some sandboxes make `NSFileCoordinator` fail with Cocoa error 512 (`deviations-02-03.md`). The new `CardStore` and CLI tests write files through it, so run `swift test` outside that sandbox.
- `swift test` prints two summary lines, one per test target. Before this plan: `Test run with 70 tests` (core) and `Test run with 58 tests` (tool), 128 in all. After: 87 and 93, 180 in all.
- Run all commands from the repository root. Only Task 7 touches the real iCloud folder.

## File map

| File | Responsibility |
| --- | --- |
| `Sources/PotterwatchCore/CloudFileStatus.swift` (new) | `CloudUploadProblem`, `CloudFileStatus`: upload error, download status, download request; pure classifiers |
| `Sources/PotterwatchCore/CardStore.swift` | `CloudStatusReader`; skip placeholders; `notDownloaded()`, `cardUploadProblems()`, `rewriteCard(id:)`; retry `EDEADLK` |
| `Sources/PotterwatchCLI/CloudAccess.swift` (new) | `CloudAccess` protocol, `LocalFolderAccess`, `ICloudAccess` (brctl at most once a minute + bounded download wait), `CLIEnvironment.cloudAccess(environment:)` |
| `Sources/PotterwatchCLI/CLI.swift` | `CLIEnvironment.cloud`; `openFetchedStore`, `notDownloadedNote`, `lines`, `Format.upload`; `--repair` check; usage lines for `--repair` and `--fetch` |
| `Sources/PotterwatchCLI/Arguments.swift` | The `--fetch` and `--repair` flags |
| `Sources/PotterwatchCLI/ListCommands.swift` | `list` fetches first, marks missing state files and upload problems |
| `Sources/PotterwatchCLI/ListeningCommands.swift` | `episodes`, `new`, `history` fetch first and say what is missing; `doctor` fetches, reports, repairs |
| `Sources/potterwatch/main.swift` | Picks `ICloudAccess` or `LocalFolderAccess` |
| `Tests/PotterwatchCoreTests/CloudFileStatusTests.swift` (new) | 8 tests |
| `Tests/PotterwatchCoreTests/CardStoreCloudTests.swift` (new) | 9 tests |
| `Tests/PotterwatchCLITests/Support.swift` | `makeWorld(cloud:)`, `FakeCloud` |
| `Tests/PotterwatchCLITests/CloudAccessTests.swift` (new) | 13 tests |
| `Tests/PotterwatchCLITests/FetchBeforeReadTests.swift` (new) | 12 tests |
| `Tests/PotterwatchCLITests/UploadProblemTests.swift` (new) | 10 tests |
| `skill/SKILL.md`, `README.md`, design doc section 8 and 11, `docs/superpowers/plans/README.md` | Text |

---

### Task 1: `CloudFileStatus` in the core

**Files:**
- Create: `Sources/PotterwatchCore/CloudFileStatus.swift`
- Test: `Tests/PotterwatchCoreTests/CloudFileStatusTests.swift`

**Interfaces:**
- Consumes: Foundation only (`URLResourceValues.isUbiquitousItem`, `.ubiquitousItemDownloadingStatus`, `.ubiquitousItemUploadingError`, `FileManager.startDownloadingUbiquitousItem(at:)`, `NSError.underlyingErrors`, `lstat`, `SF_DATALESS`).
- Produces:
  - `public enum CloudUploadProblem: Equatable, Sendable { case quotaExceeded, other(String) }`
  - `public enum CloudFileStatus` with `public static func uploadProblem(at url: URL) -> CloudUploadProblem?`, `public static func isDownloaded(at url: URL) -> Bool`, `public static func requestDownload(at url: URL) throws`
  - Internal, for tests and for `CardStore`: `static func uploadProblem(from error: NSError) -> CloudUploadProblem`, `static func isDownloaded(isUbiquitous: Bool?, status: URLUbiquitousItemDownloadingStatus?, isDataless: Bool) -> Bool`, `static func errorChain(_ error: NSError, maxDepth: Int = 4) -> [NSError]`, `static func isDataless(_ url: URL) -> Bool`, `static let fileProviderErrorDomain = "NSFileProviderErrorDomain"`, `static let fileProviderQuotaCode = -1003`

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCoreTests/CloudFileStatusTests.swift` (new)

```swift
import FileProvider
import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct CloudFileStatusTests {
    @Test func theSpelledOutDomainAndCodeMatchTheFileProviderFramework() {
        #expect(CloudFileStatus.fileProviderErrorDomain == NSFileProviderErrorDomain)
        #expect(CloudFileStatus.fileProviderQuotaCode
            == NSFileProviderError.Code.insufficientQuota.rawValue)
    }

    @Test func fileProviderQuotaErrorIsICloudFull() {
        let error = NSError(domain: "NSFileProviderErrorDomain", code: -1003, userInfo: [
            NSLocalizedDescriptionKey: "You don't have enough quota to upload this item.",
        ])
        #expect(CloudFileStatus.uploadProblem(from: error) == .quotaExceeded)
    }

    @Test func cocoaQuotaErrorIsICloudFull() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileNotUploadedDueToQuotaError)
        #expect(CloudFileStatus.uploadProblem(from: error) == .quotaExceeded)
    }

    @Test func aQuotaErrorUnderAnotherErrorIsICloudFull() {
        let quota = NSError(domain: "NSFileProviderErrorDomain", code: -1003)
        let outer = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                            userInfo: [NSUnderlyingErrorKey: quota])
        #expect(CloudFileStatus.uploadProblem(from: outer) == .quotaExceeded)
    }

    @Test func anyOtherErrorKeepsItsDescription() {
        let error = NSError(domain: "NSFileProviderErrorDomain", code: -1004, userInfo: [
            NSLocalizedDescriptionKey: "The server is unreachable.",
        ])
        #expect(CloudFileStatus.uploadProblem(from: error) == .other("The server is unreachable."))
    }

    @Test func onlyAPlaceholderCountsAsNotDownloaded() {
        #expect(!CloudFileStatus.isDownloaded(isUbiquitous: true, status: .notDownloaded, isDataless: false))
        #expect(!CloudFileStatus.isDownloaded(isUbiquitous: true, status: .current, isDataless: true))
        #expect(!CloudFileStatus.isDownloaded(isUbiquitous: nil, status: nil, isDataless: true))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: true, status: .current, isDataless: false))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: true, status: .downloaded, isDataless: false))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: true, status: nil, isDataless: false))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: nil, status: nil, isDataless: false))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: false, status: .notDownloaded, isDataless: false))
    }

    @Test func aPlainFileIsDownloadedWithNoUploadProblem() throws {
        let file = try tempFolder().appendingPathComponent("plain.json")
        try Data("{}".utf8).write(to: file)
        #expect(CloudFileStatus.isDownloaded(at: file))
        #expect(CloudFileStatus.uploadProblem(at: file) == nil)
        #expect(!CloudFileStatus.isDataless(file))
        try CloudFileStatus.requestDownload(at: file)
    }

    @Test func aMissingFileIsNotAPlaceholder() throws {
        let file = try tempFolder().appendingPathComponent("missing.json")
        #expect(CloudFileStatus.isDownloaded(at: file))
        #expect(CloudFileStatus.uploadProblem(at: file) == nil)
        try CloudFileStatus.requestDownload(at: file)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CloudFileStatusTests 2>&1 | grep -E "error:" | head -5`
Expected: a build error, `cannot find 'CloudFileStatus' in scope`.

- [ ] **Step 3: Write the implementation**

File: `Sources/PotterwatchCore/CloudFileStatus.swift` (new)

```swift
import Foundation

/// Why iCloud did not upload a file that this device wrote.
public enum CloudUploadProblem: Equatable, Sendable {
    /// The iCloud account has no free space.
    case quotaExceeded
    /// Any other upload error, with the system's description of it.
    case other(String)
}

/// What iCloud says about one file. A file that is not in iCloud at all (a plain folder, as in
/// tests and with `POTTERWATCH_DIR`) counts as downloaded with no upload problem.
public enum CloudFileStatus {
    /// `NSFileProviderErrorDomain` from the FileProvider framework, spelled out here so the core
    /// links only Foundation. A test checks that the two are equal.
    static let fileProviderErrorDomain = "NSFileProviderErrorDomain"
    /// `NSFileProviderError.Code.insufficientQuota`: "You don't have enough quota to upload this item."
    static let fileProviderQuotaCode = -1003

    public static func uploadProblem(at url: URL) -> CloudUploadProblem? {
        guard let values = try? url.resourceValues(
            forKeys: [.isUbiquitousItemKey, .ubiquitousItemUploadingErrorKey]),
            values.isUbiquitousItem == true,
            let error = values.ubiquitousItemUploadingError
        else { return nil }
        return uploadProblem(from: error)
    }

    public static func isDownloaded(at url: URL) -> Bool {
        let values = try? url.resourceValues(
            forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        return isDownloaded(
            isUbiquitous: values?.isUbiquitousItem,
            status: values?.ubiquitousItemDownloadingStatus,
            isDataless: isDataless(url))
    }

    /// Asks iCloud to bring the file's content to this device. Returns at once; the download
    /// runs in the system. Does nothing for a file that is not in iCloud.
    public static func requestDownload(at url: URL) throws {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey])
        guard values?.isUbiquitousItem == true else { return }
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
    }

    // MARK: Pure parts, tested without iCloud

    /// The quota case covers `NSFileProviderErrorDomain` -1003 and Cocoa's
    /// `NSUbiquitousFileNotUploadedDueToQuotaError`, on the error itself or on any error under it.
    static func uploadProblem(from error: NSError) -> CloudUploadProblem {
        let isQuota = errorChain(error).contains { item in
            (item.domain == fileProviderErrorDomain && item.code == fileProviderQuotaCode)
                || (item.domain == NSCocoaErrorDomain
                    && item.code == NSUbiquitousFileNotUploadedDueToQuotaError)
        }
        return isQuota ? .quotaExceeded : .other(error.localizedDescription)
    }

    /// A dataless file (a placeholder) is never downloaded. Otherwise only an iCloud item whose
    /// status is "not downloaded" counts as missing; an older local copy can still be read.
    static func isDownloaded(
        isUbiquitous: Bool?, status: URLUbiquitousItemDownloadingStatus?, isDataless: Bool
    ) -> Bool {
        if isDataless { return false }
        guard isUbiquitous == true else { return true }
        return status != .notDownloaded
    }

    /// The error and every error under it (`NSUnderlyingErrorKey` and multiple underlying
    /// errors), at most `maxDepth` levels down.
    static func errorChain(_ error: NSError, maxDepth: Int = 4) -> [NSError] {
        guard maxDepth > 0 else { return [error] }
        return [error] + error.underlyingErrors.flatMap {
            errorChain($0 as NSError, maxDepth: maxDepth - 1)
        }
    }

    /// The `dataless` file flag that macOS sets on a placeholder. Reading such a file from a
    /// plain program fails with "Resource deadlock avoided" (see docs/proof-result.md).
    static func isDataless(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_DATALESS) != 0
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter CloudFileStatusTests 2>&1 | grep "Test run with"`
Expected: `Test run with 8 tests in 1 suite passed`.

Run: `xcrun --sdk iphoneos --show-sdk-path >/dev/null && swiftc -swift-version 6 -typecheck -target arm64-apple-ios26.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -module-name PotterwatchCore Sources/PotterwatchCore/*.swift && echo IOS_OK`
Expected: `IOS_OK` (the app will use this file too).

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCore/CloudFileStatus.swift Tests/PotterwatchCoreTests/CloudFileStatusTests.swift
git commit -m "feat(core): CloudFileStatus reads iCloud upload and download state"
```

---

### Task 2: The card store skips placeholders, reports upload problems, retries `EDEADLK`

**Files:**
- Modify: `Sources/PotterwatchCore/CardStore.swift` (everything from `public struct CardStore: Sendable {` to the end)
- Test: `Tests/PotterwatchCoreTests/CardStoreCloudTests.swift`

**Interfaces:**
- Consumes: `CloudFileStatus`, `CloudUploadProblem` from Task 1, and the internal `CloudFileStatus.errorChain` (same module).
- Produces:
  - `public struct CloudStatusReader: Sendable { public var isDownloaded: @Sendable (URL) -> Bool; public var uploadProblem: @Sendable (URL) -> CloudUploadProblem?; public init(isDownloaded:uploadProblem:); public static let live }`
  - `CardStore`: `public static let writeAttempts = 5`, `public static let writeRetryPause: TimeInterval = 1.0`, `public let status: CloudStatusReader`, `public init(folder: PotterwatchFolder, status: CloudStatusReader = .live)`, internal `init(folder:status:writeFile:pause:)` with `writeFile: @Sendable (Data, URL) throws -> Void` and `pause: @Sendable (TimeInterval) -> Void`, `public func notDownloaded() -> (cards: [String], states: [String])`, `public func cardUploadProblems() -> [String: CloudUploadProblem]`, `public func rewriteCard(id: String) throws -> Bool`, internal `static func isResourceDeadlock(_ error: Error) -> Bool`
  - Unchanged signatures, new behaviour: `loadCards()`, `loadStates()`, `card(id:)`, `state(id:)` skip a file whose `status.isDownloaded` is false. `write(_:)` retries `EDEADLK` only. `PotterwatchFolder`, `CardProblem`, `FolderUnavailable`, `InvalidShowID`, `removeCard(id:)` do not change.

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCoreTests/CardStoreCloudTests.swift` (new)

```swift
import Foundation
import Testing
@testable import PotterwatchCore

/// Counts calls from the store's seams. The store calls them on the test's own thread.
private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _writes = 0
    private var _pauses: [TimeInterval] = []
    var writes: Int { lock.withLock { _writes } }
    var pauses: [TimeInterval] { lock.withLock { _pauses } }
    /// Returns the number of this write, starting at 1.
    func countWrite() -> Int { lock.withLock { _writes += 1; return _writes } }
    func countPause(_ seconds: TimeInterval) { lock.withLock { _pauses.append(seconds) } }
}

private let deadlock = NSError(
    domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
    userInfo: [NSUnderlyingErrorKey: POSIXError(.EDEADLK) as NSError])

/// "state/aaaaaaaaaaaa.json" for a file in the Potterwatch folder.
private func relative(_ url: URL) -> String {
    url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
}

/// A status where the files named (relative paths) are placeholders or carry an upload problem.
private func fakeStatus(
    placeholders: Set<String> = [], uploadProblems: [String: CloudUploadProblem] = [:]
) -> CloudStatusReader {
    CloudStatusReader(
        isDownloaded: { !placeholders.contains(relative($0)) },
        uploadProblem: { uploadProblems[relative($0)] })
}

private func card(_ id: String, title: String) -> ShowCard {
    ShowCard(id: id, feedUrl: "https://example.com/\(id).xml", title: title,
             addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent)
}

@Suite struct CardStoreCloudTests {
    @Test func aPlaceholderStateFileIsSkippedAndNamed() throws {
        let root = try tempFolder()
        let writer = CardStore(folder: PotterwatchFolder(root: root))
        try writer.write(ShowState(showId: "aaaaaaaaaaaa", sort: .newestFirst))
        try writer.write(ShowState(showId: "bbbbbbbbbbbb", sort: .newestFirst))

        let store = CardStore(
            folder: PotterwatchFolder(root: root),
            status: fakeStatus(placeholders: ["state/bbbbbbbbbbbb.json"]))
        let loaded = try store.loadStates()
        #expect(loaded.states.map(\.showId) == ["aaaaaaaaaaaa"])
        #expect(loaded.problems.isEmpty)
        #expect(store.state(id: "bbbbbbbbbbbb") == nil)
        #expect(store.notDownloaded().states == ["bbbbbbbbbbbb"])
        #expect(store.notDownloaded().cards.isEmpty)
    }

    @Test func aPlaceholderCardIsSkippedAndNamed() throws {
        let root = try tempFolder()
        let writer = CardStore(folder: PotterwatchFolder(root: root))
        try writer.write(card("aaaaaaaaaaaa", title: "Here"))
        try writer.write(card("cccccccccccc", title: "Still in iCloud"))

        let store = CardStore(
            folder: PotterwatchFolder(root: root),
            status: fakeStatus(placeholders: ["shows/cccccccccccc.json"]))
        #expect(try store.loadCards().cards.map(\.title) == ["Here"])
        #expect(store.card(id: "cccccccccccc") == nil)
        #expect(store.notDownloaded().cards == ["cccccccccccc"])
    }

    @Test func aPlainFolderHasNothingWaiting() throws {
        let store = CardStore(folder: PotterwatchFolder(root: try tempFolder()))
        try store.write(card("aaaaaaaaaaaa", title: "Here"))
        #expect(store.notDownloaded().cards.isEmpty)
        #expect(store.notDownloaded().states.isEmpty)
        #expect(store.cardUploadProblems().isEmpty)
    }

    @Test func cardUploadProblemsAreKeyedByShowId() throws {
        let root = try tempFolder()
        let writer = CardStore(folder: PotterwatchFolder(root: root))
        try writer.write(card("aaaaaaaaaaaa", title: "Stuck"))
        try writer.write(card("bbbbbbbbbbbb", title: "Fine"))

        let store = CardStore(
            folder: PotterwatchFolder(root: root),
            status: fakeStatus(uploadProblems: ["shows/aaaaaaaaaaaa.json": .quotaExceeded]))
        #expect(store.cardUploadProblems() == ["aaaaaaaaaaaa": .quotaExceeded])
    }

    @Test func rewriteCardWritesTheSameBytesAsANewFile() throws {
        let store = CardStore(folder: PotterwatchFolder(root: try tempFolder()))
        try store.write(card("aaaaaaaaaaaa", title: "Stuck"))
        let url = store.folder.shows.appendingPathComponent("aaaaaaaaaaaa.json")
        let before = try Data(contentsOf: url)
        let inodeBefore = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber]
            as? Int

        #expect(try store.rewriteCard(id: "aaaaaaaaaaaa"))
        let inodeAfter = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber]
            as? Int
        #expect(try Data(contentsOf: url) == before)
        #expect(inodeAfter != inodeBefore)
        #expect(try store.rewriteCard(id: "bbbbbbbbbbbb") == false)
    }

    @Test func aDeadlockedWriteIsTriedAgainUntilItWorks() throws {
        let recorder = Recorder()
        let store = CardStore(
            folder: PotterwatchFolder(root: try tempFolder()), status: .live,
            writeFile: { data, url in
                if recorder.countWrite() <= 2 { throw deadlock }
                try data.write(to: url, options: .atomic)
            },
            pause: { recorder.countPause($0) })
        try store.write(card("aaaaaaaaaaaa", title: "Saved"))
        #expect(recorder.writes == 3)
        #expect(recorder.pauses == [1.0, 1.0])
        #expect(store.card(id: "aaaaaaaaaaaa")?.title == "Saved")
    }

    @Test func otherWriteErrorsAreNotTriedAgain() throws {
        let recorder = Recorder()
        let store = CardStore(
            folder: PotterwatchFolder(root: try tempFolder()), status: .live,
            writeFile: { _, _ in _ = recorder.countWrite(); throw POSIXError(.EACCES) },
            pause: { recorder.countPause($0) })
        #expect(throws: POSIXError(.EACCES)) {
            try store.write(card("aaaaaaaaaaaa", title: "Never"))
        }
        #expect(recorder.writes == 1)
        #expect(recorder.pauses.isEmpty)
    }

    @Test func aWriteThatKeepsDeadlockingGivesUpAfterFiveTries() throws {
        let recorder = Recorder()
        let store = CardStore(
            folder: PotterwatchFolder(root: try tempFolder()), status: .live,
            writeFile: { _, _ in _ = recorder.countWrite(); throw deadlock },
            pause: { recorder.countPause($0) })
        let error = #expect(throws: (any Error).self) {
            try store.write(card("aaaaaaaaaaaa", title: "Never"))
        }
        #expect(CardStore.isResourceDeadlock(try #require(error)))
        #expect(recorder.writes == CardStore.writeAttempts)
        #expect(recorder.pauses == Array(repeating: CardStore.writeRetryPause, count: 4))
    }

    @Test func isResourceDeadlockLooksUnderTheError() {
        #expect(CardStore.isResourceDeadlock(POSIXError(.EDEADLK)))
        #expect(CardStore.isResourceDeadlock(deadlock))
        #expect(!CardStore.isResourceDeadlock(POSIXError(.EACCES)))
        #expect(!CardStore.isResourceDeadlock(NSError(domain: "NSFileProviderErrorDomain", code: -1003)))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CardStoreCloudTests 2>&1 | grep -E "error:" | head -5`
Expected: build errors such as `cannot find 'CloudStatusReader' in scope`.

- [ ] **Step 3: Replace the card store**

Everything above the line `public struct CardStore: Sendable {` (`PotterwatchFolder`, `CardProblem`, `FolderUnavailable`, `InvalidShowID`, `VersionProbe`) stays as it is.

Edit `Sources/PotterwatchCore/CardStore.swift`. Replace from the line `public struct CardStore: Sendable {` to the end of the file with:

```swift
/// How the store learns a file's iCloud status. The tool's tests replace it with a fake.
public struct CloudStatusReader: Sendable {
    public var isDownloaded: @Sendable (URL) -> Bool
    public var uploadProblem: @Sendable (URL) -> CloudUploadProblem?

    public init(
        isDownloaded: @escaping @Sendable (URL) -> Bool,
        uploadProblem: @escaping @Sendable (URL) -> CloudUploadProblem?
    ) {
        self.isDownloaded = isDownloaded
        self.uploadProblem = uploadProblem
    }

    /// The real answers, from `CloudFileStatus`.
    public static let live = CloudStatusReader(
        isDownloaded: { CloudFileStatus.isDownloaded(at: $0) },
        uploadProblem: { CloudFileStatus.uploadProblem(at: $0) })
}

public struct CardStore: Sendable {
    /// A write that fails with `EDEADLK` ("Resource deadlock avoided") is tried this many times
    /// in all. The iCloud proof saw it on the first write into a new folder.
    public static let writeAttempts = 5
    /// Seconds between two tries of such a write.
    public static let writeRetryPause: TimeInterval = 1.0

    public let folder: PotterwatchFolder
    public let status: CloudStatusReader
    let writeFile: @Sendable (Data, URL) throws -> Void
    let pause: @Sendable (TimeInterval) -> Void

    public init(folder: PotterwatchFolder, status: CloudStatusReader = .live) {
        self.init(
            folder: folder, status: status,
            writeFile: { data, url in try data.write(to: url, options: .atomic) },
            pause: { Thread.sleep(forTimeInterval: $0) })
    }

    /// Tests pass a writer that fails on purpose and a pause that does not sleep.
    init(
        folder: PotterwatchFolder,
        status: CloudStatusReader,
        writeFile: @escaping @Sendable (Data, URL) throws -> Void,
        pause: @escaping @Sendable (TimeInterval) -> Void
    ) {
        self.folder = folder
        self.status = status
        self.writeFile = writeFile
        self.pause = pause
    }

    public var isAvailable: Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: folder.root.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    // MARK: Reading

    /// Placeholders (files iCloud has not downloaded yet) are skipped, never read.
    /// `notDownloaded()` names them.
    public func loadCards() throws -> (cards: [ShowCard], problems: [CardProblem]) {
        let (items, problems) = try load(ShowCard.self, from: folder.shows)
        return (items, problems)
    }

    /// Placeholders are skipped, never read. `notDownloaded()` names them.
    public func loadStates() throws -> (states: [ShowState], problems: [CardProblem]) {
        let (items, problems) = try load(ShowState.self, from: folder.state)
        return (items, problems)
    }

    /// `nil` also when the card is still a placeholder.
    public func card(id: String) -> ShowCard? {
        guard ShowID.isValid(id) else { return nil }
        return readOne(ShowCard.self, at: folder.shows.appendingPathComponent("\(id).json"))
    }

    /// `nil` also when the state file is still a placeholder.
    public func state(id: String) -> ShowState? {
        guard ShowID.isValid(id) else { return nil }
        return readOne(ShowState.self, at: folder.state.appendingPathComponent("\(id).json"))
    }

    /// Show ids whose card or state file is in the folder but not downloaded to this device yet,
    /// sorted. These files are not read.
    public func notDownloaded() -> (cards: [String], states: [String]) {
        func ids(in directory: URL) -> [String] {
            fileNames(in: directory)
                .filter { !status.isDownloaded(directory.appendingPathComponent($0)) }
                .map { String($0.dropLast(".json".count)) }
        }
        return (ids(in: folder.shows), ids(in: folder.state))
    }

    /// Cards that iCloud did not upload from this device, by show id.
    public func cardUploadProblems() -> [String: CloudUploadProblem] {
        var problems: [String: CloudUploadProblem] = [:]
        for name in fileNames(in: folder.shows) {
            if let problem = status.uploadProblem(folder.shows.appendingPathComponent(name)) {
                problems[String(name.dropLast(".json".count))] = problem
            }
        }
        return problems
    }

    /// `.json` files in `directory`, without hidden files, sorted. Empty when it does not exist.
    private func fileNames(in directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
            .sorted()
    }

    private func readOne<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard status.isDownloaded(url), let data = try? Data(contentsOf: url) else { return nil }
        let decoder = PotterwatchJSON.decoder()
        guard let probe = try? decoder.decode(VersionProbe.self, from: data), probe.v == 1
        else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    private func load<T: Decodable>(
        _ type: T.Type, from directory: URL
    ) throws -> ([T], [CardProblem]) {
        guard isAvailable else { throw FolderUnavailable() }
        let decoder = PotterwatchJSON.decoder()
        var items: [T] = []
        var problems: [CardProblem] = []
        for name in fileNames(in: directory) {
            let url = directory.appendingPathComponent(name)
            guard status.isDownloaded(url) else { continue }
            do {
                let data = try Data(contentsOf: url)
                let probe = try decoder.decode(VersionProbe.self, from: data)
                guard probe.v == 1 else {
                    problems.append(.unknownVersion(file: name, version: probe.v))
                    continue
                }
                items.append(try decoder.decode(T.self, from: data))
            } catch {
                problems.append(.unreadable(file: name, reason: error.localizedDescription))
            }
        }
        return (items, problems)
    }

    // MARK: Writing

    public func write(_ card: ShowCard) throws {
        guard ShowID.isValid(card.id) else { throw InvalidShowID(id: card.id) }
        let data = try PotterwatchJSON.encoder().encode(card)
        try coordinatedWrite(data, into: folder.shows, name: "\(card.id).json")
    }

    public func write(_ state: ShowState) throws {
        guard ShowID.isValid(state.showId) else { throw InvalidShowID(id: state.showId) }
        let data = try PotterwatchJSON.encoder().encode(state)
        try coordinatedWrite(data, into: folder.state, name: "\(state.showId).json")
    }

    /// Writes the card file again with exactly the bytes it has, as a new file. iCloud retries
    /// a stuck upload only after a fresh write (docs/proof-result.md, "When iCloud is full").
    /// Returns false when there is no such card on this device.
    public func rewriteCard(id: String) throws -> Bool {
        guard ShowID.isValid(id) else { throw InvalidShowID(id: id) }
        let url = folder.shows.appendingPathComponent("\(id).json")
        guard status.isDownloaded(url), let data = try? Data(contentsOf: url) else { return false }
        try coordinatedWrite(data, into: folder.shows, name: "\(id).json")
        return true
    }

    /// Returns false when there was no such card.
    public func removeCard(id: String) throws -> Bool {
        guard ShowID.isValid(id) else { throw InvalidShowID(id: id) }
        let url = folder.shows.appendingPathComponent("\(id).json")
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        var coordinationError: NSError?
        var removeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url, options: .forDeleting, error: &coordinationError
        ) { target in
            do { try FileManager.default.removeItem(at: target) } catch { removeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let removeError { throw removeError }
        return true
    }

    /// Writes through a temporary file and a rename, under file coordination,
    /// so a reader (or iCloud) never sees half a file. Retries `EDEADLK` only.
    private func coordinatedWrite(_ data: Data, into directory: URL, name: String) throws {
        var attempt = 1
        while true {
            do {
                try coordinatedWriteOnce(data, into: directory, name: name)
                return
            } catch {
                guard attempt < Self.writeAttempts, Self.isResourceDeadlock(error) else {
                    throw error
                }
                attempt += 1
                pause(Self.writeRetryPause)
            }
        }
    }

    private func coordinatedWriteOnce(_ data: Data, into directory: URL, name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url, options: .forReplacing, error: &coordinationError
        ) { target in
            do { try writeFile(data, target) } catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }

    /// True when the error, or an error under it, is POSIX `EDEADLK`.
    static func isResourceDeadlock(_ error: Error) -> Bool {
        CloudFileStatus.errorChain(error as NSError).contains {
            $0.domain == NSPOSIXErrorDomain && $0.code == Int(EDEADLK)
        }
    }
}
```

The retried block holds the folder creation too, because the proof did not say which call failed on the first write.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter "CardStoreCloudTests|CardStoreTests" 2>&1 | grep "Test run with"`
Expected: `Test run with 20 tests in 2 suites passed` (11 existing `CardStoreTests` plus 9).

Run: `swift test 2>&1 | grep "Test run with"`
Expected: `Test run with 87 tests in 11 suites passed` and `Test run with 58 tests in 9 suites passed`.

Run: `swiftc -swift-version 6 -typecheck -target arm64-apple-ios26.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -module-name PotterwatchCore Sources/PotterwatchCore/*.swift && echo IOS_OK`
Expected: `IOS_OK`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCore/CardStore.swift Tests/PotterwatchCoreTests/CardStoreCloudTests.swift
git commit -m "feat(core): card store skips placeholders, reports uploads, retries EDEADLK"
```

---

### Task 3: The fetch seam and the real iCloud fetch

**Files:**
- Create: `Sources/PotterwatchCLI/CloudAccess.swift`
- Modify: `Sources/PotterwatchCLI/CLI.swift` (`CLIEnvironment`, `openStore`)
- Modify: `Sources/potterwatch/main.swift`
- Test: `Tests/PotterwatchCLITests/CloudAccessTests.swift`

**Interfaces:**
- Consumes: `CloudStatusReader`, `CloudFileStatus`, `CardStore(folder:status:)`, `PotterwatchFolder`, `ShowState` from Tasks 1 and 2 and plan 02.
- Produces:
  - `public protocol CloudAccess: Sendable { func fetch(_ folder: PotterwatchFolder, force: Bool) async; var status: CloudStatusReader { get } }`; `force` is the `--fetch` flag (Task 4 passes it).
  - `public struct LocalFolderAccess: CloudAccess { public init() }`: fetch does nothing; `status` is `.live`.
  - `public struct ICloudAccess: CloudAccess { public init() }` with `public static let container`, `public static let monitorSeconds = 5`, `public static let freshFor: TimeInterval = 60`, `public static var defaultMarker: URL`, `static let monitorGrace: Duration = .seconds(1)`, `public static let downloadWait: Duration = .seconds(3)`, `static let pollInterval: Duration = .milliseconds(100)`, `static var monitorArguments: [String]`, internal `init(status:runMonitor:request:sleep:marker:now:)` (`marker: URL`, `now: @Sendable () -> Date`), `func monitorRanRecently() -> Bool`, `func markMonitorRun()`, `static func placeholders(in:status:) -> [URL]`, `static func requestAndWait(_:status:request:sleep:) async -> [URL]`, `static func runBrctlMonitor() async`
  - `public static func CLIEnvironment.cloudAccess(environment: [String: String]) -> any CloudAccess`
  - `CLIEnvironment` gains `public var cloud: any CloudAccess` and the init gains a last parameter `cloud: any CloudAccess = LocalFolderAccess()`; every existing call still compiles.
  - `CLI.openStore` builds `CardStore(folder: env.folder, status: env.cloud.status)`.

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCLITests/CloudAccessTests.swift` (new)

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

/// A pretend iCloud for `ICloudAccess`: a file named in `arrivesAfter` is downloaded once the
/// fake sleep has run that many times; any other `.json` file in the list is never downloaded.
private final class Clockwork: @unchecked Sendable {
    private let lock = NSLock()
    private let arrivesAfter: [String: Int]
    private var _sleeps: [Duration] = []
    private var _events: [String] = []

    init(arrivesAfter: [String: Int]) { self.arrivesAfter = arrivesAfter }

    var sleeps: [Duration] { lock.withLock { _sleeps } }
    var events: [String] { lock.withLock { _events } }

    func sleep(_ duration: Duration) { lock.withLock { _sleeps.append(duration) } }
    func note(_ event: String) { lock.withLock { _events.append(event) } }

    var status: CloudStatusReader {
        CloudStatusReader(
            isDownloaded: { [self] url in
                lock.withLock {
                    guard let after = arrivesAfter[url.lastPathComponent] else { return false }
                    return _sleeps.count >= after
                }
            },
            uploadProblem: { _ in nil })
    }

    /// `marker` defaults to a path in a new temporary folder that does not exist yet.
    /// The clock says noon UTC on 3 Dec 2026.
    func access(marker: URL? = nil) throws -> ICloudAccess {
        ICloudAccess(
            status: status,
            runMonitor: { [self] in note("monitor") },
            request: { [self] url in note("request \(url.lastPathComponent)") },
            sleep: { [self] duration in sleep(duration) },
            marker: try marker ?? tempFolder().appendingPathComponent("cache/last-fetch"),
            now: { date("2026-12-03T12:00:00Z") })
    }
}

@Suite struct CloudAccessTests {
    @Test func theMonitorCommandIsTheOneTheProofRecommends() {
        #expect(ICloudAccess.monitorArguments == ["monitor", "-t", "5", "iCloud.app.potterwatch.player"])
    }

    @Test func potterwatchDirMeansAPlainFolderWithNothingToFetch() {
        #expect(CLIEnvironment.cloudAccess(environment: ["POTTERWATCH_DIR": "/tmp/x"]) is LocalFolderAccess)
        #expect(CLIEnvironment.cloudAccess(environment: ["POTTERWATCH_DIR": ""]) is ICloudAccess)
        #expect(CLIEnvironment.cloudAccess(environment: [:]) is ICloudAccess)
    }

    @Test func waitingStopsAsSoonAsEveryFileHasArrived() async {
        let clockwork = Clockwork(arrivesAfter: ["a.json": 2])
        let file = URL(fileURLWithPath: "/nowhere/state/a.json")
        let left = await ICloudAccess.requestAndWait(
            [file], status: clockwork.status,
            request: { clockwork.note("request \($0.lastPathComponent)") },
            sleep: { clockwork.sleep($0) })
        #expect(left.isEmpty)
        #expect(clockwork.events == ["request a.json"])
        #expect(clockwork.sleeps == [.milliseconds(100), .milliseconds(100)])
    }

    @Test func waitingGivesUpAfterTheDownloadWait() async {
        let clockwork = Clockwork(arrivesAfter: ["a.json": 1])
        let arrives = URL(fileURLWithPath: "/nowhere/state/a.json")
        let never = URL(fileURLWithPath: "/nowhere/state/b.json")
        let left = await ICloudAccess.requestAndWait(
            [arrives, never], status: clockwork.status,
            request: { clockwork.note("request \($0.lastPathComponent)") },
            sleep: { clockwork.sleep($0) })
        #expect(left == [never])
        #expect(clockwork.events == ["request a.json", "request b.json"])
        #expect(clockwork.sleeps.count == 30)
        #expect(clockwork.sleeps.reduce(Duration.zero, +) == ICloudAccess.downloadWait)
    }

    @Test func nothingToWaitForMeansNoWait() async {
        let clockwork = Clockwork(arrivesAfter: [:])
        let left = await ICloudAccess.requestAndWait(
            [], status: clockwork.status, request: { _ in }, sleep: { clockwork.sleep($0) })
        #expect(left.isEmpty)
        #expect(clockwork.sleeps.isEmpty)
    }

    @Test func fetchAsksForPlaceholdersThenRunsTheMonitorThenWaits() async throws {
        let root = try tempFolder()
        let folder = PotterwatchFolder(root: root)
        let writer = CardStore(folder: folder)
        try writer.write(ShowState(showId: "aaaaaaaaaaaa", sort: .newestFirst))
        try writer.write(ShowState(showId: "bbbbbbbbbbbb", sort: .newestFirst))
        // aaaaaaaaaaaa is a placeholder until the first fake sleep; bbbbbbbbbbbb is already here.
        let clockwork = Clockwork(arrivesAfter: ["aaaaaaaaaaaa.json": 1, "bbbbbbbbbbbb.json": 0])

        try await clockwork.access().fetch(folder, force: false)

        #expect(clockwork.events == [
            "request aaaaaaaaaaaa.json", "monitor", "request aaaaaaaaaaaa.json",
        ])
        #expect(clockwork.sleeps == [.milliseconds(100)])
    }

    /// A marker file whose modification time is `iso`.
    private func marker(touchedAt iso: String) throws -> URL {
        let url = try tempFolder().appendingPathComponent("last-fetch")
        try Data().write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date(iso)], ofItemAtPath: url.path)
        return url
    }

    private func modified(_ url: URL) throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }

    @Test func aFreshMarkerSkipsTheMonitorButNotThePlaceholderWait() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        try CardStore(folder: folder).write(ShowState(showId: "aaaaaaaaaaaa", sort: .newestFirst))
        let clockwork = Clockwork(arrivesAfter: ["aaaaaaaaaaaa.json": 1])
        let marker = try marker(touchedAt: "2026-12-03T11:59:30Z")

        try await clockwork.access(marker: marker).fetch(folder, force: false)

        #expect(!clockwork.events.contains("monitor"))
        #expect(clockwork.events == ["request aaaaaaaaaaaa.json", "request aaaaaaaaaaaa.json"])
        #expect(clockwork.sleeps == [.milliseconds(100)])
        #expect(try modified(marker) == date("2026-12-03T11:59:30Z"))
    }

    @Test func anOldMarkerRunsTheMonitorAndIsUpdated() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        let clockwork = Clockwork(arrivesAfter: [:])
        let marker = try marker(touchedAt: "2026-12-03T11:59:00Z")

        try await clockwork.access(marker: marker).fetch(folder, force: false)

        #expect(clockwork.events == ["monitor"])
        #expect(try modified(marker) == date("2026-12-03T12:00:00Z"))
    }

    @Test func aMissingMarkerRunsTheMonitorAndIsCreated() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        let clockwork = Clockwork(arrivesAfter: [:])
        let marker = try tempFolder().appendingPathComponent("app.potterwatch.cli/last-fetch")

        try await clockwork.access(marker: marker).fetch(folder, force: false)

        #expect(clockwork.events == ["monitor"])
        #expect(try modified(marker) == date("2026-12-03T12:00:00Z"))
    }

    @Test func forceRunsTheMonitorInsideTheWindow() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        let clockwork = Clockwork(arrivesAfter: [:])
        let marker = try marker(touchedAt: "2026-12-03T11:59:50Z")

        try await clockwork.access(marker: marker).fetch(folder, force: true)

        #expect(clockwork.events == ["monitor"])
        #expect(try modified(marker) == date("2026-12-03T12:00:00Z"))
    }

    @Test func anUnwritableMarkerMeansTheMonitorRunsEveryTime() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        // The marker's folder would have to be inside a plain file, so it can never be created.
        let blocker = try tempFolder().appendingPathComponent("not-a-folder")
        try Data("x".utf8).write(to: blocker)
        let clockwork = Clockwork(arrivesAfter: [:])
        let access = try clockwork.access(marker: blocker.appendingPathComponent("last-fetch"))

        await access.fetch(folder, force: false)
        await access.fetch(folder, force: false)

        #expect(clockwork.events == ["monitor", "monitor"])
    }

    @Test func theRealMarkerIsInTheUsersCaches() {
        #expect(ICloudAccess.defaultMarker.path.hasSuffix(
            "/Library/Caches/app.potterwatch.cli/last-fetch"))
        #expect(!ICloudAccess.defaultMarker.path.contains("Mobile Documents"))
    }

    @Test func thePlainFolderFetchDoesNothing() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        await LocalFolderAccess().fetch(folder, force: true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.root.path).isEmpty)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CloudAccessTests 2>&1 | grep -E "error:" | head -5`
Expected: build errors such as `cannot find type 'ICloudAccess' in scope`.

- [ ] **Step 3: Write `Sources/PotterwatchCLI/CloudAccess.swift`**

File: `Sources/PotterwatchCLI/CloudAccess.swift` (new)

```swift
import Foundation
import PotterwatchCore

/// How the tool gets what the phone wrote. Commands that read phone files call `fetch` first,
/// then read through a `CardStore` that uses `status`.
public protocol CloudAccess: Sendable {
    /// Asks iCloud to bring down what the phone wrote and waits a bounded time. When it
    /// returns, nothing it started is still running. `force` is the `--fetch` flag.
    func fetch(_ folder: PotterwatchFolder, force: Bool) async
    /// What the store asks about each file: is it downloaded, did it upload.
    var status: CloudStatusReader { get }
}

/// A plain folder (`POTTERWATCH_DIR`, and the default in tests): nothing to fetch.
public struct LocalFolderAccess: CloudAccess {
    public init() {}
    public func fetch(_ folder: PotterwatchFolder, force: Bool) async {}
    public var status: CloudStatusReader { .live }
}

/// The app's real iCloud Drive folder on this Mac.
public struct ICloudAccess: CloudAccess {
    public static let container = "iCloud.app.potterwatch.player"
    /// `brctl monitor -t` runs its query this many seconds, then stops by itself.
    public static let monitorSeconds = 5
    /// If brctl is still running this long after `monitorSeconds`, the tool stops it.
    static let monitorGrace: Duration = .seconds(1)
    /// After asking for the placeholders that are left, the tool waits at most this long.
    public static let downloadWait: Duration = .seconds(3)
    /// How often the tool checks whether a requested file has arrived.
    static let pollInterval: Duration = .milliseconds(100)
    /// After a monitor run, the next commands skip it for this many seconds, unless `--fetch`.
    public static let freshFor: TimeInterval = 60

    /// `~/Library/Caches/app.potterwatch.cli/last-fetch`: an empty file whose modification time
    /// is the end of the last monitor run. Never inside the iCloud folder.
    public static var defaultMarker: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("app.potterwatch.cli", isDirectory: true)
            .appendingPathComponent("last-fetch")
    }

    /// `brctl monitor -t 5 iCloud.app.potterwatch.player`, as docs/proof-result.md recommends.
    static var monitorArguments: [String] {
        ["monitor", "-t", String(monitorSeconds), container]
    }

    public let status: CloudStatusReader
    let runMonitor: @Sendable () async -> Void
    let request: @Sendable (URL) -> Void
    let sleep: @Sendable (Duration) async -> Void
    let marker: URL
    let now: @Sendable () -> Date

    public init() {
        self.init(
            status: .live,
            runMonitor: { await ICloudAccess.runBrctlMonitor() },
            request: { try? CloudFileStatus.requestDownload(at: $0) },
            sleep: { try? await Task.sleep(for: $0) },
            marker: ICloudAccess.defaultMarker,
            now: { Date() })
    }

    /// Tests pass a monitor that returns at once, a fake status, a sleep that does not sleep,
    /// a marker in a temporary folder and a fixed clock.
    init(
        status: CloudStatusReader,
        runMonitor: @escaping @Sendable () async -> Void,
        request: @escaping @Sendable (URL) -> Void,
        sleep: @escaping @Sendable (Duration) async -> Void,
        marker: URL,
        now: @escaping @Sendable () -> Date
    ) {
        self.status = status
        self.runMonitor = runMonitor
        self.request = request
        self.sleep = sleep
        self.marker = marker
        self.now = now
    }

    /// 1. Ask for every placeholder already known, so they download while brctl runs.
    /// 2. Unless the last monitor run ended less than `freshFor` seconds ago (and `force` is
    ///    false), run `brctl monitor` for at most `monitorSeconds` plus `monitorGrace`; it makes
    ///    the Mac pull phone files it has not heard of yet. Then mark the time.
    /// 3. Ask for the placeholders now in the folder and wait at most `downloadWait` for them.
    ///    This step runs every time, so a command never reads a placeholder.
    /// Longest added time: 5 + 1 + 3 = 9 seconds. Usual: about 5 seconds for the first command,
    /// then only the placeholder wait (usually none) for the next `freshFor` seconds.
    public func fetch(_ folder: PotterwatchFolder, force: Bool) async {
        for file in Self.placeholders(in: folder, status: status) { request(file) }
        if force || !monitorRanRecently() {
            await runMonitor()
            markMonitorRun()
        }
        _ = await Self.requestAndWait(
            Self.placeholders(in: folder, status: status),
            status: status, request: request, sleep: sleep)
    }

    /// True when the marker's modification time is less than `freshFor` seconds before `now`.
    /// A missing or unreadable marker means no.
    func monitorRanRecently() -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: marker.path),
              let last = attributes[.modificationDate] as? Date
        else { return false }
        let age = now().timeIntervalSince(last)
        return age >= 0 && age < Self.freshFor
    }

    /// Creates the marker if needed and sets its modification time to `now`. A marker that
    /// cannot be written is ignored: the tool then runs the monitor every time.
    func markMonitorRun() {
        let manager = FileManager.default
        try? manager.createDirectory(
            at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: marker.path) {
            _ = manager.createFile(atPath: marker.path, contents: Data())
        }
        try? manager.setAttributes([.modificationDate: now()], ofItemAtPath: marker.path)
    }

    /// The `.json` files in `shows/` and `state/` that are not downloaded yet.
    static func placeholders(in folder: PotterwatchFolder, status: CloudStatusReader) -> [URL] {
        [folder.shows, folder.state].flatMap { directory in
            ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
                .filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
                .sorted()
                .map { directory.appendingPathComponent($0) }
                .filter { !status.isDownloaded($0) }
        }
    }

    /// Asks for each file once, then checks every `pollInterval` until all have arrived or
    /// `downloadWait` has passed. Returns the files still not downloaded.
    static func requestAndWait(
        _ files: [URL],
        status: CloudStatusReader,
        request: (URL) -> Void,
        sleep: (Duration) async -> Void
    ) async -> [URL] {
        for file in files { request(file) }
        var waiting = files.filter { !status.isDownloaded($0) }
        let checks = Int(downloadWait / pollInterval)
        var done = 0
        while !waiting.isEmpty && done < checks {
            await sleep(pollInterval)
            done += 1
            waiting = waiting.filter { !status.isDownloaded($0) }
        }
        return waiting
    }

    /// Runs `/usr/bin/brctl monitor -t 5 <container>` and waits for it. brctl exits with status 1
    /// when its timer runs out, which is the normal end, so the status is ignored. If brctl is
    /// missing or fails, the tool goes on without it.
    static func runBrctlMonitor() async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/brctl")
        process.arguments = monitorArguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(monitorSeconds) + monitorGrace
        while process.isRunning && clock.now < deadline {
            try? await Task.sleep(for: pollInterval)
        }
        guard process.isRunning else { return }
        process.terminate()
        let killDeadline = clock.now + .seconds(1)
        while process.isRunning && clock.now < killDeadline {
            try? await Task.sleep(for: pollInterval)
        }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
}

extension CLIEnvironment {
    /// The real iCloud folder gets `ICloudAccess`. A folder from `POTTERWATCH_DIR` is a plain
    /// folder and gets `LocalFolderAccess`. Same rule as `PotterwatchFolder.resolve`.
    public static func cloudAccess(environment: [String: String]) -> any CloudAccess {
        if let override = environment["POTTERWATCH_DIR"], !override.isEmpty {
            return LocalFolderAccess()
        }
        return ICloudAccess()
    }
}
```

- [ ] **Step 4: Give the environment its cloud**

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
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
```

With:

```swift
    public var now: @Sendable () -> Date
    /// How phone files are fetched and checked. `LocalFolderAccess` unless the caller says.
    public var cloud: any CloudAccess

    public init(
        folder: PotterwatchFolder,
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date = { Date() },
        cloud: any CloudAccess = LocalFolderAccess()
    ) {
        self.folder = folder
        self.transport = transport
        self.now = now
        self.cloud = cloud
    }
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
        let store = CardStore(folder: env.folder)
        guard store.isAvailable else { throw FolderUnavailable() }
```

With:

```swift
        let store = CardStore(folder: env.folder, status: env.cloud.status)
        guard store.isAvailable else { throw FolderUnavailable() }
```

- [ ] **Step 5: Pick the real fetch in the executable**

Edit `Sources/potterwatch/main.swift`. Replace:

```swift
let environment = CLIEnvironment(folder: .resolve(), transport: URLSessionTransport())
```

With:

```swift
let environment = CLIEnvironment(
    folder: .resolve(),
    transport: URLSessionTransport(),
    cloud: CLIEnvironment.cloudAccess(environment: ProcessInfo.processInfo.environment))
```

- [ ] **Step 6: Run the tests to verify they pass**

Run: `swift test 2>&1 | grep "Test run with"`
Expected: `Test run with 87 tests in 11 suites passed` and `Test run with 71 tests in 10 suites passed`.

No command calls `fetch` yet; Task 4 wires it in. The real `runBrctlMonitor` is not unit tested (it would touch iCloud); Task 7 runs it.

- [ ] **Step 7: Commit**

```bash
git add Sources/PotterwatchCLI/CloudAccess.swift Sources/PotterwatchCLI/CLI.swift Sources/potterwatch/main.swift Tests/PotterwatchCLITests/CloudAccessTests.swift
git commit -m "feat(cli): CloudAccess seam and the bounded iCloud fetch"
```

---

### Task 4: `list`, `episodes`, `new`, `history` fetch first and say what is missing

**Files:**
- Modify: `Sources/PotterwatchCLI/CLI.swift` (helpers, `list` and `history` become `async`, usage lines for `--fetch`)
- Modify: `Sources/PotterwatchCLI/Arguments.swift` (`--fetch`)
- Modify: `Sources/PotterwatchCLI/ListCommands.swift` (`ListRow`, `list`)
- Modify: `Sources/PotterwatchCLI/ListeningCommands.swift` (`EpisodeRow`, `NewOutput`, `HistoryRow` comment, `episodes`, `new`, `history`)
- Modify: `Tests/PotterwatchCLITests/Support.swift` (`makeWorld(cloud:)`, `FakeCloud`)
- Test: `Tests/PotterwatchCLITests/FetchBeforeReadTests.swift`

**Interfaces:**
- Consumes: `CloudAccess`, `LocalFolderAccess` (Task 3); `CardStore.notDownloaded()` (Task 2).
- Produces:
  - `Arguments.fetch: Bool`, set by the global flag `--fetch` (accepted with every command; only the reading commands use it).
  - `static func CLI.openFetchedStore(_ env: CLIEnvironment, _ arguments: Arguments) async throws -> CardStore`: throws `FolderUnavailable` before any fetch, then `await env.cloud.fetch(env.folder, force: arguments.fetch)`.
  - Usage text gains three lines about `--fetch`.
  - `static func CLI.notDownloadedNote(_ waiting: (cards: [String], states: [String]), titles: [String: String]) -> String?`
  - `static func CLI.lines(_ items: [String?]) -> String`
  - JSON: `ListRow.stateNotDownloaded: Bool?`, `EpisodeRow.stateNotDownloaded: Bool?`, `NewOutput.notDownloaded: [String]?`, `HistoryRow` rows with `status` `"notDownloaded"`.
  - Test helpers: `makeWorld(routes:createFolder:cloud:)` and `final class FakeCloud: CloudAccess { init(placeholders: Set<String> = [], arriveOnFetch: Set<String> = [], uploadProblems: [String: CloudUploadProblem] = [:]); var fetches: Int; var forces: [Bool] }`.

- [ ] **Step 1: Extend the test helpers**

Edit `Tests/PotterwatchCLITests/Support.swift`. Replace:

```swift
/// `routes` maps an exact address to its answer. Any other address answers 404.
/// With `createFolder: false` the folder does not exist, like before the app's first launch.
func makeWorld(routes: [String: HTTPResponse] = [:], createFolder: Bool = true) throws -> World {
```

With:

```swift
/// `routes` maps an exact address to its answer. Any other address answers 404.
/// With `createFolder: false` the folder does not exist, like before the app's first launch.
/// `cloud` stands in for iCloud; the default is a plain folder with nothing to fetch.
func makeWorld(
    routes: [String: HTTPResponse] = [:], createFolder: Bool = true,
    cloud: any CloudAccess = LocalFolderAccess()
) throws -> World {
```

Edit `Tests/PotterwatchCLITests/Support.swift`. Replace:

```swift
        now: { date("2026-12-03T12:00:00Z") }
    )
    return World(root: root, env: env)
}
```

With:

```swift
        now: { date("2026-12-03T12:00:00Z") },
        cloud: cloud
    )
    return World(root: root, env: env)
}

/// Stands in for iCloud in tool tests. Paths are relative to the Potterwatch folder, for
/// example "state/3f9a1c0b7e2d.json". A path in `placeholders` is not downloaded; a path also
/// in `arriveOnFetch` is downloaded once `fetch` has run. Records each fetch's `force`.
final class FakeCloud: CloudAccess, @unchecked Sendable {
    private let lock = NSLock()
    private var placeholders: Set<String>
    private let arriveOnFetch: Set<String>
    private let uploadProblems: [String: CloudUploadProblem]
    private var _forces: [Bool] = []

    init(
        placeholders: Set<String> = [], arriveOnFetch: Set<String> = [],
        uploadProblems: [String: CloudUploadProblem] = [:]
    ) {
        self.placeholders = placeholders
        self.arriveOnFetch = arriveOnFetch
        self.uploadProblems = uploadProblems
    }

    var fetches: Int { lock.withLock { _forces.count } }
    /// One entry per fetch: true when the command had `--fetch`.
    var forces: [Bool] { lock.withLock { _forces } }

    func fetch(_ folder: PotterwatchFolder, force: Bool) async {
        lock.withLock {
            _forces.append(force)
            placeholders.subtract(arriveOnFetch)
        }
    }

    var status: CloudStatusReader {
        CloudStatusReader(
            isDownloaded: { [self] url in
                lock.withLock { !placeholders.contains(FakeCloud.relative(url)) }
            },
            uploadProblem: { [self] url in uploadProblems[FakeCloud.relative(url)] })
    }

    static func relative(_ url: URL) -> String {
        url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
    }
}
```

- [ ] **Step 2: Write the failing test**

File: `Tests/PotterwatchCLITests/FetchBeforeReadTests.swift` (new)

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

private let feedUrl = "https://example.com/feed.xml"
private let chipsUrl = "https://example.com/chips.xml"
private let modelId = ShowID.make(feedUrl: feedUrl)!
private let chipsId = ShowID.make(feedUrl: chipsUrl)!
private let note = "note: not downloaded from iCloud yet: Model Talk. "
    + "This answer may be old; run the command again in a minute."

private func decode<T: Decodable>(_ type: T.Type, _ result: CLIResult) throws -> T {
    try PotterwatchJSON.decoder().decode(type, from: Data(result.stdout.utf8))
}

/// Model Talk and Chip Wars Weekly on the list, each with one played episode, read through
/// `cloud`.
private func worldWithHistory(_ cloud: FakeCloud) async throws -> World {
    let chipItems = [FeedItem(guid: "cw-9", title: "Who builds the next fab",
                              pubDate: "Wed, 02 Dec 2026 09:00:00 +0000", duration: "2800")]
    let world = try makeWorld(routes: [
        feedUrl: feedResponse(),
        chipsUrl: feedResponse(title: "Chip Wars Weekly", items: chipItems),
    ], cloud: cloud)
    _ = await world.run("add", feedUrl)
    _ = await world.run("add", chipsUrl)
    try world.store.write(ShowState(showId: modelId, sort: .newestFirst, episodes: [
        EpisodeState(guid: "ep-213", title: "Small models keep winning",
                     durationSec: 3260, positionSec: 1872,
                     lastPlayedAt: date("2026-12-03T09:00:00Z")),
    ]))
    try world.store.write(ShowState(showId: chipsId, sort: .newestFirst, episodes: [
        EpisodeState(guid: "cw-8", title: "The lithography race", durationSec: 2700,
                     positionSec: 2700, lastPlayedAt: date("2026-12-02T20:00:00Z"),
                     finishedAt: date("2026-12-02T21:00:00Z")),
    ]))
    return world
}

@Suite struct FetchBeforeReadTests {
    @Test func everyCommandThatReadsPhoneFilesFetchesOnce() async throws {
        let cloud = FakeCloud()
        let world = try await worldWithHistory(cloud)
        #expect(cloud.fetches == 0)
        for command in [["list"], ["history"], ["new"], ["episodes", "model"]] {
            let before = cloud.fetches
            let result = await CLI.run(command, env: world.env)
            #expect(result.exitCode == 0)
            #expect(cloud.fetches == before + 1)
        }
    }

    @Test func theFetchFlagReachesTheFetch() async throws {
        let cloud = FakeCloud()
        let world = try await worldWithHistory(cloud)
        _ = await world.run("history")
        _ = await world.run("history", "--fetch")
        _ = await world.run("list", "--fetch", "--json")
        #expect(cloud.forces == [false, true, true])
        #expect(try Arguments.parse(["history", "--fetch"]).fetch)
    }

    @Test func addAndRemoveDoNotFetch() async throws {
        let cloud = FakeCloud()
        let world = try await worldWithHistory(cloud)
        _ = await world.run("remove", "chip")
        #expect(cloud.fetches == 0)
    }

    @Test func aMissingFolderExitsWithTwoBeforeAnyFetch() async throws {
        let cloud = FakeCloud()
        let world = try makeWorld(createFolder: false, cloud: cloud)
        #expect(await world.run("history").exitCode == 2)
        #expect(cloud.fetches == 0)
    }

    @Test func aFileThatArrivesDuringTheFetchIsRead() async throws {
        let path = "state/\(modelId).json"
        let cloud = FakeCloud(placeholders: [path], arriveOnFetch: [path])
        let world = try await worldWithHistory(cloud)
        let result = await world.run("history", "--json")
        #expect(result.stderr.isEmpty)
        #expect(try decode([CLI.HistoryRow].self, result).map(\.guid) == ["ep-213", "cw-8"])
    }

    @Test func historySaysWhichShowIsMissingInOneLine() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let result = await world.run("history")
        #expect(result.exitCode == 0)
        #expect(result.stdout == "2026-12-02  finished  Chip Wars Weekly — The lithography race")
        #expect(result.stderr == note)
    }

    @Test func historyJsonCarriesTheMissingShowAsARow() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let rows = try decode([CLI.HistoryRow].self, await world.run("history", "--json"))
        #expect(rows.map(\.guid) == ["cw-8", ""])
        #expect(rows[1] == CLI.HistoryRow(
            showId: modelId, showTitle: "Model Talk", guid: "", title: "",
            status: "notDownloaded", positionSec: 0, durationSec: nil,
            lastPlayedAt: nil, finishedAt: nil))
        let other = try decode([CLI.HistoryRow].self,
                               await world.run("history", "--show", "chip", "--json"))
        #expect(other.map(\.status) == ["finished"])
    }

    @Test func listMarksTheShowWhoseStateFileIsMissing() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let result = await world.run("list", "--json")
        #expect(result.stderr == note)
        let rows = try decode([CLI.ListRow].self, result)
        #expect(rows.first { $0.id == modelId }?.stateNotDownloaded == true)
        #expect(rows.first { $0.id == chipsId }?.stateNotDownloaded == nil)
    }

    @Test func aCardStillInICloudIsNamedByIdAndNotRead() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["shows/\(chipsId).json"]))
        let result = await world.run("list")
        #expect(result.exitCode == 0)
        #expect(!result.stdout.contains("Chip Wars Weekly"))
        #expect(result.stderr == "note: not downloaded from iCloud yet: show \(chipsId). "
            + "This answer may be old; run the command again in a minute.")
    }

    @Test func episodesMarksProgressThatMayBeOld() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let result = await world.run("episodes", "model", "--json")
        #expect(result.stderr == note)
        let rows = try decode([CLI.EpisodeRow].self, result)
        #expect(rows.map(\.stateNotDownloaded) == [true, true, true])
        #expect(rows.map(\.positionSec) == [0, 0, 0])
    }

    @Test func newNamesTheShowsWithMissingFiles() async throws {
        let world = try await worldWithHistory(FakeCloud(placeholders: ["state/\(modelId).json"]))
        let result = await world.run("new", "--json")
        #expect(result.stderr == note)
        let output = try decode(CLI.NewOutput.self, result)
        #expect(output.notDownloaded == [modelId])
        #expect(output.episodes.map(\.guid) == ["ep-214", "cw-9"])
    }

    @Test func withEverythingHereTheJsonHasNoNewFields() async throws {
        let world = try await worldWithHistory(FakeCloud())
        for command in [["list", "--json"], ["history", "--json"], ["new", "--json"],
                        ["episodes", "model", "--json"]] {
            let result = await CLI.run(command, env: world.env)
            #expect(result.stderr.isEmpty)
            #expect(!result.stdout.contains("otDownloaded"))
        }
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter FetchBeforeReadTests 2>&1 | grep -E "error:" | head -5`
Expected: build errors such as `value of type 'CLI.ListRow' has no member 'stateNotDownloaded'`.

- [ ] **Step 4: Add the shared helpers to `CLI.swift`**

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
    /// By id, then by exact title, then by a part of the title that matches one show.
```

With:

```swift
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
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            case "list": return try list(arguments, env)
```

With:

```swift
            case "list": return try await list(arguments, env)
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            case "history": return try history(arguments, env)
```

With:

```swift
            case "history": return try await history(arguments, env)
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
        Add --json to any command for structured output.
```

With:

```swift
        Add --json to any command for structured output.
        Commands that read the phone's files ask iCloud for them at most once a minute. Add --fetch
        to ask again now: use it when the owner says they just listened to something and the
        history looks old.
```

Edit `Sources/PotterwatchCLI/Arguments.swift`. Replace:

```swift
    var json = false

    /// Options that take a value. `--json` is the only flag without one.
```

With:

```swift
    var json = false
    var fetch = false

    /// Options that take a value. `--json` and `--fetch` are the flags without one.
```

Edit `Sources/PotterwatchCLI/Arguments.swift`. Replace:

```swift
            if token == "--json" {
                arguments.json = true
            } else if valueOptions.contains(token) {
```

With:

```swift
            if token == "--json" {
                arguments.json = true
            } else if token == "--fetch" {
                arguments.fetch = true
            } else if valueOptions.contains(token) {
```

- [ ] **Step 5: `list` fetches first and marks a missing state file**

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
        var lastCheckError: String?
    }
```

With:

```swift
        var lastCheckError: String?
        /// `true` when the show's state file is still only in iCloud: `lastCheckedAt` and
        /// `lastCheckError` may be missing or old. Left out when the file is here.
        var stateNotDownloaded: Bool?
    }
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace from the line `    static func list(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {` to the end of the file with:

```swift
    static func list(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = try await openFetchedStore(env, arguments)
        let loaded = try store.loadCards()
        let states = (try? store.loadStates().states) ?? []
        let stateById = Dictionary(states.map { ($0.showId, $0) }, uniquingKeysWith: { first, _ in first })
        let waiting = store.notDownloaded()

        let rows = loaded.cards
            .sorted { $0.addedAt > $1.addedAt }
            .map { card in
                ListRow(
                    id: card.id, title: card.title, feedUrl: card.feedUrl,
                    addedAt: card.addedAt, addedBy: card.addedBy, note: card.note,
                    lastCheckedAt: stateById[card.id]?.lastCheckedAt,
                    lastCheckError: stateById[card.id]?.lastCheckError,
                    stateNotDownloaded: waiting.states.contains(card.id) ? true : nil)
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
        let titles = Dictionary(loaded.cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let stderr = lines(
            loaded.problems.map { "warning: \($0.message)" }
                + [notDownloadedNote(waiting, titles: titles)])
        return try emit(rows, text: text, json: arguments.json, stderr: stderr)
    }
}
```

- [ ] **Step 6: `episodes`, `new` and `history` fetch first and say what is missing**

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
        var transcriptUrl: String?
    }
```

With:

```swift
        var transcriptUrl: String?
        /// `true` when the show's state file is still only in iCloud: `positionSec` and
        /// `finished` may be old. Left out when the file is here.
        var stateNotDownloaded: Bool?
    }
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
    struct NewOutput: Codable, Equatable {
        var episodes: [NewRow]
        var failed: [FailedRow]
    }

    struct HistoryRow: Codable, Equatable {
```

With:

```swift
    struct NewOutput: Codable, Equatable {
        var episodes: [NewRow]
        var failed: [FailedRow]
        /// Ids of shows whose card or state file is still only in iCloud. A show whose card is
        /// missing was not checked; a show whose state file is missing used the default preview
        /// filter. Left out when every file is here.
        var notDownloaded: [String]?
    }

    /// One played episode. A show whose state file is still only in iCloud gets one row with
    /// `status` `"notDownloaded"`, empty `guid` and `title`, and `positionSec` 0.
    struct HistoryRow: Codable, Equatable {
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
        let store = try openStore(env)
        let card = try resolveShow(query, in: try store.loadCards().cards)

        let result = try await FeedClient(transport: env.transport).fetch(feedUrl: card.feedUrl)
```

With:

```swift
        let store = try await openFetchedStore(env, arguments)
        let card = try resolveShow(query, in: try store.loadCards().cards)
        let stateWaiting = store.notDownloaded().states.contains(card.id)

        let result = try await FeedClient(transport: env.transport).fetch(feedUrl: card.feedUrl)
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
                transcriptUrl: episode.preferredTranscript?.url)
        }
```

With:

```swift
                transcriptUrl: episode.preferredTranscript?.url,
                stateNotDownloaded: stateWaiting ? true : nil)
        }
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
        return try emit(Array(rows), text: lines.joined(separator: "\n"), json: arguments.json)
```

With:

```swift
        let note = stateWaiting
            ? notDownloadedNote(([], [card.id]), titles: [card.id: card.title]) : nil
        return try emit(
            Array(rows), text: lines.joined(separator: "\n"), json: arguments.json,
            stderr: note ?? "")
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
        let days = try arguments.int("--days", default: 2)
        let store = try openStore(env)
        let cards = try store.loadCards().cards
```

With:

```swift
        let days = try arguments.int("--days", default: 2)
        let store = try await openFetchedStore(env, arguments)
        let cards = try store.loadCards().cards
        let waiting = store.notDownloaded()
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
        let warnings = failed.map {
            "warning: \($0.showTitle) could not be checked: \($0.error)"
        }.joined(separator: "\n")
        let everyFeedFailed = !cards.isEmpty && failed.count == cards.count
        return try emit(
            NewOutput(episodes: rows, failed: failed), text: text, json: arguments.json,
            exitCode: everyFeedFailed ? 1 : 0, stderr: warnings)
```

With:

```swift
        let warnings = failed.map {
            "warning: \($0.showTitle) could not be checked: \($0.error)"
        }
        let titles = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let note = notDownloadedNote(waiting, titles: titles)
        let waitingIds = Array(Set(waiting.cards + waiting.states)).sorted()
        let everyFeedFailed = !cards.isEmpty && failed.count == cards.count
        return try emit(
            NewOutput(episodes: rows, failed: failed,
                      notDownloaded: waitingIds.isEmpty ? nil : waitingIds),
            text: text, json: arguments.json,
            exitCode: everyFeedFailed ? 1 : 0, stderr: lines(warnings + [note]))
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
    static func history(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        let store = try openStore(env)
        let cards = try store.loadCards().cards
        let titleById = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var states = try store.loadStates().states

        if let query = arguments.options["--show"] {
            let card = try resolveShow(query, in: cards)
            states = states.filter { $0.showId == card.id }
        }
```

With:

```swift
    static func history(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = try await openFetchedStore(env, arguments)
        let cards = try store.loadCards().cards
        let titleById = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var states = try store.loadStates().states
        var waiting = store.notDownloaded().states

        if let query = arguments.options["--show"] {
            let card = try resolveShow(query, in: cards)
            states = states.filter { $0.showId == card.id }
            waiting = waiting.filter { $0 == card.id }
        }
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
                return "\(Format.day(touched))  \(status)  \(row.showTitle) — \(row.title)"
            }.joined(separator: "\n")
        return try emit(rows, text: text, json: arguments.json)
```

With:

```swift
                return "\(Format.day(touched))  \(status)  \(row.showTitle) — \(row.title)"
            }.joined(separator: "\n")
        let notices = waiting.map { id in
            HistoryRow(
                showId: id, showTitle: titleById[id] ?? "removed show \(id)", guid: "", title: "",
                status: "notDownloaded", positionSec: 0, durationSec: nil,
                lastPlayedAt: nil, finishedAt: nil)
        }
        let note = notDownloadedNote(([], waiting), titles: titleById)
        return try emit(rows + notices, text: text, json: arguments.json, stderr: note ?? "")
```

The notice rows are added after the `--days` filter and the sort, so they always come last and are never filtered out by date. In text mode they are not printed; the note on stderr says the same. When the only state file is missing, stdout still says `Nothing has been played yet.` and the note follows on stderr.

- [ ] **Step 7: Run the tests to verify they pass**

Run: `swift test 2>&1 | grep "Test run with"`
Expected: `Test run with 87 tests in 11 suites passed` and `Test run with 83 tests in 11 suites passed`.

`doctor` does not fetch yet; Task 5 rewrites it.

- [ ] **Step 8: Commit**

```bash
git add Sources/PotterwatchCLI/CLI.swift Sources/PotterwatchCLI/Arguments.swift Sources/PotterwatchCLI/ListCommands.swift Sources/PotterwatchCLI/ListeningCommands.swift Tests/PotterwatchCLITests/Support.swift Tests/PotterwatchCLITests/FetchBeforeReadTests.swift
git commit -m "feat(cli): fetch from iCloud before reading and say what has not arrived"
```

---

### Task 5: Cards iCloud did not upload, and `doctor --repair`

**Files:**
- Modify: `Sources/PotterwatchCLI/Arguments.swift` (`--repair`)
- Modify: `Sources/PotterwatchCLI/CLI.swift` (usage, `--repair` check, `doctor` becomes `async`, `Format.upload`)
- Modify: `Sources/PotterwatchCLI/ListCommands.swift` (`ListRow.uploadProblem`, one line per stuck card)
- Modify: `Sources/PotterwatchCLI/ListeningCommands.swift` (`DoctorOutput`, `NotUploadedRow`, `doctor`)
- Test: `Tests/PotterwatchCLITests/UploadProblemTests.swift`

**Interfaces:**
- Consumes: `CardStore.cardUploadProblems()`, `CardStore.rewriteCard(id:)`, `CardStore.notDownloaded()` (Task 2); `CloudUploadProblem` (Task 1); `CLI.lines`, `openStore`, `FakeCloud` (Task 4).
- Produces:
  - `Arguments.repair: Bool`, set by `--repair`. `--repair` with any command other than `doctor` fails with exit 1 and `--repair works only with doctor.`
  - `static func Format.upload(_ problem: CloudUploadProblem) -> String`: `iCloud is full` for `.quotaExceeded`, the reason for `.other`.
  - `ListRow.uploadProblem: String?`; text line `  not uploaded to iCloud: <message>` at the end of that show's block.
  - `CLI.DoctorOutput` gains `notDownloaded: [String]?` (paths such as `state/<id>.json`), `notUploaded: [CLI.NotUploadedRow]?`, `rewritten: [String]?`. `struct NotUploadedRow: Codable, Equatable { id: String; title: String; kind: String; message: String }`, `kind` is `quotaExceeded` or `other`.
  - `doctor` exit codes stay: 0 when `problems` is empty, 1 when not, 2 when the folder is missing. A stuck card or a missing download is a report, not a problem: exit 0. A rewrite that fails adds `shows/<id>.json: could not write it again (<reason>)` to `problems`, so exit 1.
  - `doctor --json` carries: `folder`, `available`, `shows`, `states`, `problems` (as today), plus `notDownloaded`, `notUploaded`, and with `--repair` `rewritten` (ids written again; `[]` when none was stuck). Each new field is left out when there is nothing to say.

- [ ] **Step 1: Write the failing test**

File: `Tests/PotterwatchCLITests/UploadProblemTests.swift` (new)

```swift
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter UploadProblemTests 2>&1 | grep -E "error:" | head -5`
Expected: build errors such as `value of type 'CLI.DoctorOutput' has no member 'notUploaded'`.

- [ ] **Step 3: Parse `--repair`**

Edit `Sources/PotterwatchCLI/Arguments.swift`. Replace:

```swift
    var fetch = false

    /// Options that take a value. `--json` and `--fetch` are the flags without one.
```

With:

```swift
    var fetch = false
    var repair = false

    /// Options that take a value. `--json`, `--fetch` and `--repair` are the flags without one.
```

Edit `Sources/PotterwatchCLI/Arguments.swift`. Replace:

```swift
                arguments.fetch = true
            } else if valueOptions.contains(token) {
```

With:

```swift
                arguments.fetch = true
            } else if token == "--repair" {
                arguments.repair = true
            } else if valueOptions.contains(token) {
```

- [ ] **Step 4: Usage, the flag check, `Format.upload`**

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
          potterwatch doctor                            check the folder and every file in it
```

With:

```swift
          potterwatch doctor [--repair]                 check the folder and every file in it;
                                                        --repair writes cards iCloud did not upload again
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            guard let command = arguments.command else {
                return CLIResult(exitCode: 1, stderr: usage)
            }
```

With:

```swift
            guard let command = arguments.command else {
                return CLIResult(exitCode: 1, stderr: usage)
            }
            if arguments.repair && command != "doctor" {
                throw ArgumentError(message: "--repair works only with doctor.")
            }
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
            case "doctor": return try doctor(arguments, env)
```

With:

```swift
            case "doctor": return try await doctor(arguments, env)
```

Edit `Sources/PotterwatchCLI/CLI.swift`. Replace:

```swift
    /// `52 min`, at least `1 min`, or `unknown length`.
```

With:

```swift
    /// `iCloud is full`, or the system's reason for any other upload problem.
    static func upload(_ problem: CloudUploadProblem) -> String {
        switch problem {
        case .quotaExceeded: return "iCloud is full"
        case .other(let reason): return reason
        }
    }

    /// `52 min`, at least `1 min`, or `unknown length`.
```

- [ ] **Step 5: `list` says when a card did not upload**

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
        var stateNotDownloaded: Bool?
    }
```

With:

```swift
        var stateNotDownloaded: Bool?
        /// Why iCloud did not upload this show's card from this Mac, such as "iCloud is full".
        /// Left out when the card uploaded.
        var uploadProblem: String?
    }
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
        let waiting = store.notDownloaded()

        let rows = loaded.cards
```

With:

```swift
        let waiting = store.notDownloaded()
        let uploads = store.cardUploadProblems()

        let rows = loaded.cards
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
                    stateNotDownloaded: waiting.states.contains(card.id) ? true : nil)
```

With:

```swift
                    stateNotDownloaded: waiting.states.contains(card.id) ? true : nil,
                    uploadProblem: uploads[card.id].map(Format.upload))
```

Edit `Sources/PotterwatchCLI/ListCommands.swift`. Replace:

```swift
            if let error = row.lastCheckError { lines.append("  last check failed: \(error)") }
            return lines.joined(separator: "\n")
```

With:

```swift
            if let error = row.lastCheckError { lines.append("  last check failed: \(error)") }
            if let problem = row.uploadProblem { lines.append("  not uploaded to iCloud: \(problem)") }
            return lines.joined(separator: "\n")
```

- [ ] **Step 6: `doctor` fetches, reports and repairs**

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace:

```swift
    struct DoctorOutput: Codable, Equatable {
        var folder: String
        var available: Bool
        var shows: Int
        var states: Int
        var problems: [String]
    }
```

With:

```swift
    struct DoctorOutput: Codable, Equatable {
        var folder: String
        var available: Bool
        var shows: Int
        var states: Int
        var problems: [String]
        /// Files still only in iCloud, such as "state/3f9a1c0b7e2d.json". Left out when none.
        var notDownloaded: [String]?
        /// Cards that iCloud did not upload from this Mac. Left out when none.
        var notUploaded: [NotUploadedRow]?
        /// With `--repair`: ids of the cards written again. Left out without `--repair`.
        var rewritten: [String]?
    }

    struct NotUploadedRow: Codable, Equatable {
        var id: String
        var title: String
        /// `quotaExceeded` or `other`.
        var kind: String
        /// "iCloud is full", or the system's reason.
        var message: String
    }
```

Edit `Sources/PotterwatchCLI/ListeningCommands.swift`. Replace from the line `    // MARK: doctor` to the end of the file with:

```swift
    // MARK: doctor

    static func doctor(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = CardStore(folder: env.folder, status: env.cloud.status)
        var output = DoctorOutput(
            folder: env.folder.root.path, available: store.isAvailable,
            shows: 0, states: 0, problems: [])
        var exitCode: Int32 = 0

        if store.isAvailable {
            await env.cloud.fetch(env.folder, force: arguments.fetch)
            let cards = try store.loadCards()
            let states = try store.loadStates()
            output.shows = cards.cards.count
            output.states = states.states.count
            output.problems = cards.problems.map { "shows/\($0.message)" }
                + states.problems.map { "state/\($0.message)" }

            let titles = Dictionary(
                cards.cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            let waiting = store.notDownloaded()
            let waitingFiles = waiting.cards.map { "shows/\($0).json" }
                + waiting.states.map { "state/\($0).json" }
            output.notDownloaded = waitingFiles.isEmpty ? nil : waitingFiles

            let stuck = store.cardUploadProblems().sorted { $0.key < $1.key }.map { id, problem in
                NotUploadedRow(
                    id: id, title: titles[id] ?? id,
                    kind: problem == .quotaExceeded ? "quotaExceeded" : "other",
                    message: Format.upload(problem))
            }
            output.notUploaded = stuck.isEmpty ? nil : stuck

            if arguments.repair {
                var rewritten: [String] = []
                for row in stuck {
                    do {
                        if try store.rewriteCard(id: row.id) { rewritten.append(row.id) }
                    } catch {
                        output.problems.append(
                            "shows/\(row.id).json: could not write it again (\(error.localizedDescription))")
                    }
                }
                output.rewritten = rewritten
            }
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
        var text = """
            folder: \(output.folder)
            available: \(output.available ? "yes" : "no")
            shows: \(output.shows)
            state files: \(output.states)
            \(problems)
            """
        if let waiting = output.notDownloaded {
            text += "\nnot downloaded from iCloud yet:\n"
                + waiting.map { "  \($0)" }.joined(separator: "\n")
        }
        if let stuck = output.notUploaded {
            text += "\nnot uploaded to iCloud:\n"
                + stuck.map { "  \($0.title) (\($0.id)): \($0.message)" }.joined(separator: "\n")
            if let rewritten = output.rewritten {
                let names = stuck.filter { rewritten.contains($0.id) }
                    .map { "\($0.title) (\($0.id))" }.joined(separator: ", ")
                text += "\nwrote again: \(names). Run 'potterwatch doctor' in a minute to see "
                    + "whether iCloud took them."
            } else {
                text += "\nFree some iCloud space if it is full, then run "
                    + "'potterwatch doctor --repair' to write these cards again."
            }
        }
        return try emit(output, text: text, json: arguments.json, exitCode: exitCode)
    }
}
```

`doctor` fetches only when the folder exists, so a missing folder still answers at once with exit 2. It passes `--fetch` on like the other reading commands. Without `--repair` it writes nothing. With `--repair` it rewrites only the cards that have an upload problem, with their exact bytes, as a new file (a new inode), because the proof found that a stuck file uploads only after a fresh write.

- [ ] **Step 7: Run the tests to verify they pass**

Run: `swift test 2>&1 | grep "Test run with"`
Expected: `Test run with 87 tests in 11 suites passed` and `Test run with 93 tests in 12 suites passed`. 180 in all, 52 more than the 128 before this plan.

Run: `swift run potterwatch help | grep -A1 "potterwatch doctor"`
Expected:

```text
  potterwatch doctor [--repair]                 check the folder and every file in it;
                                                --repair writes cards iCloud did not upload again
```

- [ ] **Step 8: Commit**

```bash
git add Sources/PotterwatchCLI/Arguments.swift Sources/PotterwatchCLI/CLI.swift Sources/PotterwatchCLI/ListCommands.swift Sources/PotterwatchCLI/ListeningCommands.swift Tests/PotterwatchCLITests/UploadProblemTests.swift
git commit -m "feat(cli): report cards iCloud did not upload; doctor --repair writes them again"
```

---

### Task 6: Skill, README and design text

**Files:**
- Modify: `skill/SKILL.md`
- Modify: `README.md`
- Modify: `docs/superpowers/specs/2026-12-03-potterwatch-design.md` (sections 8 and 11)
- Modify: `docs/superpowers/plans/README.md`

**Interfaces:**
- Consumes: the behaviour from Tasks 3 to 5.
- Produces: text only. No code depends on it.

- [ ] **Step 1: The skill**

Edit `skill/SKILL.md`. Replace:

```markdown
| Check that everything is healthy | `potterwatch doctor --json` |
```

With:

```markdown
| Check that everything is healthy | `potterwatch doctor --json` |
| Send cards iCloud did not upload again | `potterwatch doctor --repair --json` |
| Ask iCloud for the phone's files again now | add `--fetch`, for example `potterwatch history --days 7 --fetch --json` |
```

Edit `skill/SKILL.md`. Replace:

```markdown
- `list` shows `lastCheckedAt`: the last time the phone checked that feed. If it is more than
  3 days old for every show, the phone has not opened the app or iCloud is not syncing; say so.
```

With:

```markdown
- `list` shows `lastCheckedAt`: the last time the phone checked that feed. If it is more than
  3 days old for every show, the phone has not opened the app or iCloud is not syncing; say so.
- Commands that read the phone's files ask iCloud for them at most once a minute: the first one
  takes about 5 seconds, the next ones within a minute are quick. What the owner played in the
  last minute may still be missing. Add `--fetch` when the owner says they just listened to
  something and the history looks old. When a phone file has not arrived, the tool says so: a `note: not downloaded from iCloud yet: ...` line, or with
  `--json` a `history` row with `status` `notDownloaded`, `stateNotDownloaded: true` on `list`
  and `episodes` rows, and `notDownloaded` in `new`. Tell the owner that part may be old.
- If `list` shows `not uploaded to iCloud: iCloud is full` (`uploadProblem` in JSON), that show
  has not reached the phone. Tell the owner that iCloud storage is full and the show will appear
  once space is freed. When the owner says it is, run `potterwatch doctor --repair`.
```

- [ ] **Step 2: The README**

Edit `README.md`. Replace:

```markdown
Set `POTTERWATCH_DIR` to use a folder other than the app's iCloud Drive folder.
```

With:

```markdown
Set `POTTERWATCH_DIR` to use a folder other than the app's iCloud Drive folder.

Commands that read what the phone wrote (`list`, `episodes`, `new`, `history`, `doctor`) first
ask iCloud for the phone's latest files. The first one adds about 5 seconds (at most 9); for the
next minute the others skip that step and wait only for files that are still downloading. Add
`--fetch` to ask iCloud again at once. Nothing keeps running afterwards. The tool remembers the
last ask in `~/Library/Caches/app.potterwatch.cli/last-fetch`. With `POTTERWATCH_DIR` set there
is nothing to fetch and no wait.

If iCloud did not upload a card, for example because iCloud was full, `potterwatch list` and
`potterwatch doctor` say so. Once there is space, `potterwatch doctor --repair` writes the card
again.
```

- [ ] **Step 3: The design, section 8**

Edit `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. Replace:

```markdown
| `potterwatch doctor` | Checks that the iCloud folder exists, that every card is valid, and that the state files are downloaded to the Mac. |
```

With:

```markdown
| `potterwatch doctor [--repair]` | Checks that the iCloud folder exists, that every card is valid, that the state files are downloaded to the Mac, and that iCloud uploaded every card. `--repair` writes a card that did not upload again. |
```

Edit `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. Replace:

```markdown
- If the fetch does not finish in time, the command still answers from what the Mac has, and says
  how old that data is.
```

With:

```markdown
- If the fetch does not finish in time, the command still answers from what the Mac has, and says
  which shows' files have not arrived, so that part of the answer may be old.
- The fetch (plan 07): `brctl monitor -t 5 iCloud.app.potterwatch.player`, at most once a
  minute (the tool remembers the last run in `~/Library/Caches/app.potterwatch.cli/last-fetch`;
  `--fetch` runs it again at once), then, every time, a download request for each file that is
  still a placeholder, waiting at most 3 more seconds. The tool never reads a placeholder.
- `list` and `doctor` say when iCloud did not upload a card from the Mac, with the words "iCloud
  is full" when the account is full.
```

- [ ] **Step 4: The design, section 11**

Edit `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. Replace:

```markdown
| iCloud is signed out, off for the app, or full. | The app works from its own database. Shows says that agent changes are not arriving. Phone-side adds are kept locally and written as cards when iCloud returns. |
```

With:

```markdown
| iCloud is signed out, off for the app, or full. | The app works from its own database. Shows says that agent changes are not arriving. Phone-side adds are kept locally and written as cards when iCloud returns. On the Mac, `potterwatch list` and `doctor` say "iCloud is full" for a card that did not upload, and `doctor --repair` writes it again. |
```

- [ ] **Step 5: The plans index**

Edit `docs/superpowers/plans/README.md`. Replace:

```markdown
| 06 | not written yet | App: motion, haptics, final install | Yes: test on the phone | 05 | waiting for 01 |
```

With:

```markdown
| 06 | not written yet | App: motion, haptics, final install | Yes: test on the phone | 05 | waiting for 01 |
| 07 | `2026-12-03-07-tool-fetch-and-cloud-status.md` | The tool fetches from iCloud before it reads, reports cards iCloud did not upload, retries the first write | No | 03, proof result | built, real check pending |
```

- [ ] **Step 6: Check the text**

Run: `grep -c "doctor --repair" skill/SKILL.md README.md docs/superpowers/specs/2026-12-03-potterwatch-design.md`
Expected: a count of 2 for `skill/SKILL.md` and 1 for each of the other two files.

Run: `swift test 2>&1 | grep "Test run with"`
Expected: the same two lines as Task 5 Step 7 (text changes do not touch code).

- [ ] **Step 7: Commit**

```bash
git add skill/SKILL.md README.md docs/superpowers/specs/2026-12-03-potterwatch-design.md docs/superpowers/plans/README.md
git commit -m "docs: the tool fetches before it reads and reports iCloud upload problems"
```

---

### Task 7: Install and check against the real iCloud folder

**Files:**
- Modify: `docs/superpowers/plans/README.md` (status of row 07)

**Interfaces:**
- Consumes: the finished tool and `scripts/install.sh` from plan 03.
- Produces: `/usr/local/bin/potterwatch` rebuilt; measured times; no file left in the iCloud folder; the marker `~/Library/Caches/app.potterwatch.cli/last-fetch` left in place as the tool's cache.

The real folder is `~/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents/`. Keep writes to the real folder small: the only file this task writes there is one card under 1 KB, and the same step removes it.

- [ ] **Step 1: Install**

Run: `scripts/install.sh`
Expected: the last two lines are `tool:  /usr/local/bin/potterwatch` and `skill: ~/.claude/skills/potterwatch -> <repo>/skill`.

- [ ] **Step 2: Look at the folder before**

```bash
ls -A "$HOME/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents/"; echo "exit=$?"
```

Expected: no file names, then `exit=0`. If anything is listed, write down the names; Step 5 must leave exactly those and nothing else.

- [ ] **Step 3: Time the reading commands on the real folder**

The step first deletes the freshness marker so the first command is a cold one; the tool creates it again.

```bash
unset POTTERWATCH_DIR
rm -f "$HOME/Library/Caches/app.potterwatch.cli/last-fetch"
for command in doctor list history; do
  /usr/bin/time -p potterwatch "$command"; echo "exit=$?"
done 2>&1
/usr/bin/time -p potterwatch history --fetch 2>&1; echo "exit=$?"
pgrep -fl "[b]rctl monitor" || echo "no brctl left"
ls -l "$HOME/Library/Caches/app.potterwatch.cli/last-fetch"
```

Expected, for the empty folder: `doctor` prints `available: yes`, `shows: 0`, `state files: 0`, `problems: none`; `list` prints `No shows on the list yet.`; `history` (both times) prints `Nothing has been played yet.`; each `exit=0`; no `note:` line. Times: `doctor` between 5.0 and 9.0 seconds; `list` and `history` under about 1 second each (they are inside the 60-second window and nothing is waiting); `history --fetch` between 5.0 and 9.0 seconds again. A trial build measured 5.26, 0.01, 0.02 and 5.12. Then `no brctl left`, and `ls` shows the empty marker file (size 0).

If `doctor` is under 5 s, `brctl` did not run: check that `/usr/bin/brctl` exists and that `POTTERWATCH_DIR` is unset. If `list` takes about 5 s, the marker was not written: check that `~/Library/Caches/app.potterwatch.cli/` can be created. Anything over 9 s is a bug in the bounds of `ICloudAccess.fetch`.

The marker stays: it is the tool's normal cache, outside the iCloud folder and the repository.

- [ ] **Step 4: Check that a plain folder has no wait**

```bash
POTTERWATCH_DIR="$(mktemp -d)" /usr/bin/time -p potterwatch list 2>&1
```

Expected: `No shows on the list yet.` and `real` under 1 second.

- [ ] **Step 5: One test card through the real folder, removed in the same step**

This uses the public internet (Apple's directory and one public feed) and writes one card of about 300 bytes into the real folder. The `trap` removes the card and the `shows/` folder it created even if a command in between fails.

```bash
unset POTTERWATCH_DIR
DIR="$HOME/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents"
SHOW="$(potterwatch search planet money --limit 1 --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["directoryId"])')"
CARD=""
cleanup() {
  if [ -n "$CARD" ]; then potterwatch remove "$CARD"; fi
  rmdir "$DIR/shows" 2>/dev/null
  echo "left in the folder:"; ls -A "$DIR"
}
trap cleanup EXIT
CARD="$(potterwatch add "$SHOW" --note "Plan 07 check." --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["card"]["id"])')"
wc -c "$DIR/shows/$CARD.json"
/usr/bin/time -p potterwatch list 2>&1
potterwatch doctor --json | python3 -c 'import json,sys; d=json.load(sys.stdin); print("problems", d["problems"], "notUploaded" in d, "notDownloaded" in d)'
```

Expected, in order: a byte count under 1024 for `shows/<id>.json` (410 bytes on 2026-12-03); the `list` block for the show with `note: Plan 07 check.` and no `not uploaded to iCloud` line, `real` under 9.0 (under about 1 s if Step 3 ended less than 60 s earlier, about 5 s otherwise); `problems [] False False`; then `Removed: ... (<id>).`, `left in the folder:` and nothing after it (or exactly the names written down in Step 2). The marker in `~/Library/Caches/app.potterwatch.cli/` stays. If `add` took a few seconds longer than usual, the first write into the folder hit `EDEADLK` and the retry worked; that is fine.

For the first seconds after the write, macOS gives the card Cocoa error 4355 ("Couldn't access your iCloud account. The iCloud servers might be unreachable or your settings might be incorrect.") while it uploads; it cleared after 2.6 to 5.6 s in three timed runs. The first build of this plan printed it as `not uploaded to iCloud` here. `CloudFileStatus.uploadErrorGrace` (30 s, added after that run, see `deviations-07.md`) keeps such an error out of `list` and `doctor` until it has lasted 30 s since the file's last write, so no line is expected. A `not uploaded to iCloud` line with any reason other than `iCloud is full` therefore means the card has been stuck for 30 s or more.

If `doctor` shows `notUploaded` with `iCloud is full`, the account is full: the check of the report worked, the card is removed by the trap anyway, and space must be freed before the app plans.

- [ ] **Step 6: Mark the plan done**

Edit `docs/superpowers/plans/README.md`. Replace:

```markdown
| 03, proof result | built, real check pending |
```

With:

```markdown
| 03, proof result | done |
```

```bash
git add docs/superpowers/plans/README.md
git commit -m "docs: plan 07 done, real iCloud check passed"
```

## What this plan does not prove

- That `brctl monitor` pulls a waiting phone file in the slow state. The proof saw it once. This plan runs it on every read; a later check with the phone (plan 04's checklist) should write a state file from the phone and run `potterwatch history` at once.
- That rewriting the stuck file itself makes it upload. In the proof, the stuck Mac file uploaded when the Mac wrote a different, new file. `doctor --repair` writes the stuck card itself, as a new file. If that is not enough when iCloud is full, `--repair` can also write and remove a tiny marker file; that is a follow-up, not part of this plan.
- That a 60-second window is short enough. A phone change made in the Mac's slow state within a minute of the last monitor run waits for the next run, or for `--fetch`; the placeholder step still catches any file the Mac already knows about.
- That 5 tries 1 second apart are enough for the first-write `EDEADLK`. The proof's next try came a minute later and worked.
