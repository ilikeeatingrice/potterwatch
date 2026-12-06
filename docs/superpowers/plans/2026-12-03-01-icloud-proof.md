# iCloud Proof Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prove, with a throwaway iPhone app, that a small file written on the Mac reaches the phone through iCloud Drive within 2 minutes, and the other way round.

**Architecture:** A one-screen SwiftUI app with the real app id and the real iCloud container lists the files in its iCloud Documents folder and shows how long each took to arrive. A shell script on the Mac writes and deletes timestamped files in the same folder. The result is written down; the code is deleted afterwards.

**Tech Stack:** Swift 6, SwiftUI, XcodeGen, `xcodebuild`, `xcrun devicectl`, bash.

**Spec:** `docs/superpowers/specs/2026-12-03-potterwatch-design.md` (sections 5 and 12.1).

## Global Constraints

- App id: `app.potterwatch.player`. iCloud container: `iCloud.app.potterwatch.player`.
- Mac path of the folder: `~/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents/`.
- Minimum iOS 26.
- Pass rule: every change arrives within 2 minutes, in 5 of 5 tries on Wi-Fi and 5 of 5 on mobile data, with the app in front and after returning from the background.
- Everything under `proof/` is throwaway. It is deleted in the last task. Only `docs/proof-result.md` stays.
- Never print or commit Apple account details, certificates, or provisioning profiles.

## What needs the owner

This plan cannot finish without the owner. Ask for these at the start, in one message, and wait:

1. Sign in to Xcode on this Mac: Xcode → Settings → Accounts → "+" → Apple Account.
2. Connect the iPhone by cable once, unlock it, tap "Trust", and turn on Developer Mode (Settings → Privacy & Security → Developer Mode) if iOS asks.
3. Make sure iCloud Drive is on for the phone (Settings → Apple Account → iCloud → Drive).
4. Later, during Task 2: hold the phone, watch the screen, and switch between Wi-Fi and mobile data when asked.

---

### Task 1: Throwaway app that shows the iCloud folder

**Files:**
- Create: `proof/project.yml`
- Create: `proof/Sources/ProofApp.swift`
- Create: `proof/Sources/FolderWatcher.swift`
- Create: `proof/.gitignore`

**Interfaces:**
- Consumes: nothing.
- Produces: an installed app named "PW Proof" on the owner's phone, and the folder `~/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents/` on the Mac. Task 2 writes into that folder. File content format used by both sides: one line, `<unix-seconds> <label>`, in a file named `<label>.txt`.

- [ ] **Step 1: Find the owner's development team id**

Run (after the owner has signed in to Xcode):

```bash
security find-identity -p codesigning -v | grep -c "Apple Development"
```

Expected: `1` or more. If it prints `0`, open Xcode once (`open -a Xcode`), then Settings → Accounts → select the team → "Manage Certificates" → "+" → "Apple Development", and run the command again.

Then read the team id without printing the account name:

```bash
security find-identity -p codesigning -v | grep "Apple Development" | head -1 | sed -E 's/.*\(([A-Z0-9]{10})\).*/\1/'
```

That prints the certificate's 10-character id, which is not always the team id. Get the team id from the certificate itself:

```bash
security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject | sed -E 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/'
```

Expected: a 10-character id such as `AB12CD34EF`. Export it for the next steps:

```bash
export DEVELOPMENT_TEAM=<the 10 characters>
```

- [ ] **Step 2: Write `proof/.gitignore`**

```gitignore
*.xcodeproj
build/
Info.plist
Proof.entitlements
```

- [ ] **Step 3: Write `proof/project.yml`**

```yaml
name: PotterwatchProof
options:
  deploymentTarget:
    iOS: "26.0"
settings:
  base:
    DEVELOPMENT_TEAM: ${DEVELOPMENT_TEAM}
    CODE_SIGN_STYLE: Automatic
    SWIFT_VERSION: "6.0"
targets:
  PotterwatchProof:
    type: application
    platform: iOS
    sources: [Sources]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: app.potterwatch.player
        GENERATE_INFOPLIST_FILE: NO
    info:
      path: Info.plist
      properties:
        CFBundleDisplayName: PW Proof
        CFBundleShortVersionString: "0.1"
        CFBundleVersion: "1"
        UILaunchScreen: {}
        NSUbiquitousContainers:
          iCloud.app.potterwatch.player:
            NSUbiquitousContainerIsDocumentScopePublic: true
            NSUbiquitousContainerName: Potterwatch
            NSUbiquitousContainerSupportedFolderLevels: Any
    entitlements:
      path: Proof.entitlements
      properties:
        com.apple.developer.icloud-container-identifiers:
          - iCloud.app.potterwatch.player
        com.apple.developer.ubiquity-container-identifiers:
          - iCloud.app.potterwatch.player
        com.apple.developer.icloud-services:
          - CloudDocuments
```

- [ ] **Step 4: Write `proof/Sources/FolderWatcher.swift`**

```swift
import Foundation
import Observation

struct ProofFile: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let writtenAt: Date?
    let firstSeenAt: Date

    var delaySeconds: Int? {
        guard let writtenAt else { return nil }
        return Int(firstSeenAt.timeIntervalSince(writtenAt).rounded())
    }
}

@MainActor
@Observable
final class FolderWatcher {
    static let containerId = "iCloud.app.potterwatch.player"

    var status = "Looking for iCloud…"
    var files: [ProofFile] = []
    var log: [String] = []

    private var documents: URL?
    private var query: NSMetadataQuery?
    private var firstSeen: [String: Date] = [:]
    private var phoneCounter = 0

    func start() {
        Task.detached {
            let base = FileManager.default.url(forUbiquityContainerIdentifier: FolderWatcher.containerId)
            await self.containerResolved(base)
        }
    }

    private func containerResolved(_ base: URL?) {
        guard let base else {
            status = "iCloud is not available for this app"
            return
        }
        let docs = base.appendingPathComponent("Documents", isDirectory: true)
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        documents = docs
        status = "Watching the folder"

        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        q.predicate = NSPredicate(format: "%K LIKE '*.txt'", NSMetadataItemFSNameKey)
        NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidUpdate, object: q, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        q.start()
        query = q
    }

    private func refresh() {
        guard let query else { return }
        query.disableUpdates()
        defer { query.enableUpdates() }

        var seenNow: Set<String> = []
        var next: [ProofFile] = []
        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { continue }
            let name = url.lastPathComponent
            seenNow.insert(name)
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let seconds = text.split(separator: " ").first.flatMap { Double($0) }
            if firstSeen[name] == nil {
                firstSeen[name] = Date()
                log.insert("arrived: \(name)", at: 0)
            }
            next.append(ProofFile(
                name: name,
                writtenAt: seconds.map { Date(timeIntervalSince1970: $0) },
                firstSeenAt: firstSeen[name] ?? Date()
            ))
        }
        for gone in Set(files.map(\.name)).subtracting(seenNow) {
            log.insert("deleted: \(gone) at \(Date().formatted(date: .omitted, time: .standard))", at: 0)
            firstSeen[gone] = nil
        }
        files = next.sorted { $0.firstSeenAt > $1.firstSeenAt }
    }

    func writeFromPhone() {
        guard let documents else { return }
        phoneCounter += 1
        let label = "phone-\(Int(Date().timeIntervalSince1970))-\(phoneCounter)"
        let url = documents.appendingPathComponent("\(label).txt")
        let text = "\(Int(Date().timeIntervalSince1970)) \(label)\n"
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            log.insert("phone wrote: \(label).txt", at: 0)
        } catch {
            log.insert("phone write failed: \(error.localizedDescription)", at: 0)
        }
    }
}
```

- [ ] **Step 5: Write `proof/Sources/ProofApp.swift`**

```swift
import SwiftUI

@main
struct ProofApp: App {
    @State private var watcher = FolderWatcher()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
                    Section("Status") {
                        Text(watcher.status)
                        Button("Write a file from the phone") { watcher.writeFromPhone() }
                    }
                    Section("Files (\(watcher.files.count))") {
                        ForEach(watcher.files) { file in
                            VStack(alignment: .leading) {
                                Text(file.name).font(.body.monospaced())
                                if let delay = file.delaySeconds {
                                    Text("arrived after \(delay) s")
                                        .foregroundStyle(delay <= 120 ? .green : .red)
                                } else {
                                    Text("no timestamp in file").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Section("Log") {
                        ForEach(Array(watcher.log.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.footnote.monospaced())
                        }
                    }
                }
                .navigationTitle("PW Proof")
            }
            .onAppear { watcher.start() }
        }
    }
}
```

- [ ] **Step 6: Generate the project and build for a device**

```bash
cd <repo>/proof
xcodegen generate
xcodebuild -project PotterwatchProof.xcodeproj -scheme PotterwatchProof \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  -allowProvisioningUpdates build 2>&1 | tail -20
```

Expected: `** BUILD SUCCEEDED **`.

If it fails with "No profiles for 'app.potterwatch.player' were found" or "bundle identifier is not available": the app id is taken or the team cannot register it. Stop and report this to the planning session; the design says the id can still change at this point (spec section 4.2).

If it fails with a Swift concurrency error in `FolderWatcher.swift`, fix the code so it compiles under Swift 6 without changing what it does, and note the fix in the result file.

- [ ] **Step 7: Install on the phone and open it**

```bash
xcrun devicectl list devices
```

Expected: one line for the owner's iPhone with state `available (paired)` or `connected`. Copy its identifier.

```bash
xcrun devicectl device install app --device <identifier> \
  build/Build/Products/Debug-iphoneos/PotterwatchProof.app
xcrun devicectl device process launch --device <identifier> app.potterwatch.player
```

Expected: the app opens on the phone and "Status" shows "Watching the folder" within a few seconds.

If the phone says the developer is not trusted: Settings → General → VPN & Device Management → trust the developer, then launch again.

- [ ] **Step 8: Confirm the folder appears on the Mac**

```bash
ls -d ~/Library/Mobile\ Documents/iCloud~app~potterwatch~player/Documents
```

Expected: the path prints within about 2 minutes of the app's first launch. If it does not appear after 5 minutes, tap "Write a file from the phone" once and wait 2 more minutes. If it still does not appear, record that as a failed proof in Task 2's result file and stop.

- [ ] **Step 9: Commit**

```bash
cd <repo>
git add proof/project.yml proof/Sources proof/.gitignore
git commit -m "chore(proof): throwaway app that watches the iCloud folder"
```

---

### Task 2: Measure, record the result, delete the proof

**Files:**
- Create: `proof/measure.sh`
- Create: `docs/proof-result.md`
- Delete: `proof/` (last step)

**Interfaces:**
- Consumes: the installed "PW Proof" app and the Mac folder from Task 1. File format: one line `<unix-seconds> <label>` in `<label>.txt`.
- Produces: `docs/proof-result.md` with a first line that is exactly `Result: PASS` or `Result: FAIL`. The planning session reads that line to decide whether the app plans can be written as designed.

- [ ] **Step 1: Write `proof/measure.sh`**

```bash
#!/bin/bash
# Usage: measure.sh write <label> | delete <label> | watch
set -euo pipefail
DIR="$HOME/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents"

case "${1:-}" in
  write)
    label="$2"
    printf '%s %s\n' "$(date +%s)" "$label" > "$DIR/$label.txt"
    echo "wrote $label.txt at $(date +%H:%M:%S)"
    ;;
  delete)
    label="$2"
    rm -f "$DIR/$label.txt"
    echo "deleted $label.txt at $(date +%H:%M:%S)"
    ;;
  watch)
    # Prints each phone-written file once, with the seconds it took to reach the Mac.
    seen=""
    while true; do
      for f in "$DIR"/phone-*.txt; do
        [ -e "$f" ] || continue
        name="$(basename "$f")"
        case " $seen " in *" $name "*) continue ;; esac
        written="$(cut -d' ' -f1 < "$f")"
        echo "$name reached the Mac after $(( $(date +%s) - written )) s"
        seen="$seen $name"
      done
      sleep 2
    done
    ;;
  *)
    echo "usage: measure.sh write <label> | delete <label> | watch" >&2
    exit 1
    ;;
esac
```

```bash
chmod +x <repo>/proof/measure.sh
```

- [ ] **Step 2: Run the Mac → phone tries on Wi-Fi**

With the owner holding the phone, the app open and in front, and the phone on Wi-Fi, run five times with a new label each time, waiting for the phone to show the file before the next one:

```bash
<repo>/proof/measure.sh write mac-wifi-1
```

After each, the owner reads the "arrived after N s" line for that file from the phone. Write the five numbers down. A file that has not arrived after 180 s counts as a miss.

Then, for the background case: the owner sends the app to the background, you write `mac-wifi-bg-1`, the owner waits 30 s and opens the app again, and reads how many seconds after reopening the file appears (count from the reopen, by the phone clock). Do this five times.

- [ ] **Step 3: Run the Mac → phone tries on mobile data**

The owner turns Wi-Fi off on the phone. Repeat Step 2 with labels `mac-cell-1` to `mac-cell-5` and `mac-cell-bg-1` to `mac-cell-bg-5`.

- [ ] **Step 4: Run the phone → Mac tries**

In a second terminal:

```bash
<repo>/proof/measure.sh watch
```

The owner taps "Write a file from the phone" five times on Wi-Fi, one tap every 30 s, then five times on mobile data. The `watch` output prints the seconds for each. Stop `watch` with Ctrl-C afterwards.

- [ ] **Step 5: Run the delete tries**

```bash
<repo>/proof/measure.sh delete mac-wifi-1
```

The owner watches the phone's log for `deleted: mac-wifi-1.txt` and reads the time. Compare with the time the script printed. Do this five times (delete `mac-wifi-1` to `mac-wifi-5`) on whichever network the phone is on, and note which.

- [ ] **Step 6: Write `docs/proof-result.md`**

Use exactly this structure, with the measured numbers in place of the example numbers:

```markdown
Result: PASS

# iCloud proof result

Date: 2026-12-04. Phone: iPhone, iOS 27.2. Mac: macOS 27.2.
App id `app.potterwatch.player`, container `iCloud.app.potterwatch.player`.

| Direction | Network | App state | Seconds for each of 5 tries | Misses |
| --- | --- | --- | --- | --- |
| Mac → phone | Wi-Fi | in front | 4, 6, 3, 9, 5 | 0 |
| Mac → phone | Wi-Fi | reopened from background | 2, 3, 2, 4, 2 | 0 |
| Mac → phone | mobile data | in front | 7, 12, 6, 9, 8 | 0 |
| Mac → phone | mobile data | reopened from background | 3, 5, 4, 3, 6 | 0 |
| Phone → Mac | Wi-Fi | in front | 5, 4, 8, 6, 5 | 0 |
| Phone → Mac | mobile data | in front | 9, 11, 7, 10, 8 | 0 |
| Mac delete → phone | Wi-Fi | in front | 6, 5, 9, 4, 7 | 0 |

## Notes

- Anything surprising: files that arrived out of order, a first sync that was slow, an iOS prompt.
- Any change made to the code in `proof/` to make it build.
```

The first line is `Result: PASS` only if every row has 0 misses and no number above 120. Otherwise it is `Result: FAIL`, and the Notes say which rows failed. Fill in the real date, iOS version (the owner reads it from Settings → General → About) and macOS version (`sw_vers -productVersion`).

- [ ] **Step 7: Delete the proof and commit**

The owner deletes "PW Proof" from the phone (long press → Remove App). Then:

```bash
cd <repo>
rm -f ~/Library/Mobile\ Documents/iCloud~app~potterwatch~player/Documents/*.txt
git rm -r -q proof
rm -rf proof
git add docs/proof-result.md
git commit -m "docs: iCloud proof result; remove the throwaway proof app"
```

Expected: `git status --short` prints nothing, and `proof/` no longer exists.

- [ ] **Step 8: Report**

Tell the planning session the first line of `docs/proof-result.md` and the slowest number in the table.
