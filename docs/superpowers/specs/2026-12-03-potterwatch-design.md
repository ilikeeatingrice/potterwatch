# Potterwatch design

Date: 2026-12-03. Status: design approved by the owner in chat; this document is the written record.

Potterwatch is a personal podcast app for one person. It has three parts: a light iPhone app that
plays podcasts, a command-line tool on the Mac that any AI agent can call to curate the list of
shows, and a Claude Code skill on top of that tool. The name comes from the secret radio programme
in *Harry Potter and the Deathly Hallows*. It is a personal app; if it is ever published, it needs
a different name.

## 1. Why this exists

The owner finds Apple Podcasts hard to use. Each complaint maps to one rule in this design.

| Complaint about Apple Podcasts | Rule in Potterwatch |
| --- | --- |
| An episode started earlier is hard to find again. | "Continue listening" is the first block on the first screen. One tap resumes at the exact second. |
| When an episode ends, playback jumps to a different podcast. | Playback continues with the next episode of the same show, then stops. It never crosses to another show. |
| Some podcasts do not allow reordering episodes. | Every show has a "newest first / oldest first" switch. Nothing locks it. |
| No filter for free episodes; member-only episodes clutter the unplayed list. | The app reads only the public feed, which does not contain member-only episodes. A per-show filter hides short previews. |
| Recommended podcasts are not relevant. | The app has no recommendations. The owner's agent finds and adds shows. |

The owner also asked for: a light app with the basic playing features, easy navigation, easy
resume, an agent skill for curating the list, and a daily check for new episodes once a show is
on the list.

## 2. Decisions the owner made

| Question | Answer |
| --- | --- |
| Devices | iPhone only. |
| Apple Developer account | A paid account. |
| Offline listening | Yes. The app downloads episodes. |
| Agents | Claude Code first. Codex ("ChatGPT") and Antigravity later, through the same tool. |
| Where the list lives | In the owner's iCloud. The data there must stay tiny (under 1 MB) so it never fills anyone's iCloud. |
| Reordering | A sort switch per show. No hand-built queue. |
| What plays next | The next newer episode of the same show, whatever the sort switch says. Changed during the first phone check (requested: always play from older to newer, whatever the sort order). Before that: the row below in the list as shown. |
| Features | The four mockup screens are accepted. |
| Look | Minimal, hi-fi equipment style. Off-white ground, graphite instead of black, no accent colour. Podcast covers are the only colour. Subtle motion. |
| Name | Potterwatch. |

## 3. Scope

In the first version:

- Home, Shows, One show, and Player screens, plus the mini player bar.
- Streaming and downloaded playback, background audio, lock-screen and headset controls.
- Resume, "plays next" within one show, playback speed, skip back 15 s and forward 30 s.
- Per-show sort switch, "unplayed only" filter, "hide short previews" filter.
- New-episode checks when the app opens and in the background.
- Downloads on demand (a button on each episode) with automatic cleanup after listening.
- Adding a show on the phone by pasting a link.
- The Mac command-line tool and the Claude Code skill.

Not in the first version (each can be added later without changing this design):

- A hand-built play queue, chapters, a sleep timer, show notes with links, video podcasts.
- CarPlay, a Mac app, an iPad layout, an Apple Watch app.
- Dark mode. The first version always uses the light look.
- Import from Apple Podcasts.
- A silent push from the Mac that wakes the phone for a daily check on a fixed schedule.
- A hosted service or connector for agents that cannot run a tool on the Mac.
- Transcripts for the agent. Requested: a transcript helps the agent find related podcasts to
  recommend, because it shows what an episode is really about. First candidate after the first
  version. Transcripts that already exist online come first; making one from the audio is the
  last resort. Rough order, to be designed then: (1) the maker's transcript link in the feed (the
  feed reader already records it); (2) the transcript on the show's own episode page; (3) other
  public sources, such as captions when the show is also published as video; (4) only if nothing
  exists, and only when asked, a transcript made on the Mac. The text stays on the Mac's disk and
  never goes to iCloud. Reading along in the app and search inside episodes are separate, later
  questions.
- The same idea for YouTube channels. Nothing is designed. Facts to start from: every channel has
  a public feed of its newest videos, so the agent can keep a list of channels the same way it
  keeps shows; YouTube gives no file, so playing goes through YouTube's own player (ads unless a
  Premium login works there, which is untested; no sound with the phone locked; no downloads);
  captions exist for most videos and could help the agent judge style.

## 4. Parts and how they talk

```
            Mac                                   iCloud Drive                         iPhone
 ┌──────────────────────────┐        ┌──────────────────────────────┐        ┌──────────────────────┐
 │ agent (Claude Code, ...) │        │ Potterwatch folder           │        │ Potterwatch app      │
 │        │ calls           │        │                              │        │                      │
 │        ▼                 │ writes │  shows/<show-id>.json        │ reads  │  show list           │
 │ potterwatch (CLI)  ──────┼───────▶│   one card per show          │───────▶│  local database      │
 │        ▲                 │ reads  │  state/<show-id>.json        │ writes │  player, downloads   │
 │        └─────────────────┼────────│   listening progress per show│◀───────│  feed checks         │
 └──────────────────────────┘        └──────────────────────────────┘        └──────────────────────┘
        │ public internet                                                            │ public internet
        ▼                                                                            ▼
  Apple podcast directory search, podcast feeds                              podcast feeds, audio files
```

- The **iPhone app** is complete by itself. It has its own database, checks feeds itself, and plays
  with no Mac and no iCloud.
- The **iCloud folder** is the only link between the Mac and the phone. It holds two kinds of small
  JSON files.
- The **CLI** is the only supported writer of show cards on the Mac. Agents call the CLI; they do
  not edit the files by hand.
- The **shared Swift package** (`PotterwatchCore`) holds everything both sides must agree on: the
  file formats, the feed parser, the short-preview rule, and the plays-next rule.

### 4.1 Repository layout

```
potterwatch/
  Package.swift                 Swift package: PotterwatchCore, the CLI, and their tests
  Sources/PotterwatchCore/      models, card store, feed parser, rules, directory search
  Sources/potterwatch/          the command-line tool
  Tests/PotterwatchCoreTests/   unit tests with saved feeds under Fixtures/
  App/project.yml               XcodeGen project definition for the iPhone app
  App/Potterwatch/              SwiftUI app sources
  skill/SKILL.md                the Claude Code skill (installed to ~/.claude/skills/potterwatch/)
  docs/                         this design, the build plan, the mockups
```

The Xcode project is generated from `App/project.yml` with XcodeGen and is not committed.

### 4.2 Platform choices

- Swift 6, SwiftUI, minimum iOS 26. Built with Xcode 27.2 and the iOS 27.2 simulator.
- Phone database: SQLite through GRDB.swift. It is the only third-party dependency of the app. The
  reason is plain SQL, safe use from background tasks, and tests that run on the Mac.
- The CLI and the core package use only Apple system frameworks (Foundation and CryptoKit).
- App id `app.potterwatch.player`, iCloud container `iCloud.app.potterwatch.player`. The id
  contains no personal name. The proof step (section 12) confirms that Apple accepts it for the
  owner's team; changing it is free until the first real build stores data.

## 5. The iCloud folder

The app declares an iCloud Documents container with public document scope, so the folder appears
in iCloud Drive on every device signed in to the owner's Apple account. On this Mac it appears at:

```
~/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents/
```

iCloud Drive must be on on the Mac.

Layout:

```
Documents/
  shows/<show-id>.json     one card per show; written by the CLI or by the phone's "+" button
  state/<show-id>.json     listening progress for one show; written only by the phone
```

Rules that keep the two sides from overwriting each other:

- One file per show. Adding a show creates a file. Removing a show deletes its card.
- `state/` has one writer, the phone. The Mac only reads it.
- `<show-id>` is the first 12 hex characters of the SHA-256 of the normalised feed address at the
  time the show is added (lower-case scheme and host, no fragment, no trailing slash). The same
  feed added from both sides lands on the same file name. The id never changes afterwards, even
  when the feed moves.
- Every file carries `"v": 1`. A reader skips a file with a version it does not know.
- Writers write to a temporary file in the same folder and then rename it, using file
  coordination, so a reader never sees half a file.
- If iCloud reports conflicting versions of a file, the reader keeps the newest and discards the
  others.

### 5.1 Show card: `shows/<show-id>.json`

```json
{
  "v": 1,
  "id": "3f9a1c0b7e2d",
  "feedUrl": "https://example.com/feed.xml",
  "title": "Model Talk",
  "author": "Example Media",
  "artworkUrl": "https://example.com/cover.jpg",
  "directoryId": 1234567890,
  "addedAt": "2026-12-03T20:15:00Z",
  "addedBy": "agent",
  "note": "Asked for a weekly show about small language models."
}
```

- `addedBy` is `"agent"` or `"phone"`.
- `directoryId` (Apple's id for the show) and `note` are optional.
- When a feed moves, whichever side notices first rewrites `feedUrl`. All other fields are set
  once.

### 5.2 Listening state: `state/<show-id>.json`

```json
{
  "v": 1,
  "showId": "3f9a1c0b7e2d",
  "sort": "newestFirst",
  "unplayedOnly": true,
  "hidePreviews": true,
  "lastCheckedAt": "2026-12-03T15:02:00Z",
  "lastCheckError": null,
  "episodes": [
    {
      "guid": "ep-213",
      "title": "Small models keep winning",
      "publishedAt": "2026-11-26T10:00:00Z",
      "durationSec": 3260,
      "positionSec": 1872,
      "lastPlayedAt": "2026-12-03T14:40:00Z",
      "finishedAt": null
    }
  ]
}
```

- `episodes` lists only episodes the owner has started or finished, so the file stays small
  (about 200 bytes per episode).
- The phone rewrites a state file at most once a minute while playing, and at once on pause, on
  finish, and when the app goes to the background.
- The file lets an agent read listening history, and lets the app restore progress after a
  reinstall.

### 5.3 Removal is cautious

A missing card must not destroy anything quickly, because an empty folder can also mean that
iCloud has not finished syncing.

- The app treats a card as removed only when iCloud is available and has finished listing the
  folder.
- A removed show disappears from the Shows screen at once.
- Its downloads are deleted only after its card has been missing for 24 hours. The one exception
  is a removal the owner confirms on the phone itself: that deletes the downloads at once.
- Its state file is never deleted. Adding the show again restores all progress.

## 6. Feeds

- A podcast is a public RSS feed. The parser reads, per show: title, author, cover, the "moved to"
  address (`itunes:new-feed-url`), and the show type (`itunes:type`, episodic or serial).
- Per episode: `guid` (fallback: the audio address), title, publication date, audio address, type
  and size, duration (seconds or `HH:MM:SS`), episode type (`itunes:episodeType`), episode and
  season numbers, cover, a plain-text description, and transcript links (`podcast:transcript`),
  when the maker publishes them.
- A new show starts with "oldest first" when the feed says it is serial, otherwise "newest first".
- Checks send the stored `ETag` and `Last-Modified`, so an unchanged feed costs one small request.
- A permanent redirect or a "moved to" address updates the stored feed address.
- Checks run for up to 6 feeds at once with a 20-second limit each.

### 6.1 When the app checks feeds

- When the app comes to the front, if the last check is older than 15 minutes.
- When the owner pulls down on Home or Shows.
- In the background, through an iOS background refresh task requested every 6 hours. iOS decides
  the real timing. For an app opened most days this means about daily.
- Right after a new card arrives.

### 6.2 Short previews

An episode is a short preview when the show marks it as a trailer, or when it is shorter than
5 minutes. The filter is per show and is on by default. Known limit: a long teaser of a
member-only episode looks like a normal episode and is not caught.

## 7. App behaviour

### 7.1 Home

- **Continue listening.** Episodes with at least 30 seconds played and not finished, most recently
  played first, at most 20. The first one is drawn large with its progress and a play or pause
  button. Swiping a row offers "Mark as played".
  - Changed (requested: an old started episode may drop off this list, after 60 days): an episode not played for 60 days leaves this list. Its progress stays saved; it is
    still in its show's list and in History (7.8).
  - Changed (asked how 20 of them are displayed; before this, all 20 were listed and pushed
    "New" three screens down): Home draws the large one and the next 3 rows. When there are
    more, one line under them says "Show all" with the count; a tap opens the rest in place, and
    a second tap closes them again. The number 3 was chosen in planning.
- **History.** A small button in the Home header, next to the settings button, opens History
  (7.8).
- **New.** Episodes the app first saw after the show was added, not started and not finished,
  newest first, at most 50. When a show is added, its single newest episode counts as new. An
  episode leaves "New" when it is started, marked as played, or 30 days old. Short previews are
  left out for shows with that filter on.
- The app icon shows a number (a badge). The app asks for badge permission only; it sends no
  sounds and no banners.
  - Changed. Requested: a way to mark new episodes as read, so that the number on the app icon does not
    stay up. The option chosen was "When I open the app":
    the number is the count of episodes in "New" that arrived since the app was last open.
    Opening the app (or coming back to it) sets it to zero. A background check that finds new
    episodes raises it again. Before this change it was the whole count of "New", which never
    went away.
- **Clearing "New"** (added 2026-12-05, mockup `docs/mockups/NewClear.dc.html`, approved by the
  owner as shown). "Clear all" in the "New" heading, right of the count, empties the list in one
  tap, with no confirmation. Swiping one row to the left offers "Clear" for that episode; the
  long-press menu has the same entry. A cleared episode leaves "New" and never comes back to it.
  It is not marked as played: it stays in its show's list, unplayed, and plays as usual. The
  cleared mark lives in the phone's database and survives a restart of the app; it is not
  written to iCloud.
- A line at the top shows when the feeds were last checked.

### 7.2 Shows

- A grid of covers, three per row, in the order the shows were added, newest first. Each shows its
  name and either its count of new episodes or the date of its last episode.
- The last tile is "Add a show". It opens a field for pasting a feed address or an Apple Podcasts
  link. The app resolves an Apple link to a feed through Apple's public lookup, validates the
  feed, and writes a card with `addedBy: "phone"`.
- A long press on a cover offers "Remove show", with a confirmation.
- A note says that the agent keeps the list. If iCloud is off or full, the note is replaced by
  "Agent changes are not arriving" and the reason.

### 7.3 One show

- Cover, name, how often it publishes, and the episode count.
- The sort switch and the two filters. The app remembers them per show.
- Each row shows the date as a large day number with the month, the title, the length, and
  whether the episode is saved on the phone. The playing episode shows its progress. The next
  episode carries a "Plays next" label.
- A long press on a row offers "Save to phone" or "Remove download", and "Mark as played" or
  "Mark as unplayed".
- A line under the list counts what the filters hide.

### 7.4 Player

- The mini player bar sits above the tab bar on Home, Shows and One show. Tapping it opens the
  full player.
- The full player shows the cover, the show and date, the title, a scrubber, elapsed and remaining
  time, speed, skip back 15 s, play or pause, skip forward 30 s, and the "Plays next" episode.
- Speed steps: 0.8, 1.0, 1.2, 1.5, 1.8, 2.0. One global speed, remembered.
- The audio session is set for spoken audio in the background. A phone call pauses playback and
  resumes it afterwards when iOS says so. Unplugging headphones pauses.
- Lock-screen and headset controls: play, pause, skip back, skip forward, and scrubbing.
- The position is saved every 5 seconds, on pause, and when the app goes to the background.
- An episode is finished when playback reaches the end or the last 30 seconds.

### 7.5 What plays next

This is a pure function in `PotterwatchCore`. Playback always moves from older to newer. The sort
switch changes how the list is drawn, not what plays next.

1. Take all episodes of the current show by publication date, oldest first.
2. Keep only those newer than the current episode.
3. Drop short previews if that filter is on. Drop finished episodes if "unplayed only" is on.
4. The first one left plays next. If none is left, playback stops. After the newest episode of a
   show, nothing plays next.

The rule is the same wherever playback started, including from "New" on Home. It never returns an
episode of another show.

In a list drawn newest first, the "Plays next" label therefore sits on the row above the playing
episode. In a list drawn oldest first it sits on the row below.

The episode that plays next is not downloaded by itself (changed 2026-12-04, section 7.6). If the
owner did not save it, it plays by streaming; without a network, playback stops there.

### 7.6 Downloads

Changed after the first use of version 1.0. Requested: downloads on demand, with a button on each episode, and no automatic downloads.

- Nothing downloads by itself. An episode is saved to the phone only when the owner asks for it.
- Every episode row has a download button, on Home, on One show and in the player. It shows one
  of three states: not saved (tap to save), saving (tap to stop), saved (tap to remove the file,
  after a short confirmation in the same menu the long press uses). The long-press menu keeps
  "Save to phone" and "Remove download".
- Audio files are stored on the phone under Application Support, marked as excluded from backup.
  Nothing audio goes to iCloud or to the iCloud phone backup.
- A finished episode's file is deleted 24 hours after it finished. This keeps the phone from
  filling up with episodes that were already heard.
- Downloads use a background transfer session, on Wi-Fi only by default. A setting allows mobile
  data. Without Wi-Fi and with that setting off, the row says that it waits for Wi-Fi.
- If the phone has no room for the file (less than 5 GB would stay free), the row says so.
- An episode that is not downloaded plays by streaming.
- Episodes that an earlier version downloaded by itself stay on the phone as saved episodes.
- Before this change (versions up to 1.0 build 6) the app kept the next 3 unplayed episodes of
  each show downloaded, with a pacing rule. That is removed.

### 7.7 Settings

One short screen, opened from Home: allow downloads on mobile data, and a read-out of the iCloud
state and of the storage used by saved episodes. The "episodes kept per show" setting is removed
with automatic downloads.

### 7.8 History

Added in version 1.2 (build 9), so that a growing listening history stays reachable (chosen
option: "Yes, add a History list").

- One screen, opened from Home. It lists every episode the owner has listened to (at least 30
  seconds played, or finished, or marked as played), by the last time it was listened to, newest
  first, grouped by day ("Today", "Yesterday", then the date).
- Each row is the usual episode row: cover, title, show name, and either "Played" or how far it
  got. The play button plays it (a finished one from the start; an unfinished one from where it
  stopped). The download button and the long-press menu work as elsewhere.
- Episodes of a removed show are left out.
- The list loads 100 rows at a time, so years of history do not slow it down.
- It reads the phone's own database. Nothing new is written to iCloud.

### 7.9 Covers kept on the phone

Added in version 1.5 (build 12). Requested: some show covers on the Shows tab loaded more slowly than the rest; are covers kept
on the phone? Until build 11
covers lived only in memory; the iPhone's own 10 MB download cache kept the small ones, and covers over about
half a megabyte (one show's cover 6 MB, another 2 MB, three more over 1 MB) downloaded again at
every start. After `docs/storage-explainer.html`, the decision: covers are the only thing left to keep on
the phone, so add them.

- The app shrinks each cover once (at most 600 px on the long side), saves it as a JPEG in the
  app's Caches folder on the phone, and reads it from there on the next start. Never in iCloud,
  never in the iPhone backup (Caches is not backed up).
- iOS may empty Caches when the phone runs out of space; the covers then download once more. That
  is accepted.
- A cover already in memory or on disk is drawn on the first frame, with no grey square first.
- After each feed check the app fetches the covers of all shows in the background, so the Shows
  tab is ready before it opens. Episode covers are fetched when a row shows them.
- Limit: 50 MB in all. Over it, the covers looked at longest ago are deleted first. Show covers
  of shows on the list are kept before episode covers.
- A cover whose address changes in the feed is fetched again; a removed show's cover may stay
  until the limit removes it.

## 8. The command-line tool

Binary name `potterwatch`, built from the package and linked into `/usr/local/bin`. Every command
accepts `--json` for structured output. Without it, output is plain text for a person. The exit
code is 0 on success, 1 on a user error, 2 when the iCloud folder is not available.

| Command | What it does |
| --- | --- |
| `potterwatch search <words> [--limit N]` | Searches Apple's public podcast directory. Returns name, author, feed address, directory id, cover, genre, episode count, and last release date. |
| `potterwatch add <feed-address or directory-id> [--note <text>]` | Fetches and validates the feed, then writes the card. Adding a show that is already on the list changes nothing and says so. |
| `potterwatch remove <show>` | Deletes the card. `<show>` is an id or a name that matches exactly one show. |
| `potterwatch list` | Lists the shows with id, name, date added, who added them, and the last check recorded by the phone. |
| `potterwatch episodes <show> [--limit N]` | Fetches the feed now and lists episodes, marking short previews, listening progress, and episodes that have a transcript link. |
| `potterwatch new [--days N]` | Fetches all feeds now and lists episodes published in the last N days (default 2). |
| `potterwatch history [--show <show>] [--days N]` | Reads the state files: what was finished, what is in progress, what was started and left. |
| `potterwatch doctor [--repair]` | Checks that the iCloud folder exists, that every card is valid, that the state files are downloaded to the Mac, and that iCloud uploaded every card. `--repair` writes a card that did not upload again. |
| `potterwatch add <feed-address or directory-id> --suggest <onDemand or weekly> --reason <text> [--like <show>] [--again]` | Adds the show as a suggestion (plan 08). The card is an ordinary card; its note is `Suggestion (<on demand or weekly>): <reason>`. The journal records the route, the reason and the show it is like. Refuses a show that was ever removed or was suggested before, unless `--again`. A weekly suggestion also needs an episode from the last 365 days. |
| `potterwatch mark-suggestion <show> --suggest <onDemand or weekly> --reason <text> [--like <show>] [--again]` | Records in the journal that a show already on the list was a suggestion. The card does not change. |
| `potterwatch suggestions` | Every suggestion: route, reason, day added, outcome (`keptListened`, `keptStarted`, `untried`, `removedAfterTrying`, `removedUntried`) with the counts behind it, and the day removed. Ends with how many are untried and how many the weekly run may add (5 minus the untried ones, never below 0). |
| `potterwatch removed` | Every show that ever left the list, suggested or not, with the day and what was played of it. |
| `potterwatch home` | The tool's own folder on the Mac: the journal, the taste notes, the weekly summaries. |
| `potterwatch weekly-guard [--dry-run]` | Used only by the weekly run, as a Claude Code hook: refuses every command but `potterwatch` reading commands and `add <directory id> --suggest weekly` (digits only, as `search` returns it; a feed address is refused), and every file but the taste notes and the weekly summaries. The hook command fails closed: it blocks unless the guard ran, exited 0 and printed nothing. |

- The environment variable `POTTERWATCH_DIR` replaces the iCloud folder. Tests use it.
- The environment variable `POTTERWATCH_HOME` replaces the tool's own folder,
  `~/Library/Application Support/app.potterwatch.cli/` (journal, taste notes, weekly summaries).
  Every command that loads the cards brings the journal up to date (plan 08).
- The Mac may keep a state file only as a cloud placeholder. `history` and `doctor` ask iCloud to
  download such files before reading them.
- Phone-to-Mac is on demand (the owner's decision). Nothing runs in the background on the Mac for
  Potterwatch. A command that reads what the phone wrote (`history`, `new`, `episodes`, `list`,
  `doctor`) first asks iCloud to fetch, waits a few seconds, then reads. The iCloud proof found
  that the Mac does not fetch phone files by itself; `docs/proof-result.md` names the method.
- If the fetch does not finish in time, the command still answers from what the Mac has, and says
  which shows' files have not arrived, so that part of the answer may be old.
- The fetch (plan 07): `brctl monitor -t 5 iCloud.app.potterwatch.player`, at most once a
  minute (the tool remembers the last run in `~/Library/Caches/app.potterwatch.cli/last-fetch`;
  `--fetch` runs it again at once), then, every time, a download request for each file that is
  still a placeholder, waiting at most 3 more seconds. The tool never reads a placeholder.
- `list` and `doctor` say when iCloud did not upload a card from the Mac, with the words "iCloud
  is full" when the account is full.
- The tool needs no key and no account. Directory search and feeds are public.

## 9. The skill

`skill/SKILL.md` is installed at `~/.claude/skills/potterwatch/` so it works from any project.

- It triggers on requests about the owner's podcasts: add, remove, list, what is new, what to
  listen to next, find a show about a topic.
- To suggest shows, the agent reads `potterwatch history` for taste, searches with
  `potterwatch search`, and presents a short list with one line of reasoning each.
- The agent adds a show only after the owner picks it, and passes the reason as `--note`.
- The agent asks before removing a show.
- The agent never invents a feed address. Addresses come from `search` or from the owner, and
  `add` validates them.
- Codex and Antigravity get the same instructions later as a short section for their own
  instruction files. The tool does not change.

### 9.1 Recommendations: two routes

Added for plan 08. Two routes: on demand (the owner names a show and asks for more like it), and
weekly (the agent adds up to 5 shows by itself; the owner tries them and removes what does not
fit, and a removal is a signal the agent learns from). A second rule: match the style of a show,
not only its genre.

**Route 1, on demand.** The owner names a show he likes and asks for more like it. The agent
reads the taste notes and the listening history, then presents at most 5 candidates. For each:
which of his shows it resembles and in what way (the host's manner, the pace, how a story is
told). It adds the ones he picks, or all of them when he says so.

**Route 2, weekly.** Once a week the agent adds shows to the list by itself, without asking. The
owner tries them on the phone and removes what he does not like.

- When: Sunday at 09:00, by a scheduled job on this Mac that runs the agent once and exits.
  Nothing else runs in the background.
- How many: up to 5. The agent never leaves more than 5 of its own suggestions untried on the
  list (untried: still on the list, no episode started). If 3 are still untried, it adds 2. This
  cap was added in planning, so that a few quiet weeks do not fill the list and the phone's
  storage; the owner can change it.
- What it never suggests: a show that is on the list, a show that was ever removed from the list,
  a show it suggested before, or a show whose last episode is more than a year old.
- Every suggestion is added with a note that says it is a suggestion and why it fits.

**Learning from what the owner does.** The tool keeps a small journal on the Mac (not in iCloud):
every show it has seen on the list, who added it, why, and the day it disappeared. From the
journal and the listening state files, which are never deleted, the agent can tell for each
suggestion:

- kept and listened to (several episodes finished): the style was right;
- kept but untried: no signal yet;
- removed after trying (an episode started, then the show removed): the style was wrong;
- removed without trying: the idea was wrong.

A removal on the phone counts the same as a removal through the agent. Before each weekly run,
and whenever the owner asks for suggestions, the agent reads these outcomes and writes what it
learned into the taste notes, in plain sentences, with the date.

**Where things live.** The taste notes and the journal are the owner's personal data. They live
under `~/Library/Application Support/app.potterwatch.cli/` on the Mac, not in the repository and
not in iCloud. Each weekly run writes a short summary there too: what it learned, what it added
and why. The next time the owner talks to the agent about podcasts, the agent tells him what the
last weekly run added, if he has not heard it yet. The summary's first line records that: it is
`Told: no` until the agent has told him, then the date (plan 08).

**Turning it off.** One command removes the weekly job. Route 1 keeps working.

## 10. Look and motion

The four screens were approved on a private design canvas. The source of each screen is in
`docs/mockups/`: `Main.dc.html` (Home), `Shows.dc.html`, `Show.dc.html`,
`Player.dc.html`. Sizes, spacing and colours in those files are the reference for the app.

### 10.1 Colours

| Token | Value | Use |
| --- | --- | --- |
| ground | `#EDEDE8` | screen background |
| panel | `#F8F8F5` | the "playing now" panel, the selected side of the sort switch |
| graphite | `#4B4A45` | text, filled buttons, strong rules, dots, the mini player bar |
| muted | `#686861` | secondary text |
| hairline | `#D4D4CC` | thin rules, empty progress tracks |
| track | `#DCDCD5` | the sort switch background |
| on-dark muted | `#C4C4BC` | secondary text on the mini player bar |
| white | `#FFFFFF` | icons on graphite, the pause button on the mini player bar |

- There is no accent colour and no pure black. The owner rejected an orange accent, then pure
  black, then a near-black (`#353531`) that still read as black on screen.
- Podcast covers are the only colour. Covers have 6 to 10 pt corners and a soft shadow. The
  geometric covers in the mockups are stand-ins; the app shows real cover art.
- Graphite on ground has a contrast of about 7.4 to 1, muted on ground about 4.7 to 1.

### 10.2 Type

- Hanken Grotesk, bundled with the app (SIL Open Font License), weights 400 to 700.
- Screen titles 34 pt semibold with tight tracking. Episode titles 15 pt semibold. Secondary text
  13 pt. Labels 10 to 11 pt bold, upper case, with wide tracking.
- Times and dates use tabular figures.
- Text scales with the system text size setting.

### 10.3 Shape

- Lists sit on thin rules. Only the playing episode on Home has a panel.
- Section headings sit on a graphite rule, like a track listing.
- Round buttons: outlined for play, filled graphite for pause. Every touch target is at least
  44 pt.

### 10.4 Motion

| Where | Motion |
| --- | --- |
| Next to the playing episode (Home, One show, Player, mini bar) | Three small bars rise and fall while audio plays. They rest when paused. |
| Screen opens | Rows rise about 10 pt and fade in, one after another, about 0.6 s each, 0.05 to 0.08 s apart. |
| Progress lines | Draw from the left when a screen opens, about 1 s. |
| Player cover | Drifts up and down about 5 pt over 7 s. |
| "Saving" dot | Blinks slowly while an episode downloads. |
| Buttons | Shrink slightly while pressed. Play and pause give a light haptic tap. |

All of it is built with native SwiftUI animation. With "Reduce Motion" on, every animation above
is off and screens change with a plain cross-fade.

### 10.5 App icon

Chosen: "the round glasses", from five options (canvas board "5 App icon options"; the others
were a radio dial, a wand tap, a signal line and an eye).

Changed later. Requested: "can we make the icon with white background. and add a flash to the
forhead". A soft, round-cornered flash was rejected ("not sharp enough"); a reference picture of
round glasses with a sharp lightning flash above them came with "something like this. minus the
text and add back our play button"; graphite was picked over black; and "make the glasses in the
center".

- The mark: two thin round lenses joined by an arched bridge, short side arms, a play triangle in
  the right lens, and a sharp filled lightning flash above the left half of the bridge.
- Colours: the mark is graphite `#4B4A45` on a full square of white `#FFFFFF`. No other colour.
- The glasses sit in the exact centre of the icon; the flash is above them. The glasses span
  about 69% of the icon's width with the side arms.
- Sources: `docs/icon/mark.svg` (the mark alone) and `docs/icon/icon-1024.svg` (the full square
  icon with no rounded corners; iOS rounds the corners itself).

## 11. When things go wrong

| Situation | What happens |
| --- | --- |
| A feed cannot be fetched or parsed. | The old episodes stay. The show records the error and shows "not checked since" with the date. The next check tries again. |
| A feed moved. | The app or the CLI follows the redirect and rewrites `feedUrl` in the card. |
| An episode has no guid. | Its audio address is used as its identity. |
| A download fails or the phone is out of space. | The episode stays playable by streaming. The app retries at the next check, at most 3 times a day. |
| The network drops while streaming. | Playback pauses, keeps the position, and resumes when the owner taps play. |
| iCloud is signed out, off for the app, or full. | The app works from its own database. Shows says that agent changes are not arriving. Phone-side adds are kept locally and written as cards when iCloud returns. On the Mac, `potterwatch list` and `doctor` say "iCloud is full" for a card that did not upload, and `doctor --repair` writes it again. |
| A card is damaged or has an unknown version. | The app skips it and keeps the others. `potterwatch doctor` reports it. |
| All cards vanish at once. | Covered by the cautious removal rules in section 5.3. |
| The app is killed while playing. | At most 5 seconds of position are lost. |
| The CLI runs when the iCloud folder does not exist yet. | It exits with code 2 and says that the app must be opened once on the phone first. |

## 12. Testing and build order

### 12.1 Proof first

Before anything real is built, a throwaway app with the same app id and iCloud container answers
one question: does a small file reach the other side quickly and reliably?

- The Mac writes a file into the folder. The phone app shows it.
- The phone app writes a file. The Mac sees it.
- The Mac deletes a file. The phone app sees it go.
- Each is repeated 5 times on Wi-Fi and 5 times on mobile data, with the app in front and after
  returning from the background.
- Pass: every change arrives within 2 minutes.
- If it fails, the design returns to the choice of where the list lives. The two fallbacks are a
  CloudKit private database with a small signed Mac helper, or a small service on the Mac
  reached over Tailscale.

The proof code is thrown away.

### 12.2 Phases

1. **Proof** (above).
2. **Core package, CLI, skill.** Everything on the Mac. From here the owner can curate the list.
3. **App: shows, episodes, play, resume, plays next, lock screen.**
4. **App: downloads, background checks, filters, settings.**
5. **App: motion, haptics, install on the owner's phone.**

### 12.3 Tests

- **Core package, on the Mac with `swift test`.** The feed parser runs against saved copies of
  real feeds, including: no guid, durations in both formats, trailers, a moved feed, a feed with
  more than 2,000 episodes, Chinese titles, and broken XML. The plays-next rule and the
  short-preview rule are tested with tables of cases. The card store is tested for round trips,
  unknown versions, damaged files, and atomic writes.
- **CLI.** Each command runs against a temporary folder through `POTTERWATCH_DIR`, with feeds and
  directory search served from fixtures.
- **App, in the simulator.** Database migrations, the Home lists, and a UI test for "start an
  episode, leave, come back, resume at the same second".
- **App, on the owner's phone.** Background audio, lock-screen and headset controls, a phone call
  during playback, downloads on Wi-Fi and with mobile data off, background refresh, and iCloud
  sync. The simulator cannot prove these.

## 13. What only the owner can do

- Sign in to Xcode on the Mac with the Apple Developer account, once.
- Connect the phone for the first install, or accept a TestFlight invitation.
- Keep iCloud Drive on for the phone, and leave a little free space in iCloud. If iCloud is
  completely full, Apple stops syncing the folder.
- Test on the real phone after each app phase.

## 14. Known risks

- **iCloud sync timing** is the largest unknown. The proof in section 12.1 exists for it.
- **Background refresh timing** is decided by iOS. If "about daily" turns out too loose, the fix
  is the silent push from the Mac listed under "not in the first version".
- **The short-preview rule** misses long teasers.
- **Hanken Grotesk on the mockup canvas** loads from Google Fonts. If the canvas fell back to the
  system font on the owner's screen, the bundled font will look slightly different from what was
  approved. The owner checks the first real build for this.
