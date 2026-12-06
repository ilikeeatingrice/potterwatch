# Potterwatch app: shared contract for plans 04 to 07

The design is `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. This file fixes the names,
files and seams that plans 04, 05, 06 and 07 share, so each plan can be written and built on its
own. A plan may add private helpers freely. A plan that must change a name or signature listed
here changes this file in the same commit.

## 1. What the iCloud proof changed (`docs/proof-result.md`, PASS)

- Mac to phone takes 2 to 7 s with the app in front, and 2 to 4 s after the app returns from the
  background. The app watches the folder with an `NSMetadataQuery` (ubiquitous documents scope).
- Phone to Mac is on demand (owner decision, design section 8). The tool asks iCloud to fetch
  before it reads. Nothing runs in the background on the Mac. Plan 07 builds this.
- Files from the other side can arrive as placeholders. Both sides request the download before
  they read, and never read a placeholder directly.
- A full iCloud account fails silently. A write looks fine locally and never uploads. Both sides
  read the file's upload error and say "iCloud is full". After space returns, a stuck file needs a
  fresh write before it uploads.
- The first write into a new container can fail with `EDEADLK`. Writers retry.
- The Mac folder appears about 90 s after the app's first launch on the phone.

## 2. Where code lives

```
Package.swift
  PotterwatchCore        (exists) formats, card store, feeds, rules, directory search
  PotterwatchCLI         (exists) the tool's commands
  potterwatch            (exists) the executable
  PotterwatchAppCore     (plan 04) all app logic that needs no iOS-only framework; depends on
                         PotterwatchCore and GRDB; tested on the Mac with `swift test`
App/
  project.yml            (plan 04) XcodeGen; app target "Potterwatch", UI test target
  Potterwatch/
    PotterwatchApp.swift, AppModel.swift, Theme.swift, Motion.swift
    Views/               HomeView, ShowsView, ShowView, PlayerView, MiniPlayerBar   (plan 04)
                         SettingsView, AddShowSheet                                 (plan 05)
    Components/          CoverView, EpisodeRow, ProgressLine, RoundPlayButton,
                         EqualizerBars, SavingDot, SectionHeading                   (plan 04)
    Platform/            ICloudFolder, AVPlayerEngine, NowPlayingBridge             (plan 04)
                         BackgroundDownloads, BackgroundRefresh, BadgeUpdater       (plan 05)
    Resources/           Hanken Grotesk font files, Assets.xcassets (icon in plan 06)
  PotterwatchUITests/    (plan 04) the resume test
```

- GRDB.swift is the only third-party dependency. Only `PotterwatchAppCore` and the app link it.
  The plan writer looks up the current 7.x release tag; no version is guessed.
- The rule for placing code: if it can run on the Mac, it goes in `PotterwatchAppCore` behind a
  protocol and gets unit tests. `App/Potterwatch/Platform/` holds only thin adapters to iOS
  frameworks (AVFoundation player, MediaPlayer, BackgroundTasks, background URLSession, iCloud).
- Bundle id `app.potterwatch.player`, container `iCloud.app.potterwatch.player`, minimum iOS 26,
  Swift 6, light look only. Background refresh task id `app.potterwatch.player.refresh`.
  Background download session id `app.potterwatch.player.downloads`.
- The team id comes from the environment variable `DEVELOPMENT_TEAM` and is never committed. Read
  it with `defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier | grep teamID`
  (that prints the whole `teamID = ...;` line; plan 04 Task 9 has the command that prints the bare id).

## 3. The phone database (plan 04 creates all of it in one migration, "v1")

`show`
: `id` (PK), `feedUrl`, `title`, `author`, `artworkUrl`, `directoryId`, `addedAt`, `addedBy`,
  `note`, `showType` (`episodic` or `serial`), `sort`, `unplayedOnly`, `hidePreviews`, `etag`,
  `lastModified`, `lastCheckedAt`, `lastCheckError`, `removedAt` (hidden from Shows),
  `cardMissingSince` (for the 24-hour rule), `removalConfirmedOnPhone`, `pendingCardWrite`
  (a phone-side add that iCloud has not taken yet), `stateDirty`, `lastStateWriteAt`.

`episode`
: PK (`showId`, `guid`); `title`, `publishedAt`, `audioUrl`, `audioType`, `audioBytes`,
  `durationSec`, `episodeType`, `episodeNumber`, `seasonNumber`, `artworkUrl`, `summary`,
  `transcriptUrl`, `firstSeenAt`, `isNew`, `positionSec`, `lastPlayedAt`, `finishedAt`,
  `savedByHand`, `downloadState` (`none`, `queued`, `downloading`, `downloaded`, `failed`),
  `downloadFile`, `downloadedBytes`, `downloadFailuresToday`, `lastDownloadAttemptAt`,
  `goneFromFeed`.

`setting`
: `key` (PK), `value`. Keys: `speed`, `allowCellularDownloads`, `keepPerShow`, `lastFeedCheckAt`.

Plans 05 and 06 add no migration. Columns that only plan 05 uses exist from the start.

## 4. Seams in `PotterwatchAppCore`

Names are fixed. Parameter lists may grow; say so here when they do.

| Type | Plan | What it is |
| --- | --- | --- |
| `AppDatabase` | 04 | Opens the database (`init(path:)`, `inMemory()`), runs the migration. |
| `ShowRecord`, `EpisodeRecord` | 04 | GRDB records for the two tables. |
| `Library` | 04 | Read side: `shows()`, `episodes(showId:)` with sort and both filters applied, `hiddenCounts(showId:)`, `continueListening()` (at most 20), `newEpisodes(now:)` (at most 50, 30-day rule, previews left out), `playsNext(after:)` (calls `PlayNext` from the core). Write side: `markPlayed`, `markUnplayed`, `setSort`, `setFilters`. |
| `FeedRefresher` | 04 | `refresh(showId:)`, `refreshAll()` (6 at once, 20 s each) with `FeedClient`. Applies a feed to the database: new episodes, the "new" flag, validators, errors, a moved address (rewrites the card). |
| `CloudFolder` (protocol) | 04 | `status` (`available`, `signedOut`, `notReady`), `listCards()` returning the cards plus `isComplete`, `write(_ card:)`, `removeCard(id:)`, `write(_ state:)`, `loadStates()`, `uploadProblem(showId:)`, and an async stream of "the folder changed". |
| `DirectoryCloudFolder` | 04 | `CloudFolder` over a plain directory with `CardStore`. Used by tests and by the simulator. |
| `CardSync` | 04 | Reconciles cards with the database: a new card inserts a show and refreshes it; a card missing from a complete listing sets `removedAt` and `cardMissingSince`; a returned card clears both. Plan 05 adds: pending phone adds, the 24-hour cleanup. |
| `StateWriter` | 04 | Builds a `ShowState` from the database and writes it: at most once a minute while playing; at once on pause, finish and background. `restore(from:)` fills progress from state files into an empty database. |
| `AudioEngine` (protocol) | 04 | `load(url:startAt:)`, `play()`, `pause()`, `seek(to:)`, `setRate(_:)`, `currentTime`, and an async stream of events (`timeChanged`, `reachedEnd`, `stalled`, `failed`). |
| `PlaybackController` | 04 | `@MainActor @Observable`. Owns "what is playing". Resume at the saved second, save every 5 s, finish at the end or in the last 30 s, then `Library.playsNext`, speed steps, skip back 15 s and forward 30 s. Uses a downloaded file when there is one, else the stream address. |
| `DownloadPlanner` | 05 | Pure function: given the episodes of a show, the settings and the clock, which files to fetch and which to delete. |
| `Downloader` (protocol) | 05 | `start(episode:)`, `cancel(episode:)`, events. The iOS adapter is `BackgroundDownloads`. |
| `ShowAdder` | 05 | Phone-side add: resolves an Apple link with `DirectorySearch`, validates the feed, inserts the show, writes the card or marks it pending. |
| `CloudHealth` | 05 | Turns `CloudFolder.status` and upload problems into the one line Shows and Settings display. |

From plan 07, in `PotterwatchCore` (both the tool and the app use it):

```swift
public enum CloudUploadProblem: Equatable, Sendable { case quotaExceeded, other(String) }
public enum CloudFileStatus {
    public static func uploadProblem(at url: URL) -> CloudUploadProblem?
    public static func uploadProblem(at url: URL, now: Date) -> CloudUploadProblem?
    public static let uploadErrorGrace: TimeInterval   // 30
    public static func isDownloaded(at url: URL) -> Bool
    public static func requestDownload(at url: URL) throws
}
```

Right after a write, macOS gives the file Cocoa error 4355 ("Couldn't access your iCloud
account") until the upload ends: 2.6 to 5.6 s on the Mac (`deviations-07.md`). So
`uploadProblem(at:)` reports the quota error at once, and any other upload error only once the
file was last written `uploadErrorGrace` seconds or more ago. Code that needs another clock passes
`now`.

The quota case covers `NSFileProviderErrorDomain` code -1003 and Cocoa's
`NSUbiquitousFileNotUploadedDueToQuotaError`.

## 5. Seams in the app target

| Type | Plan | What it is |
| --- | --- | --- |
| `AppModel` | 04 | `@MainActor @Observable` composition root. Owns the database, `Library`, `FeedRefresher`, `CardSync`, `StateWriter`, `PlaybackController`. Views read it from the environment. Decides when feeds are checked (design 6.1). |
| `ICloudFolder` | 04 | `CloudFolder` over the real container: ubiquity URL, `NSMetadataQuery`, download requests, newest-wins for conflicting versions. |
| `AVPlayerEngine` | 04 | `AudioEngine` over `AVPlayer`, spoken-audio session, interruptions, route changes. |
| `NowPlayingBridge` | 04 | Lock-screen info and remote commands. |
| `Theme` | 04 | Colour tokens and the font, exactly as design section 10. |
| `Motion` | 04 defines, 06 fills | View modifiers `riseIn(index:)` and `pressScale()`. Plan 04 ships them as no-ops. Plan 06 gives them their animation and the Reduce Motion rule. |
| `EqualizerBars`, `ProgressLine`, `SavingDot` | 04 defines, 06 fills | Plan 04 draws them still. Plan 06 animates them. Their initialisers do not change. |
| `Haptics` | 04 defines, 06 fills | `Haptics.tap()`. A no-op in plan 04. |

Plan 04 calls these hooks in every place design section 10.4 names. That way plan 06 changes only
`Motion.swift`, `Haptics.swift` and the three components, and plans 05 and 06 do not collide.

## 6. What each plan covers

| Plan | Covers | Design sections |
| --- | --- | --- |
| 04 | Database, library queries, feed checks on open and on pull, cards arriving and leaving (marking only), all four screens and the mini bar in their final look but still, the sort switch, playing, resume, plays next, lock screen, state files, the resume UI test | 5, 6, 6.1 (not background), 7.1 to 7.5, 10.1 to 10.3 |
| 05 | Downloads and cleanup, background feed checks, the two filters and the hidden-count line, Settings, add and remove on the phone, the badge, the iCloud-off and iCloud-full notice, pending adds, the 24-hour removal cleanup | 5.3, 6.1 (background), 7.2, 7.3, 7.6, 7.7, 11 |
| 06 | Motion, haptics, Reduce Motion, text size check, the app icon, the final install and the phone checklist | 10.4, 10.5, 12.3 (phone) |
| 07 | The tool fetches before it reads, reports files iCloud did not upload, retries the first write | 8, proof result |

## 7. Rules for every plan

- Test first for everything in `PotterwatchAppCore`. Tests use `inMemory()` databases,
  `DirectoryCloudFolder` on a temporary folder, `ScriptedTransport` for feeds, and a fake
  `AudioEngine`. No test uses the network, the real iCloud folder, or real time (pass a clock in).
- The look comes from `docs/mockups/*.dc.html`. Sizes, spacing and colours there are the
  reference. Example shows in the mockups are made up; never ship them as data.
- Never commit the team id, an Apple account name, a certificate or a provisioning profile.
- What only the phone can prove is written as a numbered checklist for the owner at the end of
  the plan, in plain words, one action per line with what should then be seen.

## 8. Refinements from plan 04

Plan 04 (`2026-12-03-04-app-play.md`) was written against the code after plan 07 and checked by
building it in a scratch copy. Where it is more exact than sections 2 to 5 above, plan 04 wins.
Plans 05 and 06 read plan 04's Interfaces blocks for exact signatures.

1. **`CloudFolder` details.** `status` is `{ get async }` and `changes()` is `async` (the real folder is a `@MainActor` class). `listCards()` returns `CardListing { cards, unreadableIds, isComplete }`: `unreadableIds` holds card files that exist but cannot be read (damaged, unknown version, or still a placeholder), so a damaged card never counts as a removed show (design 11). `DirectoryCloudFolder.init(root:status:)` takes plan 07's `CloudStatusReader` (default `.live`), so a test can fake a placeholder and an upload problem. `uploadProblem(showId:)` answers for the show's card first, then its state file.
2. **`AudioEngine` details.** The protocol is `@MainActor`. It gains `duration: Double?` and two events, `pausedBySystem` (a phone call began, headphones unplugged) and `resumedBySystem` (iOS ended the interruption and allowed resuming). Without them the controller cannot know that iOS paused the audio (design 7.4).
3. **Added parameters.** `Library.shows(now:)` takes the clock (it counts new episodes). `FeedRefresher.init(database:client:cloud:now:limit:)` takes the cloud folder (a moved feed rewrites the card) and the time limit. `CardSync.init(database:cloud:refresher:stateWriter:now:)` takes the refresher (a new card is checked at once) and the state writer (a new card restores its progress from `state/`, design 5.3). `PlaybackController.init(library:engine:stateWriter:now:localFile:)`; `localFile` is where plan 05 plugs in downloaded files.
4. **Added members.** `Library`: `allEpisodes(showId:)`, `item(_:)`, `lastPlayed()`, `savePosition(_:seconds:now:)`, `setting(_:)`, `set(_:to:)`, `speed()`, `setSpeed(_:)`, `lastFeedCheckAt()`. `PlaybackController`: `startListening()`, `restoreLast()`, `resume()`, `pause()`, `toggle()`, `saveForBackground()`, `handle(_:)`, `onSave`, `onNowPlayingChange`. `StateWriter`: `state(showId:)`, `flush(_:)`. New public types: `EpisodeKey`, `EpisodeItem`, `ShowSummary`, `HiddenCounts`, `SettingKey`, `ShowType`, `DownloadState`, `CloudStatus`, `CardListing`, `CardSyncResult`, `RefreshOutcome`, `StateWriteReason`, `AudioEvent`, `Formats`.
5. **`Motion` gains `drift()`.** Design 10.4 makes the player cover drift. Contract section 5 lists only `riseIn(index:)` and `pressScale()`, which would force plan 06 to edit `PlayerView`. With a third no-op hook, plan 06 still changes only `Motion.swift`, `Haptics.swift` and the three components.
6. **App files added** (private helpers, listed so plans 05 and 06 know them): `UITestWorld.swift`, `Haptics.swift`, `Platform/ArtworkStore.swift`, `Views/RootView.swift` (with `MainTabBar`), `Components/Glyphs.swift` (with `Dot`). `EpisodeRow` is the Home row (`.resume`, `.new`); the One show row is `DatedEpisodeRow`, private to `ShowView.swift`.
7. **No asset catalog in plan 04.** Section 2 lists `Assets.xcassets`; plan 06 creates it with the
   icon.
8. **Home's large panel.** It shows the episode in the player; when nothing is loaded, the first
   "Continue listening" episode. Its label is "Playing now", "Paused" or "Continue".
9. **Settings entry point.** The Home mockup has no Settings button. Plan 04 leaves room on the
   "Feeds checked" line; plan 05 puts the button there.

10. **Marks go through the player.** `PlaybackController` gains `markPlayed(_:)` and
    `markUnplayed(_:)`; `AppModel.markPlayed` and `markUnplayed` call them. Marking the loaded
    episode as played stops the sound and loads the "plays next" episode paused. The player saves
    a position only for an episode that was played or moved since it was loaded. Found on the
    phone in check 28 (`deviations-04.md`).
11. **Picking the phone.** `devicectl` lists booted simulators as connected iPhones. The install
    step also requires `hardwareProperties.reality == "physical"`.

## 9. Refinements from plan 06

Plan 06 (`2026-12-03-06-app-motion-icon.md`) was checked in a scratch copy on top of plan 04
without plan 05. Where it is more exact than the sections above, plan 06 wins.

1. Plan 06 also edits `Theme.swift` and `Views/PlayerView.swift`, for larger text sizes. Section 5
   said it would change only the hook files. The edits are anchored, and plan 05 touches neither
   file. Plan 06 is built after plan 05.
2. New public types in `PotterwatchAppCore`: `CubicBezier`, `MotionSpec` (every motion number and
   the one Reduce Motion switch), `RiseSchedule` (which rows rise and when).
3. New files: `App/PotterwatchUITests/PressTests.swift`, `ScreenTourTests.swift`,
   `scripts/make-app-icon.swift`, `App/Potterwatch/Resources/Assets.xcassets`.
4. The cross-fade between screens under Reduce Motion comes from iOS ("Prefer Cross-Fade
   Transitions"), not from app code. SwiftUI has no cross-fade for a push or a full-screen cover.
5. One row delay of 0.06 s serves every screen. The mockups use 0.05 s on Shows and 0.12 s on the
   player; the hook only receives an index.
6. The icon is rendered from `docs/icon/icon-1024.svg` as it is. The "74%" note no longer holds:
   since version 1.4 (build 11, 2026-12-05) design 10.5 says the glasses span about 69% of the
   width with the side arms, and the drawing matches (the arms run from x 149 to 875 of 1024 with
   their round ends, about 71%; the arm lines alone about 68%).

## 10. Refinements from plan 05

Plan 05 (`2026-12-03-05-app-downloads.md`) was checked in a scratch copy on top of plan 04. Where
it is more exact than the sections above, plan 05 wins.

1. The 24-hour cleanup after a card goes missing is decided by `DownloadPlanner` and carried out
   by `Downloads`, not by `CardSync`. One place owns every file deletion.
2. `DownloadState` gains `removedByHand` (stored as text; no migration).
3. `SettingKey` gains `lastBackgroundCheckAt`. Settings shows it; that is how the owner can tell
   that a background check ran.
4. `CloudStatus` gains `offForApp`.
5. `CardSyncResult` gains `cardsWritten` and `cardsRemoved`. A card removed on the phone while
   iCloud was away is deleted at the next sync, unless it was added again after the removal.
6. Every `Downloader` method is `async`. A download's request travels in the URLSession task's
   `taskDescription`.
7. New types, among them `CheckCycle`: the one check that runs at launch, on coming to the front,
   on pull-down, when the folder changes, and in the background. `Downloads`, `DownloadStore`,
   `ShowRemover`, `CloudNotice`, `SimulatedFullCloudFolder` are new as well.
8. Downloads follow the show's list order (design 7.6, changed 2026-12-03): `DownloadPlanner`
   orders with `PlayNext.ordered`, the same function that draws the list and picks what plays
   next.
9. New app files: `FilterChip`, `CheckGlyph`, `SlidersGlyph`, and a UI test file.
   `AppModel.debugCloud` is internal so the UI test world can use it.
10. Plays next (changed 2026-12-03, built in plan 05's session): `PlayNext.next` has no `sort`
    parameter any more; the next episode is always the next newer one after the filters.
    `DownloadPlanner` also keeps the episode that plays next after the last-played one. The
    player hides its "Plays next" block when nothing is next.
11. Plan 05 as built ended at 345 package tests and 8 UI tests (`deviations-05.md`).

## 11. As built after plan 06

The app is at version 1.0 (build 6): 374 package tests, 9 UI tests (`deviations-06.md`).

- Downloads keep the phone from filling up (built first in plan 06's session): a 5 GB free-space
  floor, at most 6 automatic starts per check, one episode per show round by round.
  `Downloads.init` gains `freeBytes:`; `DownloadState` gains `noSpace`; new public
  `DownloadCandidate`, `DownloadPace`, `SpaceHold`; `DownloadPlanner` gains `freeSpaceFloor`,
  `unknownFileSize`, `startsPerCheck` and `pace(_:running:freeBytes:)`. Debug launch argument
  `-simulateFreeSpaceGB <n>`.
- Open: at the largest accessibility text size some one-line texts end in "…" (the add tile, the
  Home "Continue" line, the mini bar title). Not at ordinary sizes.

### After task 09: downloads on demand (version 1.1, build 7)

Requested after the first use of 1.0: downloads on demand, with a button on each episode, and no
automatic downloads. Design 7.6 and 7.7 were changed the
same day. Details and every changed test: `deviations-09.md`.

- Nothing downloads by itself. `DownloadPlanner.plan(show:episodes:now:calendar:)` (no
  `keepPerShow:`) fetches only an unfinished episode with `savedByHand` that is due (`none`,
  `noSpace`, or `failed` while `mayRetry`). It deletes only a finished episode's file 24 h after
  it finished and a removed show's files; `Downloads.reconcile` deletes files no row refers to.
  It never deletes the file of an unfinished episode of a live show.
- Gone: the pacing (`DownloadCandidate`, `DownloadPace`, `SpaceHold`, `startsPerCheck`,
  `Downloads.spaceHold()`), "episodes kept per show" (`DownloadSettings.keepPerShow`,
  `SettingKey.keepPerShow`, `Library.setKeepPerShow`), plays-next downloads, and
  `DownloadState.removedByHand` (Remove download now leaves `none`).
- New: `DownloadPlanner.room(for:running:freeBytes:) -> SaveRoom`. A save starts only if 5 GB
  stay free after it (design 7.6); otherwise the row is `noSpace`. No cap.
- New: `Downloads.plan(startingDownloads:)`. `CheckCycle.runInBackground()` passes false: the
  background check reads feeds (New, badge) and deletes, but starts no download. The foreground
  check starts again only saves by hand (a failed one, one that found no room, one whose file
  vanished).
- New: `DownloadStatus` and `EpisodeRecord.downloadStatus(onWiFi:allowCellular:)` (`notSaved`,
  `saving`, `waitingForWiFi`, `noSpace`, `saved`, or nil for no button), and
  `Formats.downloadNote` for the two states that put text on a row.
- The database has a second migration, "v2-downloads-on-demand": build 6's downloaded rows get
  `savedByHand`, its automatic downloads still on their way become `none` (reconcile cancels
  them in the system), `removedByHand` becomes `none`, and the `keepPerShow` row goes.
- App: `DownloadButton` on Home (Continue rows, New rows, the large panel), One show rows and the
  player; `NetworkWatch` (Wi-Fi or not, debug `-simulateNoWiFi`); `AppModel.downloadStatus(for:)`.
  The UI test world can download (`UITestDownloader`, `-uiTestDownloadSeconds <n>`); its feed
  addresses are `https://potterwatch.invalid/…`, mapped to local files for playback.
- Settings: the mobile-data switch and the storage read-out stay; "Episodes kept per show" and
  "Downloads are paused" are gone.
- `RootView` (build 8): the mini bar and the tab bar are laid out below the screen in a `VStack`,
  not in a bottom `.safeAreaInset`, which did not reach the scroll views inside the Shows
  `NavigationStack`. Identifiers `miniPlayer`, `tabBar`, `episode-<guid>`.
- Built and checked on a phone as 1.1 (build 8): 439 package tests, 19 UI tests (tour skipped).

### After task 10: Continue forgets, Home folds, History (version 1.2, build 9)

To keep a growing listening history manageable, three things were decided (design 7.1, 7.8) and
three mockups approved (`HomeMany`, `HomeManyOpen`, `History`). Details and
every changed test: `deviations-10.md`.

- `Library.continueListening(now:)` (was `continueListening()`): an episode not played for
  `Library.continueMaxIdle` (60 days) leaves the list. Nothing is written; a new play brings it
  back. `lastPlayed()` is unchanged.
- `Library.history(limit:playing:) -> HistoryPage`: at least 30 s played or finished, newest
  listened first (`lastPlayedAt`, else `finishedAt`), removed shows left out, the episode in the
  player kept on the list. Pages of `Library.historyPageSize` (100) by asking for a larger
  limit. New public `HistoryEntry`, `HistoryPage`, `HistoryDay`, `History.days(_:calendar:)`,
  `Formats.historyDay`, `Formats.listened`.
- `ContinueFold`: `rowsWhenClosed` (3), `visibleCount(total:isOpen:)`,
  `line(rows:count:isOpen:)`. Home draws the large panel, that many rows, and the line "Show
  all 20" / "Show fewer"; the open state is `@State` in `RootView`, never saved.
- App: `HistoryView` (a sheet from Home, like Settings), `EpisodeRow.Kind.history`,
  `EpisodeMenu` (the long-press menu, shared by One show and History), `ClockGlyph`,
  `ChevronGlyph.up`, `AppModel.history(limit:)`. Identifiers `home.history`, `home.showAll`,
  `history.done`, `history.empty`, `history-<guid>`.
- `Motion.swift`: `TouchWatcher.reset()` reports the release, so a button no longer stays
  shrunk after a scroll that started on it.
- The UI test world seeds listened episodes with `-uiTestContinue <n>` and `-uiTestHistory`.
- Nothing new is written to iCloud; the database has no new migration.
- Built and checked on a phone as 1.2 (build 9): 453 package tests, 28 UI tests
  (27 pass, the tour skipped).

### After task 10, added task: clearing "New" and the icon number (version 1.3, build 10)

Requested: a way to mark new episodes as read, so that the number on the app icon does not
stay up. The option chosen for the number was "When I open the app", and the mockup
`NewClear` was approved (design 7.1, the items "Changed 2026-12-05" under the badge and "Clearing
"New""). Details: `deviations-10.md`, "Added task".

- `Library.clearFromNew(_:)` and `Library.clearAllNew()` set only `episode.isNew` to 0. Not
  played, position and downloads untouched, no state file marked dirty: nothing goes to iCloud.
  `clearAllNew` also clears new marks "New" does not list (hidden previews, older than 30 days,
  beyond 50). No migration: the column existed since "v1".
- `Library.noteAppOpen(at:)` / `lastOpenAt()` keep the setting `lastOpenAt` (ISO 8601 with
  milliseconds). `Library.iconNumber(now:)` counts the "New" list's episodes first seen after it;
  with no opening recorded (the first launch after an update), all of "New".
- `AppModel.appBecameActive()` (scene phase `.active`, and `start()` when the app was not
  launched in the background) and `wentToBackground()` record the opening and show 0;
  `reload()` shows 0 while the app is in front and `iconNumber` otherwise, so a background
  refresh raises it.
- Home: `SectionHeading` takes an optional `Action` (a small text button after the count);
  "New" uses it for "Clear all" (`home.clearAllNew`, no confirmation). New rows have the swipe
  "Clear" and a long-press menu: "Clear from New", then `EpisodeMenu`.
- The UI test world adds New episodes with `-uiTestNew <n>`; `NewClearTests` (4).
- Built and checked on a phone as 1.3 (build 10): 465 package tests, 32 UI tests
  (31 pass, the tour skipped).

### After task 12: covers kept on the phone (version 1.5, build 12)

Asked: why do some show covers load slower than the rest? Covers lived only
in memory; the big ones downloaded again at every start (design 7.9,
`docs/storage-explainer.html`). Details: `deviations-12.md`.

- New in `PotterwatchAppCore`:
  - `CoverStore`: one JPEG per cover address in a flat folder, named by 16 hex characters of the
    SHA-256 of the address. `read` marks a cover looked at (the file's modification date, from
    the injected clock); `write(_:for:keeping:)` writes atomically and trims. Over
    `CoverStore.limitBytes` (50 MB) it deletes covers not in the given set of show covers first,
    oldest looked-at first, then show covers, oldest first.
  - `CoverShrinker.jpeg(from:)`: ImageIO, at most `maxPixels` (600) on the long side, never
    enlarged, JPEG at `jpegQuality` (0.85).
  - `Covers` (actor): `cachedData(for:)` (the phone only), `data(for:)` (the phone, then the
    network through `HTTPTransport`, one download per address at a time; a failure writes
    nothing and is tried again next time), `prefetch(_:)` (only covers not on the phone,
    `prefetchWidth` (3) at a time).
  - `Library.showCoverAddresses()`: the cover addresses of the shows on the list.
- App: the folder is `Library/Caches/Covers` (`URL.cachesDirectory`): not in iCloud, not in the
  iPhone backup; iOS may empty it when the phone is short of space. `ArtworkStore` keeps one
  prepared image per address in memory (no size in the key) and reads memory, then `Covers`;
  decoding runs on its actor (`byPreparingForDisplay`). `AppModel.init` gains `coversRoot:`,
  sets `ArtworkStore.shared` and reads the show covers from the phone into memory at launch.
  `CoverView` draws a cover already in memory on the first frame. After a check that read feeds
  (`runCheck(feeds: true)`, not awaited; `backgroundRefresh()`, awaited) the app fetches the
  covers of all shows in the order of the Shows list, only on Wi-Fi or with "downloads on mobile
  data" on; a cover a row needs on screen always loads.
- The UI test world: `-uiTestCovers` gives its show a cover served from memory,
  `-uiTestCoverNetworkOff` makes it fail, covers in `uitest-world/covers`. `CoverDiskTests`.
- Nothing new is written to iCloud; the database has no new migration.
- Built: 482 package tests, 33 UI tests (32 pass, the tour skipped).
