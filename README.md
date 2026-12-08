# Potterwatch

A personal podcast app for iPhone, with a Mac command-line tool and a Claude Code skill that
curate the show list.

<p>
  <img src="docs/screenshots/home.png" width="148" alt="Home: an episode to continue, two more started ones, and new episodes">
  <img src="docs/screenshots/shows.png" width="148" alt="Shows: the covers of six shows in a grid">
  <img src="docs/screenshots/show.png" width="148" alt="One show: its episodes, newest first">
  <img src="docs/screenshots/player.png" width="148" alt="The player, with the episode that plays next">
  <img src="docs/screenshots/history.png" width="148" alt="History: the episodes played, by day">
</p>

The shows in these screenshots are made up, and so are their covers.

The app is built for one listener. It plays podcasts and nothing else: no recommendations, no
store, no account. The list of shows lives in a small folder in iCloud Drive. An AI agent on the
Mac keeps that list: it adds and removes shows, and it can suggest new ones.

## The three parts

The agent changes the show list through the tool, the app and the tool share one iCloud Drive
folder, and only the app plays audio:

<p><img src="docs/architecture.svg" alt="The parts of Potterwatch and how they talk: on the Mac, Claude Code runs the potterwatch tool; the tool writes show cards to the iCloud Drive folder and reads listening progress from it; the iPhone app reads the cards and writes progress; the tool searches the Apple Podcasts directory and checks feeds; the app fetches feeds, audio and covers from the internet."></p>

- **The iPhone app** (`App/`, SwiftUI, iOS 26). Home shows what to continue and what is new,
  Shows holds the list, One show lists the episodes, and the player has speed, skip and
  lock-screen controls. Playback continues with the next episode of the same show and never
  jumps to another show. Episodes can be saved on the phone for offline listening. New episodes
  are checked when the app opens and in the background.
- **The command-line tool** `potterwatch` (`Sources/PotterwatchCLI`, macOS). It reads and writes
  the shared iCloud folder: list, add and remove shows, search the Apple Podcasts directory, see
  new episodes and listening history. Any agent that can run a command can use it.
  `potterwatch help` lists the commands.
- **The Claude Code skill** (`skill/SKILL.md`). It teaches Claude Code to curate the list with
  the tool, including suggestions on demand ("more shows like this one") and an optional weekly
  run that adds up to 5 shows by itself.

Shared code lives in `Sources/PotterwatchCore` (feeds, show cards, the iCloud folder format) and
`Sources/PotterwatchAppCore` (the app's database, downloads, playback rules), so both are tested
with `swift test`.

The design is in `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. The implementation
plans are in `docs/superpowers/plans/`, and the screen mockups in `docs/mockups/`. Some code
comments and plans name working notes that are not in this repository (`docs/proof-result.md`,
`docs/phone-check-*.md`, `deviations-*.md`, `session-brief-*.md`): they were kept private.

## Requirements

- A Mac with Xcode 26 or later and Swift 6.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- For the app on a real iPhone: an Apple Developer account (iCloud containers need one).
- For the skill: [Claude Code](https://claude.com/claude-code).

## Build the app

The Xcode project is generated from `App/project.yml` and is not checked in.

1. Choose your own identifiers. The app's bundle id and iCloud container are
   `app.potterwatch.player` and `iCloud.app.potterwatch.player`; Apple lets only one team use
   them, so replace both with ids of your own in these places:
   - `App/project.yml` (bundle ids, the background task id and the iCloud container)
   - `App/Potterwatch/Platform/ICloudFolder.swift` (`containerId`)
   - `App/Potterwatch/Platform/BackgroundRefresh.swift` and `BackgroundDownloads.swift` (task ids)
   - `Sources/PotterwatchCLI/CloudAccess.swift` (`container`)
   - `Sources/PotterwatchCore/CardStore.swift` (the folder `iCloud~app~potterwatch~player`, the
     container id with `.` written as `~`)
   - two tests that check those values: `Tests/PotterwatchCLITests/CloudAccessTests.swift` and
     `Tests/PotterwatchCoreTests/CardStoreTests.swift`
2. Put your team id in the environment. It is read from there and never written into a file:

       export DEVELOPMENT_TEAM=<your 10-character team id>

3. Generate the project and build:

       cd App
       xcodegen generate
       xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
         -destination 'generic/platform=iOS' -derivedDataPath build \
         DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" -allowProvisioningUpdates build

   Or open `App/Potterwatch.xcodeproj` in Xcode and run it on your phone.

To build for the simulator without signing, add `CODE_SIGNING_ALLOWED=NO` and use a simulator
destination such as `-destination 'platform=iOS Simulator,name=iPhone 17'`.

## Install the tool and the skill

    scripts/install.sh

This builds `potterwatch`, links it into `/usr/local/bin`, and links the skill into
`~/.claude/skills/potterwatch`. `/usr/local/bin` must exist and be writable (on a new Apple
silicon Mac, create it first with `sudo mkdir -p /usr/local/bin` and make it yours).

The tool works on the app's iCloud Drive folder. Set `POTTERWATCH_DIR` to use another folder,
for example to try the tool without the app. The tool keeps its own notes (a journal of the
shows it has seen, taste notes for suggestions, weekly summaries) in
`~/Library/Application Support/app.potterwatch.cli/`, never in iCloud; set `POTTERWATCH_HOME` to
use another folder.

The weekly suggestions are optional:

    scripts/install-weekly.sh         # Sundays 09:00; log in ~/Library/Logs/Potterwatch/
    scripts/weekly-run.sh --dry-run   # what a weekly run would add; changes nothing
    scripts/uninstall-weekly.sh       # turns the weekly run off

The weekly run starts Claude Code once, headless, in restricted mode. A hook lets it run only the
tool's reading commands and `potterwatch add <directory id> --suggest weekly`, and write only the
taste notes and its own summary. `scripts/check-weekly-hook.sh` checks that hook.

## Tests

    swift test

This runs the tests of the shared code and the tool. They need no network and no iCloud.

One test, `FeedParserTests.parsesTheSavedRealFeeds`, parses real podcast feeds. The repository
ships none, so it is skipped. To run it, save your own feed files as `.xml` in
`Tests/PotterwatchCoreTests/Fixtures/real/` (see the README there).

The app's UI tests run in the simulator against a built-in test world:

    cd App
    xcodegen generate
    xcodebuild test -project Potterwatch.xcodeproj -scheme Potterwatch \
      -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build \
      CODE_SIGNING_ALLOWED=NO

The screenshots at the top come from `DemoScreenshotsTests`, which walks through the screens
with a demo library of invented shows (launch arguments `-uiTestWorld -uiTestDemo`). It runs
only when asked: add `TEST_RUNNER_PW_DEMO=1` before the command above and
`-only-testing:PotterwatchUITests/DemoScreenshotsTests` after it.

## Name

The name comes from the secret radio programme in *Harry Potter and the Deathly Hallows*. This is
a personal project, not affiliated with the books or their publishers.

## Licence

The code is under the [PolyForm Noncommercial License 1.0.0](LICENSE). The fonts in
`App/Potterwatch/Resources/Fonts/` (Hanken Grotesk) are under the SIL Open Font License; see
`OFL.txt` there.
