# Potterwatch, first version

Version 1.4 (build 11) was the last build tested on a phone (the new app icon, white
with graphite glasses in the centre and a sharp lightning flash above them). Earlier builds:
1.3 (build 10) added clearing "New" and an icon number that goes to zero when the app opens;
1.2 (build 9) folded Home to 3 rows and added the 60-day rule and History; 1.1 (build 8) added
downloads on demand and the mini bar fix; 1.0 (build 6) was the first version. This page says what it does, what it does not do,
and how to build and install it again. The full design is
`docs/superpowers/specs/2026-12-03-potterwatch-design.md`; the build plans are in
`docs/superpowers/plans/`.

## What it does

- Four screens: Home (Continue listening, New), Shows, One show, and the Player, with the mini
  player bar above the tabs.
- Home stays short (version 1.2, build 9, so that a growing listening history stays
  manageable): it shows the large panel and the next 3 started episodes; with more, one
  line "Show all 20" opens the rest in place and "Show fewer" closes them. It starts closed at
  every launch. An episode not played for 60 days leaves Continue listening; its progress
  stays, and it is still in its show's list and in History.
- History, opened by the clock button in the Home header next to the settings button:
  every episode listened to (at least 30 seconds, or finished, or marked as played), newest
  first, grouped by day ("Today", "Yesterday", "Tue, Dec 1"). Each row plays the episode (a
  played one from the start), saves it to the phone, and has the long-press menu.
- "New" can be cleared (version 1.3, build 10): "Clear all"
  in the heading empties it, a swipe to the left or the long-press menu clears one episode. A
  cleared episode is not played; it stays unplayed in its show's list and never comes back to
  "New". The number on the app icon counts only the new episodes that arrived since the app was
  last open, and goes to zero when the app opens.
- Plays streamed and downloaded episodes in the background, with lock-screen and headset
  controls.
- Resumes at the exact second. When an episode ends, the next episode of the same show plays,
  then playback stops. It never crosses to another show.
- Playback speed (0.8 to 2.0), back 15 s, forward 30 s.
- Per show: newest first or oldest first, "unplayed only", "hide short previews".
- Checks feeds when the app opens and in the background, and shows on the icon the count of new
  episodes that arrived since the app was last open (since version 1.3; before, all of "New").
- Downloads on demand (version 1.1, build 7, on request): every episode
  row on Home, One show and the player has a download button (a down arrow: tap saves; the
  saving dot: tap stops; a check: tap offers "Remove download"). Nothing downloads by itself.
  Downloads wait for Wi-Fi unless mobile data is allowed in Settings, and a save that would
  leave less than 5 GB free says so on its row. A played episode's file is deleted 24 hours
  after it finished. Episodes version 1.0 downloaded by itself stay saved after the update.
- Adds a show on the phone by pasting a link; removes one with a long press.
- Keeps covers on the phone (version 1.5, build 12, because some show covers came in
  late): each cover is shrunk once to a 600 px JPEG and saved in the
  app's Caches folder, not in iCloud and not in the iPhone backup, 50 MB at most. Show covers
  appear at once on the next start, and after each feed check the app fetches new show covers
  in the background (on Wi-Fi, or on mobile data when that is allowed). If iOS empties Caches
  when the phone is full, the covers download once more. Everything else the app keeps on the
  phone (the database, downloaded audio) is in its Application Support folder; the show list
  and progress also travel through iCloud (`docs/storage-explainer.html`).
- On the Mac, the `potterwatch` tool and the Claude Code skill keep the list of shows. The list
  travels through iCloud.
- Subtle motion from the approved mockups, a light tap on play and pause, and no motion with
  Reduce Motion on. Text grows with the system text size.

## What it does not do

These were left out on purpose (design section 3). Each can be added later without changing the
design.

- A hand-built play queue, chapters, a sleep timer, show notes with links, video podcasts.
- CarPlay, a Mac app, an iPad layout, an Apple Watch app.
- Dark mode. The app always uses its light look.
- Import from Apple Podcasts.
- A silent push from the Mac that wakes the phone for a daily check at a fixed time.
- A hosted service for agents that cannot run a tool on the Mac.

## Build and install it again

You need a Mac with Xcode signed in to the developer account, and the phone connected by
cable and unlocked. Run from the repository folder.

1. Rebuild the Mac tool and the skill:

       scripts/install.sh

2. Read the team id from Xcode into the shell (it is never written into a file):

       export DEVELOPMENT_TEAM=$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier \
         | awk -F' = ' '/teamID/ {gsub(/[;" ]/, "", $2); print $2; exit}')

3. Generate the Xcode project and build a signed app:

       cd App
       xcodegen generate
       xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
         -destination 'generic/platform=iOS' -derivedDataPath build \
         DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" -allowProvisioningUpdates build

4. Install it on the connected phone and open it:

       xcrun devicectl list devices --json-output /tmp/pw-devices.json > /dev/null
       DEVICE=$(python3 -c '
       import json
       devices = json.load(open("/tmp/pw-devices.json"))["result"]["devices"]
       print(next(d["identifier"] for d in devices
                  if d["hardwareProperties"]["deviceType"] == "iPhone"
                  and d["hardwareProperties"].get("reality") == "physical"
                  and d["connectionProperties"].get("tunnelState") == "connected"))')
       xcrun devicectl device install app --device "$DEVICE" build/Build/Products/Debug-iphoneos/Potterwatch.app
       xcrun devicectl device process launch --device "$DEVICE" app.potterwatch.player

Installing over the old app keeps its shows, progress and downloads. A development build stops
opening when its provisioning profile ends; installing it again with these steps renews it.

The app icon (version 1.4, build 11; design 10.5) is white, with the graphite round glasses in
the exact centre, a play triangle in the right lens, and a sharp filled lightning flash above the
left half of the bridge. It is rendered as it is from `docs/icon/icon-1024.svg`, the drawing the
owner approved. To make the app icon again after `docs/icon/icon-1024.svg` changes:

    swift scripts/make-app-icon.swift docs/icon/icon-1024.svg \
      App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png

## Tests

    swift test                       # the shared package, the tool, the app logic
    cd App && xcodegen generate && xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
      -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build \
      CODE_SIGNING_ALLOWED=NO test   # the app's UI tests
