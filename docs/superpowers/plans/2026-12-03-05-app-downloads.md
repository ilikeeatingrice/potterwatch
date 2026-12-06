# App Slice 2: Downloads — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The phone keeps episodes on the phone and keeps itself up to date. It downloads the next unplayed episodes of each show in the show's list order (the newest ones when the show is sorted newest first; the ones below the episode played last when it is sorted oldest first), every episode in progress and every episode saved by hand, on Wi-Fi unless the owner allows mobile data, and deletes what is no longer wanted. iOS wakes it every few hours to check feeds and plan downloads. One show gets its two filters and the line that counts what they hide. Settings opens from Home. The owner can add a show by pasting a link and remove one with a long press. The app icon shows the number of new episodes. When agent changes cannot arrive (iCloud signed out, off for the app, or full), Shows says so and why.

**Architecture:** As in plan 04, everything that can run on a Mac goes into `PotterwatchAppCore`, test-first with `swift test`. New there:
- `DownloadPlanner`: a pure function per show.
- `Downloads`: applies the plans through the `Downloader` protocol, records download events, and handles save and remove by hand.
- `DownloadStore`: the files under Application Support, excluded from backup.
- `ShowAdder` and `ShowRemover`: add and remove on the phone.
- `CloudHealth`: one iCloud report, and stuck files written again.
- `CheckCycle`: the one check used at launch, on coming to the front, on pull-down, when the folder changes, and in the background.
- `CardSync` gains pending phone adds and the delete of a card removed on the phone.

The app target gains three thin adapters in `Platform/`:
- `BackgroundDownloads`: a background `URLSession`;
- `BackgroundRefresh`: a `BGAppRefreshTask` request, handled through SwiftUI's `.backgroundTask`;
- `BadgeUpdater`: badge permission and count.

It also gains two screens, `SettingsView` and `AddShowSheet`, and a `FilterChip` component. `AppModel` wires it all together and runs every check through `CheckCycle`.

**Tech Stack:** Same as plan 04: Swift 6 language mode with complete strict concurrency, SwiftUI, Observation, GRDB.swift 7.12.1, Swift Testing for the package, XCTest for UI tests, XcodeGen 2.49, Xcode 27.2, iOS 26 minimum (iOS 27.2 simulator). New frameworks in the app: BackgroundTasks, UserNotifications (badge only), Foundation's background `URLSession`, CryptoKit (in `PotterwatchAppCore`, for file names).

**Spec:** `docs/superpowers/specs/2026-12-03-potterwatch-design.md`, sections 5.3, 6.1 (background), 7.2, 7.3, 7.6, 7.7, 11. **Contract:** `docs/superpowers/plans/app-architecture.md`, section 6 row 05, and section 8 (plan 04 refinements). Exact signatures of plan 04 types are in plan 04's Interfaces blocks (`2026-12-03-04-app-play.md`).

## Global Constraints

- Run every command from the repository root unless a step says `cd App`.
- **Starting point.** Plan 04 is done through its Task 8, and the tool time-zone fix from `deviations-04.md` is in. This plan was checked against `main` at `117032c` (plan 06's file is the only change since `ca44f49`; no code changed).
  - Every "Old text" block below occurs exactly once in it.
  - If plan 04's Task 9 later changes a file this plan edits, apply the edit by hand and write a deviation.
- **Test counts.**
  - Before: 95 core, 97 tool, 73 app-core, so 265 package tests, and 1 UI test.
  - After: 95 core, 97 tool, 144 app-core, so 336 package tests, and 5 UI tests.
  - The tool and the core do not change.
- Swift 6 language mode, `SWIFT_STRICT_CONCURRENCY: complete` (from plan 04). Isolation in this plan:
  - Every new `PotterwatchAppCore` type is a `Sendable` struct (or enum), with no actor.
  - The test `FakeDownloader` is a `final class` marked `@unchecked Sendable`, and it guards its state with an `NSLock`.
  - `BackgroundDownloads` is **not** main-actor isolated. URLSession calls its delegate methods on the session's own serial `OperationQueue`. The class keeps its few mutable fields behind an `NSLock`, so it is `@unchecked Sendable`. It reports through an `AsyncStream`, which any thread may feed. Its `sessionId` is `nonisolated static let`, because SwiftUI's `.backgroundTask` reads it outside the main actor.
  - `BackgroundRefresh` is a caseless enum. Its `taskId` and `interval` are `nonisolated static let`.
  - The two `.backgroundTask` closures are `@Sendable` and run off the main actor. Each captures `model` in a capture list (`{ [model] in ... }`) and only `await`s one `@MainActor` method on it, so no main-actor state is touched from another thread.
  - `BadgeUpdater` is `@MainActor`.
- Tests:
  - They never use the network, the real iCloud folder, or real time.
  - They use plan 04's helpers by name: `World`, `TestClock`, `utc`, `date(_:)`, `tempFolder()`, `showA`, `showB`, `card(_:)`, `feedXML()`, `ScriptedTransport`, `ScriptedCloudFolder`, and the `World` extensions (`library`, `cloud`, `stateWriter`, `refresher`, `cardSync`, `transport(_:)`, `insertShow`, `insertEpisode`, `episode`, `show`).
  - This plan adds `FakeDownloader` and further `World` extensions (Tasks 3 to 8).
- In some sandboxes `NSFileCoordinator` fails (deviations-02-03.md). The suites that write through `DirectoryCloudFolder` must run outside such a sandbox:
  - `DownloadsTests`
  - `PhoneListChangesTests`
  - `ShowAdderTests`
  - `CloudHealthTests`
  - `CheckCycleTests`
  - plan 04's `CardSyncTests`
- **Downloaded files.**
  - They live in `Application Support/Potterwatch/Downloads/<showId>/<name>.<ext>`.
  - The folder is excluded from iCloud backup (`isExcludedFromBackup`).
  - The database stores each path relative to that folder.
  - The name is the first 16 hex digits of the SHA-256 of the episode's guid. The extension comes from `audioType`, else from the URL, else `mp3`.
  - The listening state files in iCloud are never deleted by anything in this plan.
- **Debug switches.** They exist only in Debug builds (`#if DEBUG`; XcodeGen's Debug configuration sets `DEBUG`). The phone build in Task 11 is a Debug build. There are two:
  - `-simulateICloudFull` makes every file read as "not uploaded because iCloud is full".
  - `-cleanupClockOffsetHours N` moves only the download rules' clock N hours forward.
- The UI test world (`-uiTestWorld`) has no downloader and no badge. No download starts and no permission question appears in UI tests.
- No animation and no haptic. New views call plan 04's still hooks where design 10.4 names them:
  - `riseIn(index:)` on the Settings groups;
  - `pressScale()` on every new button and chip;
  - `SavingDot` beside "Saving".

  Plan 06 fills the hooks.
- The look comes from `docs/mockups/*.dc.html` through `Theme` only. The mockups do not show two things, so this plan sets them:
  - **Off filter chip:** the same capsule as the on chip, with a 1.5 pt graphite outline and no check mark.
  - **Settings button on Home:** a slider glyph on the same 24-unit grid as the other glyphs.
- Signing: the team id comes only from the environment variable `DEVELOPMENT_TEAM`, exactly as in plan 04 Task 9. Never write it, an Apple account name or an email into any file. Simulator builds and UI tests use `CODE_SIGNING_ALLOWED=NO`.
- Never create or write anything under `~/Library/Mobile Documents/` from a build or test step.
- Write every deviation from this plan into `docs/superpowers/plans/deviations-05.md` (the task, what the plan said, what was done, and why). Commit it with its task.

## What needs the owner

- Nothing until Task 11.
- Task 11 Step 3: the phone connected by cable and unlocked. Automatic signing needs no new capability: background fetch and the task id are Info.plist entries only.
- Task 11 Step 5: about 30 minutes with the phone, for the checklist. On the same day, leave the phone on the charger, on Wi-Fi, overnight; the background check is read the next day.
- In iOS Settings, **General → Background App Refresh** must be on, for Potterwatch too. Checklist line 16 says how to check.

## Contract changes this plan needs

The contract is not edited by this plan. The planning session applies these to `app-architecture.md`.

1. **The 24-hour cleanup moves out of `CardSync`.** Contract section 4 says "Plan 05 adds [to CardSync]: pending phone adds, the 24-hour cleanup". In this plan, `CardSync` gains the pending adds and the delete of a card removed on the phone. Deciding which files to delete, including 24 hours after a card went missing, belongs to `DownloadPlanner` and is carried out by `Downloads`. That way one place owns every file deletion.
2. **`DownloadState` gains `removedByHand`.** Contract section 3 lists `none, queued, downloading, downloaded, failed`. A file the owner removed by hand must not be fetched again at the next check, and the schema has no other place to keep that. The value is stored as text, so no migration is needed.
3. **`SettingKey` gains `lastBackgroundCheckAt`.** Settings shows when iOS last ran a background check. It is the only way the owner can see that the background check works.
4. **`CloudStatus` gains `offForApp`.** The design names three reasons agent changes stop: signed out, off for the app, and iCloud full. Plan 04's `signedOut` covered the first two. `ICloudFolder` now returns `offForApp` when iCloud has an account but no container for the app.
5. **`CardSyncResult` gains `cardsWritten` and `cardsRemoved`.** Both are sorted show ids.
6. **`Downloader` signatures.** All are `async`:
   - `start(episode: DownloadRequest)`
   - `cancel(episode: EpisodeKey)`
   - `running() -> Set<EpisodeKey>`
   - `events() -> AsyncStream<DownloadEvent>`

   `DownloadEvent` is `started`, `finished(key, file:bytes:)` or `failed(key, reason)`. A `DownloadRequest` travels in the URLSession task's `taskDescription` as JSON. That way a download that ends after a relaunch can still be matched to its episode.
7. **New public types in `PotterwatchAppCore`:**
   - `DownloadSettings`, `DownloadPlan`, `DownloadPlanner`
   - `DownloadRequest`, `DownloadEvent`, `DownloadStore`
   - `Downloads`, `DownloadUsage`
   - `ShowRemover`, `ShowAdder`, `AddShowResult`, `AddShowError`
   - `CloudNotice`, `CloudReport`, `CloudHealth`, `SimulatedFullCloudFolder`
   - `CheckCycle`

   Also new: `Formats` gains `hiddenLine`, `storage`, `savedLine`, `keptPerShow` and `backgroundCheckLine`, and `EpisodeRecord` gains `hasDownload` and `isSaving`.
8. **App files added:**
   - `Components/FilterChip.swift`
   - `CheckGlyph` and `SlidersGlyph` in `Components/Glyphs.swift`
   - the UI test file `PotterwatchUITests/SettingsAndShowsTests.swift`

   `AppModel.debugCloud(_:)` is internal, so `UITestWorld` can use it.
9. **Design 7.6: "the 3 newest unplayed" becomes "the next 3 unplayed in the show's list order".** The planning session decided this, from the owner's rule "plays next follows the list down". Newest first is unchanged. Oldest first keeps the unplayed episodes below the episode played most recently (by `lastPlayedAt`, else `finishedAt`), or the oldest ones when nothing was played. Started and hand-saved episodes are kept outside the count, as before. Flipping the sort changes the kept set at the next plan. Please update design section 7.6 (and 5.3 if it repeats the rule).
10. **`CheckCycle` is the one check.** It is not in the contract. Without it, the foreground, the pull-down, the folder watcher and the background refresh would each order the same five steps by hand.

## File map

| File | Task | Responsibility |
| --- | --- | --- |
| `Sources/PotterwatchAppCore/Library.swift` | 1 | `SettingKey.lastBackgroundCheckAt` |
| `Sources/PotterwatchAppCore/DownloadSettings.swift` | 1 | Mobile data and episodes kept per show; the background check time |
| `Sources/PotterwatchAppCore/Formats+Downloads.swift` | 1 | Hidden-count line, storage, Settings lines |
| `Sources/PotterwatchAppCore/Records.swift`, `App/Potterwatch/Components/EpisodeRow.swift` | 2 | `DownloadState.removedByHand` and the row switch that must name it |
| `Sources/PotterwatchAppCore/DownloadPlanner.swift` | 2 | What to fetch and what to delete, per show |
| `Sources/PotterwatchAppCore/Downloader.swift` | 3 | `Downloader`, `DownloadRequest`, `DownloadEvent`, `DownloadStore` |
| `Sources/PotterwatchAppCore/Downloads.swift` | 4 | Applies plans, records events, save and remove by hand, reconcile, usage |
| `Sources/PotterwatchAppCore/CardSync.swift` | 5 | Pending phone adds written; cards removed on the phone deleted |
| `Sources/PotterwatchAppCore/ShowRemover.swift` | 5 | Remove on the phone |
| `Sources/PotterwatchAppCore/ShowAdder.swift` | 6 | Add on the phone |
| `Sources/PotterwatchAppCore/CloudFolder.swift`, `CloudHealth.swift` | 7 | `offForApp`; the iCloud report and notice; stuck files rewritten; the simulated full folder |
| `Sources/PotterwatchAppCore/CheckCycle.swift` | 8 | The one check |
| `Tests/PotterwatchAppCoreTests/*.swift` | 1 to 8 | Tests and the `DownloadSupport` helpers |
| `App/Potterwatch/Platform/BackgroundDownloads.swift`, `BackgroundRefresh.swift`, `BadgeUpdater.swift` | 9 | iOS adapters |
| `App/Potterwatch/AppModel.swift`, `PotterwatchApp.swift`, `UITestWorld.swift`, `Platform/ICloudFolder.swift`, `App/project.yml` | 9 | Wiring, background tasks, debug switches, `offForApp`, Info.plist, version 0.5 |
| `App/Potterwatch/Views/SettingsView.swift`, `AddShowSheet.swift`, `Components/FilterChip.swift`, `Components/Glyphs.swift` | 10 | New screens and parts |
| `App/Potterwatch/Views/HomeView.swift`, `ShowsView.swift`, `ShowView.swift` | 10 | Settings button, add and remove, notice, chips, hidden line, Saving mark, Save to phone |
| `App/PotterwatchUITests/SettingsAndShowsTests.swift` | 10 | Four UI tests for the new screens |
| `docs/superpowers/plans/README.md` | 11 | Row 05 |

---
### Task 1: Download settings and their wording

**Files:**
- Modify: `Sources/PotterwatchAppCore/Library.swift` (one `SettingKey` case)
- Create: `Sources/PotterwatchAppCore/DownloadSettings.swift`
- Create: `Sources/PotterwatchAppCore/Formats+Downloads.swift`
- Test: `Tests/PotterwatchAppCoreTests/DownloadSettingsTests.swift`
- Test: `Tests/PotterwatchAppCoreTests/DownloadFormatsTests.swift`

**Interfaces:**
- Consumes: `Library.setting(_:)`, `Library.set(_:to:)`, the internal `Library.setting(_:_:)` for a `Database`, `SettingKey`, `HiddenCounts`, `Formats.episodes(_:)`, `Formats.shortDate(_:now:calendar:)` (plan 04).
- Produces:
  - `SettingKey.lastBackgroundCheckAt`
  - `struct DownloadSettings: Equatable, Sendable { var allowCellular: Bool; var keepPerShow: Int; static let defaultKeepPerShow = 3; static let keepRange = 0...10; init(allowCellular: Bool = false, keepPerShow: Int = 3) }`
  - `Library.downloadSettings() throws -> DownloadSettings`, `setAllowCellularDownloads(_ allow: Bool) throws`, `setKeepPerShow(_ count: Int) throws` (kept between 0 and 10), `lastBackgroundCheckAt() throws -> Date?`, `recordBackgroundCheck(at: Date) throws`; internal `static func downloadSettings(_ db: Database) throws -> DownloadSettings`
  - `Formats.hiddenLine(_ counts: HiddenCounts) -> String?`, `storage(_ bytes: Int) -> String`, `savedLine(count: Int, bytes: Int) -> String`, `keptPerShow(_ count: Int) -> String`, `backgroundCheckLine(_ date: Date?, now: Date, calendar: Calendar) -> String`

Rules this task pins (design 7.3, 7.6, 7.7): mobile data is off until the owner turns it on; 3 episodes kept per show by default, 0 to 10; the hidden-count line names played episodes and short previews, in the singular for one, and is absent when the filters hide nothing; storage is in decimal MB and GB, as iOS Settings counts it.

- [ ] **Step 1: Write the failing tests**

`Tests/PotterwatchAppCoreTests/DownloadSettingsTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadSettingsTests {
    @Test func defaultsAreWiFiOnlyAndThreePerShow() throws {
        let world = try World()
        #expect(try world.library.downloadSettings() == DownloadSettings(allowCellular: false, keepPerShow: 3))
    }

    @Test func bothSettingsAreRemembered() throws {
        let world = try World()
        try world.library.setAllowCellularDownloads(true)
        try world.library.setKeepPerShow(7)
        #expect(try world.library.downloadSettings() == DownloadSettings(allowCellular: true, keepPerShow: 7))
    }

    @Test func episodesKeptPerShowStaysBetweenZeroAndTen() throws {
        let world = try World()
        try world.library.setKeepPerShow(14)
        #expect(try world.library.downloadSettings().keepPerShow == 10)
        try world.library.setKeepPerShow(-2)
        #expect(try world.library.downloadSettings().keepPerShow == 0)
    }

    @Test func theLastBackgroundCheckIsRecorded() throws {
        let world = try World()
        #expect(try world.library.lastBackgroundCheckAt() == nil)
        try world.library.recordBackgroundCheck(at: date("2026-12-04T06:12:00Z"))
        #expect(try world.library.lastBackgroundCheckAt() == date("2026-12-04T06:12:00Z"))
    }
}
```

`Tests/PotterwatchAppCoreTests/DownloadFormatsTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadFormatsTests {
    let now = date("2026-12-04T12:00:00Z")

    @Test func hiddenLineNamesWhatEachFilterHides() {
        #expect(Formats.hiddenLine(HiddenCounts(played: 210, previews: 3))
            == "Hidden by your filters: 210 played episodes and 3 short previews.")
        #expect(Formats.hiddenLine(HiddenCounts(played: 1, previews: 0))
            == "Hidden by your filters: 1 played episode.")
        #expect(Formats.hiddenLine(HiddenCounts(played: 0, previews: 1))
            == "Hidden by your filters: 1 short preview.")
        #expect(Formats.hiddenLine(HiddenCounts(played: 0, previews: 0)) == nil)
    }

    @Test func storageInMegabytesAndGigabytes() {
        #expect(Formats.storage(0) == "0 MB")
        #expect(Formats.storage(300_000) == "1 MB")
        #expect(Formats.storage(142_400_000) == "142 MB")
        #expect(Formats.storage(1_234_000_000) == "1.2 GB")
    }

    @Test func savedLineCountsEpisodesAndBytes() {
        #expect(Formats.savedLine(count: 0, bytes: 0) == "Nothing saved on the phone")
        #expect(Formats.savedLine(count: 1, bytes: 52_000_000) == "1 episode · 52 MB")
        #expect(Formats.savedLine(count: 3, bytes: 142_400_000) == "3 episodes · 142 MB")
    }

    @Test func keptPerShow() {
        #expect(Formats.keptPerShow(0) == "None")
        #expect(Formats.keptPerShow(1) == "1 episode")
        #expect(Formats.keptPerShow(3) == "3 episodes")
    }

    @Test func backgroundCheckLine() {
        #expect(Formats.backgroundCheckLine(nil, now: now, calendar: utc)
            == "No background check yet")
        #expect(Formats.backgroundCheckLine(date("2026-12-04T06:12:00Z"), now: now, calendar: utc)
            == "Last background check today at 6:12")
        #expect(Formats.backgroundCheckLine(date("2026-12-02T23:05:00Z"), now: now, calendar: utc)
            == "Last background check Dec 2 at 23:05")
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter "DownloadSettingsTests|DownloadFormatsTests" 2>&1 | grep -E "error:" | head -3`
Expected: the build fails, for example `error: value of type 'Library' has no member 'downloadSettings'` and `error: type 'Formats' has no member 'hiddenLine'`.

- [ ] **Step 3: Write the implementation**

Old text in `Sources/PotterwatchAppCore/Library.swift`:

```swift
    case keepPerShow
    case lastFeedCheckAt
}
```

New text in `Sources/PotterwatchAppCore/Library.swift`:

```swift
    case keepPerShow
    case lastFeedCheckAt
    /// Plan 05: when iOS last ran a background refresh.
    case lastBackgroundCheckAt
}
```

`Sources/PotterwatchAppCore/DownloadSettings.swift`:

```swift
import Foundation
import GRDB

/// The two download settings (design 7.6 and 7.7).
public struct DownloadSettings: Equatable, Sendable {
    public static let defaultKeepPerShow = 3
    public static let keepRange = 0...10

    /// False: downloads wait for Wi-Fi.
    public var allowCellular: Bool
    /// How many of the newest unplayed episodes of each show stay on the phone.
    public var keepPerShow: Int

    public init(allowCellular: Bool = false, keepPerShow: Int = DownloadSettings.defaultKeepPerShow) {
        self.allowCellular = allowCellular
        self.keepPerShow = keepPerShow
    }
}

extension Library {
    public func downloadSettings() throws -> DownloadSettings {
        try database.writer.read { db in try Self.downloadSettings(db) }
    }

    public func setAllowCellularDownloads(_ allow: Bool) throws {
        try set(.allowCellularDownloads, to: allow ? "true" : "false")
    }

    /// Kept between 0 and 10.
    public func setKeepPerShow(_ count: Int) throws {
        let range = DownloadSettings.keepRange
        try set(.keepPerShow, to: String(min(max(count, range.lowerBound), range.upperBound)))
    }

    /// When a background refresh last ran. Settings shows it, so the owner can tell iOS ran one.
    public func lastBackgroundCheckAt() throws -> Date? {
        try setting(.lastBackgroundCheckAt).flatMap { ISO8601DateFormatter().date(from: $0) }
    }

    public func recordBackgroundCheck(at date: Date) throws {
        try set(.lastBackgroundCheckAt, to: ISO8601DateFormatter().string(from: date))
    }

    static func downloadSettings(_ db: Database) throws -> DownloadSettings {
        let range = DownloadSettings.keepRange
        let keep = try setting(db, .keepPerShow).flatMap(Int.init) ?? DownloadSettings.defaultKeepPerShow
        return DownloadSettings(
            allowCellular: try setting(db, .allowCellularDownloads) == "true",
            keepPerShow: min(max(keep, range.lowerBound), range.upperBound))
    }
}
```

`Sources/PotterwatchAppCore/Formats+Downloads.swift`:

```swift
import Foundation

/// The wording plan 05 adds: the hidden-count line, storage, and the Settings lines.
extension Formats {
    /// `Hidden by your filters: 210 played episodes and 3 short previews.` Nil when the filters
    /// hide nothing.
    public static func hiddenLine(_ counts: HiddenCounts) -> String? {
        var parts: [String] = []
        if counts.played > 0 {
            parts.append(counts.played == 1 ? "1 played episode" : "\(counts.played) played episodes")
        }
        if counts.previews > 0 {
            parts.append(counts.previews == 1 ? "1 short preview" : "\(counts.previews) short previews")
        }
        guard !parts.isEmpty else { return nil }
        return "Hidden by your filters: " + parts.joined(separator: " and ") + "."
    }

    /// `0 MB`, `142 MB`, `1.2 GB`. Decimal units, as iOS Settings counts storage.
    public static func storage(_ bytes: Int) -> String {
        guard bytes > 0 else { return "0 MB" }
        let megabytes = Double(bytes) / 1_000_000
        if megabytes >= 1000 {
            return String(format: "%.1f GB", megabytes / 1000)
        }
        return "\(max(1, Int(megabytes.rounded()))) MB"
    }

    /// `3 episodes · 142 MB`, or `Nothing saved on the phone`.
    public static func savedLine(count: Int, bytes: Int) -> String {
        guard count > 0 else { return "Nothing saved on the phone" }
        return "\(episodes(count)) · \(storage(bytes))"
    }

    /// The value next to "Episodes kept per show": `None`, `1 episode`, `3 episodes`.
    public static func keptPerShow(_ count: Int) -> String {
        count == 0 ? "None" : episodes(count)
    }

    /// `Last background check today at 6:12`, `Last background check Dec 2 at 23:05`.
    public static func backgroundCheckLine(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return "No background check yet" }
        let time = timeOfDay(date, calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) {
            return "Last background check today at \(time)"
        }
        return "Last background check \(shortDate(date, now: now, calendar: calendar)) at \(time)"
    }

    private static func timeOfDay(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "H:mm"
        return formatter.string(from: date)
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter "DownloadSettingsTests|DownloadFormatsTests" 2>&1 | tail -3`
Expected: `Test run with 9 tests in 2 suites passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/Library.swift Sources/PotterwatchAppCore/DownloadSettings.swift \
  Sources/PotterwatchAppCore/Formats+Downloads.swift \
  Tests/PotterwatchAppCoreTests/DownloadSettingsTests.swift Tests/PotterwatchAppCoreTests/DownloadFormatsTests.swift
git commit -m "feat(app-core): download settings and their wording"
```

---

### Task 2: `DownloadPlanner` and the `removedByHand` state

**Files:**
- Modify: `Sources/PotterwatchAppCore/Records.swift` (one `DownloadState` case)
- Modify: `App/Potterwatch/Components/EpisodeRow.swift` (its `switch` over `DownloadState` must name the new case, or the app stops compiling)
- Create: `Sources/PotterwatchAppCore/DownloadPlanner.swift`
- Test: `Tests/PotterwatchAppCoreTests/DownloadPlannerTests.swift`

**Interfaces:**
- Consumes: `ShowRecord` (`removedAt`, `cardMissingSince`, `removalConfirmedOnPhone`, `hidePreviews`), `EpisodeRecord` (`key`, `isFinished`, `finishedAt`, `positionSec`, `savedByHand`, `downloadState`, `downloadFailuresToday`, `lastDownloadAttemptAt`, `lastPlayedAt`, `goneFromFeed`, `audioUrl`, `publishedAt`, `isShortPreview`, internal `playNextCandidate`), `ShowRecord.sort` (plan 04); `PlayNext.ordered(_:by:)` (core), the same function that orders the One show list and plays next.
- Produces:
  - `DownloadState.removedByHand`
  - `struct DownloadPlan: Equatable, Sendable { var fetch: [EpisodeKey]; var delete: [EpisodeKey]; init(fetch: [EpisodeKey] = [], delete: [EpisodeKey] = []) }`
  - `enum DownloadPlanner { static let finishedKeep: TimeInterval; static let removedKeep: TimeInterval; static let failuresPerDay = 3; static func plan(show: ShowRecord, episodes: [EpisodeRecord], keepPerShow: Int, now: Date, calendar: Calendar) -> DownloadPlan; static func wantedKeys(show: ShowRecord, episodes: [EpisodeRecord], keepPerShow: Int) -> Set<EpisodeKey>; static func mayRetry(_ episode: EpisodeRecord, now: Date, calendar: Calendar) -> Bool }`; internal `isFetchable(_:)`, `listOrder(show:episodes:) -> [EpisodeRecord]`, `lastPlayedIndex(in:) -> Int?`
  - `EpisodeRecord.hasDownload: Bool` (queued, downloading or downloaded), `EpisodeRecord.isSaving: Bool` (queued or downloading)

Rules this task pins (design 5.3, 7.6, 11):
- Wanted: the next `keepPerShow` unplayed, unstarted episodes in the show's list order, every started one, and every one saved by hand. A short preview counts only while the show shows previews. The list order is the one One show displays (`PlayNext.ordered`), so the phone keeps what plays next (the planning session's decision, from the owner's rule "plays next follows the list down"):
  - Newest first: the newest unplayed episodes.
  - Oldest first: the unplayed episodes below the anchor, the episode of the show played most recently (in progress or finished; by `lastPlayedAt`, else `finishedAt`). With nothing played in the show, the oldest unplayed episodes from the top of the list. When the anchor is the last episode, no unplayed episode is kept.
  - Flipping the sort switch changes the kept set at the next plan (`AppModel.setSort` plans at once). Files that fall out are deleted like any other unwanted file; started and hand-saved episodes stay.
- A file removed by hand keeps its place in that count, so the next one down is not fetched in its stead; it is not fetched again.
- A finished episode is never fetched; its file is deleted 24 hours after `finishedAt`, saved by hand or not.
- An unwanted file (or running download) of an unfinished episode is deleted.
- A failed download is due again at the next check, unless it already failed 3 times on the day of its last try (the counter starts again on a new calendar day).
- Only `http` and `https` addresses of episodes still in the feed are fetched.
- A removed show: nothing happens for 24 hours after `cardMissingSince` (or `removedAt` when that is missing); then every file goes. A removal confirmed on the phone deletes at once.

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchAppCoreTests/DownloadPlannerTests.swift`:

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadPlannerTests {
    let now = date("2026-12-04T12:00:00Z")

    private func show(_ edit: (inout ShowRecord) -> Void = { _ in }) -> ShowRecord {
        var show = ShowRecord(card: card(showA))
        edit(&show)
        return show
    }

    /// One episode of show A, published `day` days before 4 Dec 2026.
    private func episode(
        _ guid: String, day: Int, position: Double = 0, finished: Date? = nil,
        state: DownloadState = .none, saved: Bool = false, type: String? = nil,
        duration: Int = 3000, failures: Int = 0, lastAttempt: Date? = nil,
        gone: Bool = false, audioUrl: String? = nil, played: Date? = nil
    ) -> EpisodeRecord {
        var record = EpisodeRecord(
            showId: showA, guid: guid, title: guid,
            publishedAt: now.addingTimeInterval(-Double(day) * 86_400),
            audioUrl: audioUrl ?? "https://example.com/audio/\(guid).mp3", durationSec: duration,
            episodeType: type, firstSeenAt: date("2026-11-01T00:00:00Z"),
            positionSec: position, finishedAt: finished)
        record.downloadState = state
        record.downloadFile = state == .downloaded ? "\(showA)/\(guid).mp3" : nil
        record.savedByHand = saved
        record.downloadFailuresToday = failures
        record.lastDownloadAttemptAt = lastAttempt
        record.goneFromFeed = gone
        record.lastPlayedAt = played
        return record
    }

    private func hours(_ count: Double) -> Date { now.addingTimeInterval(-count * 3600) }

    private var oldestFirst: ShowRecord { show { $0.sort = .oldestFirst } }

    /// Seven episodes, ep-6 the oldest. The owner finished ep-5 three days ago, is in the middle
    /// of ep-4 (played an hour ago: the anchor), and finished ep-2 two days ago.
    private func listenedShow(downloaded: Set<String> = []) -> [EpisodeRecord] {
        func state(_ guid: String) -> DownloadState { downloaded.contains(guid) ? .downloaded : .none }
        return [
            episode("ep-6", day: 6, state: state("ep-6")),
            episode("ep-5", day: 5, finished: hours(72), played: hours(72)),
            episode("ep-4", day: 4, position: 600, state: state("ep-4"), played: hours(1)),
            episode("ep-3", day: 3, state: state("ep-3")),
            episode("ep-2", day: 2, finished: hours(48), played: hours(48)),
            episode("ep-1", day: 1, state: state("ep-1")),
            episode("ep-0", day: 0, state: state("ep-0")),
        ]
    }

    private func plan(
        _ episodes: [EpisodeRecord], keep: Int = 3, show: ShowRecord? = nil
    ) -> (fetch: [String], delete: [String]) {
        let result = DownloadPlanner.plan(
            show: show ?? self.show(), episodes: episodes, keepPerShow: keep, now: now, calendar: utc)
        return (result.fetch.map(\.guid), result.delete.map(\.guid))
    }

    @Test func theNewestUnplayedEpisodesAreFetchedUpToTheSetting() {
        let episodes = (1...5).map { episode("ep-\($0)", day: $0) }
        #expect(plan(episodes).fetch == ["ep-1", "ep-2", "ep-3"])
        #expect(plan(episodes, keep: 1).fetch == ["ep-1"])
        #expect(plan(episodes, keep: 10).fetch == ["ep-1", "ep-2", "ep-3", "ep-4", "ep-5"])
    }

    @Test func oldestFirstWithNothingPlayedKeepsTheOldestUnplayed() {
        let episodes = (1...5).map { episode("ep-\($0)", day: $0) }
        #expect(plan(episodes, show: oldestFirst).fetch == ["ep-5", "ep-4", "ep-3"])
    }

    @Test func oldestFirstKeepsTheUnplayedEpisodesAfterTheOneLastPlayed() {
        // ep-6 lies above the anchor: its file goes. ep-4 is kept because it is started.
        let episodes = listenedShow(downloaded: ["ep-6"])
        #expect(plan(episodes, keep: 2, show: oldestFirst) == (["ep-4", "ep-3", "ep-1"], ["ep-6"]))
    }

    @Test func oldestFirstWithTheLastEpisodePlayedKeepsNoUnplayedOnes() {
        // ep-1 was marked played an hour ago with no play time, so `finishedAt` makes it the
        // anchor, ahead of ep-4, played five days ago. Nothing is below it.
        let episodes = [
            episode("ep-4", day: 4, position: 300, state: .downloaded, played: hours(120)),
            episode("ep-3", day: 3, state: .downloaded, saved: true),
            episode("ep-2", day: 2, state: .downloaded),
            episode("ep-1", day: 1, finished: hours(1)),
        ]
        #expect(plan(episodes, show: oldestFirst) == ([], ["ep-2"]))
    }

    @Test func newestFirstIgnoresWhatWasPlayedLast() {
        let episodes = listenedShow(downloaded: ["ep-6"])
        #expect(plan(episodes, keep: 2) == (["ep-0", "ep-1", "ep-4"], ["ep-6"]))
    }

    @Test func flippingTheSortChangesWhatIsKept() {
        let episodes = listenedShow(downloaded: ["ep-4", "ep-3", "ep-1"])
        #expect(plan(episodes, keep: 2, show: oldestFirst) == ([], []))
        #expect(plan(episodes, keep: 2) == (["ep-0"], ["ep-3"]))
    }

    @Test func startedAndSavedEpisodesAreKeptEvenWithZeroPerShow() {
        let episodes = [
            episode("new", day: 1),
            episode("started", day: 20, position: 600),
            episode("saved", day: 40, saved: true),
        ]
        #expect(plan(episodes, keep: 0).fetch == ["started", "saved"])
        #expect(plan(episodes, keep: 1).fetch == ["new", "started", "saved"])
    }

    @Test func whatIsOnThePhoneOrOnItsWayIsNotFetchedAgain() {
        let episodes = [
            episode("done", day: 1, state: .downloaded),
            episode("waiting", day: 2, state: .queued),
            episode("coming", day: 3, state: .downloading),
            episode("ep-4", day: 4),
        ]
        #expect(plan(episodes, keep: 4) == (["ep-4"], []))
    }

    @Test func shortPreviewsAreLeftOutWhileTheShowHidesThem() {
        let episodes = [
            episode("trailer", day: 1, type: "trailer"),
            episode("teaser", day: 2, duration: 120),
            episode("ep-3", day: 3),
        ]
        #expect(plan(episodes, keep: 2).fetch == ["ep-3"])
        let showing = show { $0.hidePreviews = false }
        #expect(plan(episodes, keep: 2, show: showing).fetch == ["trailer", "teaser"])
    }

    @Test func onlyWebAddressesStillInTheFeedAreFetched() {
        let episodes = [
            episode("gone", day: 1, gone: true),
            episode("restored", day: 2, position: 100, audioUrl: ""),
            episode("local", day: 3, audioUrl: "file:///tmp/a.mp3"),
            episode("ep-4", day: 4),
        ]
        #expect(plan(episodes, keep: 3).fetch == ["ep-4"])
    }

    @Test func aFinishedEpisodeIsDeleted24HoursAfterItFinished() {
        let recent = episode("recent", day: 3, finished: now.addingTimeInterval(-23 * 3600), state: .downloaded)
        let old = episode("old", day: 4, finished: now.addingTimeInterval(-24 * 3600), state: .downloaded)
        let savedOld = episode(
            "saved-old", day: 5, finished: now.addingTimeInterval(-30 * 3600), state: .downloaded,
            saved: true)
        #expect(plan([recent, old, savedOld]) == ([], ["old", "saved-old"]))
    }

    @Test func aFinishedEpisodeIsNeverFetched() {
        let finished = episode("finished", day: 1, finished: now.addingTimeInterval(-3600), saved: true)
        #expect(plan([finished]) == ([], []))
    }

    @Test func anEpisodeThatLeftTheKeptSetIsDeleted() {
        let episodes = [
            episode("ep-1", day: 1),
            episode("ep-2", day: 2, state: .downloaded),
            episode("ep-3", day: 3, state: .downloaded),
            episode("ep-4", day: 4, state: .downloaded),
            episode("ep-5", day: 5, state: .queued),
        ]
        #expect(plan(episodes) == (["ep-1"], ["ep-4", "ep-5"]))
    }

    @Test func anEpisodeRemovedByHandHoldsItsPlaceAndIsNotFetched() {
        let episodes = [
            episode("ep-1", day: 1, state: .removedByHand),
            episode("ep-2", day: 2),
            episode("ep-3", day: 3),
        ]
        #expect(plan(episodes, keep: 2).fetch == ["ep-2"])
    }

    @Test func aFailedDownloadIsRetriedAtMostThreeTimesADay() {
        let today = now.addingTimeInterval(-3600)
        let yesterday = now.addingTimeInterval(-20 * 3600)
        #expect(plan([episode("a", day: 1, state: .failed, failures: 2, lastAttempt: today)]).fetch == ["a"])
        #expect(plan([episode("a", day: 1, state: .failed, failures: 3, lastAttempt: today)]).fetch == [])
        #expect(plan([episode("a", day: 1, state: .failed, failures: 3, lastAttempt: yesterday)]).fetch == ["a"])
    }

    @Test func aShowWhoseCardWentMissingKeepsItsDownloadsFor24Hours() {
        let episodes = [
            episode("saved", day: 1, state: .downloaded),
            episode("coming", day: 2, state: .downloading),
            episode("plain", day: 3),
        ]
        let missing23h = show {
            $0.removedAt = now.addingTimeInterval(-23 * 3600)
            $0.cardMissingSince = now.addingTimeInterval(-23 * 3600)
        }
        #expect(plan(episodes, show: missing23h) == ([], []))
        let missing24h = show {
            $0.removedAt = now.addingTimeInterval(-24 * 3600)
            $0.cardMissingSince = now.addingTimeInterval(-24 * 3600)
        }
        #expect(plan(episodes, show: missing24h) == ([], ["saved", "coming"]))
    }

    @Test func aRemovalConfirmedOnThePhoneDeletesAtOnce() {
        let removed = show {
            $0.removedAt = now
            $0.cardMissingSince = now
            $0.removalConfirmedOnPhone = true
        }
        #expect(plan([episode("saved", day: 1, state: .downloaded)], show: removed) == ([], ["saved"]))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DownloadPlannerTests 2>&1 | grep -E "error:" | head -3`
Expected: the build fails with `error: cannot find 'DownloadPlanner' in scope`.

- [ ] **Step 3: Write the implementation**

Old text in `Sources/PotterwatchAppCore/Records.swift`:

```swift
    case downloaded
    case failed
}
```

New text in `Sources/PotterwatchAppCore/Records.swift`:

```swift
    case downloaded
    case failed
    /// Plan 05: the owner removed the file by hand. Not fetched again until it is saved by hand.
    case removedByHand
}
```

Old text in `App/Potterwatch/Components/EpisodeRow.swift`:

```swift
        case .none, .failed:
            EmptyView()
```

New text in `App/Potterwatch/Components/EpisodeRow.swift`:

```swift
        case .none, .failed, .removedByHand:
            EmptyView()
```

`Sources/PotterwatchAppCore/DownloadPlanner.swift`:

```swift
import Foundation
import PotterwatchCore

/// Which audio files of one show to fetch and which to delete, in the show's list order.
public struct DownloadPlan: Equatable, Sendable {
    public var fetch: [EpisodeKey]
    /// Files to delete, and downloads still running to cancel.
    public var delete: [EpisodeKey]

    public init(fetch: [EpisodeKey] = [], delete: [EpisodeKey] = []) {
        self.fetch = fetch
        self.delete = delete
    }
}

/// The download rules of design 5.3, 7.6 and 11, as one pure function per show.
///
/// - The phone keeps the next `keepPerShow` unplayed episodes in the show's list order, every
///   started episode, and every episode saved by hand. Short previews count only while the
///   show shows them.
///   - Newest first: the newest unplayed episodes.
///   - Oldest first: the unplayed episodes below the one the owner played last (by
///     `lastPlayedAt`, else `finishedAt`); with nothing played, the oldest ones.
/// - A finished episode's file is deleted 24 hours after it finished, saved by hand or not.
/// - A file the owner removed by hand is not fetched again unless it is saved by hand.
/// - A failed download is tried again at the next check, at most 3 failures a day.
/// - A show whose card went missing keeps its files for 24 hours; a removal confirmed on the
///   phone deletes them at once.
public enum DownloadPlanner {
    public static let finishedKeep: TimeInterval = 24 * 60 * 60
    public static let removedKeep: TimeInterval = 24 * 60 * 60
    public static let failuresPerDay = 3

    public static func plan(
        show: ShowRecord, episodes: [EpisodeRecord], keepPerShow: Int, now: Date,
        calendar: Calendar
    ) -> DownloadPlan {
        let ordered = listOrder(show: show, episodes: episodes)
        if let removedAt = show.removedAt {
            let missingSince = show.cardMissingSince ?? removedAt
            guard show.removalConfirmedOnPhone
                    || now.timeIntervalSince(missingSince) >= removedKeep
            else { return DownloadPlan() }
            return DownloadPlan(delete: ordered.filter(\.hasDownload).map(\.key))
        }

        let wanted = wantedKeys(show: show, episodes: ordered, keepPerShow: keepPerShow)
        var plan = DownloadPlan()
        for episode in ordered {
            if let finishedAt = episode.finishedAt {
                if episode.hasDownload && now.timeIntervalSince(finishedAt) >= finishedKeep {
                    plan.delete.append(episode.key)
                }
                continue
            }
            if wanted.contains(episode.key) {
                let due = episode.downloadState == .none
                    || (episode.downloadState == .failed && mayRetry(episode, now: now, calendar: calendar))
                if due && isFetchable(episode) { plan.fetch.append(episode.key) }
            } else if episode.hasDownload {
                plan.delete.append(episode.key)
            }
        }
        return plan
    }

    /// The unfinished episodes the phone keeps: the next unplayed ones in list order, every
    /// started one, every one saved by hand.
    public static func wantedKeys(
        show: ShowRecord, episodes: [EpisodeRecord], keepPerShow: Int
    ) -> Set<EpisodeKey> {
        let unfinished = episodes.filter { !$0.isFinished }
        var list = listOrder(show: show, episodes: episodes)
        if show.sort == .oldestFirst, let anchor = lastPlayedIndex(in: list) {
            list = Array(list[(anchor + 1)...])
        }
        let next = list
            .filter { episode in
                !episode.isFinished
                    && episode.positionSec == 0
                    && !(show.hidePreviews && episode.isShortPreview)
                    && (isFetchable(episode) || episode.hasDownload
                        || episode.downloadState == .removedByHand)
            }
            .prefix(max(0, keepPerShow))
        let kept = unfinished.filter { $0.positionSec > 0 || $0.savedByHand }
        return Set(next.map(\.key) + kept.map(\.key))
    }

    /// The episode the owner played last, in progress or finished: the latest `lastPlayedAt`,
    /// else `finishedAt` (an episode marked played without playing).
    static func lastPlayedIndex(in list: [EpisodeRecord]) -> Int? {
        list.indices
            .compactMap { index in (list[index].lastPlayedAt ?? list[index].finishedAt).map { (index, $0) } }
            .max { $0.1 < $1.1 }?
            .0
    }

    /// True unless the episode already failed 3 times on the day of its last try.
    public static func mayRetry(_ episode: EpisodeRecord, now: Date, calendar: Calendar) -> Bool {
        guard let last = episode.lastDownloadAttemptAt, calendar.isDate(last, inSameDayAs: now)
        else { return true }
        return episode.downloadFailuresToday < failuresPerDay
    }

    /// A web address of an episode the feed still lists.
    static func isFetchable(_ episode: EpisodeRecord) -> Bool {
        !episode.goneFromFeed
            && (episode.audioUrl.hasPrefix("https://") || episode.audioUrl.hasPrefix("http://"))
    }

    /// The show's list as One show displays it: feed order (newest first, ties by guid, undated
    /// last) through the same `PlayNext.ordered` that the list and plays-next use.
    static func listOrder(show: ShowRecord, episodes: [EpisodeRecord]) -> [EpisodeRecord] {
        let feedOrder = episodes.sorted { left, right in
            let a = left.publishedAt ?? .distantPast
            let b = right.publishedAt ?? .distantPast
            return a != b ? a > b : left.guid < right.guid
        }
        let byGuid = Dictionary(feedOrder.map { ($0.guid, $0) }, uniquingKeysWith: { first, _ in first })
        return PlayNext.ordered(feedOrder.map(\.playNextCandidate), by: show.sort)
            .compactMap { byGuid[$0.guid] }
    }
}

extension EpisodeRecord {
    /// A file on the phone, or a download on its way.
    public var hasDownload: Bool {
        downloadState == .downloaded || downloadState == .queued || downloadState == .downloading
    }

    /// Queued or downloading: the "Saving" mark.
    public var isSaving: Bool {
        downloadState == .queued || downloadState == .downloading
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DownloadPlannerTests 2>&1 | tail -3`
Expected: `Test run with 17 tests in 1 suite passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/Records.swift App/Potterwatch/Components/EpisodeRow.swift \
  Sources/PotterwatchAppCore/DownloadPlanner.swift Tests/PotterwatchAppCoreTests/DownloadPlannerTests.swift
git commit -m "feat(app-core): download planner decides what to fetch and what to delete"
```

---

### Task 3: `Downloader`, `DownloadRequest`, `DownloadStore`

**Files:**
- Create: `Sources/PotterwatchAppCore/Downloader.swift`
- Create: `Tests/PotterwatchAppCoreTests/DownloadSupport.swift`
- Test: `Tests/PotterwatchAppCoreTests/DownloadStoreTests.swift`

**Interfaces:**
- Consumes: `EpisodeKey`, `EpisodeRecord` (`audioType`, `audioUrl`, `downloadState`, `downloadFile`) (plan 04); CryptoKit `SHA256`.
- Produces:
  - `struct DownloadRequest: Codable, Equatable, Sendable { var key: EpisodeKey; var url: String; var file: String; var allowsCellular: Bool; init(key:url:file:allowsCellular:); var taskDescription: String; init?(taskDescription: String) }`
  - `enum DownloadEvent: Equatable, Sendable { case started(EpisodeKey); case finished(EpisodeKey, file: String, bytes: Int); case failed(EpisodeKey, String) }`
  - `protocol Downloader: Sendable { func start(episode request: DownloadRequest) async; func cancel(episode key: EpisodeKey) async; func running() async -> Set<EpisodeKey>; func events() async -> AsyncStream<DownloadEvent> }`
  - `struct DownloadStore: Sendable { let root: URL; init(root: URL); static func file(for: EpisodeRecord) -> String; func url(for file: String) -> URL; func prepare() throws; @discardableResult func moveIntoPlace(_ temporary: URL, as file: String) throws -> Int; func delete(_ file: String); func exists(_ file: String) -> Bool; func size(_ file: String) -> Int?; func playableFile(for: EpisodeRecord) -> URL?; func allFiles() -> [String]; func totalBytes() -> Int }`; internal `static func fileExtension(for:)`
  - Test helpers: `final class FakeDownloader: Downloader, @unchecked Sendable` (`started`, `cancelled`, `setRunning(_:)`, `send(_:)`), `World.downloadRoot`, `World.downloadStore`, `World.temporaryAudio(bytes:)`

`DownloadRequest` encodes `EpisodeKey`, which plan 04 already made `Codable`.

- [ ] **Step 1: Write the test helpers and the failing test**

`Tests/PotterwatchAppCoreTests/DownloadSupport.swift`:

```swift
import Foundation
@testable import PotterwatchAppCore

/// A downloader that only records what it is asked. The test sends the events.
final class FakeDownloader: Downloader, @unchecked Sendable {
    private let lock = NSLock()
    private var startedRequests: [DownloadRequest] = []
    private var cancelledKeys: [EpisodeKey] = []
    private var runningKeys: Set<EpisodeKey> = []
    private let stream: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
    }

    var started: [DownloadRequest] { lock.withLock { startedRequests } }
    var cancelled: [EpisodeKey] { lock.withLock { cancelledKeys } }

    /// Pretends the system still runs these downloads (after a relaunch).
    func setRunning(_ keys: Set<EpisodeKey>) { lock.withLock { runningKeys = keys } }

    func start(episode request: DownloadRequest) async {
        lock.withLock {
            startedRequests.append(request)
            runningKeys.insert(request.key)
        }
    }

    func cancel(episode key: EpisodeKey) async {
        lock.withLock {
            cancelledKeys.append(key)
            runningKeys.remove(key)
        }
    }

    func running() async -> Set<EpisodeKey> { lock.withLock { runningKeys } }

    func events() async -> AsyncStream<DownloadEvent> { stream }

    func send(_ event: DownloadEvent) { continuation.yield(event) }
}

extension World {
    var downloadRoot: URL { cloudRoot.appendingPathComponent("downloads", isDirectory: true) }
    var downloadStore: DownloadStore { DownloadStore(root: downloadRoot) }

    /// A finished download sitting in the system's temporary folder, as URLSession leaves it.
    func temporaryAudio(bytes: Int = 1000) throws -> URL {
        let url = try tempFolder().appendingPathComponent("CFNetworkDownload_\(UUID()).tmp")
        try Data(count: bytes).write(to: url)
        return url
    }
}
```

`Tests/PotterwatchAppCoreTests/DownloadStoreTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadStoreTests {
    private func episode(_ guid: String, audioUrl: String = "https://example.com/a.mp3",
                         type: String? = "audio/mpeg") -> EpisodeRecord {
        var record = EpisodeRecord(
            showId: showA, guid: guid, title: guid, audioUrl: audioUrl,
            firstSeenAt: date("2026-12-01T00:00:00Z"))
        record.audioType = type
        return record
    }

    @Test func aFileNameIsStableSafeAndPerShow() {
        let name = DownloadStore.file(for: episode("https://example.com/ep/1?x=/y"))
        #expect(name == DownloadStore.file(for: episode("https://example.com/ep/1?x=/y")))
        #expect(name.hasPrefix("\(showA)/"))
        #expect(name.hasSuffix(".mp3"))
        #expect(name.split(separator: "/").count == 2)
        #expect(name != DownloadStore.file(for: episode("ep-2")))
    }

    @Test func theExtensionFollowsTheAudioTypeThenTheAddress() {
        #expect(DownloadStore.file(for: episode("a", type: "audio/x-m4a")).hasSuffix(".m4a"))
        #expect(DownloadStore.file(for: episode("a", audioUrl: "https://x.com/a.M4A?t=1", type: nil)).hasSuffix(".m4a"))
        #expect(DownloadStore.file(for: episode("a", audioUrl: "https://x.com/play?id=1", type: nil)).hasSuffix(".mp3"))
    }

    @Test func movingAFileIntoPlaceReplacesAnOldOneAndIsLeftOutOfBackups() throws {
        let world = try World()
        let store = world.downloadStore
        let name = DownloadStore.file(for: episode("ep-1"))
        #expect(try store.moveIntoPlace(world.temporaryAudio(bytes: 10), as: name) == 10)
        #expect(try store.moveIntoPlace(world.temporaryAudio(bytes: 2500), as: name) == 2500)
        #expect(store.size(name) == 2500)
        let values = try store.root.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func onlyADownloadedEpisodeWithItsFileIsPlayable() throws {
        let world = try World()
        let store = world.downloadStore
        var record = episode("ep-1")
        let name = DownloadStore.file(for: record)
        #expect(store.playableFile(for: record) == nil)
        record.downloadState = .downloaded
        record.downloadFile = name
        #expect(store.playableFile(for: record) == nil)
        _ = try store.moveIntoPlace(world.temporaryAudio(), as: name)
        #expect(store.playableFile(for: record) == store.url(for: name))
        record.downloadState = .queued
        #expect(store.playableFile(for: record) == nil)
    }

    @Test func totalBytesCountsEveryFileAndDeleteRemovesOne() throws {
        let world = try World()
        let store = world.downloadStore
        #expect(store.totalBytes() == 0)
        _ = try store.moveIntoPlace(world.temporaryAudio(bytes: 300), as: "\(showA)/one.mp3")
        _ = try store.moveIntoPlace(world.temporaryAudio(bytes: 200), as: "\(showB)/two.mp3")
        #expect(store.totalBytes() == 500)
        #expect(Set(store.allFiles()) == ["\(showA)/one.mp3", "\(showB)/two.mp3"])
        store.delete("\(showA)/one.mp3")
        #expect(store.totalBytes() == 200)
        #expect(!store.exists("\(showA)/one.mp3"))
    }

    @Test func aRequestTravelsInTheTaskDescription() {
        let request = DownloadRequest(
            key: EpisodeKey(showId: showA, guid: "ep/1"), url: "https://example.com/a.mp3",
            file: "\(showA)/abc.mp3", allowsCellular: false)
        #expect(DownloadRequest(taskDescription: request.taskDescription) == request)
        #expect(DownloadRequest(taskDescription: "not json") == nil)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DownloadStoreTests 2>&1 | grep -E "error:" | head -3`
Expected: the build fails with `error: cannot find type 'Downloader' in scope`.

- [ ] **Step 3: Write the implementation**

`Sources/PotterwatchAppCore/Downloader.swift`:

```swift
import CryptoKit
import Foundation

/// One audio file to fetch. It travels with the system's download task as its description, so
/// a download that finishes while the app is not running still knows where it belongs.
public struct DownloadRequest: Codable, Equatable, Sendable {
    public var key: EpisodeKey
    public var url: String
    /// Where the file goes, relative to the downloads folder.
    public var file: String
    public var allowsCellular: Bool

    public init(key: EpisodeKey, url: String, file: String, allowsCellular: Bool) {
        self.key = key
        self.url = url
        self.file = file
        self.allowsCellular = allowsCellular
    }

    public var taskDescription: String {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    public init?(taskDescription: String) {
        guard let request = try? JSONDecoder().decode(Self.self, from: Data(taskDescription.utf8))
        else { return nil }
        self = request
    }
}

public enum DownloadEvent: Equatable, Sendable {
    /// The first bytes arrived.
    case started(EpisodeKey)
    /// The file is in place under the downloads folder.
    case finished(EpisodeKey, file: String, bytes: Int)
    case failed(EpisodeKey, String)
}

/// Fetches audio files. The app's `BackgroundDownloads` uses a background `URLSession`; tests
/// use a fake.
public protocol Downloader: Sendable {
    func start(episode request: DownloadRequest) async
    func cancel(episode key: EpisodeKey) async
    /// The downloads the system is running or holding right now.
    func running() async -> Set<EpisodeKey>
    /// Yields every event. One listener at a time.
    func events() async -> AsyncStream<DownloadEvent>
}

/// The folder that holds downloaded audio, under Application Support on the phone, left out of
/// backups (design 7.6). File names are relative to it, so the database survives the app
/// container moving on an update.
public struct DownloadStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// `<show-id>/<16 hex characters of the SHA-256 of the guid>.<extension>`.
    public static func file(for episode: EpisodeRecord) -> String {
        let digest = SHA256.hash(data: Data(episode.guid.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined().prefix(16)
        return "\(episode.showId)/\(hex).\(fileExtension(for: episode))"
    }

    /// From the audio type first, then the address, else `mp3`.
    static func fileExtension(for episode: EpisodeRecord) -> String {
        switch episode.audioType?.lowercased() {
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/x-m4a", "audio/m4a", "audio/mp4", "audio/aac": return "m4a"
        case "audio/wav", "audio/x-wav": return "wav"
        default: break
        }
        let fromAddress = URL(string: episode.audioUrl)?.pathExtension.lowercased() ?? ""
        let known = ["mp3", "m4a", "mp4", "aac", "wav"]
        return known.contains(fromAddress) ? fromAddress : "mp3"
    }

    public func url(for file: String) -> URL {
        root.appendingPathComponent(file, isDirectory: false)
    }

    /// Creates the folder and leaves it out of iCloud and computer backups.
    public func prepare() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = root
        try folder.setResourceValues(values)
    }

    /// Moves a finished download into place, replacing an older copy. Returns its size.
    @discardableResult
    public func moveIntoPlace(_ temporary: URL, as file: String) throws -> Int {
        try prepare()
        let target = url(for: file)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.moveItem(at: temporary, to: target)
        return size(file) ?? 0
    }

    public func delete(_ file: String) {
        try? FileManager.default.removeItem(at: url(for: file))
    }

    public func exists(_ file: String) -> Bool {
        FileManager.default.fileExists(atPath: url(for: file).path)
    }

    public func size(_ file: String) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url(for: file).path))?[.size] as? Int
    }

    /// The file to play instead of the stream, when the episode is downloaded and the file is there.
    public func playableFile(for episode: EpisodeRecord) -> URL? {
        guard episode.downloadState == .downloaded, let file = episode.downloadFile, exists(file)
        else { return nil }
        return url(for: file)
    }

    /// Every file under the folder, relative to it.
    public func allFiles() -> [String] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey])
        else { return [] }
        let base = root.resolvingSymlinksInPath().path + "/"
        var files: [String] = []
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            else { continue }
            files.append(String(url.resolvingSymlinksInPath().path.dropFirst(base.count)))
        }
        return files.sorted()
    }

    /// Bytes used by every file under the folder (the Settings read-out).
    public func totalBytes() -> Int {
        allFiles().compactMap(size).reduce(0, +)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DownloadStoreTests 2>&1 | tail -3`
Expected: `Test run with 6 tests in 1 suite passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/Downloader.swift Tests/PotterwatchAppCoreTests/DownloadSupport.swift \
  Tests/PotterwatchAppCoreTests/DownloadStoreTests.swift
git commit -m "feat(app-core): downloader seam and the downloads folder"
```

---

### Task 4: `Downloads`: plan, events, save, remove, reconcile

**Files:**
- Modify: `Tests/PotterwatchAppCoreTests/DownloadSupport.swift` (append)
- Create: `Sources/PotterwatchAppCore/Downloads.swift`
- Test: `Tests/PotterwatchAppCoreTests/DownloadsTests.swift`

**Interfaces:**
- Consumes: `DownloadPlanner`, `DownloadSettings` (Tasks 1, 2); `Downloader`, `DownloadRequest`, `DownloadEvent`, `DownloadStore` (Task 3); `AppDatabase`, `ShowRecord`, `EpisodeRecord` (plan 04).
- Produces:
  - `struct DownloadUsage: Equatable, Sendable { var count: Int; var bytes: Int; init(count:bytes:) }`
  - `struct Downloads: Sendable { let store: DownloadStore; init(database: AppDatabase, downloader: any Downloader, store: DownloadStore, now: @escaping @Sendable () -> Date, calendar: Calendar = .current); @discardableResult func plan() async -> DownloadPlan; func handle(_ event: DownloadEvent) async; func save(_ key: EpisodeKey) async; func remove(_ key: EpisodeKey) async; func restartAll() async; func reconcile() async; func usage() -> DownloadUsage }`
  - Test helpers: `World.downloads(_:)`, `World.updateEpisode(_:_:_:)`, `World.giveDownload(_:_:bytes:)`

Rules this task pins:
- `plan()` claims rows in one write transaction: a fetched row becomes `queued` with its `downloadFile` and `lastDownloadAttemptAt`; a deleted row goes back to `none` with no file. Only after the transaction does it cancel downloads, delete files and start requests, so a crash in between leaves at worst a file that `reconcile()` cleans up.
- Every request carries the mobile data setting of that moment. `restartAll()` cancels and starts again what is queued or downloading, so a change of the setting applies at once.
- `started` moves `queued` to `downloading`. `finished` keeps the file only while the row still wants it (queued or downloading); otherwise the file is deleted. `failed` sets `failed` and counts the failure (a new day starts the count at 1).
- `save(_:)` marks the episode saved by hand (a removed-by-hand or failed row is due again), then plans. `remove(_:)` marks it `removedByHand`, cancels and deletes.
- `reconcile()` runs at launch and in the background: a row marked downloaded whose file is gone goes back to `none`; a row saving with no running download and no file goes back to `none` (planned again); a finished file in place is recorded as downloaded; files no row knows are deleted.
- The 24-hour cleanup after a card went missing is just a `plan()` at a later time: listening progress and the state file stay.

- [ ] **Step 1: Write the test helpers and the failing test**

Append to `Tests/PotterwatchAppCoreTests/DownloadSupport.swift`, after one empty line:

```swift
extension World {
    func downloads(_ downloader: FakeDownloader) -> Downloads {
        Downloads(database: database, downloader: downloader, store: downloadStore,
                  now: clock.closure, calendar: utc)
    }

    /// Changes one episode row in place.
    func updateEpisode(_ showId: String, _ guid: String, _ edit: (inout EpisodeRecord) -> Void) throws {
        try database.writer.write { db in
            guard var episode = try EpisodeRecord.fetchOne(db, key: ["showId": showId, "guid": guid])
            else { return }
            edit(&episode)
            try episode.update(db)
        }
    }

    /// Puts a downloaded file for the episode on disk and marks the row downloaded.
    func giveDownload(_ showId: String, _ guid: String, bytes: Int = 1000) throws {
        guard let episode = try episode(showId, guid) else { return }
        let file = DownloadStore.file(for: episode)
        try downloadStore.moveIntoPlace(temporaryAudio(bytes: bytes), as: file)
        try updateEpisode(showId, guid) {
            $0.downloadState = .downloaded
            $0.downloadFile = file
            $0.downloadedBytes = bytes
        }
    }
}
```

`Tests/PotterwatchAppCoreTests/DownloadsTests.swift`:

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadsTests {
    let fake = FakeDownloader()

    /// Show A with four unplayed episodes, newest first: ep-4 to ep-1.
    private func world() throws -> World {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-4", published: "2026-12-03T10:00:00Z")
        try world.insertEpisode(showA, "ep-3", published: "2026-11-26T10:00:00Z")
        try world.insertEpisode(showA, "ep-2", published: "2026-11-19T10:00:00Z")
        try world.insertEpisode(showA, "ep-1", published: "2026-11-12T10:00:00Z")
        return world
    }

    @Test func planStartsTheNewestThreeOnWiFiOnly() async throws {
        let world = try world()
        let plan = await world.downloads(fake).plan()
        #expect(plan.fetch.map(\.guid) == ["ep-4", "ep-3", "ep-2"])
        #expect(fake.started.map(\.key.guid) == ["ep-4", "ep-3", "ep-2"])
        #expect(fake.started.allSatisfy { !$0.allowsCellular })
        let first = try #require(fake.started.first)
        #expect(first.url == "https://example.com/audio/ep-4.mp3")
        let row = try #require(try world.episode(showA, "ep-4"))
        #expect(first.file == DownloadStore.file(for: row))
        #expect(row.downloadState == .queued)
        #expect(row.downloadFile == first.file)
        #expect(row.lastDownloadAttemptAt == world.clock.now)
    }

    @Test func theMobileDataSettingTravelsWithEachRequest() async throws {
        let world = try world()
        try world.library.setAllowCellularDownloads(true)
        try world.library.setKeepPerShow(1)
        await world.downloads(fake).plan()
        #expect(fake.started.map(\.key.guid) == ["ep-4"])
        #expect(fake.started.first?.allowsCellular == true)
    }

    @Test func aSecondPlanStartsNothingTwice() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.plan()
        #expect(await downloads.plan() == DownloadPlan())
        #expect(fake.started.count == 3)
    }

    @Test func aFinishedDownloadIsRecordedAndPlaysFromThePhone() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.plan()
        let request = try #require(fake.started.first)
        await downloads.handle(.started(request.key))
        #expect(try world.episode(showA, "ep-4")?.downloadState == .downloading)
        let bytes = try world.downloadStore.moveIntoPlace(world.temporaryAudio(bytes: 4321), as: request.file)
        await downloads.handle(.finished(request.key, file: request.file, bytes: bytes))
        let row = try #require(try world.episode(showA, "ep-4"))
        #expect(row.downloadState == .downloaded)
        #expect(row.downloadedBytes == 4321)
        #expect(world.downloadStore.playableFile(for: row) == world.downloadStore.url(for: request.file))
    }

    @Test func aFailedDownloadIsTriedAgainAtMostThreeTimesADay() async throws {
        let world = try world()
        try world.library.setKeepPerShow(1)
        let downloads = world.downloads(fake)
        let key = EpisodeKey(showId: showA, guid: "ep-4")
        for attempt in 1...3 {
            await downloads.plan()
            #expect(fake.started.count == attempt)
            await downloads.handle(.failed(key, "The network connection was lost."))
        }
        let row = try #require(try world.episode(showA, "ep-4"))
        #expect(row.downloadState == .failed)
        #expect(row.downloadFailuresToday == 3)
        await downloads.plan()
        #expect(fake.started.count == 3)
        world.clock.advance(24 * 3600)
        await downloads.plan()
        #expect(fake.started.count == 4)
        #expect(try world.episode(showA, "ep-4")?.downloadFailuresToday == 0)
    }

    @Test func aFinishedEpisodesFileGoes24HoursAfterItFinished() async throws {
        let world = try world()
        try world.library.setKeepPerShow(0)
        try world.giveDownload(showA, "ep-3")
        let file = try #require(try world.episode(showA, "ep-3")?.downloadFile)
        try world.library.markPlayed(.init(showId: showA, guid: "ep-3"), now: world.clock.now)
        let downloads = world.downloads(fake)
        world.clock.advance(23 * 3600)
        #expect(await downloads.plan() == DownloadPlan())
        #expect(world.downloadStore.exists(file))
        world.clock.advance(3600)
        #expect(await downloads.plan().delete.map(\.guid) == ["ep-3"])
        #expect(!world.downloadStore.exists(file))
        let row = try #require(try world.episode(showA, "ep-3"))
        #expect(row.downloadState == .none)
        #expect(row.downloadFile == nil)
        #expect(row.finishedAt != nil)
    }

    @Test func saveToPhoneFetchesAnEpisodeTheRulesWouldSkip() async throws {
        let world = try world()
        try world.library.setKeepPerShow(0)
        let downloads = world.downloads(fake)
        #expect(await downloads.plan() == DownloadPlan())
        await downloads.save(.init(showId: showA, guid: "ep-1"))
        #expect(fake.started.map(\.key.guid) == ["ep-1"])
        #expect(try world.episode(showA, "ep-1")?.savedByHand == true)
    }

    @Test func removeDownloadDeletesTheFileAndKeepsItOff() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-4")
        let file = try #require(try world.episode(showA, "ep-4")?.downloadFile)
        let downloads = world.downloads(fake)
        await downloads.remove(.init(showId: showA, guid: "ep-4"))
        #expect(!world.downloadStore.exists(file))
        let row = try #require(try world.episode(showA, "ep-4"))
        #expect(row.downloadState == .removedByHand)
        #expect(!row.savedByHand)
        await downloads.plan()
        #expect(!fake.started.map(\.key.guid).contains("ep-4"))
        await downloads.save(.init(showId: showA, guid: "ep-4"))
        #expect(fake.started.map(\.key.guid).contains("ep-4"))
    }

    @Test func removingARunningDownloadCancelsItAndALateFileIsThrownAway() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.plan()
        let request = try #require(fake.started.first)
        await downloads.remove(request.key)
        #expect(fake.cancelled == [request.key])
        try world.downloadStore.moveIntoPlace(world.temporaryAudio(), as: request.file)
        await downloads.handle(.finished(request.key, file: request.file, bytes: 1000))
        #expect(!world.downloadStore.exists(request.file))
        #expect(try world.episode(showA, "ep-4")?.downloadState == .removedByHand)
    }

    @Test func reconcileAfterARelaunch() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.plan()
        let requests = fake.started
        // ep-4 still runs in the system; ep-3 finished while the app was not running; ep-2 was lost.
        fake.setRunning([requests[0].key])
        try world.downloadStore.moveIntoPlace(world.temporaryAudio(bytes: 77), as: requests[1].file)
        try world.downloadStore.moveIntoPlace(world.temporaryAudio(), as: "\(showA)/orphan.mp3")
        await downloads.reconcile()
        #expect(try world.episode(showA, "ep-4")?.downloadState == .queued)
        let finished = try #require(try world.episode(showA, "ep-3"))
        #expect(finished.downloadState == .downloaded)
        #expect(finished.downloadedBytes == 77)
        #expect(try world.episode(showA, "ep-2")?.downloadState == DownloadState.none)
        #expect(!world.downloadStore.exists("\(showA)/orphan.mp3"))
    }

    @Test func aDownloadedRowWhoseFileVanishedIsReset() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-4")
        let file = try #require(try world.episode(showA, "ep-4")?.downloadFile)
        world.downloadStore.delete(file)
        await world.downloads(fake).reconcile()
        #expect(try world.episode(showA, "ep-4")?.downloadState == DownloadState.none)
    }

    @Test func restartAllCancelsAndStartsAgainWithTheNewSetting() async throws {
        let world = try world()
        let downloads = world.downloads(fake)
        await downloads.plan()
        try world.library.setAllowCellularDownloads(true)
        await downloads.restartAll()
        #expect(Set(fake.cancelled.map(\.guid)) == ["ep-4", "ep-3", "ep-2"])
        #expect(fake.started.count == 6)
        #expect(fake.started.suffix(3).allSatisfy { $0.allowsCellular })
    }

    @Test func usageCountsDownloadedEpisodesAndTheirBytes() async throws {
        let world = try world()
        #expect(world.downloads(fake).usage() == DownloadUsage(count: 0, bytes: 0))
        try world.giveDownload(showA, "ep-4", bytes: 3000)
        try world.giveDownload(showA, "ep-3", bytes: 2000)
        #expect(world.downloads(fake).usage() == DownloadUsage(count: 2, bytes: 5000))
    }

    @Test func aShowWhoseCardWentMissingLosesItsFilesAfter24HoursButKeepsItsProgress() async throws {
        let world = try world()
        try world.giveDownload(showA, "ep-4")
        try world.library.savePosition(.init(showId: showA, guid: "ep-3"), seconds: 600, now: world.clock.now)
        try await world.cloud.write(ShowState(showId: showA, sort: .newestFirst))
        try await world.cardSync.sync()
        #expect(try world.show(showA)?.removedAt != nil)
        let downloads = world.downloads(fake)
        world.clock.advance(23 * 3600)
        await downloads.plan()
        #expect(try world.episode(showA, "ep-4")?.downloadState == .downloaded)
        world.clock.advance(3600)
        await downloads.plan()
        #expect(try world.episode(showA, "ep-4")?.downloadState == DownloadState.none)
        #expect(world.downloadStore.allFiles().isEmpty)
        #expect(try world.episode(showA, "ep-3")?.positionSec == 600)
        #expect(world.cloud.store.state(id: showA) != nil)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DownloadsTests 2>&1 | grep -E "error:" | head -3`
Expected: the build fails with `error: cannot find type 'Downloads' in scope`.

- [ ] **Step 3: Write the implementation**

`Sources/PotterwatchAppCore/Downloads.swift`:

```swift
import Foundation
import GRDB

/// What Settings shows about downloads.
public struct DownloadUsage: Equatable, Sendable {
    public var count: Int
    public var bytes: Int

    public init(count: Int, bytes: Int) {
        self.count = count
        self.bytes = bytes
    }
}

/// Runs the download rules: plans every show with `DownloadPlanner`, starts and cancels
/// downloads through a `Downloader`, deletes files, and records what happened. Each decision is
/// taken inside one database transaction, so two plans at once never start a file twice.
public struct Downloads: Sendable {
    public let store: DownloadStore
    private let database: AppDatabase
    private let downloader: any Downloader
    private let now: @Sendable () -> Date
    private let calendar: Calendar

    public init(
        database: AppDatabase,
        downloader: any Downloader,
        store: DownloadStore,
        now: @escaping @Sendable () -> Date,
        calendar: Calendar = .current
    ) {
        self.database = database
        self.downloader = downloader
        self.store = store
        self.now = now
        self.calendar = calendar
    }

    /// A file to delete, and whether a download is still running for it.
    struct Removal: Sendable {
        var key: EpisodeKey
        var file: String?
        var wasRunning: Bool
    }

    // MARK: Planning

    /// Plans every show, then starts and deletes what the plans say. Returns all of it.
    @discardableResult
    public func plan() async -> DownloadPlan {
        let stamp = now()
        let calendar = self.calendar
        guard let (requests, removals) = try? await database.writer.write({ db in
            try Self.claim(db, now: stamp, calendar: calendar)
        }) else { return DownloadPlan() }
        await carryOut(removals)
        for request in requests {
            await downloader.start(episode: request)
        }
        return DownloadPlan(fetch: requests.map(\.key), delete: removals.map(\.key))
    }

    static func claim(
        _ db: Database, now: Date, calendar: Calendar
    ) throws -> ([DownloadRequest], [Removal]) {
        let settings = try Library.downloadSettings(db)
        var requests: [DownloadRequest] = []
        var removals: [Removal] = []
        for show in try ShowRecord.fetchAll(db, sql: "SELECT * FROM show ORDER BY id") {
            let episodes = try EpisodeRecord.fetchAll(
                db, sql: "SELECT * FROM episode WHERE showId = ?", arguments: [show.id])
            let plan = DownloadPlanner.plan(
                show: show, episodes: episodes, keepPerShow: settings.keepPerShow, now: now,
                calendar: calendar)
            let byKey = Dictionary(episodes.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            for key in plan.delete {
                guard var episode = byKey[key] else { continue }
                removals.append(Removal(key: key, file: episode.downloadFile, wasRunning: episode.isSaving))
                episode.downloadState = .none
                episode.downloadFile = nil
                episode.downloadedBytes = nil
                if episode.isFinished { episode.savedByHand = false }
                try episode.update(db)
            }
            for key in plan.fetch {
                guard var episode = byKey[key] else { continue }
                if let last = episode.lastDownloadAttemptAt, !calendar.isDate(last, inSameDayAs: now) {
                    episode.downloadFailuresToday = 0
                }
                let file = DownloadStore.file(for: episode)
                episode.downloadState = .queued
                episode.downloadFile = file
                episode.lastDownloadAttemptAt = now
                try episode.update(db)
                requests.append(DownloadRequest(
                    key: key, url: episode.audioUrl, file: file,
                    allowsCellular: settings.allowCellular))
            }
        }
        return (requests, removals)
    }

    // MARK: Events

    public func handle(_ event: DownloadEvent) async {
        switch event {
        case .started(let key):
            try? await database.writer.write { db in
                try db.execute(
                    sql: """
                        UPDATE episode SET downloadState = 'downloading'
                        WHERE showId = ? AND guid = ? AND downloadState = 'queued'
                        """,
                    arguments: [key.showId, key.guid])
            }
        case .finished(let key, let file, let bytes):
            let kept = (try? await database.writer.write { db -> Bool in
                guard var episode = try EpisodeRecord.fetchOne(
                    db, key: ["showId": key.showId, "guid": key.guid])
                else { return false }
                if episode.downloadState == .downloaded && episode.downloadFile == file { return true }
                guard episode.isSaving else { return false }
                episode.downloadState = .downloaded
                episode.downloadFile = file
                episode.downloadedBytes = bytes
                episode.downloadFailuresToday = 0
                try episode.update(db)
                return true
            }) ?? false
            if !kept { store.delete(file) }
        case .failed(let key, _):
            try? await database.writer.write { db in
                try db.execute(
                    sql: """
                        UPDATE episode SET downloadState = 'failed',
                            downloadFailuresToday = downloadFailuresToday + 1
                        WHERE showId = ? AND guid = ? AND downloadState IN ('queued', 'downloading')
                        """,
                    arguments: [key.showId, key.guid])
            }
        }
    }

    // MARK: The owner's choices

    /// "Save to phone": keep this episode on the phone, whatever the rules say.
    public func save(_ key: EpisodeKey) async {
        try? await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE episode SET savedByHand = 1,
                        downloadState = CASE WHEN downloadState IN ('removedByHand', 'failed')
                            THEN 'none' ELSE downloadState END
                    WHERE showId = ? AND guid = ?
                    """,
                arguments: [key.showId, key.guid])
        }
        await plan()
    }

    /// "Remove download": delete the file and do not fetch it again until it is saved.
    public func remove(_ key: EpisodeKey) async {
        let removal = try? await database.writer.write { db -> Removal? in
            guard var episode = try EpisodeRecord.fetchOne(
                db, key: ["showId": key.showId, "guid": key.guid])
            else { return nil }
            let removal = Removal(key: key, file: episode.downloadFile, wasRunning: episode.isSaving)
            episode.savedByHand = false
            episode.downloadState = .removedByHand
            episode.downloadFile = nil
            episode.downloadedBytes = nil
            try episode.update(db)
            return removal
        }
        if let removal { await carryOut([removal]) }
    }

    /// The mobile data setting changed: cancel what runs and start it again under the new rule.
    public func restartAll() async {
        for key in await downloader.running() {
            await downloader.cancel(episode: key)
        }
        try? await database.writer.write { db in
            try db.execute(
                sql: "UPDATE episode SET downloadState = 'none' WHERE downloadState IN ('queued', 'downloading')")
        }
        await plan()
    }

    // MARK: After a launch

    /// Makes the rows match the system and the disk: a download the system no longer runs is
    /// either finished (its file is there) or lost; a downloaded row whose file vanished is reset;
    /// a file no row knows is deleted.
    public func reconcile() async {
        let running = await downloader.running()
        let store = self.store
        let referenced = (try? await database.writer.write { db -> Set<String> in
            let rows = try EpisodeRecord.fetchAll(
                db,
                sql: "SELECT * FROM episode WHERE downloadState IN ('queued', 'downloading', 'downloaded')")
            var keep = Set<String>()
            for var episode in rows {
                let file = episode.downloadFile ?? DownloadStore.file(for: episode)
                if episode.isSaving && running.contains(episode.key) {
                    keep.insert(file)
                    continue
                }
                if store.exists(file) {
                    episode.downloadState = .downloaded
                    episode.downloadFile = file
                    episode.downloadedBytes = store.size(file)
                    keep.insert(file)
                } else {
                    episode.downloadState = .none
                    episode.downloadFile = nil
                    episode.downloadedBytes = nil
                }
                try episode.update(db)
            }
            return keep
        }) ?? Set(store.allFiles())
        for file in store.allFiles() where !referenced.contains(file) {
            store.delete(file)
        }
    }

    // MARK: Read-out

    public func usage() -> DownloadUsage {
        let count = (try? database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM episode WHERE downloadState = 'downloaded'") ?? 0
        }) ?? 0
        return DownloadUsage(count: count, bytes: store.totalBytes())
    }

    // MARK: Private

    private func carryOut(_ removals: [Removal]) async {
        for removal in removals {
            if removal.wasRunning { await downloader.cancel(episode: removal.key) }
            if let file = removal.file { store.delete(file) }
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run (outside any sandbox): `swift test --filter DownloadsTests 2>&1 | tail -3`
Expected: `Test run with 14 tests in 1 suite passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/Downloads.swift Tests/PotterwatchAppCoreTests/DownloadSupport.swift \
  Tests/PotterwatchAppCoreTests/DownloadsTests.swift
git commit -m "feat(app-core): downloads follow the plan, events, save and remove by hand"
```

---

### Task 5: Remove on the phone, and pending cards in `CardSync`

**Files:**
- Modify: `Sources/PotterwatchAppCore/CardSync.swift` (four edits)
- Create: `Sources/PotterwatchAppCore/ShowRemover.swift`
- Test: `Tests/PotterwatchAppCoreTests/PhoneListChangesTests.swift`

**Interfaces:**
- Consumes: `CardSync`, `CardSyncResult`, `CloudFolder.write(_ card:)`, `CloudFolder.removeCard(id:)`, `ShowRecord.card` (plan 04); `Downloads.plan()` (Task 4).
- Produces:
  - `CardSyncResult` gains `cardsWritten: [String]` and `cardsRemoved: [String]` (sorted); `init(inserted:removed:returned:cardsWritten:cardsRemoved:)`, every argument defaulting to `[]`
  - `struct ShowRemover: Sendable { init(database: AppDatabase, cloud: any CloudFolder, downloads: Downloads?, now: @escaping @Sendable () -> Date); func remove(showId: String) async }`
  - Test helper: `World.remover(cloud:downloader:)`

Rules this task pins (design 5.3, 11):
- `sync()` first writes the card of every phone-side add still marked `pendingCardWrite` (and not removed), and clears the mark for each card written; then it lists the folder as before.
- Remove on the phone sets `removedAt` and `cardMissingSince` to now, `removalConfirmedOnPhone`, and clears `pendingCardWrite`. It deletes the card when the folder is available, and plans downloads (which deletes the show's files at once). Listening progress and the state file stay.
- If the card could not be deleted (iCloud away), the next `sync()` finds it and deletes it: a card whose `addedAt` is not after `removedAt` of a show removed on the phone. A card added later (a re-add from the agent) brings the show back as plan 04 already does.

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchAppCoreTests/PhoneListChangesTests.swift`:

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

extension World {
    func remover(cloud: (any CloudFolder)? = nil, downloader: FakeDownloader = FakeDownloader()) -> ShowRemover {
        ShowRemover(database: database, cloud: cloud ?? self.cloud, downloads: downloads(downloader),
                    now: clock.closure)
    }
}

/// Design 5.3 and 11: adds and removals made on the phone reach iCloud, now or later.
@Suite struct PhoneListChangesTests {
    @Test func aPendingPhoneAddIsWrittenWhenICloudIsThere() async throws {
        let world = try World()
        try world.insertShow(showA) {
            $0.addedBy = .phone
            $0.pendingCardWrite = true
        }
        let result = try await world.cardSync.sync()
        #expect(result.cardsWritten == [showA])
        #expect(result.removed.isEmpty)
        #expect(world.cloud.store.card(id: showA)?.addedBy == .phone)
        #expect(try world.show(showA)?.pendingCardWrite == false)
    }

    @Test func aPendingPhoneAddWaitsWhileICloudIsAway() async throws {
        let world = try World()
        try world.insertShow(showA) { $0.pendingCardWrite = true }
        var away = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        away.currentStatus = .signedOut
        let sync = CardSync(database: world.database, cloud: away, refresher: world.refresher,
                            stateWriter: world.stateWriter, now: world.clock.closure)
        #expect(try await sync.sync() == CardSyncResult())
        #expect(try world.show(showA)?.pendingCardWrite == true)
        #expect(try world.show(showA)?.removedAt == nil)
    }

    @Test func removingOnThePhoneHidesTheShowAndDeletesTheCardAndTheFilesAtOnce() async throws {
        let world = try World()
        try world.insertShow(showA)
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        try world.library.savePosition(.init(showId: showA, guid: "ep-1"), seconds: 300, now: world.clock.now)
        try world.giveDownload(showA, "ep-1")
        try await world.cloud.write(card(showA))
        try await world.cloud.write(ShowState(showId: showA, sort: .newestFirst))

        await world.remover().remove(showId: showA)

        let show = try #require(try world.show(showA))
        #expect(show.removedAt == world.clock.now)
        #expect(show.cardMissingSince == world.clock.now)
        #expect(show.removalConfirmedOnPhone)
        #expect(try world.library.shows(now: world.clock.now).isEmpty)
        #expect(world.cloud.store.card(id: showA) == nil)
        #expect(world.cloud.store.state(id: showA) != nil)
        #expect(world.downloadStore.allFiles().isEmpty)
        #expect(try world.episode(showA, "ep-1")?.positionSec == 300)
    }

    @Test func aCardThatCouldNotBeDeletedThenIsDeletedAtTheNextSync() async throws {
        let world = try World()
        try world.insertShow(showA, addedAt: "2026-12-01T00:00:00Z")
        try await world.cloud.write(card(showA, addedAt: "2026-12-01T00:00:00Z"))
        var away = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        away.currentStatus = .signedOut
        await world.remover(cloud: away).remove(showId: showA)
        #expect(world.cloud.store.card(id: showA) != nil)

        let result = try await world.cardSync.sync()
        #expect(result.cardsRemoved == [showA])
        #expect(result.returned.isEmpty)
        #expect(world.cloud.store.card(id: showA) == nil)
        #expect(try world.show(showA)?.removedAt != nil)
    }

    @Test func aShowAddedAgainAfterAPhoneRemovalComesBack() async throws {
        let world = try World()
        try world.insertShow(showA) {
            $0.removedAt = date("2026-12-02T00:00:00Z")
            $0.cardMissingSince = date("2026-12-02T00:00:00Z")
            $0.removalConfirmedOnPhone = true
        }
        try await world.cloud.write(card(showA, addedAt: "2026-12-03T08:00:00Z"))
        let result = try await world.cardSync.sync()
        #expect(result.returned == [showA])
        let show = try #require(try world.show(showA))
        #expect(show.removedAt == nil)
        #expect(!show.removalConfirmedOnPhone)
        #expect(world.cloud.store.card(id: showA) != nil)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter PhoneListChangesTests 2>&1 | grep -E "error:" | head -3`
Expected: the build fails, for example with `error: cannot find type 'ShowRemover' in scope`.

- [ ] **Step 3: Write the implementation**

Old text in `Sources/PotterwatchAppCore/CardSync.swift`:

```swift
    public var inserted: [String]
    public var removed: [String]
    public var returned: [String]

    public init(inserted: [String] = [], removed: [String] = [], returned: [String] = []) {
        self.inserted = inserted
        self.removed = removed
        self.returned = returned
    }
```

New text in `Sources/PotterwatchAppCore/CardSync.swift`:

```swift
    public var inserted: [String]
    public var removed: [String]
    public var returned: [String]
    /// Phone-side adds whose card was written during this sync (plan 05).
    public var cardsWritten: [String]
    /// Cards of shows the owner removed on the phone, deleted during this sync (plan 05).
    public var cardsRemoved: [String]

    public init(
        inserted: [String] = [], removed: [String] = [], returned: [String] = [],
        cardsWritten: [String] = [], cardsRemoved: [String] = []
    ) {
        self.inserted = inserted
        self.removed = removed
        self.returned = returned
        self.cardsWritten = cardsWritten
        self.cardsRemoved = cardsRemoved
    }
```

Old text in `Sources/PotterwatchAppCore/CardSync.swift`:

```swift
        guard await cloud.status == .available else { return CardSyncResult() }
        let listing = try await cloud.listCards()
        let stamp = now()
        let result = try await database.writer.write { db in
            try Self.reconcile(listing, in: db, now: stamp)
        }
```

New text in `Sources/PotterwatchAppCore/CardSync.swift`:

```swift
        guard await cloud.status == .available else { return CardSyncResult() }
        let written = await writePendingCards()
        let listing = try await cloud.listCards()
        let stamp = now()
        var result = try await database.writer.write { db in
            try Self.reconcile(listing, in: db, now: stamp)
        }
        result.cardsWritten = written
        for id in result.cardsRemoved {
            try? await cloud.removeCard(id: id)
        }
```

Old text in `Sources/PotterwatchAppCore/CardSync.swift`:

```swift
            if var show = try ShowRecord.fetchOne(db, key: card.id) {
                var changed = false
```

New text in `Sources/PotterwatchAppCore/CardSync.swift`:

```swift
            if var show = try ShowRecord.fetchOne(db, key: card.id) {
                // Removed on the phone and the delete has not reached iCloud yet. A card added
                // after the removal is a new add and brings the show back (below).
                if show.removalConfirmedOnPhone, let removedAt = show.removedAt,
                   card.addedAt <= removedAt {
                    result.cardsRemoved.append(card.id)
                    continue
                }
                var changed = false
```

Old text in `Sources/PotterwatchAppCore/CardSync.swift`:

```swift
        result.inserted.sort()
        result.removed.sort()
        result.returned.sort()
        return result
    }
```

New text in `Sources/PotterwatchAppCore/CardSync.swift`:

```swift
        result.inserted.sort()
        result.removed.sort()
        result.returned.sort()
        result.cardsRemoved.sort()
        return result
    }

    /// Writes the card of every phone-side add that iCloud has not taken yet (design 11).
    private func writePendingCards() async -> [String] {
        let pending = (try? await database.writer.read { db in
            try ShowRecord.fetchAll(
                db, sql: "SELECT * FROM show WHERE pendingCardWrite = 1 AND removedAt IS NULL ORDER BY id")
        }) ?? []
        var written: [String] = []
        for show in pending {
            do {
                try await cloud.write(show.card)
                try await database.writer.write { db in
                    try db.execute(
                        sql: "UPDATE show SET pendingCardWrite = 0 WHERE id = ?", arguments: [show.id])
                }
                written.append(show.id)
            } catch {
                continue
            }
        }
        return written
    }
```

`Sources/PotterwatchAppCore/ShowRemover.swift`:

```swift
import Foundation
import GRDB

/// "Remove show" on the phone (design 5.3, 7.2). The show leaves the list at once, its card is
/// deleted (now, or by `CardSync` when iCloud is back), and its downloads are deleted at once
/// because the owner confirmed it on the phone. Listening progress and the state file stay, so
/// adding the show again brings everything back.
public struct ShowRemover: Sendable {
    private let database: AppDatabase
    private let cloud: any CloudFolder
    private let downloads: Downloads?
    private let now: @Sendable () -> Date

    public init(
        database: AppDatabase,
        cloud: any CloudFolder,
        downloads: Downloads?,
        now: @escaping @Sendable () -> Date
    ) {
        self.database = database
        self.cloud = cloud
        self.downloads = downloads
        self.now = now
    }

    public func remove(showId: String) async {
        let stamp = now()
        try? await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE show SET removedAt = ?, cardMissingSince = ?, removalConfirmedOnPhone = 1,
                        pendingCardWrite = 0
                    WHERE id = ?
                    """,
                arguments: [stamp, stamp, showId])
        }
        if await cloud.status == .available {
            try? await cloud.removeCard(id: showId)
        }
        await downloads?.plan()
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass, and that plan 04's card tests still pass**

Run (outside any sandbox): `swift test --filter "PhoneListChangesTests|CardSyncTests" 2>&1 | tail -3`
Expected: `Test run with 14 tests in 2 suites passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/CardSync.swift Sources/PotterwatchAppCore/ShowRemover.swift \
  Tests/PotterwatchAppCoreTests/PhoneListChangesTests.swift
git commit -m "feat(app-core): remove on the phone; pending phone cards written when iCloud is back"
```

---

### Task 6: `ShowAdder`

**Files:**
- Create: `Sources/PotterwatchAppCore/ShowAdder.swift`
- Test: `Tests/PotterwatchAppCoreTests/ShowAdderTests.swift`

**Interfaces:**
- Consumes: `DirectorySearch(transport:)`, `DirectorySearch.directoryId(fromAppleLink:)`, `DirectorySearch.lookup(id:) -> DirectoryShow?`, `FeedClient(transport:).fetch(feedUrl:)`, `FeedError`, `ShowID.make(feedUrl:)`, `ShowID.normalize(_:)`, `ShowCard`, `HTTPTransport` (core); `FeedRefresher.apply(_:validators:movedTo:to:in:now:)`, `FeedRefresher.describe(_:)`, `StateWriter.restore(from:)`, `CloudFolder.loadStates()` (plan 04).
- Produces:
  - `enum AddShowResult: Equatable, Sendable { case added(id: String, title: String, waitingForICloud: Bool); case alreadyOnList(id: String, title: String) }`
  - `enum AddShowError: Error, Equatable, Sendable { case empty, notALink, noPublicFeed, notAFeed, broken; case unreachable(String); var message: String }`
  - `struct ShowAdder: Sendable { init(database: AppDatabase, cloud: any CloudFolder, transport: any HTTPTransport, stateWriter: StateWriter, now: @escaping @Sendable () -> Date); func add(_ text: String) async throws -> AddShowResult }`
  - Test helper: `World.adder(cloud:)`

Rules this task pins (design 7.2, 5.3, 11):
- The pasted text is trimmed. An Apple Podcasts link is resolved with Apple's public lookup (`DirectorySearch`); a show with no public feed is refused with a plain reason. An address without `://` gets `https://`.
- A show already on the list (same id or same normalised address) changes nothing and needs no network.
- The feed is fetched and must parse; a moved feed is added under its new address. The show goes into the database with its episodes at once (the same `FeedRefresher.apply` plan 04 uses), so the new tile is complete.
- The card has `addedBy: phone` and `addedAt` in whole seconds. When iCloud is available the card is written and progress is restored from the show's state file (a show removed earlier, or listened to on another phone, comes back where it was). Otherwise the show is kept with `pendingCardWrite`, and Task 5's `sync()` writes the card later.
- A show removed earlier comes back: same row, `removedAt`, `cardMissingSince` and `removalConfirmedOnPhone` cleared.

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchAppCoreTests/ShowAdderTests.swift`:

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

extension World {
    func adder(cloud: (any CloudFolder)? = nil) -> ShowAdder {
        ShowAdder(database: database, cloud: cloud ?? self.cloud, transport: transport(routes),
                  stateWriter: stateWriter, now: clock.closure)
    }
}

@Suite struct ShowAdderTests {
    let feed = "https://feeds.example.com/model-talk.xml"
    var id: String { ShowID.make(feedUrl: feed)! }
    let appleLink = "https://podcasts.apple.com/us/podcast/model-talk/id1234567890"
    let lookup = "https://itunes.apple.com/lookup?id=1234567890&entity=podcast"

    private func lookupAnswer(feedUrl: String?) -> HTTPResponse {
        let item = feedUrl.map {
            #"{"collectionId":1234567890,"collectionName":"Model Talk","artistName":"Example Media","feedUrl":"\#($0)"}"#
        }
        return HTTPResponse(status: 200, body: Data(#"{"results":[\#(item ?? "")]}"#.utf8))
    }

    @Test func aFeedAddressAddsTheShowAndWritesAPhoneCard() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        let result = try await world.adder().add("  \(feed)\n")
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: false))
        let card = try #require(world.cloud.store.card(id: id))
        #expect(card.addedBy == .phone)
        #expect(card.feedUrl == feed)
        #expect(card.addedAt == world.clock.now)
        #expect(try world.library.shows(now: world.clock.now).map(\.id) == [id])
        #expect(try world.episode(id, "ep-214")?.isNew == true)
        #expect(try world.show(id)?.pendingCardWrite == false)
    }

    @Test func anAppleLinkIsResolvedThroughTheDirectory() async throws {
        let world = try World(routes: [
            lookup: lookupAnswer(feedUrl: feed),
            feed: HTTPResponse(status: 200, body: feedXML()),
        ])
        let result = try await world.adder().add(appleLink)
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: false))
        #expect(world.cloud.store.card(id: id)?.directoryId == 1234567890)
    }

    @Test func anAddressWithoutTheSchemeStillWorks() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        let result = try await world.adder().add("feeds.example.com/model-talk.xml")
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: false))
    }

    @Test func whatIsNotAFeedIsRefusedWithAPlainReason() async throws {
        let page = "https://example.com/page"
        let world = try World(routes: [page: HTTPResponse(status: 200, body: Data("<html></html>".utf8))])
        let adder = world.adder()
        await #expect(throws: AddShowError.notAFeed) { try await adder.add(page) }
        await #expect(throws: AddShowError.notALink) { try await adder.add("hello there") }
        await #expect(throws: AddShowError.empty) { try await adder.add("   ") }
        await #expect(throws: AddShowError.unreachable("The server answered 404.")) {
            try await adder.add("https://example.com/missing.xml")
        }
        await #expect(throws: AddShowError.noPublicFeed) {
            try await World(routes: [lookup: lookupAnswer(feedUrl: nil)]).adder().add(appleLink)
        }
        #expect(try world.library.shows(now: world.clock.now).isEmpty)
        #expect(AddShowError.noPublicFeed.message
            == "Apple has no public feed for this show. Member-only shows cannot be added.")
    }

    @Test func aShowAlreadyOnTheListChangesNothing() async throws {
        let world = try World()
        try world.insertShow(showA, title: "Old Friend")
        let result = try await world.adder().add("https://example.com/\(showA).xml")
        #expect(result == .alreadyOnList(id: showA, title: "Old Friend"))
    }

    @Test func withoutICloudTheShowIsKeptAndItsCardWaits() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        var away = ScriptedCloudFolder(listing: CardListing(cards: [], isComplete: true))
        away.currentStatus = .signedOut
        let result = try await world.adder(cloud: away).add(feed)
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: true))
        #expect(try world.show(id)?.pendingCardWrite == true)
        #expect(try world.library.shows(now: world.clock.now).map(\.id) == [id])

        let sync = try await world.cardSync.sync()
        #expect(sync.cardsWritten == [id])
        #expect(world.cloud.store.card(id: id)?.addedBy == .phone)
    }

    @Test func addingAgainAfterARemovalBringsTheShowAndItsProgressBack() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        _ = try await world.adder().add(feed)
        try world.library.savePosition(.init(showId: id, guid: "ep-213"), seconds: 900, now: world.clock.now)
        await world.remover().remove(showId: id)
        world.clock.advance(3600)
        let result = try await world.adder().add(feed)
        #expect(result == .added(id: id, title: "Model Talk", waitingForICloud: false))
        let show = try #require(try world.show(id))
        #expect(show.removedAt == nil)
        #expect(!show.removalConfirmedOnPhone)
        #expect(try world.episode(id, "ep-213")?.positionSec == 900)
        #expect(world.cloud.store.card(id: id)?.addedAt == world.clock.now)
    }

    @Test func aNewPhoneRestoresProgressFromTheStateFile() async throws {
        let world = try World(routes: [feed: HTTPResponse(status: 200, body: feedXML())])
        try await world.cloud.write(ShowState(
            showId: id, sort: .oldestFirst,
            episodes: [EpisodeState(guid: "ep-213", title: "Small models keep winning", positionSec: 1200,
                                    lastPlayedAt: date("2026-12-01T09:00:00Z"))]))
        _ = try await world.adder().add(feed)
        #expect(try world.episode(id, "ep-213")?.positionSec == 1200)
        #expect(try world.show(id)?.sort == .oldestFirst)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ShowAdderTests 2>&1 | grep -E "error:" | head -3`
Expected: the build fails with `error: cannot find type 'ShowAdder' in scope`.

- [ ] **Step 3: Write the implementation**

`Sources/PotterwatchAppCore/ShowAdder.swift`:

```swift
import Foundation
import GRDB
import PotterwatchCore

public enum AddShowResult: Equatable, Sendable {
    /// `waitingForICloud`: iCloud is not available; the card is written when it returns.
    case added(id: String, title: String, waitingForICloud: Bool)
    case alreadyOnList(id: String, title: String)
}

public enum AddShowError: Error, Equatable, Sendable {
    case empty
    case notALink
    case noPublicFeed
    case notAFeed
    case broken
    case unreachable(String)

    /// One plain sentence for the add sheet.
    public var message: String {
        switch self {
        case .empty: "Paste a feed address or an Apple Podcasts link."
        case .notALink: "That is not a feed address or an Apple Podcasts link."
        case .noPublicFeed: "Apple has no public feed for this show. Member-only shows cannot be added."
        case .notAFeed: "That address is not a podcast feed."
        case .broken: "The feed at that address is broken."
        case .unreachable(let reason): "The feed could not be fetched. \(reason)"
        }
    }
}

/// "Add a show" on the phone (design 7.2): resolves an Apple Podcasts link through Apple's public
/// lookup, fetches and checks the feed, puts the show and its episodes in the database, and
/// writes a card with `addedBy: "phone"`. Without iCloud the show is kept with
/// `pendingCardWrite`, and `CardSync` writes the card when iCloud returns (design 11).
public struct ShowAdder: Sendable {
    private let database: AppDatabase
    private let cloud: any CloudFolder
    private let transport: any HTTPTransport
    private let stateWriter: StateWriter
    private let now: @Sendable () -> Date

    public init(
        database: AppDatabase,
        cloud: any CloudFolder,
        transport: any HTTPTransport,
        stateWriter: StateWriter,
        now: @escaping @Sendable () -> Date
    ) {
        self.database = database
        self.cloud = cloud
        self.transport = transport
        self.stateWriter = stateWriter
        self.now = now
    }

    public func add(_ text: String) async throws -> AddShowResult {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { throw AddShowError.empty }

        var directory: DirectoryShow?
        var feedUrl: String
        if let directoryId = DirectorySearch.directoryId(fromAppleLink: input) {
            do {
                directory = try await DirectorySearch(transport: transport).lookup(id: directoryId)
            } catch {
                throw AddShowError.unreachable(FeedRefresher.describe(error))
            }
            guard let directory else { throw AddShowError.noPublicFeed }
            feedUrl = directory.feedUrl
        } else {
            feedUrl = input.contains("://") ? input : "https://" + input
        }
        guard ShowID.make(feedUrl: feedUrl) != nil else { throw AddShowError.notALink }
        if let existing = try onList(feedUrl) {
            return .alreadyOnList(id: existing.id, title: existing.title)
        }

        let feed: FeedShow
        let validators: FeedValidators
        let movedTo: String?
        do {
            guard case .fetched(let fetched, let fresh, let moved) =
                try await FeedClient(transport: transport).fetch(feedUrl: feedUrl)
            else { throw AddShowError.notAFeed }
            (feed, validators, movedTo) = (fetched, fresh, moved)
        } catch let error as AddShowError {
            throw error
        } catch FeedError.notAFeed {
            throw AddShowError.notAFeed
        } catch FeedError.malformed {
            throw AddShowError.broken
        } catch {
            throw AddShowError.unreachable(FeedRefresher.describe(error))
        }

        let finalUrl = movedTo ?? feedUrl
        guard let id = ShowID.make(feedUrl: finalUrl) else { throw AddShowError.notALink }
        if let existing = try onList(finalUrl) {
            return .alreadyOnList(id: existing.id, title: existing.title)
        }

        let stamp = now()
        let card = ShowCard(
            id: id,
            feedUrl: finalUrl,
            title: feed.title.isEmpty ? (directory?.title ?? finalUrl) : feed.title,
            author: feed.author ?? directory?.author,
            artworkUrl: feed.artworkUrl ?? directory?.artworkUrl,
            directoryId: directory?.directoryId,
            addedAt: Date(timeIntervalSince1970: stamp.timeIntervalSince1970.rounded(.down)),
            addedBy: .phone)
        try await database.writer.write { db in
            // A show removed earlier comes back with its episodes and progress.
            let earlier = try ShowRecord.fetchOne(db, key: id)
            var show = earlier ?? ShowRecord(card: card)
            show.feedUrl = card.feedUrl
            show.title = card.title
            show.author = card.author
            show.artworkUrl = card.artworkUrl
            show.directoryId = card.directoryId
            show.addedAt = card.addedAt
            show.addedBy = card.addedBy
            show.removedAt = nil
            show.cardMissingSince = nil
            show.removalConfirmedOnPhone = false
            show.pendingCardWrite = true
            if earlier == nil { try show.insert(db) } else { try show.update(db) }
            _ = try FeedRefresher.apply(
                feed, validators: validators, movedTo: nil, to: id, in: db, now: stamp)
        }

        let available = await cloud.status == .available
        if available {
            let states = (try? await cloud.loadStates()) ?? []
            try? stateWriter.restore(from: states.filter { $0.showId == id })
        }
        var waiting = true
        if available, (try? await cloud.write(card)) != nil {
            try? await database.writer.write { db in
                try db.execute(sql: "UPDATE show SET pendingCardWrite = 0 WHERE id = ?", arguments: [id])
            }
            waiting = false
        }
        return .added(id: id, title: card.title, waitingForICloud: waiting)
    }

    /// A show on the list (not removed) with this id or the same normalised address.
    private func onList(_ feedUrl: String) throws -> ShowRecord? {
        let id = ShowID.make(feedUrl: feedUrl)
        let normalized = ShowID.normalize(feedUrl)
        return try database.writer.read { db in
            try ShowRecord.fetchAll(db, sql: "SELECT * FROM show WHERE removedAt IS NULL")
                .first { $0.id == id || ShowID.normalize($0.feedUrl) == normalized }
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run (outside any sandbox): `swift test --filter ShowAdderTests 2>&1 | tail -3`
Expected: `Test run with 8 tests in 1 suite passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/ShowAdder.swift Tests/PotterwatchAppCoreTests/ShowAdderTests.swift
git commit -m "feat(app-core): add a show on the phone from a feed address or an Apple link"
```

---

### Task 7: `CloudHealth`, `CloudNotice`, `SimulatedFullCloudFolder`

**Files:**
- Modify: `Sources/PotterwatchAppCore/CloudFolder.swift` (one `CloudStatus` case)
- Create: `Sources/PotterwatchAppCore/CloudHealth.swift`
- Test: `Tests/PotterwatchAppCoreTests/CloudHealthTests.swift`

**Interfaces:**
- Consumes: `CloudFolder` (`status`, `listCards()`, `write`, `uploadProblem(showId:)`), `DirectoryCloudFolder(root:status:)`, `StateWriter.state(showId:)`, `ShowRecord.card` (plan 04); `CloudUploadProblem`, `CloudStatusReader(isDownloaded:uploadProblem:)` (core, plan 07; its 30-second grace already applies inside `uploadProblem`).
- Produces:
  - `CloudStatus.offForApp`
  - `enum CloudNotice: Equatable, Sendable { case signedOut, offForApp, full; static let title = "Agent changes are not arriving"; var reason: String }`
  - `struct CloudReport: Equatable, Sendable { var status: CloudStatus; var notice: CloudNotice?; var otherProblem: String?; init(status:notice:otherProblem:); var settingsLine: String }`
  - `struct CloudHealth: Sendable { init(database: AppDatabase, cloud: any CloudFolder, stateWriter: StateWriter); func report() async -> CloudReport; @discardableResult func rewriteStuckFiles() async -> [String] }`
  - `struct SimulatedFullCloudFolder: CloudFolder { let base: any CloudFolder; init(base:) }`
  - Test helpers: `World.health(cloud:)`, `World.cloud(uploadProblem:)`

Rules this task pins (design 7.2, 11; `docs/proof-result.md`, "When iCloud is full"):
- Signed out and off for the app each give their notice. Not ready yet gives none (it is normal for a few seconds at launch).
- "Full" comes only from `uploadProblem` returning `.quotaExceeded` for a show on the list, so plan 07's 30-second grace applies. Other upload errors give no notice; Settings names them.
- iCloud retries a stuck upload only after a fresh write. Every check therefore writes again the state file, and the card when one is in the folder, of each show with an upload problem. A card that is not in the folder is never made up here (that would undo a removal by the agent). Pending phone cards are written by Task 5.

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchAppCoreTests/CloudHealthTests.swift`:

```swift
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CloudHealthTests 2>&1 | grep -E "error:" | head -3`
Expected: the build fails with `error: cannot find type 'CloudHealth' in scope`.

- [ ] **Step 3: Write the implementation**

Old text in `Sources/PotterwatchAppCore/CloudFolder.swift`:

```swift
    /// No iCloud account, or iCloud Drive is off for the app.
    case signedOut
```

New text in `Sources/PotterwatchAppCore/CloudFolder.swift`:

```swift
    /// No iCloud account, or iCloud Drive is off.
    case signedOut
    /// Plan 05: signed in, but iCloud Drive is off for this app (no container).
    case offForApp
```

`Sources/PotterwatchAppCore/CloudHealth.swift`:

```swift
import Foundation
import GRDB
import PotterwatchCore

/// Why agent changes are not arriving (design 7.2 and 11). Shows displays the title and the
/// reason in place of the note about the agent.
public enum CloudNotice: Equatable, Sendable {
    case signedOut
    case offForApp
    case full

    public static let title = "Agent changes are not arriving"

    public var reason: String {
        switch self {
        case .signedOut:
            "This iPhone is not signed in to iCloud, or iCloud Drive is off. Shows you add here wait on the phone."
        case .offForApp:
            "iCloud Drive is off for Potterwatch. Turn it on in Settings, under your name, then iCloud."
        case .full:
            "iCloud is full. Free some space in iCloud. The app sends its changes again by itself."
        }
    }
}

/// The state of the iCloud folder in one value: what Shows and Settings display.
public struct CloudReport: Equatable, Sendable {
    public var status: CloudStatus
    public var notice: CloudNotice?
    /// An upload error other than "full", once it outlasted plan 07's 30-second grace.
    public var otherProblem: String?

    public init(status: CloudStatus, notice: CloudNotice? = nil, otherProblem: String? = nil) {
        self.status = status
        self.notice = notice
        self.otherProblem = otherProblem
    }

    /// The iCloud line in Settings.
    public var settingsLine: String {
        if let notice { return notice.reason }
        if status == .notReady { return "Waiting for iCloud to answer." }
        if let otherProblem { return "iCloud has not uploaded some of the app's files: \(otherProblem)" }
        return "On. Agent changes arrive in about a minute."
    }
}

/// Turns `CloudFolder.status` and the upload errors of the phone's own files into one report,
/// and writes stuck files again. iCloud retries a stuck upload only after a fresh write
/// (docs/proof-result.md, "When iCloud is full"), so every check rewrites what is stuck; once
/// space is back, the rewrite is what makes the file upload.
public struct CloudHealth: Sendable {
    private let database: AppDatabase
    private let cloud: any CloudFolder
    private let stateWriter: StateWriter

    public init(database: AppDatabase, cloud: any CloudFolder, stateWriter: StateWriter) {
        self.database = database
        self.cloud = cloud
        self.stateWriter = stateWriter
    }

    public func report() async -> CloudReport {
        let status = await cloud.status
        switch status {
        case .signedOut: return CloudReport(status: status, notice: .signedOut)
        case .offForApp: return CloudReport(status: status, notice: .offForApp)
        case .notReady: return CloudReport(status: status)
        case .available: break
        }
        var report = CloudReport(status: status)
        for id in showIds() {
            switch await cloud.uploadProblem(showId: id) {
            case .quotaExceeded?:
                report.notice = .full
                return report
            case .other(let description)?:
                report.otherProblem = report.otherProblem ?? description
            case nil:
                break
            }
        }
        return report
    }

    /// Writes again the state file and the card of every show whose files iCloud did not
    /// upload. A card that is not in the folder is never made up here. Returns the show ids.
    @discardableResult
    public func rewriteStuckFiles() async -> [String] {
        guard await cloud.status == .available else { return [] }
        let present = Set(((try? await cloud.listCards())?.cards ?? []).map(\.id))
        var rewritten: [String] = []
        for id in showIds() {
            guard await cloud.uploadProblem(showId: id) != nil else { continue }
            if let state = try? stateWriter.state(showId: id) {
                try? await cloud.write(state)
            }
            if present.contains(id), let show = try? await database.writer.read({ db in
                try ShowRecord.fetchOne(db, key: id)
            }) {
                try? await cloud.write(show.card)
            }
            rewritten.append(id)
        }
        return rewritten
    }

    private func showIds() -> [String] {
        (try? database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM show WHERE removedAt IS NULL ORDER BY id")
        }) ?? []
    }
}

/// Debug builds only (`-simulateICloudFull`): the real folder, except that every file reads as
/// stuck because iCloud is full. The owner's phone check uses it instead of filling a real iCloud account.
public struct SimulatedFullCloudFolder: CloudFolder {
    public let base: any CloudFolder

    public init(base: any CloudFolder) {
        self.base = base
    }

    public var status: CloudStatus {
        get async { await base.status }
    }

    public func listCards() async throws -> CardListing { try await base.listCards() }
    public func write(_ card: ShowCard) async throws { try await base.write(card) }
    public func removeCard(id: String) async throws { try await base.removeCard(id: id) }
    public func write(_ state: ShowState) async throws { try await base.write(state) }
    public func loadStates() async throws -> [ShowState] { try await base.loadStates() }
    public func uploadProblem(showId: String) async -> CloudUploadProblem? { .quotaExceeded }
    public func changes() async -> AsyncStream<Void> { await base.changes() }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run (outside any sandbox): `swift test --filter CloudHealthTests 2>&1 | tail -3`
Expected: `Test run with 8 tests in 1 suite passed`. The app is not built in this task; Task 9 changes `ICloudFolder` to return the new case.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/CloudFolder.swift Sources/PotterwatchAppCore/CloudHealth.swift \
  Tests/PotterwatchAppCoreTests/CloudHealthTests.swift
git commit -m "feat(app-core): one iCloud report, stuck files written again, simulated full iCloud"
```

---

### Task 8: `CheckCycle`

**Files:**
- Create: `Sources/PotterwatchAppCore/CheckCycle.swift`
- Test: `Tests/PotterwatchAppCoreTests/CheckCycleTests.swift`

**Interfaces:**
- Consumes: `CardSync.sync()`, `FeedRefresher.refreshAll()`, `StateWriter.flush(.background)` (plan 04); `Downloads.plan()`, `Downloads.reconcile()` (Task 4); `CloudHealth` (Task 7); `Library.recordBackgroundCheck(at:)` (Task 1).
- Produces:
  - `struct CheckCycle: Sendable { init(database: AppDatabase, cardSync: CardSync, refresher: FeedRefresher, stateWriter: StateWriter, downloads: Downloads?, health: CloudHealth, now: @escaping @Sendable () -> Date); @discardableResult func run(checkFeeds: Bool) async -> CloudReport; @discardableResult func runInBackground() async -> CloudReport }`
  - Test helper: `World.cycle(_:cloud:)`

Rules this task pins (design 6.1): one check is, in order: cards (with pending phone adds out and phone removals deleted), feeds when asked, the download plan, stuck files written again, the iCloud report. The background run first records downloads that ended while the app slept, runs the check with feeds, writes every changed state file, then records the time for Settings.

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchAppCoreTests/CheckCycleTests.swift`:

```swift
import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

extension World {
    func cycle(_ downloader: FakeDownloader, cloud: (any CloudFolder)? = nil) -> CheckCycle {
        let folder = cloud ?? self.cloud
        let refresher = FeedRefresher(
            database: database, client: FeedClient(transport: transport(routes)), cloud: folder,
            now: clock.closure)
        let stateWriter = StateWriter(database: database, cloud: folder, now: clock.closure)
        return CheckCycle(
            database: database,
            cardSync: CardSync(database: database, cloud: folder, refresher: refresher,
                               stateWriter: stateWriter, now: clock.closure),
            refresher: refresher, stateWriter: stateWriter, downloads: downloads(downloader),
            health: CloudHealth(database: database, cloud: folder, stateWriter: stateWriter),
            now: clock.closure)
    }
}

@Suite struct CheckCycleTests {
    let feedA = "https://example.com/\(showA).xml"
    let fake = FakeDownloader()

    @Test func oneCheckBringsCardsFeedsDownloadsAndTheReport() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML())])
        try await world.cloud.write(card(showA))
        try world.insertShow(showB) {
            $0.addedBy = .phone
            $0.pendingCardWrite = true
        }
        let report = await world.cycle(fake).run(checkFeeds: true)
        #expect(report == CloudReport(status: .available))
        #expect(try world.episode(showA, "ep-214") != nil)
        #expect(world.cloud.store.card(id: showB)?.addedBy == .phone)
        #expect(fake.started.map(\.key.guid) == ["ep-214", "ep-213"])
        #expect(try world.library.lastFeedCheckAt() == world.clock.now)
    }

    @Test func withoutFeedsOnlyNewCardsAreChecked() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 200, body: feedXML())])
        try world.insertShow(showB)
        try await world.cloud.write(card(showB))
        try await world.cloud.write(card(showA))
        await world.cycle(fake).run(checkFeeds: false)
        #expect(try world.episode(showA, "ep-214") != nil)
        #expect(try world.show(showB)?.lastCheckedAt == nil)
        #expect(try world.library.lastFeedCheckAt() == nil)
    }

    @Test func aFullICloudComesBackInTheReport() async throws {
        let world = try World()
        try world.insertShow(showA)
        try await world.cloud.write(card(showA))
        let report = await world.cycle(fake, cloud: SimulatedFullCloudFolder(base: world.cloud))
            .run(checkFeeds: false)
        #expect(report.notice == .full)
        #expect(world.cloud.store.state(id: showA) != nil)
    }

    @Test func theBackgroundRunRecordsItselfAndWritesStateFiles() async throws {
        let world = try World(routes: [feedA: HTTPResponse(status: 304)])
        try world.insertShow(showA)
        try await world.cloud.write(card(showA))
        try world.insertEpisode(showA, "ep-1", published: "2026-11-26T10:00:00Z")
        try world.library.savePosition(.init(showId: showA, guid: "ep-1"), seconds: 120, now: world.clock.now)
        await world.cycle(fake).runInBackground()
        #expect(try world.library.lastBackgroundCheckAt() == world.clock.now)
        #expect(try world.library.lastFeedCheckAt() == world.clock.now)
        #expect(world.cloud.store.state(id: showA)?.episodes.first?.positionSec == 120)
        #expect(fake.started.map(\.key.guid) == ["ep-1"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CheckCycleTests 2>&1 | grep -E "error:" | head -3`
Expected: the build fails with `error: cannot find type 'CheckCycle' in scope`.

- [ ] **Step 3: Write the implementation**

`Sources/PotterwatchAppCore/CheckCycle.swift`:

```swift
import Foundation

/// One check, the same when the app comes to the front, on pull-down, when the folder changes,
/// and in a background refresh (design 6.1): cards in (with pending phone adds and removals out),
/// feeds when asked, the download plan, stuck iCloud files written again, then the iCloud report.
public struct CheckCycle: Sendable {
    private let database: AppDatabase
    private let cardSync: CardSync
    private let refresher: FeedRefresher
    private let stateWriter: StateWriter
    private let downloads: Downloads?
    private let health: CloudHealth
    private let now: @Sendable () -> Date

    public init(
        database: AppDatabase,
        cardSync: CardSync,
        refresher: FeedRefresher,
        stateWriter: StateWriter,
        downloads: Downloads?,
        health: CloudHealth,
        now: @escaping @Sendable () -> Date
    ) {
        self.database = database
        self.cardSync = cardSync
        self.refresher = refresher
        self.stateWriter = stateWriter
        self.downloads = downloads
        self.health = health
        self.now = now
    }

    @discardableResult
    public func run(checkFeeds: Bool) async -> CloudReport {
        _ = try? await cardSync.sync()
        if checkFeeds {
            await refresher.refreshAll()
        }
        await downloads?.plan()
        await health.rewriteStuckFiles()
        return await health.report()
    }

    /// A background refresh: downloads that ended while the app slept are recorded first, then
    /// one full check, then every changed state file is written, then the time is recorded so
    /// Settings can show that iOS ran it.
    @discardableResult
    public func runInBackground() async -> CloudReport {
        await downloads?.reconcile()
        let report = await run(checkFeeds: true)
        await stateWriter.flush(.background)
        try? Library(database: database).recordBackgroundCheck(at: now())
        return report
    }
}
```

- [ ] **Step 4: Run the test, then the whole package**

Run (outside any sandbox): `swift test --filter CheckCycleTests 2>&1 | tail -3`
Expected: `Test run with 4 tests in 1 suite passed`.

Run (outside any sandbox): `swift test 2>&1 | grep "Test run with"`
Expected, in this order or another:
```text
✔ Test run with 95 tests in 12 suites passed after ...
✔ Test run with 97 tests in 13 suites passed after ...
✔ Test run with 144 tests in 17 suites passed after ...
```

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/CheckCycle.swift Tests/PotterwatchAppCoreTests/CheckCycleTests.swift
git commit -m "feat(app-core): one check cycle for front, pull-down and background"
```

---

### Task 9: iOS adapters and the composition root

**Files:**
- Create: `App/Potterwatch/Platform/BackgroundDownloads.swift`
- Create: `App/Potterwatch/Platform/BackgroundRefresh.swift`
- Create: `App/Potterwatch/Platform/BadgeUpdater.swift`
- Modify: `App/Potterwatch/AppModel.swift` (twelve edits)
- Modify: `App/Potterwatch/UITestWorld.swift` (one edit)
- Modify: `App/Potterwatch/Platform/ICloudFolder.swift` (one line)
- Modify: `App/Potterwatch/PotterwatchApp.swift` (two background tasks)
- Modify: `App/project.yml` (background fetch, task id, version 0.5)

**Interfaces:**
- Consumes: everything from Tasks 1 to 8; plan 04's `AppModel` (its init, `make()`, `start()`, `cameToFront()`, `pullToRefresh()`, `wentToBackground()`, `detail(showId:)`, `reload()`), `PlaybackController.init(...localFile:)`, `ICloudFolder.status`.
- Produces:
  - `final class BackgroundDownloads: NSObject, Downloader, URLSessionDownloadDelegate, @unchecked Sendable { nonisolated static let sessionId = "app.potterwatch.player.downloads"; init(store: DownloadStore); func waitForBackgroundEvents() async }`
  - `enum BackgroundRefresh { nonisolated static let taskId = "app.potterwatch.player.refresh"; nonisolated static let interval: TimeInterval = 21600; static func schedule(after now: Date = Date()) }`
  - `@MainActor final class BadgeUpdater { func askOnce() async; func show(_ count: Int) }`
  - `ShowDetail.hidden: HiddenCounts`
  - `AppModel` gains: init parameters `downloader: (any Downloader)? = nil`, `downloadsRoot: URL`, `badge: BadgeUpdater? = nil`, `downloadClock: (@Sendable () -> Date)? = nil`; read-only `cloudReport`, `downloadSettings`, `downloadUsage`, `lastBackgroundCheckAt`, `canDownload`; `setFilters(showId:unplayedOnly:hidePreviews:) async`, `saveToPhone(_:) async`, `removeDownload(_:) async`, `addShow(_:) async throws -> AddShowResult`, `removeShow(_:) async`, `setAllowCellularDownloads(_:) async`, `setKeepPerShow(_:) async`, `refreshSettings() async`, `backgroundRefresh() async`, `finishBackgroundDownloads() async`; internal `static func debugCloud(_:) -> any CloudFolder`

What the adapters do (design 6.1, 7.6):
- `BackgroundDownloads`:
  - It uses one background session with the contract's id and `sessionSendsLaunchEvents`. It is not discretionary.
  - Each request sets `allowsCellularAccess` from the setting. A background session waits for Wi-Fi by itself.
  - `didFinishDownloadingTo` moves the file synchronously, because iOS deletes the temporary file when that method returns. A status outside 200 to 299 is a failure.
  - The first `didWriteData` reports `started`. A cancelled task reports nothing.
  - The request comes back from the task's `taskDescription`, so events after a relaunch still find their episode.
- `BackgroundRefresh.schedule()`:
  - It asks for the next run at least 6 hours ahead. iOS decides the real time.
  - It is called at launch, on going to the background, and at the start of each run.
  - In the simulator `submit` fails, and that is ignored.
- `PotterwatchApp`:
  - `.backgroundTask(.appRefresh(...))` runs `model.backgroundRefresh()`, which is `CheckCycle.runInBackground()`. SwiftUI completes the iOS task when the closure returns and cancels it when time runs out.
  - `.backgroundTask(.urlSession(...))` waits until the session has delivered all events. The download listener records them.
- `ICloudFolder` returns `offForApp` when there is an iCloud account (`ubiquityIdentityToken`) but the container lookup returned nothing.
- `AppModel`:
  - It runs every check through `CheckCycle` and keeps the last `CloudReport` for Shows and Settings.
  - `setSort` plans downloads right after the sort changes, because what stays on the phone follows the list order.
  - It passes `DownloadStore.playableFile(for:)` as the playback controller's `localFile`, so a saved episode plays from the phone.
  - It sets the badge to the count of New on every reload, and asks for badge permission once, after the first check.
  - With `-uiTestWorld` it has no downloader and no badge.

- [ ] **Step 1: Write the three adapters**

`App/Potterwatch/Platform/BackgroundDownloads.swift`:

```swift
import Foundation
import PotterwatchAppCore

/// `Downloader` over a background `URLSession` (design 7.6). The system runs the transfers, also
/// while the app is suspended or not running, and wakes the app when they end.
///
/// URLSession calls the delegate on its own serial queue, never on the main actor. So this class
/// is not main-actor isolated: its few mutable fields sit behind a lock, and it reports through
/// an `AsyncStream`, which any thread may feed.
final class BackgroundDownloads: NSObject, Downloader, URLSessionDownloadDelegate, @unchecked Sendable {
    nonisolated static let sessionId = "app.potterwatch.player.downloads"

    private let store: DownloadStore
    private let stream: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private let lock = NSLock()
    private var startedKeys: Set<EpisodeKey> = []
    private var eventsDelivered = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var session: URLSession!

    init(store: DownloadStore) {
        self.store = store
        (stream, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionId)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        // Each request says whether it may use mobile data (the Settings switch).
        configuration.allowsCellularAccess = true
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    // MARK: Downloader

    func start(episode request: DownloadRequest) async {
        guard let url = URL(string: request.url) else {
            continuation.yield(.failed(request.key, "The audio address is not valid."))
            return
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.allowsCellularAccess = request.allowsCellular
        urlRequest.setValue("Potterwatch/1.0", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: urlRequest)
        task.taskDescription = request.taskDescription
        task.resume()
    }

    func cancel(episode key: EpisodeKey) async {
        for task in await session.allTasks where Self.request(of: task)?.key == key {
            task.cancel()
        }
    }

    func running() async -> Set<EpisodeKey> {
        Set(await session.allTasks.compactMap { task in
            task.state == .completed ? nil : Self.request(of: task)?.key
        })
    }

    func events() async -> AsyncStream<DownloadEvent> {
        stream
    }

    /// Returns once the system has delivered every event of a background launch (or at once
    /// if it already has). The `.urlSession` background task waits on this.
    func waitForBackgroundEvents() async {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let resumeNow = lock.withLock {
                if eventsDelivered {
                    eventsDelivered = false
                    return true
                }
                waiters.append(waiter)
                return false
            }
            if resumeNow { waiter.resume() }
        }
    }

    // MARK: URLSessionDownloadDelegate (called on the session's queue)

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard let request = Self.request(of: downloadTask) else { return }
        let first = lock.withLock { startedKeys.insert(request.key).inserted }
        if first { continuation.yield(.started(request.key)) }
    }

    /// The file at `location` is deleted when this method returns, so it is moved here.
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let request = Self.request(of: downloadTask) else { return }
        lock.withLock { _ = startedKeys.remove(request.key) }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            continuation.yield(.failed(request.key, "The server answered \(status)."))
            return
        }
        do {
            let bytes = try store.moveIntoPlace(location, as: request.file)
            continuation.yield(.finished(request.key, file: request.file, bytes: bytes))
        } catch {
            continuation.yield(.failed(request.key, error.localizedDescription))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let request = Self.request(of: task) else { return }
        lock.withLock { _ = startedKeys.remove(request.key) }
        if (error as NSError).code == NSURLErrorCancelled { return }
        continuation.yield(.failed(request.key, error.localizedDescription))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let ready = lock.withLock {
            let ready = waiters
            waiters = []
            if ready.isEmpty { eventsDelivered = true }
            return ready
        }
        ready.forEach { $0.resume() }
    }

    private static func request(of task: URLSessionTask) -> DownloadRequest? {
        task.taskDescription.flatMap(DownloadRequest.init(taskDescription:))
    }
}
```

`App/Potterwatch/Platform/BackgroundRefresh.swift`:

```swift
import BackgroundTasks
import Foundation

/// The background feed check (design 6.1): an iOS app refresh task, asked for every 6 hours.
/// iOS decides when it really runs. `PotterwatchApp` handles it with SwiftUI's
/// `.backgroundTask(.appRefresh(...))`, which wraps the `BGAppRefreshTask` and cancels the
/// Swift task when iOS's time runs out.
enum BackgroundRefresh {
    nonisolated static let taskId = "app.potterwatch.player.refresh"
    nonisolated static let interval: TimeInterval = 6 * 60 * 60

    /// Asks for the next run about 6 hours after `now`. A new request replaces the old one. The
    /// simulator does not run app refresh tasks; there `submit` fails and nothing happens.
    static func schedule(after now: Date = Date()) {
        let request = BGAppRefreshTaskRequest(identifier: taskId)
        request.earliestBeginDate = now.addingTimeInterval(interval)
        try? BGTaskScheduler.shared.submit(request)
    }
}
```

`App/Potterwatch/Platform/BadgeUpdater.swift`:

```swift
import UserNotifications

/// The app icon badge: the count of "New" (design 7.1). The app asks for badge permission only.
/// It sends no notifications, so there are no sounds and no banners.
@MainActor
final class BadgeUpdater {
    private var asked = false
    private var shown: Int?

    /// Shows the system question once per launch; iOS asks the owner only the first time.
    func askOnce() async {
        guard !asked else { return }
        asked = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.badge])
    }

    func show(_ count: Int) {
        guard count != shown else { return }
        shown = count
        Task {
            try? await UNUserNotificationCenter.current().setBadgeCount(count)
        }
    }
}
```

- [ ] **Step 2: Wire them into `AppModel`**

Old text in `App/Potterwatch/AppModel.swift`:

```swift
struct ShowDetail: Equatable {
    var show: ShowRecord
    var episodes: [EpisodeRecord]
    var episodeCount: Int
    var cadence: String?
}
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
struct ShowDetail: Equatable {
    var show: ShowRecord
    var episodes: [EpisodeRecord]
    var episodeCount: Int
    var cadence: String?
    /// What the two filters hide (plan 05, the line under the list).
    var hidden: HiddenCounts
}
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
    /// Goes up by one on every reload. Screens that load their own data use it as a task id.
    private(set) var revision = 0
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
    /// Goes up by one on every reload. Screens that load their own data use it as a task id.
    private(set) var revision = 0
    /// What Shows and Settings say about iCloud (plan 05).
    private(set) var cloudReport = CloudReport(status: .notReady)
    private(set) var downloadSettings = DownloadSettings()
    /// Filled when Settings opens; it walks the downloads folder.
    private(set) var downloadUsage = DownloadUsage(count: 0, bytes: 0)
    private(set) var lastBackgroundCheckAt: Date?
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
    @ObservationIgnored private var started = false
    @ObservationIgnored private var checking = false
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
    @ObservationIgnored private var started = false
    @ObservationIgnored private var checking = false
    @ObservationIgnored private let downloader: (any Downloader)?
    @ObservationIgnored private let downloads: Downloads?
    @ObservationIgnored private let health: CloudHealth
    @ObservationIgnored private let cycle: CheckCycle
    @ObservationIgnored private let adder: ShowAdder
    @ObservationIgnored private let remover: ShowRemover
    @ObservationIgnored private let badge: BadgeUpdater?
    @ObservationIgnored private var listeningForDownloads = false
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
        now: @escaping @Sendable () -> Date,
        prepareCloud: @escaping @MainActor () async -> Void = {}
    ) {
        self.now = now
        self.cloud = cloud
        self.prepareCloud = prepareCloud
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
        now: @escaping @Sendable () -> Date,
        prepareCloud: @escaping @MainActor () async -> Void = {},
        downloader: (any Downloader)? = nil,
        downloadsRoot: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PotterwatchDownloads", isDirectory: true),
        badge: BadgeUpdater? = nil,
        downloadClock: (@Sendable () -> Date)? = nil
    ) {
        self.now = now
        self.cloud = cloud
        self.prepareCloud = prepareCloud
        self.downloader = downloader
        self.badge = badge
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
        playback = PlaybackController(
            library: library, engine: engine, stateWriter: stateWriter, now: now)
    }
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
        let store = DownloadStore(root: downloadsRoot)
        let downloads = downloader.map {
            Downloads(database: database, downloader: $0, store: store, now: downloadClock ?? now)
        }
        self.downloads = downloads
        playback = PlaybackController(
            library: library, engine: engine, stateWriter: stateWriter, now: now,
            localFile: { store.playableFile(for: $0) })
        health = CloudHealth(database: database, cloud: cloud, stateWriter: stateWriter)
        cycle = CheckCycle(
            database: database, cardSync: cardSync, refresher: refresher, stateWriter: stateWriter,
            downloads: downloads, health: health, now: now)
        adder = ShowAdder(
            database: database, cloud: cloud, transport: transport, stateWriter: stateWriter, now: now)
        remover = ShowRemover(database: database, cloud: cloud, downloads: downloads, now: now)
    }
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
        let database = (try? AppDatabase(path: support.appendingPathComponent("potterwatch.sqlite").path))
            ?? (try! AppDatabase.inMemory())
        #if targetEnvironment(simulator)
        let root = URL.documentsDirectory.appendingPathComponent("PotterwatchCloud", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: root.appendingPathComponent("shows"), withIntermediateDirectories: true)
        return AppModel(
            database: database, cloud: DirectoryCloudFolder(root: root), engine: AVPlayerEngine(),
            transport: URLSessionTransport(), now: { Date() })
        #else
        let folder = ICloudFolder()
        return AppModel(
            database: database, cloud: folder, engine: AVPlayerEngine(),
            transport: URLSessionTransport(), now: { Date() },
            prepareCloud: { await folder.start() })
        #endif
    }
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
        let database = (try? AppDatabase(path: support.appendingPathComponent("potterwatch.sqlite").path))
            ?? (try! AppDatabase.inMemory())
        let downloadsRoot = support.appendingPathComponent("Downloads", isDirectory: true)
        let downloader = BackgroundDownloads(store: DownloadStore(root: downloadsRoot))
        #if targetEnvironment(simulator)
        let root = URL.documentsDirectory.appendingPathComponent("PotterwatchCloud", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: root.appendingPathComponent("shows"), withIntermediateDirectories: true)
        return AppModel(
            database: database, cloud: debugCloud(DirectoryCloudFolder(root: root)),
            engine: AVPlayerEngine(), transport: URLSessionTransport(), now: { Date() },
            downloader: downloader, downloadsRoot: downloadsRoot, badge: BadgeUpdater(),
            downloadClock: debugDownloadClock())
        #else
        let folder = ICloudFolder()
        return AppModel(
            database: database, cloud: debugCloud(folder), engine: AVPlayerEngine(),
            transport: URLSessionTransport(), now: { Date() },
            prepareCloud: { await folder.start() },
            downloader: downloader, downloadsRoot: downloadsRoot, badge: BadgeUpdater(),
            downloadClock: debugDownloadClock())
        #endif
    }

    /// Debug builds, for the phone checklist: `-simulateICloudFull` makes every file read as
    /// stuck because iCloud is full, without filling a real iCloud account.
    static func debugCloud(_ cloud: any CloudFolder) -> any CloudFolder {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-simulateICloudFull") {
            return SimulatedFullCloudFolder(base: cloud)
        }
        #endif
        return cloud
    }

    /// Debug builds, for the phone checklist: `-cleanupClockOffsetHours 25` moves only the
    /// download rules' clock forward, so the 24-hour rules can be seen at once. Listening
    /// times, feed checks and state files keep the real clock.
    private static func debugDownloadClock() -> (@Sendable () -> Date)? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-cleanupClockOffsetHours"),
           index + 1 < arguments.count, let hours = Double(arguments[index + 1]) {
            let offset = hours * 3600
            return { Date().addingTimeInterval(offset) }
        }
        #endif
        return nil
    }
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
        playback.startListening()
        reload()
        playback.restoreLast()
        await prepareCloud()
        watchCloud()
        await cameToFront()
    }
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
        playback.startListening()
        listenForDownloads()
        reload()
        playback.restoreLast()
        await prepareCloud()
        watchCloud()
        await downloads?.reconcile()
        BackgroundRefresh.schedule()
        await cameToFront()
        await badge?.askOnce()
    }
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
    func cameToFront() async {
        guard started else { return }
        await syncCards()
        let last = lastFeedCheckAt ?? .distantPast
        if now().timeIntervalSince(last) > Self.checkInterval {
            await checkFeeds()
        }
    }

    /// The owner pulled down on Home or Shows.
    func pullToRefresh() async {
        await syncCards()
        await checkFeeds()
    }
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
    func cameToFront() async {
        guard started else { return }
        let last = lastFeedCheckAt ?? .distantPast
        await runCheck(feeds: now().timeIntervalSince(last) > Self.checkInterval)
    }

    /// The owner pulled down on Home or Shows.
    func pullToRefresh() async {
        await runCheck(feeds: true)
    }

    /// iOS ran the background refresh (design 6.1). The app may have been launched for it alone,
    /// so this does not rely on `start()`.
    func backgroundRefresh() async {
        BackgroundRefresh.schedule()
        await prepareCloud()
        listenForDownloads()
        cloudReport = await cycle.runInBackground()
        reload()
    }

    /// iOS woke the app because background downloads ended. Their events are recorded by the
    /// download listener; this returns once the system has delivered them all.
    func finishBackgroundDownloads() async {
        listenForDownloads()
        await (downloader as? BackgroundDownloads)?.waitForBackgroundEvents()
    }
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
    func wentToBackground() async {
        await playback.saveForBackground()
        await stateWriter.flush(.background)
    }
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
    func wentToBackground() async {
        await playback.saveForBackground()
        await stateWriter.flush(.background)
        BackgroundRefresh.schedule()
    }
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
    func setSort(showId: String, _ sort: PotterwatchCore.SortOrder) async {
        try? library.setSort(showId: showId, sort)
        reload()
        await stateWriter.flush(.pause)
    }
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
    func setSort(showId: String, _ sort: PotterwatchCore.SortOrder) async {
        try? library.setSort(showId: showId, sort)
        reload()
        await stateWriter.flush(.pause)
        // Which episodes stay on the phone follows the list order (plan 05).
        await downloads?.plan()
        reload()
    }
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
    func detail(showId: String) -> ShowDetail? {
        guard let show = try? library.show(id: showId) else { return nil }
        let all = (try? library.allEpisodes(showId: showId)) ?? []
        let episodes = (try? library.episodes(showId: showId)) ?? []
        let live = all.filter { !$0.goneFromFeed }
        return ShowDetail(
            show: show, episodes: episodes, episodeCount: live.count,
            cadence: Formats.cadence(live.compactMap(\.publishedAt)))
    }

    // MARK: Private

    private func syncCards() async {
        _ = try? await cardSync.sync()
        reload()
    }

    private func checkFeeds() async {
        guard !checking else { return }
        checking = true
        await refresher.refreshAll()
        checking = false
        reload()
    }

    private func watchCloud() {
        Task { [weak self] in
            guard let stream = await self?.cloud.changes() else { return }
            for await _ in stream {
                await self?.syncCards()
            }
        }
    }
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
    func detail(showId: String) -> ShowDetail? {
        guard let show = try? library.show(id: showId) else { return nil }
        let all = (try? library.allEpisodes(showId: showId)) ?? []
        let episodes = (try? library.episodes(showId: showId)) ?? []
        let live = all.filter { !$0.goneFromFeed }
        return ShowDetail(
            show: show, episodes: episodes, episodeCount: live.count,
            cadence: Formats.cadence(live.compactMap(\.publishedAt)),
            hidden: (try? library.hiddenCounts(showId: showId)) ?? HiddenCounts(played: 0, previews: 0))
    }

    // MARK: Plan 05 actions

    /// True when this model can download (not in the UI test world).
    var canDownload: Bool { downloads != nil }

    func setFilters(showId: String, unplayedOnly: Bool, hidePreviews: Bool) async {
        try? library.setFilters(showId: showId, unplayedOnly: unplayedOnly, hidePreviews: hidePreviews)
        reload()
        await stateWriter.flush(.pause)
        await downloads?.plan()
        reload()
    }

    func saveToPhone(_ key: EpisodeKey) async {
        await downloads?.save(key)
        reload()
    }

    func removeDownload(_ key: EpisodeKey) async {
        await downloads?.remove(key)
        reload()
    }

    func addShow(_ text: String) async throws -> AddShowResult {
        let result = try await adder.add(text)
        reload()
        await downloads?.plan()
        reload()
        return result
    }

    func removeShow(_ showId: String) async {
        await remover.remove(showId: showId)
        reload()
    }

    func setAllowCellularDownloads(_ allow: Bool) async {
        try? library.setAllowCellularDownloads(allow)
        reload()
        await downloads?.restartAll()
        reload()
    }

    func setKeepPerShow(_ count: Int) async {
        try? library.setKeepPerShow(count)
        reload()
        await downloads?.plan()
        reload()
    }

    /// Settings opened: read the iCloud state and the storage used now.
    func refreshSettings() async {
        cloudReport = await health.report()
        downloadUsage = downloads?.usage() ?? DownloadUsage(count: 0, bytes: 0)
    }

    // MARK: Private

    /// One check through `CheckCycle` (cards, feeds when asked, downloads, iCloud).
    private func runCheck(feeds: Bool) async {
        if feeds {
            guard !checking else { return }
            checking = true
        }
        cloudReport = await cycle.run(checkFeeds: feeds)
        if feeds { checking = false }
        reload()
    }

    private func watchCloud() {
        Task { [weak self] in
            guard let stream = await self?.cloud.changes() else { return }
            for await _ in stream {
                await self?.runCheck(feeds: false)
            }
        }
    }

    /// Records every download event. Started once, at launch or by a background wake-up.
    private func listenForDownloads() {
        guard !listeningForDownloads, let downloader, let downloads else { return }
        listeningForDownloads = true
        Task { [weak self] in
            for await event in await downloader.events() {
                await downloads.handle(event)
                self?.reload()
            }
        }
    }
```

Old text in `App/Potterwatch/AppModel.swift`:

```swift
        lastFeedCheckAt = (try? library.lastFeedCheckAt()) ?? nil
        revision += 1
    }
```

New text in `App/Potterwatch/AppModel.swift`:

```swift
        lastFeedCheckAt = (try? library.lastFeedCheckAt()) ?? nil
        downloadSettings = (try? library.downloadSettings()) ?? DownloadSettings()
        lastBackgroundCheckAt = (try? library.lastBackgroundCheckAt()) ?? nil
        badge?.show(newItems.count)
        revision += 1
    }
```

Old text in `App/Potterwatch/UITestWorld.swift`:

```swift
        return AppModel(
            database: database, cloud: DirectoryCloudFolder(root: cloudRoot),
            engine: AVPlayerEngine(), transport: transport, now: { Date() })
```

New text in `App/Potterwatch/UITestWorld.swift`:

```swift
        return AppModel(
            database: database, cloud: AppModel.debugCloud(DirectoryCloudFolder(root: cloudRoot)),
            engine: AVPlayerEngine(), transport: transport, now: { Date() })
```

- [ ] **Step 3: `offForApp`, the background tasks, and the project**

Old text in `App/Potterwatch/Platform/ICloudFolder.swift`:

```swift
        if lookedUp && root == nil { return .signedOut }
```

New text in `App/Potterwatch/Platform/ICloudFolder.swift`:

```swift
        if lookedUp && root == nil { return .offForApp }
```

Old text in `App/Potterwatch/PotterwatchApp.swift`:

```swift
                    default:
                        break
                    }
                }
        }
    }
}
```

New text in `App/Potterwatch/PotterwatchApp.swift`:

```swift
                    default:
                        break
                    }
                }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.taskId)) { [model] in
            await model.backgroundRefresh()
        }
        .backgroundTask(.urlSession(BackgroundDownloads.sessionId)) { [model] in
            await model.finishBackgroundDownloads()
        }
    }
}
```

Old text in `App/project.yml`:

```yaml
        CFBundleShortVersionString: "0.4"
        CFBundleVersion: "4"
        UILaunchScreen: {}
        UIBackgroundModes: [audio]
```

New text in `App/project.yml`:

```yaml
        CFBundleShortVersionString: "0.5"
        CFBundleVersion: "5"
        UILaunchScreen: {}
        UIBackgroundModes: [audio, fetch]
        BGTaskSchedulerPermittedIdentifiers:
          - app.potterwatch.player.refresh
```

- [ ] **Step 4: Build for the simulator and for a device**

```bash
cd App
xcodegen generate
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|warning: .*Potterwatch/|BUILD"
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|BUILD"
cd ..
```
Expected: `** BUILD SUCCEEDED **` twice, with no `error:` and no warning from an app source file. The device build compiles the `ICloudFolder` branch, which the simulator build skips.

- [ ] **Step 5: Commit**

```bash
git add App/Potterwatch/Platform/BackgroundDownloads.swift App/Potterwatch/Platform/BackgroundRefresh.swift \
  App/Potterwatch/Platform/BadgeUpdater.swift App/Potterwatch/AppModel.swift App/Potterwatch/UITestWorld.swift \
  App/Potterwatch/Platform/ICloudFolder.swift App/Potterwatch/PotterwatchApp.swift App/project.yml
git commit -m "feat(app): background downloads, background refresh, badge, one check cycle"
```

---

### Task 10: Screens: Settings, add sheet, filter chips, menus, iCloud notice (frontend)

**Files:**
- Test: `App/PotterwatchUITests/SettingsAndShowsTests.swift`
- Modify: `App/Potterwatch/Components/Glyphs.swift` (append `CheckGlyph`, `SlidersGlyph`)
- Create: `App/Potterwatch/Components/FilterChip.swift`
- Create: `App/Potterwatch/Views/SettingsView.swift`
- Create: `App/Potterwatch/Views/AddShowSheet.swift`
- Modify: `App/Potterwatch/Views/HomeView.swift` (Settings button)
- Modify: `App/Potterwatch/Views/ShowsView.swift` (add tile, Remove show, the notice)
- Modify: `App/Potterwatch/Views/ShowView.swift` (chips, hidden line, Saving mark, Save to phone, Remove download)

**Interfaces:**
- Consumes: the `AppModel` members from Task 9; `Formats` lines from Task 1; `CloudNotice` (Task 7); `AddShowError.message` (Task 6); `EpisodeRecord.hasDownload`, `isSaving` (Task 2); plan 04's `Theme`, `pwText`, `Dot`, `SavingDot`, `PlusGlyph`, `riseIn(index:)`, `pressScale()`.
- Produces:
  - `struct FilterChip: View { init(title: String, isOn: Bool, action: () -> Void) }`
  - `struct CheckGlyph: Shape`, `struct SlidersGlyph: Shape`
  - `struct SettingsView: View`, `struct AddShowSheet: View`
  - Accessibility identifiers used by the UI tests: `home.settings`, `settings.done`, `settings.mobileData`, `settings.keepPerShow`, `shows.add`, `shows.note`, `addShow.field`, `addShow.add`, `addShow.close`, `addShow.message`, `show.hidden`

What the screens show (design 7.2, 7.3, 7.6, 7.7; mockups `Show.dc.html`, `Shows.dc.html`, `Main.dc.html`):
- **Home:** the Settings button sits at the end of the "Feeds checked" line. It is a 22 pt slider glyph in a 44 pt touch area, and it opens `SettingsView` as a sheet.
- **Settings:** three groups, each with a graphite rule on top and an upper-case label:
  - **Downloads:** "Use mobile data" (a switch, off by default, with "Off: episodes download on Wi-Fi only."), "Episodes kept per show" (a stepper from 0 to 10, with "None", "1 episode", "3 episodes"), and "Saved on this phone" (`savedLine`).
  - **iCloud:** the report's `settingsLine`, titled "Agent changes", or `CloudNotice.title` while there is a notice.
  - **Background check:** "Every 6 hours, when iOS allows" over `backgroundCheckLine`.
  - Settings reads the iCloud state and the storage when it opens.
- **Shows:**
  - The "Add a show" tile opens `AddShowSheet`.
  - A long press on a cover offers "Remove show", which opens a confirmation. On iOS 26 that confirmation is a popover with no Cancel button: tap outside it to cancel. Its line is: "Its downloads are deleted now. Your listening progress stays, so adding it again brings it back."
  - While the report has a notice, the note under the grid has the notice's title and reason instead of "Your agent keeps this list".
- **Add sheet:**
  - Parts: a text field, the system Paste button (pastes and adds at once, with no paste permission question), and an Add button.
  - While the feed is checked, the Add button reads "Checking the feed…".
  - An error shows one plain sentence.
  - On success the sheet closes. When iCloud is away, it says the show waits for iCloud; when the show is already on the list, it says so.
- **One show:**
  - The two chips sit under the sort switch:
    - Selected: graphite capsule, white 13 pt semibold text, a white check mark.
    - Not selected: the same capsule with a graphite outline.
    - Both: at least 44 pt high, 14 pt padding at the sides, 8 pt apart.
  - Under the list, in 12 pt muted text, comes the line that counts what the filters hide.
  - A row that is saving shows `SavingDot` and "Saving" after its details.
  - The long-press menu offers "Save to phone" (an unfinished episode with no file) or "Remove download" (an episode with a file or a download on its way). It offers neither in the UI test world, which cannot download.

- [ ] **Step 1: Write the failing UI tests**

`App/PotterwatchUITests/SettingsAndShowsTests.swift`:

```swift
import XCTest

/// Plan 05 screens in the UI test world (one show, two silent episodes, no network, no
/// downloads): Settings, the filter chips and their line, the add sheet, the remove dialog,
/// and the iCloud notice.
final class SettingsAndShowsTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset"] + extra
        app.launch()
        return app
    }

    @MainActor
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testSettingsOpensFromHome() throws {
        let app = launch()
        let open = app.buttons["home.settings"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let keep = app.steppers["settings.keepPerShow"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        XCTAssertEqual(keep.label, "Episodes kept per show, 3 episodes")
        keep.buttons["settings.keepPerShow-Increment"].tap()
        XCTAssertEqual(keep.label, "Episodes kept per show, 4 episodes")
        XCTAssertEqual(app.switches["settings.mobileData"].value as? String, "0")
        XCTAssertTrue(app.staticTexts["Nothing saved on the phone"].exists)
        XCTAssertTrue(app.staticTexts["No background check yet"].exists)
        snapshot("settings")
        app.buttons["settings.done"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    @MainActor
    func testFiltersHideAPlayedEpisodeAndSayHowMany() throws {
        let app = launch()
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let title = app.staticTexts["Silent episode one"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.press(forDuration: 1.0)
        XCTAssertFalse(app.buttons["Save to phone"].exists)
        app.buttons["Mark as played"].tap()

        app.buttons["Unplayed only"].tap()
        let hidden = app.staticTexts["show.hidden"]
        XCTAssertTrue(hidden.waitForExistence(timeout: 5))
        XCTAssertEqual(hidden.label, "Hidden by your filters: 1 played episode.")
        XCTAssertFalse(app.staticTexts["Silent episode one"].exists)
        snapshot("show with filters")
        app.buttons["Unplayed only"].tap()
        XCTAssertTrue(app.staticTexts["Silent episode one"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAddSheetExplainsABadLinkAndRemoveAsksFirst() throws {
        let app = launch()
        app.buttons["tab.shows"].tap()
        let add = app.buttons["shows.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let field = app.textFields["addShow.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("hello there")
        app.buttons["addShow.add"].tap()
        let message = app.staticTexts["addShow.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertEqual(message.label, "That is not a feed address or an Apple Podcasts link.")
        snapshot("add sheet")
        app.buttons["addShow.close"].tap()

        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.press(forDuration: 1.0)
        app.buttons["Remove show"].tap()
        let dialog = app.sheets["Remove Quiet Test Show?"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5))
        XCTAssertTrue(dialog.buttons["Remove show"].exists)
        snapshot("remove dialog")
        // iOS 26 shows this dialog as a popover without a Cancel button: tap outside it.
        app.otherElements["PopoverDismissRegion"].tap()
        XCTAssertFalse(dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
    }

    @MainActor
    func testAFullICloudReplacesTheAgentNote() throws {
        let app = launch(["-simulateICloudFull"])
        app.buttons["tab.shows"].tap()
        let note = app.staticTexts["shows.note"]
        let expected = NSPredicate(format: "label CONTAINS 'Agent changes are not arriving'")
        expectation(for: expected, evaluatedWith: note)
        waitForExpectations(timeout: 15)
        XCTAssertTrue(note.label.contains("iCloud is full"))
        snapshot("icloud full")
    }
}
```

- [ ] **Step 2: Run them to verify they fail**

```bash
cd App
xcodegen generate
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO test -only-testing:PotterwatchUITests/SettingsAndShowsTests 2>&1 \
  | grep -E "Test Case.*(passed|failed)|TEST (SUCCEEDED|FAILED)"
cd ..
```
Expected: all four `SettingsAndShowsTests` cases `failed` (no `home.settings` button, no chips, no add sheet, no notice), then `** TEST FAILED **`.

- [ ] **Step 3: Glyphs and the filter chip**

Append to `App/Potterwatch/Components/Glyphs.swift`, after one empty line:

```swift
/// `M5 12l5 5 9-10`: the check mark on a selected filter chip.
struct CheckGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        path.move(to: CGPoint(x: 5 * s, y: 12 * s))
        path.addLine(to: CGPoint(x: 10 * s, y: 17 * s))
        path.addLine(to: CGPoint(x: 19 * s, y: 7 * s))
        return path
    }
}

/// Three slider lines with knobs: the Settings button on Home. The mockups have no settings
/// icon; this one uses the same 24-unit grid and stroke as the other glyphs.
struct SlidersGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        for (y, knob) in [(6.0, 15.0), (12.0, 8.0), (18.0, 13.0)] {
            path.move(to: CGPoint(x: 4 * s, y: y * s))
            path.addLine(to: CGPoint(x: 20 * s, y: y * s))
            path.addEllipse(in: CGRect(x: (knob - 2) * s, y: (y - 2) * s, width: 4 * s, height: 4 * s))
        }
        return path
    }
}
```

`App/Potterwatch/Components/FilterChip.swift`:

```swift
import SwiftUI

/// A filter chip (mockup `Show.dc.html`): graphite with a check mark when on. The mockup shows
/// only the selected chip; off is the same shape with a graphite outline.
struct FilterChip: View {
    var title: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isOn {
                    CheckGlyph()
                        .stroke(Theme.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .frame(width: 13, height: 13)
                }
                Text(title)
                    .font(Theme.font(13, .semibold, relativeTo: .footnote))
            }
            .foregroundStyle(isOn ? Theme.white : Theme.graphite)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background {
                if isOn {
                    Capsule().fill(Theme.graphite)
                } else {
                    Capsule().strokeBorder(Theme.graphite, lineWidth: 1.5)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pressScale()
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
```

- [ ] **Step 4: Settings and the add sheet**

`App/Potterwatch/Views/SettingsView.swift`:

```swift
import PotterwatchAppCore
import SwiftUI

/// Settings (plan 05), opened from Home: downloads, iCloud, and the last background check.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let settings = model.downloadSettings
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Settings")
                        .pwText(.screenTitle)
                        .foregroundStyle(Theme.graphite)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }
                        .pwText(.label)
                        .foregroundStyle(Theme.graphite)
                        .frame(minWidth: 44, minHeight: 44)
                        .pressScale()
                        .accessibilityIdentifier("settings.done")
                }

                group("Downloads", index: 0) {
                    Toggle(isOn: Binding(
                        get: { settings.allowCellular },
                        set: { allow in Task { await model.setAllowCellularDownloads(allow) } }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Use mobile data").pwText(.episodeTitle)
                            Text("Off: episodes download on Wi-Fi only.")
                                .pwText(.secondary).foregroundStyle(Theme.muted)
                        }
                    }
                    .tint(Theme.graphite)
                    .foregroundStyle(Theme.graphite)
                    .accessibilityIdentifier("settings.mobileData")

                    Stepper(
                        value: Binding(
                            get: { settings.keepPerShow },
                            set: { count in Task { await model.setKeepPerShow(count) } }),
                        in: DownloadSettings.keepRange
                    ) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Episodes kept per show").pwText(.episodeTitle)
                            Text(Formats.keptPerShow(settings.keepPerShow))
                                .pwText(.secondary).foregroundStyle(Theme.muted)
                        }
                    }
                    .foregroundStyle(Theme.graphite)
                    .accessibilityIdentifier("settings.keepPerShow")

                    line("Saved on this phone",
                         Formats.savedLine(count: model.downloadUsage.count, bytes: model.downloadUsage.bytes))
                }

                group("iCloud", index: 1) {
                    line(model.cloudReport.notice == nil ? "Agent changes" : CloudNotice.title,
                         model.cloudReport.settingsLine)
                }

                group("Background check", index: 2) {
                    line("Every 6 hours, when iOS allows",
                         Formats.backgroundCheckLine(model.lastBackgroundCheckAt, now: model.now(), calendar: .app))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .background(Theme.ground)
        .task { await model.refreshSettings() }
    }

    private func group<Content: View>(
        _ title: String, index: Int, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).pwText(.label).foregroundStyle(Theme.graphite)
            content()
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.graphite).frame(height: 1)
        }
        .riseIn(index: index)
    }

    private func line(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).pwText(.episodeTitle).foregroundStyle(Theme.graphite)
            Text(value)
                .pwText(.secondary)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
```

`App/Potterwatch/Views/AddShowSheet.swift`:

```swift
import PotterwatchAppCore
import SwiftUI

/// "Add a show" (design 7.2): paste a feed address or an Apple Podcasts link.
struct AddShowSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var adding = false
    @State private var message: String?
    @State private var finished = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("Add a show")
                    .pwText(.showTitle)
                    .foregroundStyle(Theme.graphite)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(finished ? "Done" : "Cancel") { dismiss() }
                    .pwText(.label)
                    .foregroundStyle(Theme.graphite)
                    .frame(minWidth: 44, minHeight: 44)
                    .pressScale()
                    .accessibilityIdentifier("addShow.close")
            }

            Text("Paste the show's feed address, or its link from Apple Podcasts.")
                .pwText(.note)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)

            TextField("https://", text: $text, axis: .vertical)
                .pwText(.note)
                .foregroundStyle(Theme.graphite)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .focused($focused)
                .lineLimit(1...4)
                .padding(14)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(adding || finished)
                .accessibilityIdentifier("addShow.field")

            HStack(spacing: 12) {
                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    Task { @MainActor in
                        text = first
                        await add()
                    }
                }
                .buttonBorderShape(.capsule)
                .tint(Theme.graphite)
                .disabled(adding || finished)

                Button {
                    Task { await add() }
                } label: {
                    Text(adding ? "Checking the feed…" : "Add")
                        .font(Theme.font(14, .semibold, relativeTo: .subheadline))
                        .foregroundStyle(Theme.white)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                        .background(Theme.graphite, in: Capsule())
                }
                .buttonStyle(.plain)
                .pressScale()
                .disabled(adding || finished || text.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("addShow.add")
            }

            if let message {
                Text(message)
                    .pwText(.note)
                    .foregroundStyle(Theme.graphite)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("addShow.message")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .background(Theme.ground)
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func add() async {
        guard !adding else { return }
        adding = true
        message = nil
        defer { adding = false }
        do {
            switch try await model.addShow(text) {
            case .added(_, _, waitingForICloud: false):
                dismiss()
            case .added(_, let title, waitingForICloud: true):
                message = "\(title) is on this phone. iCloud is not available, so your agent sees it when iCloud is back."
                finished = true
            case .alreadyOnList(_, let title):
                message = "\(title) is already on your list."
                finished = true
            }
        } catch let error as AddShowError {
            message = error.message
        } catch {
            message = error.localizedDescription
        }
    }
}
```

- [ ] **Step 5: Home, Shows and One show**

Old text in `App/Potterwatch/Views/HomeView.swift`:

```swift
struct HomeView: View {
    @Environment(AppModel.self) private var model
```

New text in `App/Potterwatch/Views/HomeView.swift`:

```swift
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var settingsOpen = false
```

Old text in `App/Potterwatch/Views/HomeView.swift`:

```swift
        .refreshable { await model.pullToRefresh() }
    }

    private func header(now: Date) -> some View {
```

New text in `App/Potterwatch/Views/HomeView.swift`:

```swift
        .refreshable { await model.pullToRefresh() }
        .sheet(isPresented: $settingsOpen) {
            SettingsView()
        }
    }

    private func header(now: Date) -> some View {
```

Old text in `App/Potterwatch/Views/HomeView.swift`:

```swift
            Spacer()
            // Plan 05 adds the Settings button to this line.
            Text(Formats.checkedLine(model.lastFeedCheckAt, now: now, calendar: .app))
                .pwText(.small)
                .foregroundStyle(Theme.muted)
        }
```

New text in `App/Potterwatch/Views/HomeView.swift`:

```swift
            Spacer()
            Text(Formats.checkedLine(model.lastFeedCheckAt, now: now, calendar: .app))
                .pwText(.small)
                .foregroundStyle(Theme.muted)
            Button {
                settingsOpen = true
            } label: {
                SlidersGlyph()
                    .stroke(Theme.graphite, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .frame(width: 22, height: 22)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pressScale()
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("home.settings")
        }
```

Old text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
struct ShowsView: View {
    @Environment(AppModel.self) private var model
```

New text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
struct ShowsView: View {
    @Environment(AppModel.self) private var model
    @State private var addOpen = false
    @State private var removing: ShowSummary?
```

Old text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
                        .riseIn(index: index)
                        // Plan 05 adds the long-press "Remove show" menu here.
                    }
                    AddShowTile()
                        .riseIn(index: model.shows.count)
                }
                .padding(.horizontal, 4)

                // Plan 05 replaces this note with "Agent changes are not arriving" when iCloud
                // is off or full.
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your agent keeps this list")
                        .pwText(.label)
                        .foregroundStyle(Theme.graphite)
                    Text("Ask your agent to add or remove a show. The change arrives here in about a minute. The app shows no recommendations.")
                        .pwText(.note)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
```

New text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
                        .riseIn(index: index)
                        .contextMenu {
                            Button("Remove show", role: .destructive) { removing = summary }
                        }
                    }
                    AddShowTile { addOpen = true }
                        .riseIn(index: model.shows.count)
                }
                .padding(.horizontal, 4)

                // The note about the agent; "Agent changes are not arriving" while iCloud is
                // signed out, off for the app, or full.
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.cloudReport.notice == nil ? "Your agent keeps this list" : CloudNotice.title)
                        .pwText(.label)
                        .foregroundStyle(Theme.graphite)
                    Text(model.cloudReport.notice?.reason
                         ?? "Ask your agent to add or remove a show. The change arrives here in about a minute. The app shows no recommendations.")
                        .pwText(.note)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("shows.note")
```

Old text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
        .refreshable { await model.pullToRefresh() }
        .toolbar(.hidden, for: .navigationBar)
    }
}
```

New text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
        .refreshable { await model.pullToRefresh() }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $addOpen) {
            AddShowSheet()
        }
        .confirmationDialog(
            "Remove \(removing?.show.title ?? "this show")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { summary in
            Button("Remove show", role: .destructive) {
                Task { await model.removeShow(summary.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its downloads are deleted now. Your listening progress stays, so adding it again brings it back.")
        }
    }
}
```

Old text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
/// The dashed "Add a show" tile. Plan 05 opens `AddShowSheet` from it; until then it does nothing.
private struct AddShowTile: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                // Plan 05: open AddShowSheet.
            } label: {
```

New text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
/// The dashed "Add a show" tile. It opens `AddShowSheet`.
private struct AddShowTile: View {
    var action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: action) {
```

Old text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
            .accessibilityLabel("Add a show by pasting a link")
```

New text in `App/Potterwatch/Views/ShowsView.swift`:

```swift
            .accessibilityLabel("Add a show by pasting a link")
            .accessibilityIdentifier("shows.add")
```

Old text in `App/Potterwatch/Views/ShowView.swift`:

```swift
                    // Plan 05 adds the "Unplayed only" and "Hide short previews" chips here.
```

New text in `App/Potterwatch/Views/ShowView.swift`:

```swift
                    HStack(spacing: 8) {
                        FilterChip(title: "Unplayed only", isOn: detail.show.unplayedOnly) {
                            Task {
                                await model.setFilters(
                                    showId: showId, unplayedOnly: !detail.show.unplayedOnly,
                                    hidePreviews: detail.show.hidePreviews)
                            }
                        }
                        FilterChip(title: "Hide short previews", isOn: detail.show.hidePreviews) {
                            Task {
                                await model.setFilters(
                                    showId: showId, unplayedOnly: detail.show.unplayedOnly,
                                    hidePreviews: !detail.show.hidePreviews)
                            }
                        }
                    }
```

Old text in `App/Potterwatch/Views/ShowView.swift`:

```swift
                    // Plan 05 adds the line that counts what the filters hide here.
```

New text in `App/Potterwatch/Views/ShowView.swift`:

```swift
                    if let hidden = Formats.hiddenLine(detail.hidden) {
                        Text(hidden)
                            .pwText(.small)
                            .foregroundStyle(Theme.muted)
                            .accessibilityIdentifier("show.hidden")
                    }
```

Old text in `App/Potterwatch/Views/ShowView.swift`:

```swift
                } else {
                    Text(meta)
                        .pwText(.secondary)
                        .foregroundStyle(Theme.muted)
                }
```

New text in `App/Potterwatch/Views/ShowView.swift`:

```swift
                } else {
                    HStack(spacing: 6) {
                        Text(meta)
                        if episode.isSaving {
                            SavingDot()
                            Text("Saving")
                        }
                    }
                    .pwText(.secondary)
                    .foregroundStyle(Theme.muted)
                }
```

Old text in `App/Potterwatch/Views/ShowView.swift`:

```swift
            // Plan 05 adds "Save to phone" and "Remove download" here.
            if episode.isFinished {
```

New text in `App/Potterwatch/Views/ShowView.swift`:

```swift
            if model.canDownload {
                if episode.hasDownload {
                    Button("Remove download") { Task { await model.removeDownload(episode.key) } }
                } else if !episode.isFinished {
                    Button("Save to phone") { Task { await model.saveToPhone(episode.key) } }
                }
            }
            if episode.isFinished {
```

- [ ] **Step 6: Run the UI tests to verify they pass**

Run the command from Step 2 again.
Expected (each case takes 10 to 30 s):
```text
Test Case '-[PotterwatchUITests.SettingsAndShowsTests testAFullICloudReplacesTheAgentNote]' passed (...)
Test Case '-[PotterwatchUITests.SettingsAndShowsTests testAddSheetExplainsABadLinkAndRemoveAsksFirst]' passed (...)
Test Case '-[PotterwatchUITests.SettingsAndShowsTests testFiltersHideAPlayedEpisodeAndSayHowMany]' passed (...)
Test Case '-[PotterwatchUITests.SettingsAndShowsTests testSettingsOpensFromHome]' passed (...)
** TEST SUCCEEDED **
```
Then look at the screenshots the tests attach ("settings", "show with filters", "add sheet", "remove dialog", "icloud full"):
```bash
rm -rf /tmp/pw05-shots && mkdir /tmp/pw05-shots
xcrun xcresulttool export attachments --path "$(ls -td App/build/Logs/Test/*.xcresult | head -1)" \
  --output-path /tmp/pw05-shots
```
Open the `.png` files in `/tmp/pw05-shots` and compare them with the mockups: same colours, type and spacing as the screens plan 04 built. Write any difference you cannot fix into `deviations-05.md`.

- [ ] **Step 7: Commit**

```bash
git add App/PotterwatchUITests/SettingsAndShowsTests.swift App/Potterwatch/Components/Glyphs.swift \
  App/Potterwatch/Components/FilterChip.swift App/Potterwatch/Views/SettingsView.swift \
  App/Potterwatch/Views/AddShowSheet.swift App/Potterwatch/Views/HomeView.swift \
  App/Potterwatch/Views/ShowsView.swift App/Potterwatch/Views/ShowView.swift
git commit -m "feat(app): Settings, add and remove on the phone, filter chips, iCloud notice"
```

---

### Task 11: All tests, the phone, the checklist

**Files:**
- Create: `docs/superpowers/plans/deviations-05.md` only if something differed from this plan.
- Modify: `docs/superpowers/plans/README.md` (row 05).

**Interfaces:**
- Consumes: the app (Tasks 9 and 10), the `potterwatch` tool.
- Produces: green package and UI tests; the app on the owner's phone; the owner's checklist answers.

- [ ] **Step 1: Run every package test once**

Run (outside any sandbox): `swift test 2>&1 | grep "Test run with"`
Expected: three lines, `95 tests`, `97 tests` and `144 tests`, each `passed`.

- [ ] **Step 2: Run every UI test once**

```bash
cd App
xcodegen generate
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "error:|Test Case.*(passed|failed)|TEST (SUCCEEDED|FAILED)"
cd ..
```
Expected: five cases `passed` (plan 04's `ResumeTests` and the four from Task 10), then `** TEST SUCCEEDED **`.

- [ ] **Step 3: Build signed and install on the phone**

The owner connects the phone by cable and unlocks it. Set `DEVELOPMENT_TEAM` exactly as plan 04 Task 9 Step 4 does, and check that `echo ${#DEVELOPMENT_TEAM}` prints `10`. Never print the id itself.

```bash
cd App
xcodegen generate
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" -allowProvisioningUpdates build 2>&1 | grep -E "error:|BUILD"
xcrun devicectl list devices --json-output /tmp/pw-devices.json > /dev/null
DEVICE=$(python3 -c '
import json
devices = json.load(open("/tmp/pw-devices.json"))["result"]["devices"]
print(next(d["identifier"] for d in devices
           if d["properties"]["hardware"]["deviceType"] == "iPhone"
           and d["properties"]["connection"]["state"] == "connected"))')
xcrun devicectl device install app --device "$DEVICE" build/Build/Products/Debug-iphoneos/Potterwatch.app
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing app.potterwatch.player
cd ..
```
Expected: `** BUILD SUCCEEDED **`, both `devicectl` commands end without an error, and the app opens on the phone as version 0.5. The data from plan 04 stays (same app id; no migration).

- [ ] **Step 4: The commands the checklist asks for**

The owner asks for these by line number. Run them with `DEVICE` set as in Step 3. In the launch commands, the arguments after `--` reach the app; they work only in this Debug build and only for that one launch.

```bash
# Checklist line 27: remove the show the owner names, keeping its feed address for line 29
SHOW='Planet Money'   # the title the owner names, exactly as `potterwatch list` prints it
potterwatch list --json > /tmp/pw-list.json
FEED=$(python3 -c '
import json, sys
rows = json.load(open("/tmp/pw-list.json"))
print(next(r["feedUrl"] for r in rows if r["title"] == sys.argv[1]))' "$SHOW")
echo "$FEED"
potterwatch remove "$SHOW"
# Checklist line 29: add it again
potterwatch add "$FEED"
# Checklist lines 25 and 28: the download rules' clock 25 hours ahead
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing \
  app.potterwatch.player -- -cleanupClockOffsetHours 25
# Checklist line 31: iCloud shown as full
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing \
  app.potterwatch.player -- -simulateICloudFull
```
Expected: each command ends without an error and the app comes to the front.

- [ ] **Step 5: The owner's phone checklist**

Give the owner the checklist below. The owner answers each line with OK or with what they saw. Write every "not OK" line into `deviations-05.md` with the line number, then fix it (or, when the fix belongs to plan 06, say so). Line 18 is read the next day; the rest takes about 30 minutes.

- [ ] **Step 6: Update the plans index and commit**

In `docs/superpowers/plans/README.md`, set row 05's plan column to `2026-12-03-05-app-downloads.md` and its status to `built, phone checklist passed` (or name the open lines, as plan 04 does).

```bash
git add docs/superpowers/plans/README.md
test -f docs/superpowers/plans/deviations-05.md && git add docs/superpowers/plans/deviations-05.md
git commit -m "docs: plan 05 built and checked on the phone"
```

---

## Phone checklist (for the owner)

You need: the phone with Potterwatch 0.5, the Mac with the phone on the cable for lines 25 to 33, Wi-Fi you can turn off, and the Apple Podcasts app. The first time, Potterwatch saves up to 3 episodes of every show; on Wi-Fi this can take some minutes. Each line is one thing to do, then what you should see. Answer each line with OK, or say what you saw.

**The number on the icon**

1. Open Potterwatch. → iOS asks if Potterwatch may send notifications. Tap **Allow**. (The app uses only the number on its icon. It never makes a sound and never shows a banner.)
2. Look at Home. Remember the number next to **New**. Go to the home screen of the phone. → The Potterwatch icon shows the same number.
3. Open Potterwatch. Play one episode from **New** for five seconds and pause. Go to the home screen. → The number on the icon is one smaller.

**Saving episodes on Wi-Fi**

4. Make sure Wi-Fi is on. Open Potterwatch, tap **Shows**, and open a show. → Some rows say **Saving**. After a minute or two they say **Saved on phone**.
5. Go to **Home**. Tap the small button with three lines, right of "Feeds checked". → **Settings** opens.
6. Look under **Saved on this phone**. → You see a number of episodes and a size in MB, for example "6 episodes · 310 MB".
7. Check that **Use mobile data** is off. Tap **Done**.

**No saving without Wi-Fi**

8. Open Control Center and turn Wi-Fi off. Leave mobile data on.
9. Open a show. Press and hold an episode that does not say "Saved on phone". Tap **Save to phone**. → The row says **Saving**.
10. Wait two minutes. → The row still says **Saving**. It does not change to "Saved on phone".
11. Turn Wi-Fi on again. → Within a few minutes the row says **Saved on phone**.

**Playing with no network**

12. Turn on Airplane mode. If Wi-Fi stays on, turn Wi-Fi off too.
13. Play an episode that says **Saved on phone**. → It plays.
14. Tap **+30** three times. → It plays on each time, with no waiting.
15. Turn Airplane mode off.

**The background check**

16. Open the iPhone **Settings** app, then **General**, then **Background App Refresh**. → It is on, and Potterwatch is on in the list. If not, turn both on.
17. Open Potterwatch, then its Settings. Read the line under **Every 6 hours, when iOS allows**. Then go to the home screen. Do not swipe Potterwatch away: iOS does not wake apps you swiped away. Leave the phone on the charger, on Wi-Fi, overnight.
18. The next day, open Potterwatch, then its Settings. → The line says "Last background check" and a time from the night, for example "Last background check today at 4:12". (iOS chooses the time. If it still says "No background check yet", tell us; iOS can need some days to learn when you use the app.)

**Adding a show by pasting a link**

19. Open the Apple Podcasts app. Find a show that is not in Potterwatch. Tap **⋯** (or the share button) and then **Copy Link**.
20. Open Potterwatch, tap **Shows**, then tap the **Add a show** tile. → A sheet "Add a show" opens.
21. Tap **Paste**. → After a few seconds the sheet closes and the new show is the first tile on Shows.
22. On the Mac, run: `potterwatch list --fetch` → The new show is first on the list. Under its name is a line like `added 2026-12-04 by phone`, with today's date.

**Removing a show**

23. On Shows, press and hold the cover of the show you just added. Tap **Remove show**. → A box asks "Remove" and the show's name, and says that its downloads are deleted and your progress stays.
24. Tap **Remove show**. → The tile goes away. On the Mac, wait 30 seconds and run `potterwatch list --fetch` → the show is not on the list.

**The 24-hour rules** (for lines 25, 27, 28, 29 and 31, tell the session the line number; it does that step from the Mac)

25. Open a show. Press and hold an episode that says **Saved on phone** and tap **Mark as played**. → The row says "Played" and still "Saved on phone". Now ask the session for line 25. → Potterwatch opens again.
26. Open the same show. → That row no longer says "Saved on phone". (The phone now believes 25 hours have passed, and played episodes are kept only 24 hours.)
27. Choose a show that has episodes saved on the phone. Ask the session for line 27 and name that show. → Within about 10 seconds the tile goes away on the phone. In Potterwatch Settings, **Saved on this phone** does not go down: the files are kept 24 hours, in case the removal was a mistake.
28. Ask the session for line 28. Open Potterwatch Settings. → **Saved on this phone** is smaller now.
29. Ask the session for line 29. → Within about 10 seconds the show is back on the phone. If you had started one of its episodes, it is still at the same place.
30. Swipe Potterwatch away and open it from its icon. (This starts it with the normal clock again.)

**When iCloud is full** (shown with a test switch; your iCloud is not filled)

31. Ask the session for line 31. Open **Shows**. → Under the covers, the heading says "AGENT CHANGES ARE NOT ARRIVING", and the text says "iCloud is full. Free some space in iCloud. The app sends its changes again by itself."
32. Open Settings from Home. → The iCloud part says the same.
33. Swipe Potterwatch away and open it from its icon. Open **Shows**. → The heading says "YOUR AGENT KEEPS THIS LIST" again.

**Oldest first** (Wi-Fi on)

34. Open a show where you have played some episodes but not the last one. Tap **Oldest first**. → Within a minute or two, the 3 episodes you have not played that come right below the one you played last say **Saving**, then **Saved on phone**.
35. Look at the unplayed episodes above the one you played last. → None of them says "Saved on phone" any more, except one you have started or saved by hand.
36. Tap **Newest first**. → Within a minute or two, the 3 newest episodes you have not played say **Saved on phone** again.
