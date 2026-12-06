# Core Package Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `PotterwatchCore`, the Swift package that holds everything the iPhone app and the Mac command-line tool must agree on: file formats, the card store, the feed parser, the rules, and directory search.

**Architecture:** One Swift package at the repository root with one library target and one test target. Every network call goes through a small `HTTPTransport` protocol so tests never touch the network. Every file operation goes through `CardStore`, which works on any folder, so tests use a temporary folder.

**Tech Stack:** Swift 6 (strict concurrency), Foundation, CryptoKit, Swift Testing (`import Testing`), SwiftPM.

**Spec:** `docs/superpowers/specs/2026-12-03-potterwatch-design.md` (sections 4 to 7.5).

## Global Constraints

- Only Apple system frameworks: Foundation and CryptoKit. No third-party packages.
- The package must build for macOS 14+ and iOS 26+. Code that only exists on macOS sits inside `#if os(macOS)`.
- Swift 6 language mode. All public model types are `Sendable` structs or enums.
- File format version is `1`. Field names in JSON are exactly those in spec sections 5.1 and 5.2.
- Dates in JSON are ISO 8601 with whole seconds, for example `2026-12-03T20:15:00Z`.
- A show id is the first 12 lower-case hex characters of the SHA-256 of the normalised feed address.
- A short preview is an episode marked `trailer` or shorter than 300 seconds.
- Tests use Swift Testing, not XCTest. Tests never use the network and never touch the real iCloud folder.
- Run all commands from the repository root.

## File map

| File | Responsibility |
| --- | --- |
| `Package.swift` | Package definition |
| `Sources/PotterwatchCore/Models.swift` | `ShowCard`, `ShowState`, `EpisodeState`, `SortOrder`, `AddedBy`, `PotterwatchJSON` |
| `Sources/PotterwatchCore/ShowID.swift` | Normalise a feed address and derive the show id |
| `Sources/PotterwatchCore/CardStore.swift` | `PotterwatchFolder`, `CardStore`, `CardProblem`, `FolderUnavailable` |
| `Sources/PotterwatchCore/DurationParser.swift` | Parse `3260`, `54:20`, `1:02:03` into seconds |
| `Sources/PotterwatchCore/FeedParser.swift` | `FeedShow`, `FeedEpisode`, `FeedError`, `FeedParser`, `PlainText` |
| `Sources/PotterwatchCore/Rules.swift` | `PreviewRule`, `PlayNextCandidate`, `PlayNext` |
| `Sources/PotterwatchCore/HTTPTransport.swift` | `HTTPResponse`, `HTTPTransport`, `URLSessionTransport`, `ScriptedTransport` |
| `Sources/PotterwatchCore/FeedClient.swift` | `FeedValidators`, `FeedFetchResult`, `FeedFetchError`, `FeedClient` |
| `Sources/PotterwatchCore/DirectorySearch.swift` | `DirectoryShow`, `DirectorySearch` |
| `Tests/PotterwatchCoreTests/Support.swift` | `fixture(_:)`, `tempFolder()`, `date(_:)` test helpers |
| `Tests/PotterwatchCoreTests/Fixtures/` | Saved feeds and directory answers |

---

### Task 1: Package scaffold and file-format models

**Files:**
- Create: `Package.swift`
- Create: `.gitignore`
- Create: `Sources/PotterwatchCore/Models.swift`
- Create: `Tests/PotterwatchCoreTests/Support.swift`
- Create: `Tests/PotterwatchCoreTests/Fixtures/card.json`
- Create: `Tests/PotterwatchCoreTests/Fixtures/state.json`
- Test: `Tests/PotterwatchCoreTests/ModelsTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `enum AddedBy: String { case agent, phone }`
  - `enum SortOrder: String { case newestFirst, oldestFirst }`
  - `struct ShowCard { v, id, feedUrl, title, author?, artworkUrl?, directoryId?, addedAt, addedBy, note? }` with a memberwise `init` where `v` defaults to `1` and the optionals default to `nil`
  - `struct EpisodeState { guid, title, publishedAt?, durationSec?, positionSec, lastPlayedAt?, finishedAt? }`
  - `struct ShowState { v, showId, sort, unplayedOnly, hidePreviews, lastCheckedAt?, lastCheckError?, episodes }`
  - `enum PotterwatchJSON { static func encoder() -> JSONEncoder; static func decoder() -> JSONDecoder }`
  - Test helpers: `fixture(_ name: String) throws -> Data`, `tempFolder() throws -> URL`, `date(_ iso: String) -> Date`

- [ ] **Step 1: Write `Package.swift` and `.gitignore`**

`Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Potterwatch",
    platforms: [.macOS("14.0"), .iOS("26.0")],
    products: [
        .library(name: "PotterwatchCore", targets: ["PotterwatchCore"]),
    ],
    targets: [
        .target(name: "PotterwatchCore"),
        .testTarget(
            name: "PotterwatchCoreTests",
            dependencies: ["PotterwatchCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
```

`.gitignore`:

```gitignore
.build/
.swiftpm/
*.xcodeproj
DerivedData/
.DS_Store
```

- [ ] **Step 2: Write the fixtures and the test helpers**

`Tests/PotterwatchCoreTests/Fixtures/card.json` (the example from spec section 5.1):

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

`Tests/PotterwatchCoreTests/Fixtures/state.json` (the example from spec section 5.2):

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

`Tests/PotterwatchCoreTests/Support.swift`:

```swift
import Foundation
import Testing

/// Loads `Fixtures/<name>`, for example `fixture("card.json")`.
func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    return try Data(contentsOf: url.appendingPathComponent(name))
}

/// A new empty folder that the caller may fill. Each call returns a different one.
func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("potterwatch-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// `date("2026-12-03T10:00:00Z")`
func date(_ iso: String) -> Date {
    ISO8601DateFormatter().date(from: iso)!
}
```

- [ ] **Step 3: Write the failing test**

`Tests/PotterwatchCoreTests/ModelsTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct ModelsTests {
    @Test func decodesTheSpecCard() throws {
        let card = try PotterwatchJSON.decoder().decode(ShowCard.self, from: fixture("card.json"))
        #expect(card.v == 1)
        #expect(card.id == "3f9a1c0b7e2d")
        #expect(card.feedUrl == "https://example.com/feed.xml")
        #expect(card.title == "Model Talk")
        #expect(card.author == "Example Media")
        #expect(card.directoryId == 1234567890)
        #expect(card.addedAt == date("2026-12-03T20:15:00Z"))
        #expect(card.addedBy == .agent)
        #expect(card.note == "Asked for a weekly show about small language models.")
    }

    @Test func decodesTheSpecState() throws {
        let state = try PotterwatchJSON.decoder().decode(ShowState.self, from: fixture("state.json"))
        #expect(state.showId == "3f9a1c0b7e2d")
        #expect(state.sort == .newestFirst)
        #expect(state.unplayedOnly)
        #expect(state.hidePreviews)
        #expect(state.lastCheckError == nil)
        #expect(state.episodes.count == 1)
        #expect(state.episodes[0].guid == "ep-213")
        #expect(state.episodes[0].positionSec == 1872)
        #expect(state.episodes[0].finishedAt == nil)
    }

    @Test func cardSurvivesARoundTrip() throws {
        let card = ShowCard(
            id: "0123456789ab", feedUrl: "https://example.com/a.xml", title: "A",
            addedAt: date("2026-12-01T00:00:00Z"), addedBy: .phone
        )
        let data = try PotterwatchJSON.encoder().encode(card)
        let back = try PotterwatchJSON.decoder().decode(ShowCard.self, from: data)
        #expect(back == card)
        #expect(back.v == 1)
        #expect(back.author == nil)
    }

    @Test func encodedCardUsesIsoDatesAndPlainSlashes() throws {
        let card = ShowCard(
            id: "0123456789ab", feedUrl: "https://example.com/a.xml", title: "A",
            addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent
        )
        let text = String(decoding: try PotterwatchJSON.encoder().encode(card), as: UTF8.self)
        #expect(text.contains("\"addedAt\" : \"2026-12-01T00:00:00Z\""))
        #expect(text.contains("https://example.com/a.xml"))
        #expect(text.contains("\"addedBy\" : \"agent\""))
    }
}
```

- [ ] **Step 4: Run the test to verify it fails**

Run: `swift test --filter ModelsTests 2>&1 | tail -20`
Expected: a compile error such as `cannot find 'PotterwatchJSON' in scope` (the library target has no sources yet, so SwiftPM may instead say the target has no source files; both mean "not implemented").

- [ ] **Step 5: Write `Sources/PotterwatchCore/Models.swift`**

```swift
import Foundation

public enum AddedBy: String, Codable, Sendable {
    case agent
    case phone
}

public enum SortOrder: String, Codable, Sendable {
    case newestFirst
    case oldestFirst
}

/// One show on the list. Stored at `shows/<id>.json`.
public struct ShowCard: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var v: Int
    public var id: String
    public var feedUrl: String
    public var title: String
    public var author: String?
    public var artworkUrl: String?
    public var directoryId: Int?
    public var addedAt: Date
    public var addedBy: AddedBy
    public var note: String?

    public init(
        v: Int = ShowCard.currentVersion,
        id: String,
        feedUrl: String,
        title: String,
        author: String? = nil,
        artworkUrl: String? = nil,
        directoryId: Int? = nil,
        addedAt: Date,
        addedBy: AddedBy,
        note: String? = nil
    ) {
        self.v = v
        self.id = id
        self.feedUrl = feedUrl
        self.title = title
        self.author = author
        self.artworkUrl = artworkUrl
        self.directoryId = directoryId
        self.addedAt = addedAt
        self.addedBy = addedBy
        self.note = note
    }
}

/// Listening progress for one episode the owner has started or finished.
public struct EpisodeState: Codable, Equatable, Sendable {
    public var guid: String
    public var title: String
    public var publishedAt: Date?
    public var durationSec: Int?
    public var positionSec: Int
    public var lastPlayedAt: Date?
    public var finishedAt: Date?

    public init(
        guid: String,
        title: String,
        publishedAt: Date? = nil,
        durationSec: Int? = nil,
        positionSec: Int,
        lastPlayedAt: Date? = nil,
        finishedAt: Date? = nil
    ) {
        self.guid = guid
        self.title = title
        self.publishedAt = publishedAt
        self.durationSec = durationSec
        self.positionSec = positionSec
        self.lastPlayedAt = lastPlayedAt
        self.finishedAt = finishedAt
    }
}

/// Listening state for one show. Stored at `state/<showId>.json`. Only the phone writes it.
public struct ShowState: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var v: Int
    public var showId: String
    public var sort: SortOrder
    public var unplayedOnly: Bool
    public var hidePreviews: Bool
    public var lastCheckedAt: Date?
    public var lastCheckError: String?
    public var episodes: [EpisodeState]

    public init(
        v: Int = ShowState.currentVersion,
        showId: String,
        sort: SortOrder,
        unplayedOnly: Bool = false,
        hidePreviews: Bool = true,
        lastCheckedAt: Date? = nil,
        lastCheckError: String? = nil,
        episodes: [EpisodeState] = []
    ) {
        self.v = v
        self.showId = showId
        self.sort = sort
        self.unplayedOnly = unplayedOnly
        self.hidePreviews = hidePreviews
        self.lastCheckedAt = lastCheckedAt
        self.lastCheckError = lastCheckError
        self.episodes = episodes
    }
}

/// The one JSON style used for every file and for the tool's `--json` output.
public enum PotterwatchJSON {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter ModelsTests 2>&1 | tail -20`
Expected: `Test run with 4 tests passed`.

- [ ] **Step 7: Commit**

```bash
git add Package.swift .gitignore Sources Tests
git commit -m "feat(core): package scaffold and file-format models"
```

---

### Task 2: Show id

**Files:**
- Create: `Sources/PotterwatchCore/ShowID.swift`
- Test: `Tests/PotterwatchCoreTests/ShowIDTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `ShowID.normalize(_ feedUrl: String) -> String?` (nil when the text is not an http or https address)
  - `ShowID.make(feedUrl: String) -> String?` (12 lower-case hex characters, nil when `normalize` is nil)
  - `ShowID.isValid(_ id: String) -> Bool` (exactly 12 characters from `0-9a-f`)

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchCoreTests/ShowIDTests.swift`:

```swift
import Testing
@testable import PotterwatchCore

@Suite struct ShowIDTests {
    @Test func normalizeLowercasesSchemeAndHostOnly() {
        #expect(ShowID.normalize("HTTPS://Example.COM/Feed.XML") == "https://example.com/Feed.XML")
    }

    @Test func normalizeDropsFragmentTrailingSlashAndSpaces() {
        #expect(ShowID.normalize("  https://example.com/feed/#top \n") == "https://example.com/feed")
        #expect(ShowID.normalize("https://example.com/") == "https://example.com")
    }

    @Test func normalizeKeepsTheQuery() {
        #expect(ShowID.normalize("https://example.com/feed?id=7") == "https://example.com/feed?id=7")
    }

    @Test func normalizeRejectsOtherSchemesAndGarbage() {
        #expect(ShowID.normalize("ftp://example.com/feed.xml") == nil)
        #expect(ShowID.normalize("not an address") == nil)
        #expect(ShowID.normalize("") == nil)
    }

    @Test func sameFeedWrittenDifferentlyGetsTheSameId() throws {
        let a = try #require(ShowID.make(feedUrl: "https://example.com/feed.xml"))
        let b = try #require(ShowID.make(feedUrl: "HTTPS://EXAMPLE.com/feed.xml#x"))
        #expect(a == b)
    }

    @Test func differentFeedsGetDifferentIds() throws {
        let a = try #require(ShowID.make(feedUrl: "https://example.com/a.xml"))
        let b = try #require(ShowID.make(feedUrl: "https://example.com/b.xml"))
        #expect(a != b)
    }

    @Test func idIsTwelveLowercaseHexCharacters() throws {
        let id = try #require(ShowID.make(feedUrl: "https://example.com/feed.xml"))
        #expect(id.count == 12)
        #expect(ShowID.isValid(id))
    }

    @Test func isValidRejectsPathTricks() {
        #expect(!ShowID.isValid("../../etc/pw"))
        #expect(!ShowID.isValid("0123456789AB"))
        #expect(!ShowID.isValid("0123456789a"))
        #expect(ShowID.isValid("0123456789ab"))
    }

    @Test func makeIsNilForABadAddress() {
        #expect(ShowID.make(feedUrl: "nope") == nil)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ShowIDTests 2>&1 | tail -20`
Expected: compile error `cannot find 'ShowID' in scope`.

- [ ] **Step 3: Write `Sources/PotterwatchCore/ShowID.swift`**

```swift
import CryptoKit
import Foundation

public enum ShowID {
    /// Lower-case scheme and host, no fragment, no trailing slash. Nil unless http or https.
    public static func normalize(_ feedUrl: String) -> String? {
        let trimmed = feedUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(),
              !host.isEmpty
        else { return nil }
        components.scheme = scheme
        components.host = host
        components.fragment = nil
        guard var text = components.string else { return nil }
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    /// The first 12 hex characters of the SHA-256 of the normalised address.
    public static func make(feedUrl: String) -> String? {
        guard let normalized = normalize(feedUrl) else { return nil }
        let digest = SHA256.hash(data: Data(normalized.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(12))
    }

    /// True for exactly 12 characters from 0-9 and a-f. Guards file names built from an id.
    public static func isValid(_ id: String) -> Bool {
        id.count == 12 && id.allSatisfy { "0123456789abcdef".contains($0) }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ShowIDTests 2>&1 | tail -20`
Expected: `Test run with 9 tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCore/ShowID.swift Tests/PotterwatchCoreTests/ShowIDTests.swift
git commit -m "feat(core): show id from the normalised feed address"
```

---

### Task 3: Folder and card store

**Files:**
- Create: `Sources/PotterwatchCore/CardStore.swift`
- Test: `Tests/PotterwatchCoreTests/CardStoreTests.swift`

**Interfaces:**
- Consumes: `ShowCard`, `ShowState`, `PotterwatchJSON` (Task 1); `ShowID.isValid` (Task 2).
- Produces:
  - `struct PotterwatchFolder { let root: URL; init(root: URL); var shows: URL; var state: URL }`
  - macOS only: `PotterwatchFolder.resolve(environment: [String: String] = ProcessInfo.processInfo.environment, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> PotterwatchFolder`. `POTTERWATCH_DIR` wins; otherwise `<home>/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents`.
  - `enum CardProblem: Equatable { case unreadable(file: String, reason: String); case unknownVersion(file: String, version: Int) }` with `var file: String` and `var message: String`
  - `struct FolderUnavailable: Error, Equatable`
  - `struct InvalidShowID: Error, Equatable { let id: String }`
  - `struct CardStore { init(folder: PotterwatchFolder); var isAvailable: Bool }` with:
    - `func loadCards() throws -> (cards: [ShowCard], problems: [CardProblem])` (throws `FolderUnavailable` when the root folder does not exist; cards sorted by file name)
    - `func loadStates() throws -> (states: [ShowState], problems: [CardProblem])`
    - `func card(id: String) -> ShowCard?`
    - `func state(id: String) -> ShowState?`
    - `func write(_ card: ShowCard) throws`
    - `func write(_ state: ShowState) throws`
    - `func removeCard(id: String) throws -> Bool` (false when there was no such card)

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchCoreTests/CardStoreTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct CardStoreTests {
    private func makeStore() throws -> CardStore {
        CardStore(folder: PotterwatchFolder(root: try tempFolder()))
    }

    private func card(_ id: String, title: String = "A") -> ShowCard {
        ShowCard(id: id, feedUrl: "https://example.com/\(id).xml", title: title,
                 addedAt: date("2026-12-01T00:00:00Z"), addedBy: .agent)
    }

    @Test func emptyFolderHasNoCards() throws {
        let store = try makeStore()
        let result = try store.loadCards()
        #expect(result.cards.isEmpty)
        #expect(result.problems.isEmpty)
    }

    @Test func missingRootThrowsFolderUnavailable() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("potterwatch-missing-\(UUID().uuidString)")
        let store = CardStore(folder: PotterwatchFolder(root: missing))
        #expect(!store.isAvailable)
        #expect(throws: FolderUnavailable()) { _ = try store.loadCards() }
    }

    @Test func writeThenLoadReturnsTheCard() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa", title: "First"))
        try store.write(card("bbbbbbbbbbbb", title: "Second"))
        let result = try store.loadCards()
        #expect(result.cards.map(\.title) == ["First", "Second"])
        #expect(store.card(id: "bbbbbbbbbbbb")?.title == "Second")
        #expect(store.card(id: "cccccccccccc") == nil)
    }

    @Test func cardFileIsNamedAfterTheIdInsideShows() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa"))
        let path = store.folder.shows.appendingPathComponent("aaaaaaaaaaaa.json").path
        #expect(FileManager.default.fileExists(atPath: path))
    }

    @Test func writingTwiceReplacesTheCard() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa", title: "Old"))
        try store.write(card("aaaaaaaaaaaa", title: "New"))
        #expect(try store.loadCards().cards.map(\.title) == ["New"])
    }

    @Test func writeRejectsAnIdThatIsNotTwelveHexCharacters() throws {
        let store = try makeStore()
        #expect(throws: InvalidShowID(id: "../escape")) {
            try store.write(card("../escape"))
        }
    }

    @Test func removeDeletesTheCardAndReportsWhetherItExisted() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa"))
        #expect(try store.removeCard(id: "aaaaaaaaaaaa") == true)
        #expect(try store.removeCard(id: "aaaaaaaaaaaa") == false)
        #expect(try store.loadCards().cards.isEmpty)
    }

    @Test func damagedAndUnknownVersionFilesAreSkippedAndReported() throws {
        let store = try makeStore()
        try store.write(card("aaaaaaaaaaaa", title: "Good"))
        try Data("{ not json".utf8)
            .write(to: store.folder.shows.appendingPathComponent("bbbbbbbbbbbb.json"))
        try Data(#"{"v": 2, "id": "cccccccccccc"}"#.utf8)
            .write(to: store.folder.shows.appendingPathComponent("cccccccccccc.json"))
        try Data("ignore me".utf8)
            .write(to: store.folder.shows.appendingPathComponent("notes.txt"))

        let result = try store.loadCards()
        #expect(result.cards.map(\.title) == ["Good"])
        #expect(result.problems.count == 2)
        #expect(result.problems.contains(.unknownVersion(file: "cccccccccccc.json", version: 2)))
        #expect(result.problems.contains { problem in
            if case .unreadable(let file, _) = problem { return file == "bbbbbbbbbbbb.json" }
            return false
        })
        #expect(result.problems.map(\.file).sorted() == ["bbbbbbbbbbbb.json", "cccccccccccc.json"])
    }

    @Test func statesRoundTrip() throws {
        let store = try makeStore()
        let state = ShowState(
            showId: "aaaaaaaaaaaa", sort: .oldestFirst, unplayedOnly: true,
            episodes: [EpisodeState(guid: "g1", title: "One", positionSec: 42)]
        )
        try store.write(state)
        #expect(try store.loadStates().states == [state])
        #expect(store.state(id: "aaaaaaaaaaaa") == state)
        #expect(FileManager.default.fileExists(
            atPath: store.folder.state.appendingPathComponent("aaaaaaaaaaaa.json").path))
    }

    #if os(macOS)
    @Test func resolveUsesTheOverrideWhenSet() {
        let folder = PotterwatchFolder.resolve(
            environment: ["POTTERWATCH_DIR": "/tmp/pw-override"],
            home: URL(fileURLWithPath: "/home/someone")
        )
        #expect(folder.root.path == "/tmp/pw-override")
    }

    @Test func resolveFallsBackToTheICloudFolder() {
        let folder = PotterwatchFolder.resolve(
            environment: [:], home: URL(fileURLWithPath: "/home/someone")
        )
        #expect(folder.root.path ==
            "/home/someone/Library/Mobile Documents/iCloud~app~potterwatch~player/Documents")
    }
    #endif
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CardStoreTests 2>&1 | tail -20`
Expected: compile error `cannot find 'CardStore' in scope`.

- [ ] **Step 3: Write `Sources/PotterwatchCore/CardStore.swift`**

```swift
import Foundation

/// The folder that holds `shows/` and `state/`. On the Mac it lives in iCloud Drive.
public struct PotterwatchFolder: Equatable, Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var shows: URL { root.appendingPathComponent("shows", isDirectory: true) }
    public var state: URL { root.appendingPathComponent("state", isDirectory: true) }

    #if os(macOS)
    public static let iCloudRelativePath =
        "Library/Mobile Documents/iCloud~app~potterwatch~player/Documents"

    /// `POTTERWATCH_DIR` wins. Otherwise the app's iCloud Drive folder under `home`.
    public static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> PotterwatchFolder {
        if let override = environment["POTTERWATCH_DIR"], !override.isEmpty {
            return PotterwatchFolder(root: URL(fileURLWithPath: override, isDirectory: true))
        }
        return PotterwatchFolder(
            root: home.appendingPathComponent(iCloudRelativePath, isDirectory: true))
    }
    #endif
}

/// A file in `shows/` or `state/` that could not be used. The rest of the folder still loads.
public enum CardProblem: Equatable, Sendable {
    case unreadable(file: String, reason: String)
    case unknownVersion(file: String, version: Int)

    public var file: String {
        switch self {
        case .unreadable(let file, _): return file
        case .unknownVersion(let file, _): return file
        }
    }

    public var message: String {
        switch self {
        case .unreadable(let file, let reason): return "\(file): cannot be read (\(reason))"
        case .unknownVersion(let file, let version): return "\(file): unknown version \(version)"
        }
    }
}

/// The root folder does not exist, for example because the app never ran on the phone.
public struct FolderUnavailable: Error, Equatable, Sendable {
    public init() {}
}

public struct InvalidShowID: Error, Equatable, Sendable {
    public let id: String
    public init(id: String) { self.id = id }
}

private struct VersionProbe: Decodable {
    let v: Int
}

public struct CardStore: Sendable {
    public let folder: PotterwatchFolder

    public init(folder: PotterwatchFolder) {
        self.folder = folder
    }

    public var isAvailable: Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: folder.root.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    // MARK: Reading

    public func loadCards() throws -> (cards: [ShowCard], problems: [CardProblem]) {
        let (items, problems) = try load(ShowCard.self, from: folder.shows)
        return (items, problems)
    }

    public func loadStates() throws -> (states: [ShowState], problems: [CardProblem]) {
        let (items, problems) = try load(ShowState.self, from: folder.state)
        return (items, problems)
    }

    public func card(id: String) -> ShowCard? {
        guard ShowID.isValid(id) else { return nil }
        return readOne(ShowCard.self, at: folder.shows.appendingPathComponent("\(id).json"))
    }

    public func state(id: String) -> ShowState? {
        guard ShowID.isValid(id) else { return nil }
        return readOne(ShowState.self, at: folder.state.appendingPathComponent("\(id).json"))
    }

    private func readOne<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = PotterwatchJSON.decoder()
        guard let probe = try? decoder.decode(VersionProbe.self, from: data), probe.v == 1
        else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    private func load<T: Decodable>(
        _ type: T.Type, from directory: URL
    ) throws -> ([T], [CardProblem]) {
        guard isAvailable else { throw FolderUnavailable() }
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
            .sorted()
        let decoder = PotterwatchJSON.decoder()
        var items: [T] = []
        var problems: [CardProblem] = []
        for name in names {
            let url = directory.appendingPathComponent(name)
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
    /// so a reader (or iCloud) never sees half a file.
    private func coordinatedWrite(_ data: Data, into directory: URL, name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url, options: .forReplacing, error: &coordinationError
        ) { target in
            do { try data.write(to: target, options: .atomic) } catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter CardStoreTests 2>&1 | tail -20`
Expected: `Test run with 11 tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCore/CardStore.swift Tests/PotterwatchCoreTests/CardStoreTests.swift
git commit -m "feat(core): card store with one file per show"
```

---

### Task 4: Feed parser

**Files:**
- Create: `Sources/PotterwatchCore/DurationParser.swift`
- Create: `Sources/PotterwatchCore/FeedParser.swift`
- Create: `Tests/PotterwatchCoreTests/Fixtures/basic.xml`
- Create: `Tests/PotterwatchCoreTests/Fixtures/quirks.xml`
- Create: `Tests/PotterwatchCoreTests/Fixtures/moved.xml`
- Create: `Tests/PotterwatchCoreTests/Fixtures/broken.xml`
- Create: `Tests/PotterwatchCoreTests/Fixtures/notfeed.html`
- Create: `Tests/PotterwatchCoreTests/Fixtures/real/` (two downloaded feeds)
- Test: `Tests/PotterwatchCoreTests/FeedParserTests.swift`

**Interfaces:**
- Consumes: nothing from earlier tasks (uses `fixture` and `date` from Task 1's `Support.swift`).
- Produces:
  - `DurationParser.seconds(from raw: String) -> Int?`
  - `struct FeedEpisode { guid, title, publishedAt?, audioUrl, audioType?, audioBytes?, durationSec?, episodeType?, episodeNumber?, seasonNumber?, artworkUrl?, summary? }` (all `String` or `Int` or `Date`)
  - `struct FeedShow { title, author?, artworkUrl?, newFeedUrl?, isSerial: Bool, episodes: [FeedEpisode] }` (episodes in feed order)
  - `enum FeedError: Error, Equatable { case notAFeed; case malformed(String) }`
  - `FeedParser.parse(_ data: Data) throws -> FeedShow`

- [ ] **Step 1: Write the fixtures**

`Tests/PotterwatchCoreTests/Fixtures/basic.xml`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>Model Talk</title>
    <itunes:author>Example Media</itunes:author>
    <itunes:image href="https://example.com/cover.jpg"/>
    <itunes:type>episodic</itunes:type>
    <image>
      <url>https://example.com/fallback.jpg</url>
      <title>Model Talk image</title>
    </image>
    <item>
      <title>Agents that write their own tools</title>
      <guid isPermaLink="false">ep-214</guid>
      <pubDate>Thu, 03 Dec 2026 10:00:00 +0000</pubDate>
      <enclosure url="https://example.com/audio/214.mp3" type="audio/mpeg" length="50000000"/>
      <itunes:duration>3120</itunes:duration>
      <itunes:episodeType>full</itunes:episodeType>
      <itunes:episode>214</itunes:episode>
      <itunes:season>3</itunes:season>
      <description><![CDATA[<p>Tools that <b>build</b> tools.</p>]]></description>
    </item>
    <item>
      <title>Small models keep winning</title>
      <guid>ep-213</guid>
      <pubDate>Thu, 26 Nov 2026 10:00:00 +0000</pubDate>
      <enclosure url="https://example.com/audio/213.mp3" type="audio/mpeg" length="52000000"/>
      <itunes:duration>54:20</itunes:duration>
    </item>
  </channel>
</rss>
```

`Tests/PotterwatchCoreTests/Fixtures/quirks.xml`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>硅谷早知道</title>
    <image>
      <url>https://example.cn/fallback.jpg</url>
    </image>
    <item>
      <title>芯片战争：谁来建下一座晶圆厂</title>
      <pubDate>Wed, 25 Nov 2026 08:30:00 GMT</pubDate>
      <enclosure url="https://example.cn/audio/88.m4a" type="audio/x-m4a" length="61000000"/>
      <itunes:duration>1:02:03</itunes:duration>
      <itunes:image href="https://example.cn/ep88.jpg"/>
    </item>
    <item>
      <title>Coming soon</title>
      <guid>trailer-1</guid>
      <pubDate>Mon, 2 Nov 2026 08:30:00 +0800</pubDate>
      <enclosure url="https://example.cn/audio/trailer.mp3" type="audio/mpeg" length="900000"/>
      <itunes:duration>90</itunes:duration>
      <itunes:episodeType>trailer</itunes:episodeType>
    </item>
    <item>
      <title>A blog post with no audio</title>
      <guid>post-1</guid>
      <pubDate>Sun, 01 Nov 2026 08:30:00 +0000</pubDate>
    </item>
    <item>
      <title>No date and no duration</title>
      <guid>ep-undated</guid>
      <enclosure url="https://example.cn/audio/undated.mp3" type="audio/mpeg"/>
    </item>
  </channel>
</rss>
```

`Tests/PotterwatchCoreTests/Fixtures/moved.xml`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>The Long Build</title>
    <itunes:new-feed-url>https://new.example.com/long-build.xml</itunes:new-feed-url>
    <itunes:type>Serial</itunes:type>
    <item>
      <title>Chapter one</title>
      <guid>lb-1</guid>
      <pubDate>Sat, 28 Nov 2026 12:00:00 +0000</pubDate>
      <enclosure url="https://new.example.com/audio/1.mp3" type="audio/mpeg" length="40000000"/>
      <itunes:duration>2400</itunes:duration>
    </item>
  </channel>
</rss>
```

`Tests/PotterwatchCoreTests/Fixtures/broken.xml` (cut off on purpose; no closing tags):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
  <channel>
    <title>Broken</title>
    <item>
      <title>Half an epi
```

`Tests/PotterwatchCoreTests/Fixtures/notfeed.html`:

```html
<html><head><title>Not a feed</title></head><body><p>Hello</p></body></html>
```

- [ ] **Step 2: Download two real feeds as fixtures**

```bash
mkdir -p Tests/PotterwatchCoreTests/Fixtures/real
cd Tests/PotterwatchCoreTests/Fixtures/real
curl -sL --max-time 60 -A "Potterwatch/1.0" -o the-daily.xml "https://feeds.simplecast.com/54nAGcIl"
curl -sL --max-time 60 -A "Potterwatch/1.0" -o planet-money.xml "https://feeds.npr.org/510289/podcast.xml"
grep -c "<item" the-daily.xml planet-money.xml
cd -
```

Expected: each file prints a count above 0.

If an address no longer answers with a feed, find the show's current address through Apple's public directory and download that instead:

```bash
curl -s "https://itunes.apple.com/search?media=podcast&entity=podcast&limit=1&term=planet+money" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["results"][0]["feedUrl"])'
```

Any two large, well-known public feeds are acceptable; keep the two file names unique and note any substitution in the commit message.

- [ ] **Step 3: Write the failing test**

`Tests/PotterwatchCoreTests/FeedParserTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct DurationParserTests {
    @Test func parsesPlainSeconds() {
        #expect(DurationParser.seconds(from: "3260") == 3260)
        #expect(DurationParser.seconds(from: " 90 ") == 90)
        #expect(DurationParser.seconds(from: "3260.7") == 3260)
    }

    @Test func parsesClockForms() {
        #expect(DurationParser.seconds(from: "54:20") == 3260)
        #expect(DurationParser.seconds(from: "1:02:03") == 3723)
        #expect(DurationParser.seconds(from: "00:00:45") == 45)
    }

    @Test func rejectsGarbage() {
        #expect(DurationParser.seconds(from: "") == nil)
        #expect(DurationParser.seconds(from: "abc") == nil)
        #expect(DurationParser.seconds(from: "1:2:3:4") == nil)
        #expect(DurationParser.seconds(from: "-5") == nil)
    }
}

@Suite struct FeedParserTests {
    @Test func parsesShowFields() throws {
        let show = try FeedParser.parse(fixture("basic.xml"))
        #expect(show.title == "Model Talk")
        #expect(show.author == "Example Media")
        #expect(show.artworkUrl == "https://example.com/cover.jpg")
        #expect(show.newFeedUrl == nil)
        #expect(show.isSerial == false)
        #expect(show.episodes.count == 2)
    }

    @Test func parsesEpisodeFields() throws {
        let episode = try FeedParser.parse(fixture("basic.xml")).episodes[0]
        #expect(episode.guid == "ep-214")
        #expect(episode.title == "Agents that write their own tools")
        #expect(episode.publishedAt == date("2026-12-03T10:00:00Z"))
        #expect(episode.audioUrl == "https://example.com/audio/214.mp3")
        #expect(episode.audioType == "audio/mpeg")
        #expect(episode.audioBytes == 50_000_000)
        #expect(episode.durationSec == 3120)
        #expect(episode.episodeType == "full")
        #expect(episode.episodeNumber == 214)
        #expect(episode.seasonNumber == 3)
        #expect(episode.summary == "Tools that build tools.")
    }

    @Test func parsesClockDurationAndKeepsFeedOrder() throws {
        let episodes = try FeedParser.parse(fixture("basic.xml")).episodes
        #expect(episodes.map(\.guid) == ["ep-214", "ep-213"])
        #expect(episodes[1].durationSec == 3260)
        #expect(episodes[1].episodeType == nil)
    }

    @Test func fallsBackToTheChannelImageUrl() throws {
        let show = try FeedParser.parse(fixture("quirks.xml"))
        #expect(show.title == "硅谷早知道")
        #expect(show.artworkUrl == "https://example.cn/fallback.jpg")
        #expect(show.author == nil)
    }

    @Test func usesTheAudioAddressWhenThereIsNoGuid() throws {
        let episode = try FeedParser.parse(fixture("quirks.xml")).episodes[0]
        #expect(episode.guid == "https://example.cn/audio/88.m4a")
        #expect(episode.title == "芯片战争：谁来建下一座晶圆厂")
        #expect(episode.durationSec == 3723)
        #expect(episode.publishedAt == date("2026-11-25T08:30:00Z"))
        #expect(episode.artworkUrl == "https://example.cn/ep88.jpg")
    }

    @Test func readsTrailersAndOffsetDates() throws {
        let episode = try FeedParser.parse(fixture("quirks.xml")).episodes[1]
        #expect(episode.guid == "trailer-1")
        #expect(episode.episodeType == "trailer")
        #expect(episode.durationSec == 90)
        #expect(episode.publishedAt == date("2026-11-02T00:30:00Z"))
    }

    @Test func skipsItemsWithoutAudioAndToleratesMissingFields() throws {
        let episodes = try FeedParser.parse(fixture("quirks.xml")).episodes
        #expect(episodes.map(\.guid) ==
            ["https://example.cn/audio/88.m4a", "trailer-1", "ep-undated"])
        #expect(episodes[2].publishedAt == nil)
        #expect(episodes[2].durationSec == nil)
        #expect(episodes[2].audioBytes == nil)
    }

    @Test func readsMovedAddressAndSerialType() throws {
        let show = try FeedParser.parse(fixture("moved.xml"))
        #expect(show.newFeedUrl == "https://new.example.com/long-build.xml")
        #expect(show.isSerial == true)
    }

    @Test func brokenXmlIsMalformed() throws {
        let data = try fixture("broken.xml")
        #expect {
            try FeedParser.parse(data)
        } throws: { error in
            if case FeedError.malformed = error { return true }
            return false
        }
    }

    @Test func aWebPageIsNotAFeed() throws {
        let data = try fixture("notfeed.html")
        #expect(throws: FeedError.notAFeed) { try FeedParser.parse(data) }
        #expect(throws: FeedError.notAFeed) { try FeedParser.parse(Data("hello".utf8)) }
    }

    @Test func parsesTwoThousandFiveHundredEpisodesQuickly() throws {
        var xml = "<?xml version=\"1.0\"?><rss version=\"2.0\"><channel><title>Big</title>"
        for index in 0..<2500 {
            xml += "<item><title>Episode \(index)</title><guid>big-\(index)</guid>"
            xml += "<enclosure url=\"https://example.com/\(index).mp3\" type=\"audio/mpeg\"/></item>"
        }
        xml += "</channel></rss>"
        let data = Data(xml.utf8)
        var count = 0
        let elapsed = try ContinuousClock().measure {
            count = try FeedParser.parse(data).episodes.count
        }
        #expect(count == 2500)
        #expect(elapsed < .seconds(5))
    }

    @Test func parsesTheSavedRealFeeds() throws {
        let fixtures = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let real = fixtures.appendingPathComponent("real")
        let files = try FileManager.default.contentsOfDirectory(atPath: real.path)
            .filter { $0.hasSuffix(".xml") }
        #expect(files.count >= 2)
        for file in files {
            let show = try FeedParser.parse(Data(contentsOf: real.appendingPathComponent(file)))
            #expect(!show.title.isEmpty, "\(file): empty show title")
            #expect(!show.episodes.isEmpty, "\(file): no episodes")
            #expect(show.episodes.allSatisfy { !$0.guid.isEmpty && !$0.audioUrl.isEmpty },
                    "\(file): an episode has no guid or no audio address")
            let dated = show.episodes.filter { $0.publishedAt != nil }.count
            #expect(dated * 10 >= show.episodes.count * 9, "\(file): fewer than 90% of dates parsed")
            #expect(Set(show.episodes.map(\.guid)).count == show.episodes.count,
                    "\(file): duplicate guids")
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it fails**

Run: `swift test --filter "DurationParserTests|FeedParserTests" 2>&1 | tail -20`
Expected: compile error `cannot find 'DurationParser' in scope`.

- [ ] **Step 5: Write `Sources/PotterwatchCore/DurationParser.swift`**

```swift
import Foundation

public enum DurationParser {
    /// Accepts `3260`, `3260.7`, `54:20`, `1:02:03`. Nil for anything else.
    public static func seconds(from raw: String) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 3 else { return nil }
        var total = 0.0
        for part in parts {
            guard let number = Double(part), number >= 0 else { return nil }
            total = total * 60 + number
        }
        return Int(total)
    }
}
```

- [ ] **Step 6: Write `Sources/PotterwatchCore/FeedParser.swift`**

```swift
import Foundation

public struct FeedEpisode: Equatable, Sendable {
    public var guid: String
    public var title: String
    public var publishedAt: Date?
    public var audioUrl: String
    public var audioType: String?
    public var audioBytes: Int?
    public var durationSec: Int?
    public var episodeType: String?
    public var episodeNumber: Int?
    public var seasonNumber: Int?
    public var artworkUrl: String?
    public var summary: String?

    public init(
        guid: String,
        title: String,
        publishedAt: Date? = nil,
        audioUrl: String,
        audioType: String? = nil,
        audioBytes: Int? = nil,
        durationSec: Int? = nil,
        episodeType: String? = nil,
        episodeNumber: Int? = nil,
        seasonNumber: Int? = nil,
        artworkUrl: String? = nil,
        summary: String? = nil
    ) {
        self.guid = guid
        self.title = title
        self.publishedAt = publishedAt
        self.audioUrl = audioUrl
        self.audioType = audioType
        self.audioBytes = audioBytes
        self.durationSec = durationSec
        self.episodeType = episodeType
        self.episodeNumber = episodeNumber
        self.seasonNumber = seasonNumber
        self.artworkUrl = artworkUrl
        self.summary = summary
    }
}

public struct FeedShow: Equatable, Sendable {
    public var title: String
    public var author: String?
    public var artworkUrl: String?
    public var newFeedUrl: String?
    public var isSerial: Bool
    /// In the order the feed lists them.
    public var episodes: [FeedEpisode]

    public init(
        title: String,
        author: String? = nil,
        artworkUrl: String? = nil,
        newFeedUrl: String? = nil,
        isSerial: Bool = false,
        episodes: [FeedEpisode] = []
    ) {
        self.title = title
        self.author = author
        self.artworkUrl = artworkUrl
        self.newFeedUrl = newFeedUrl
        self.isSerial = isSerial
        self.episodes = episodes
    }
}

public enum FeedError: Error, Equatable, Sendable {
    /// The data has no `<channel>`: a web page, an error page, or empty.
    case notAFeed
    /// The data is a feed but the XML is broken.
    case malformed(String)
}

public enum FeedParser {
    public static func parse(_ data: Data) throws -> FeedShow {
        let delegate = FeedDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        let finished = parser.parse()
        guard delegate.sawChannel else { throw FeedError.notAFeed }
        guard finished else {
            throw FeedError.malformed(parser.parserError?.localizedDescription ?? "unknown XML error")
        }
        return delegate.show
    }
}

/// Turns the HTML of a description into one line of plain text.
enum PlainText {
    static func fromHTML(_ html: String, limit: Int = 500) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let entities = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "),
        ]
        for (entity, character) in entities {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > limit ? String(text.prefix(limit)) : text
    }
}

private final class FeedDelegate: NSObject, XMLParserDelegate {
    var show = FeedShow(title: "")
    var sawChannel = false

    private struct PartialItem {
        var guid = ""
        var title = ""
        var pubDate = ""
        var audioUrl = ""
        var audioType: String?
        var audioBytes: Int?
        var duration = ""
        var episodeType = ""
        var episodeNumber = ""
        var seasonNumber = ""
        var artworkUrl: String?
        var description = ""
        var summary = ""
    }

    private var path: [String] = []
    private var text = ""
    private var item: PartialItem?
    private let dateFormatters: [DateFormatter] = [
        "EEE, dd MMM yyyy HH:mm:ss Z",
        "EEE, dd MMM yyyy HH:mm:ss zzz",
        "dd MMM yyyy HH:mm:ss Z",
        "EEE, dd MMM yyyy HH:mm Z",
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = format
        return formatter
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
        qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]
    ) {
        path.append(elementName)
        text = ""
        switch elementName {
        case "channel":
            sawChannel = true
        case "item":
            item = PartialItem()
        case "enclosure":
            if item != nil, item?.audioUrl.isEmpty == true, let url = attributeDict["url"] {
                item?.audioUrl = url
                item?.audioType = attributeDict["type"]
                item?.audioBytes = attributeDict["length"].flatMap { Int($0) }
            }
        case "itunes:image":
            if let href = attributeDict["href"] {
                if item != nil { item?.artworkUrl = href } else { show.artworkUrl = href }
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(
        _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = path.dropLast().last
        if item != nil {
            switch elementName {
            case "title" where parent == "item": item?.title = value
            case "guid": item?.guid = value
            case "pubDate": item?.pubDate = value
            case "itunes:duration": item?.duration = value
            case "itunes:episodeType": item?.episodeType = value
            case "itunes:episode": item?.episodeNumber = value
            case "itunes:season": item?.seasonNumber = value
            case "description": item?.description = value
            case "itunes:summary": item?.summary = value
            case "item": finishItem()
            default: break
            }
        } else if parent == "channel" {
            switch elementName {
            case "title": show.title = value
            case "itunes:author": show.author = value.isEmpty ? nil : value
            case "itunes:new-feed-url": show.newFeedUrl = value.isEmpty ? nil : value
            case "itunes:type": show.isSerial = value.lowercased() == "serial"
            default: break
            }
        } else if elementName == "url", parent == "image", show.artworkUrl == nil, !value.isEmpty {
            show.artworkUrl = value
        }
        path.removeLast()
        text = ""
    }

    private func finishItem() {
        defer { item = nil }
        guard let item, !item.audioUrl.isEmpty else { return }
        let rawSummary = item.description.isEmpty ? item.summary : item.description
        let summary = PlainText.fromHTML(rawSummary)
        show.episodes.append(FeedEpisode(
            guid: item.guid.isEmpty ? item.audioUrl : item.guid,
            title: item.title,
            publishedAt: parseDate(item.pubDate),
            audioUrl: item.audioUrl,
            audioType: item.audioType,
            audioBytes: item.audioBytes,
            durationSec: DurationParser.seconds(from: item.duration),
            episodeType: item.episodeType.isEmpty ? nil : item.episodeType.lowercased(),
            episodeNumber: Int(item.episodeNumber),
            seasonNumber: Int(item.seasonNumber),
            artworkUrl: item.artworkUrl,
            summary: summary.isEmpty ? nil : summary
        ))
    }

    private func parseDate(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        for formatter in dateFormatters {
            if let date = formatter.date(from: raw) { return date }
        }
        return nil
    }
}
```

- [ ] **Step 7: Run the test to verify it passes**

Run: `swift test --filter "DurationParserTests|FeedParserTests" 2>&1 | tail -30`
Expected: `Test run with 15 tests passed`.

If `parsesTheSavedRealFeeds` fails, read the failure message. It names the file and what is wrong. Fix the parser for the general case the real feed shows (for example a date format that is missing from `dateFormatters`), add a small case for it to `quirks.xml` with its own assertion, and run again. Do not weaken the assertions and do not special-case a show by name.

- [ ] **Step 8: Commit**

```bash
git add Sources/PotterwatchCore/DurationParser.swift Sources/PotterwatchCore/FeedParser.swift Tests/PotterwatchCoreTests
git commit -m "feat(core): feed parser with saved-feed tests"
```

---

### Task 5: Short-preview rule and plays-next rule

**Files:**
- Create: `Sources/PotterwatchCore/Rules.swift`
- Test: `Tests/PotterwatchCoreTests/RulesTests.swift`

**Interfaces:**
- Consumes: `SortOrder` (Task 1).
- Produces:
  - `PreviewRule.shortLimitSec: Int` (300)
  - `PreviewRule.isShortPreview(episodeType: String?, durationSec: Int?) -> Bool`
  - `struct PlayNextCandidate { guid: String; publishedAt: Date?; isShortPreview: Bool; isFinished: Bool }`
  - `PlayNext.ordered(_ episodes: [PlayNextCandidate], by sort: SortOrder) -> [PlayNextCandidate]`
  - `PlayNext.next(after currentGuid: String, in episodes: [PlayNextCandidate], sort: SortOrder, unplayedOnly: Bool, hidePreviews: Bool) -> String?`

The `episodes` argument is always every episode of one show, in feed order. The rule can never return an episode of another show because it never sees one.

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchCoreTests/RulesTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct PreviewRuleTests {
    @Test func trailersAreShortPreviewsWhateverTheirLength() {
        #expect(PreviewRule.isShortPreview(episodeType: "trailer", durationSec: 3600))
        #expect(PreviewRule.isShortPreview(episodeType: "Trailer", durationSec: nil))
    }

    @Test func episodesUnderFiveMinutesAreShortPreviews() {
        #expect(PreviewRule.isShortPreview(episodeType: nil, durationSec: 299))
        #expect(PreviewRule.isShortPreview(episodeType: "full", durationSec: 90))
    }

    @Test func fiveMinutesOrMoreIsANormalEpisode() {
        #expect(!PreviewRule.isShortPreview(episodeType: nil, durationSec: 300))
        #expect(!PreviewRule.isShortPreview(episodeType: "bonus", durationSec: 3000))
    }

    @Test func unknownOrZeroLengthIsNotAShortPreview() {
        #expect(!PreviewRule.isShortPreview(episodeType: nil, durationSec: nil))
        #expect(!PreviewRule.isShortPreview(episodeType: "full", durationSec: 0))
    }
}

@Suite struct PlayNextTests {
    /// Feed order is newest first: e4 (newest), e3, e2, e1 (oldest).
    private func show(
        finished: Set<String> = [], previews: Set<String> = []
    ) -> [PlayNextCandidate] {
        let days = ["e4": 4, "e3": 3, "e2": 2, "e1": 1]
        return ["e4", "e3", "e2", "e1"].map { guid in
            PlayNextCandidate(
                guid: guid,
                publishedAt: Date(timeIntervalSince1970: Double(days[guid]!) * 86_400),
                isShortPreview: previews.contains(guid),
                isFinished: finished.contains(guid)
            )
        }
    }

    @Test func newestFirstGoesDownToTheOlderEpisode() {
        let next = PlayNext.next(after: "e3", in: show(), sort: .newestFirst,
                                 unplayedOnly: false, hidePreviews: false)
        #expect(next == "e2")
    }

    @Test func oldestFirstGoesDownToTheNewerEpisode() {
        let next = PlayNext.next(after: "e3", in: show(), sort: .oldestFirst,
                                 unplayedOnly: false, hidePreviews: false)
        #expect(next == "e4")
    }

    @Test func stopsAfterTheLastRow() {
        #expect(PlayNext.next(after: "e1", in: show(), sort: .newestFirst,
                              unplayedOnly: false, hidePreviews: false) == nil)
        #expect(PlayNext.next(after: "e4", in: show(), sort: .oldestFirst,
                              unplayedOnly: false, hidePreviews: false) == nil)
    }

    @Test func unplayedOnlySkipsFinishedEpisodes() {
        let next = PlayNext.next(after: "e4", in: show(finished: ["e3", "e2"]),
                                 sort: .newestFirst, unplayedOnly: true, hidePreviews: false)
        #expect(next == "e1")
    }

    @Test func finishedEpisodesStillPlayWhenTheFilterIsOff() {
        let next = PlayNext.next(after: "e4", in: show(finished: ["e3"]),
                                 sort: .newestFirst, unplayedOnly: false, hidePreviews: false)
        #expect(next == "e3")
    }

    @Test func hidePreviewsSkipsShortPreviews() {
        let next = PlayNext.next(after: "e4", in: show(previews: ["e3"]),
                                 sort: .newestFirst, unplayedOnly: false, hidePreviews: true)
        #expect(next == "e2")
    }

    @Test func theCurrentEpisodeMayItselfBeFinishedOrHidden() {
        let next = PlayNext.next(after: "e3", in: show(finished: ["e3"], previews: ["e3"]),
                                 sort: .newestFirst, unplayedOnly: true, hidePreviews: true)
        #expect(next == "e2")
    }

    @Test func nothingLeftAfterFiltersMeansStop() {
        let next = PlayNext.next(after: "e2", in: show(finished: ["e1"]),
                                 sort: .newestFirst, unplayedOnly: true, hidePreviews: false)
        #expect(next == nil)
    }

    @Test func unknownCurrentEpisodeMeansStop() {
        #expect(PlayNext.next(after: "nope", in: show(), sort: .newestFirst,
                              unplayedOnly: false, hidePreviews: false) == nil)
    }

    @Test func orderingsAreMirrorImages() {
        let newest = PlayNext.ordered(show(), by: .newestFirst).map(\.guid)
        let oldest = PlayNext.ordered(show(), by: .oldestFirst).map(\.guid)
        #expect(newest == ["e4", "e3", "e2", "e1"])
        #expect(oldest == ["e1", "e2", "e3", "e4"])
    }

    @Test func sameDateKeepsFeedOrderAndUndatedEpisodesCountAsOldest() {
        let sameDay = Date(timeIntervalSince1970: 86_400)
        let episodes = [
            PlayNextCandidate(guid: "a", publishedAt: sameDay, isShortPreview: false, isFinished: false),
            PlayNextCandidate(guid: "b", publishedAt: sameDay, isShortPreview: false, isFinished: false),
            PlayNextCandidate(guid: "undated", publishedAt: nil, isShortPreview: false, isFinished: false),
        ]
        #expect(PlayNext.ordered(episodes, by: .newestFirst).map(\.guid) == ["a", "b", "undated"])
        #expect(PlayNext.ordered(episodes, by: .oldestFirst).map(\.guid) == ["undated", "b", "a"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter "PreviewRuleTests|PlayNextTests" 2>&1 | tail -20`
Expected: compile error `cannot find 'PreviewRule' in scope`.

- [ ] **Step 3: Write `Sources/PotterwatchCore/Rules.swift`**

```swift
import Foundation

public enum PreviewRule {
    public static let shortLimitSec = 300

    /// A trailer, or an episode with a known length under five minutes.
    public static func isShortPreview(episodeType: String?, durationSec: Int?) -> Bool {
        if episodeType?.lowercased() == "trailer" { return true }
        if let durationSec, durationSec > 0, durationSec < shortLimitSec { return true }
        return false
    }
}

public struct PlayNextCandidate: Equatable, Sendable {
    public var guid: String
    public var publishedAt: Date?
    public var isShortPreview: Bool
    public var isFinished: Bool

    public init(guid: String, publishedAt: Date?, isShortPreview: Bool, isFinished: Bool) {
        self.guid = guid
        self.publishedAt = publishedAt
        self.isShortPreview = isShortPreview
        self.isFinished = isFinished
    }
}

public enum PlayNext {
    /// `episodes` is every episode of one show in feed order.
    /// Newest first: by date, newest on top; equal dates keep feed order; undated count as oldest.
    /// Oldest first is the exact mirror image.
    public static func ordered(
        _ episodes: [PlayNextCandidate], by sort: SortOrder
    ) -> [PlayNextCandidate] {
        let newestFirst = episodes.enumerated().sorted { left, right in
            let leftDate = left.element.publishedAt ?? .distantPast
            let rightDate = right.element.publishedAt ?? .distantPast
            if leftDate != rightDate { return leftDate > rightDate }
            return left.offset < right.offset
        }.map(\.element)
        return sort == .newestFirst ? newestFirst : Array(newestFirst.reversed())
    }

    /// The guid of the row below the current one, after sort and filters. Nil means stop.
    public static func next(
        after currentGuid: String,
        in episodes: [PlayNextCandidate],
        sort: SortOrder,
        unplayedOnly: Bool,
        hidePreviews: Bool
    ) -> String? {
        let list = ordered(episodes, by: sort)
        guard let index = list.firstIndex(where: { $0.guid == currentGuid }) else { return nil }
        for candidate in list[(index + 1)...] {
            if hidePreviews && candidate.isShortPreview { continue }
            if unplayedOnly && candidate.isFinished { continue }
            return candidate.guid
        }
        return nil
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter "PreviewRuleTests|PlayNextTests" 2>&1 | tail -20`
Expected: `Test run with 15 tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchCore/Rules.swift Tests/PotterwatchCoreTests/RulesTests.swift
git commit -m "feat(core): short-preview rule and plays-next rule"
```

---

### Task 6: HTTP transport and feed client

**Files:**
- Create: `Sources/PotterwatchCore/HTTPTransport.swift`
- Create: `Sources/PotterwatchCore/FeedClient.swift`
- Test: `Tests/PotterwatchCoreTests/FeedClientTests.swift`

**Interfaces:**
- Consumes: `FeedParser.parse`, `FeedShow`, `FeedError` (Task 4); `ShowID.normalize` (Task 2).
- Produces:
  - `struct HTTPResponse { status: Int; headers: [String: String]; body: Data; permanentRedirectUrl: String? }` (header names lower-case; `init(status:headers:body:permanentRedirectUrl:)` with `headers` defaulting to `[:]`, `body` to `Data()`, `permanentRedirectUrl` to `nil`)
  - `protocol HTTPTransport: Sendable { func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse }`
  - `struct URLSessionTransport: HTTPTransport { init() }` (real network, 20 s limit, follows redirects, reports the final address only when every redirect was permanent)
  - `struct ScriptedTransport: HTTPTransport { init(_ handler: @escaping @Sendable (String, [String: String]) throws -> HTTPResponse) }` (for tests, here and in later plans)
  - `struct FeedValidators: Codable, Equatable { etag: String?; lastModified: String?; init(etag: String? = nil, lastModified: String? = nil) }`
  - `enum FeedFetchResult: Equatable { case notModified; case fetched(show: FeedShow, validators: FeedValidators, movedTo: String?) }`
  - `enum FeedFetchError: Error, Equatable { case http(Int); case badUrl }`
  - `struct FeedClient { init(transport: any HTTPTransport); func fetch(feedUrl: String, validators: FeedValidators = FeedValidators()) async throws -> FeedFetchResult }`

- [ ] **Step 1: Write the failing test**

`Tests/PotterwatchCoreTests/FeedClientTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct FeedClientTests {
    @Test func fetchParsesTheFeedAndKeepsTheValidators() async throws {
        let body = try fixture("basic.xml")
        let client = FeedClient(transport: ScriptedTransport { url, headers in
            #expect(url == "https://example.com/feed.xml")
            #expect(headers["If-None-Match"] == nil)
            return HTTPResponse(
                status: 200,
                headers: ["etag": "\"abc\"", "last-modified": "Thu, 03 Dec 2026 10:00:00 GMT"],
                body: body
            )
        })
        let result = try await client.fetch(feedUrl: "https://example.com/feed.xml")
        guard case .fetched(let show, let validators, let movedTo) = result else {
            Issue.record("expected .fetched, got \(result)")
            return
        }
        #expect(show.title == "Model Talk")
        #expect(validators == FeedValidators(
            etag: "\"abc\"", lastModified: "Thu, 03 Dec 2026 10:00:00 GMT"))
        #expect(movedTo == nil)
    }

    @Test func sendsTheStoredValidatorsAndUnderstandsNotModified() async throws {
        let client = FeedClient(transport: ScriptedTransport { _, headers in
            #expect(headers["If-None-Match"] == "\"abc\"")
            #expect(headers["If-Modified-Since"] == "Thu, 03 Dec 2026 10:00:00 GMT")
            return HTTPResponse(status: 304)
        })
        let result = try await client.fetch(
            feedUrl: "https://example.com/feed.xml",
            validators: FeedValidators(
                etag: "\"abc\"", lastModified: "Thu, 03 Dec 2026 10:00:00 GMT")
        )
        #expect(result == .notModified)
    }

    @Test func aServerErrorThrowsItsStatus() async throws {
        let client = FeedClient(transport: ScriptedTransport { _, _ in HTTPResponse(status: 503) })
        await #expect(throws: FeedFetchError.http(503)) {
            _ = try await client.fetch(feedUrl: "https://example.com/feed.xml")
        }
    }

    @Test func aWebPageThrowsNotAFeed() async throws {
        let body = try fixture("notfeed.html")
        let client = FeedClient(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body)
        })
        await #expect(throws: FeedError.notAFeed) {
            _ = try await client.fetch(feedUrl: "https://example.com/feed.xml")
        }
    }

    @Test func reportsTheAddressFromTheFeedWhenItMoved() async throws {
        let body = try fixture("moved.xml")
        let client = FeedClient(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body)
        })
        let result = try await client.fetch(feedUrl: "https://old.example.com/long-build.xml")
        guard case .fetched(_, _, let movedTo) = result else {
            Issue.record("expected .fetched")
            return
        }
        #expect(movedTo == "https://new.example.com/long-build.xml")
    }

    @Test func reportsAPermanentRedirect() async throws {
        let body = try fixture("basic.xml")
        let client = FeedClient(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body,
                         permanentRedirectUrl: "https://cdn.example.com/feed.xml")
        })
        let result = try await client.fetch(feedUrl: "https://example.com/feed.xml")
        guard case .fetched(_, _, let movedTo) = result else {
            Issue.record("expected .fetched")
            return
        }
        #expect(movedTo == "https://cdn.example.com/feed.xml")
    }

    @Test func doesNotReportAMoveToTheSameAddress() async throws {
        let body = try fixture("moved.xml")
        let client = FeedClient(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body,
                         permanentRedirectUrl: "https://NEW.example.com/long-build.xml/")
        })
        let result = try await client.fetch(feedUrl: "https://new.example.com/long-build.xml")
        guard case .fetched(_, _, let movedTo) = result else {
            Issue.record("expected .fetched")
            return
        }
        #expect(movedTo == nil)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter FeedClientTests 2>&1 | tail -20`
Expected: compile error `cannot find 'FeedClient' in scope`.

- [ ] **Step 3: Write `Sources/PotterwatchCore/HTTPTransport.swift`**

```swift
import Foundation

public struct HTTPResponse: Sendable {
    public var status: Int
    /// Header names are lower-case.
    public var headers: [String: String]
    public var body: Data
    /// The final address, set only when every redirect on the way was permanent (301 or 308).
    public var permanentRedirectUrl: String?

    public init(
        status: Int,
        headers: [String: String] = [:],
        body: Data = Data(),
        permanentRedirectUrl: String? = nil
    ) {
        self.status = status
        self.headers = headers
        self.body = body
        self.permanentRedirectUrl = permanentRedirectUrl
    }
}

public protocol HTTPTransport: Sendable {
    func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse
}

/// A transport that answers from a closure. Tests use it instead of the network.
public struct ScriptedTransport: HTTPTransport {
    public typealias Handler = @Sendable (_ url: String, _ headers: [String: String]) throws -> HTTPResponse

    private let handler: Handler

    public init(_ handler: @escaping Handler) {
        self.handler = handler
    }

    public func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse {
        try handler(url, headers)
    }
}

/// The real network.
public struct URLSessionTransport: HTTPTransport {
    public init() {}

    public func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse {
        guard let target = URL(string: url) else { throw FeedFetchError.badUrl }
        var request = URLRequest(
            url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Potterwatch/1.0", forHTTPHeaderField: "User-Agent")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let tracker = RedirectTracker()
        let (data, response) = try await URLSession.shared.data(for: request, delegate: tracker)
        guard let http = response as? HTTPURLResponse else { throw FeedFetchError.http(0) }
        var lowered: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String {
                lowered[name.lowercased()] = value
            }
        }
        return HTTPResponse(
            status: http.statusCode, headers: lowered, body: data,
            permanentRedirectUrl: tracker.permanentUrl)
    }
}

private final class RedirectTracker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var allPermanent = true
    private var last: String?

    var permanentUrl: String? {
        lock.withLock { allPermanent ? last : nil }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        lock.withLock {
            if response.statusCode != 301 && response.statusCode != 308 { allPermanent = false }
            last = request.url?.absoluteString
        }
        return request
    }
}
```

- [ ] **Step 4: Write `Sources/PotterwatchCore/FeedClient.swift`**

```swift
import Foundation

/// What the server gave us last time, sent back so an unchanged feed costs one small request.
public struct FeedValidators: Codable, Equatable, Sendable {
    public var etag: String?
    public var lastModified: String?

    public init(etag: String? = nil, lastModified: String? = nil) {
        self.etag = etag
        self.lastModified = lastModified
    }
}

public enum FeedFetchResult: Equatable, Sendable {
    case notModified
    /// `movedTo` is the feed's new address when the feed or a permanent redirect names one.
    case fetched(show: FeedShow, validators: FeedValidators, movedTo: String?)
}

public enum FeedFetchError: Error, Equatable, Sendable {
    case http(Int)
    case badUrl
}

public struct FeedClient: Sendable {
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    public func fetch(
        feedUrl: String, validators: FeedValidators = FeedValidators()
    ) async throws -> FeedFetchResult {
        var headers: [String: String] = [:]
        if let etag = validators.etag { headers["If-None-Match"] = etag }
        if let lastModified = validators.lastModified { headers["If-Modified-Since"] = lastModified }

        let response = try await transport.get(feedUrl, headers: headers)
        if response.status == 304 { return .notModified }
        guard (200..<300).contains(response.status) else {
            throw FeedFetchError.http(response.status)
        }

        let show = try FeedParser.parse(response.body)
        let fresh = FeedValidators(
            etag: response.headers["etag"], lastModified: response.headers["last-modified"])
        return .fetched(
            show: show, validators: fresh,
            movedTo: movedAddress(from: feedUrl, show: show, response: response))
    }

    private func movedAddress(
        from feedUrl: String, show: FeedShow, response: HTTPResponse
    ) -> String? {
        let current = ShowID.normalize(feedUrl)
        for candidate in [show.newFeedUrl, response.permanentRedirectUrl] {
            guard let candidate, let normalized = ShowID.normalize(candidate) else { continue }
            if normalized != current { return candidate }
        }
        return nil
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter FeedClientTests 2>&1 | tail -20`
Expected: `Test run with 7 tests passed`.

- [ ] **Step 6: Commit**

```bash
git add Sources/PotterwatchCore/HTTPTransport.swift Sources/PotterwatchCore/FeedClient.swift Tests/PotterwatchCoreTests/FeedClientTests.swift
git commit -m "feat(core): feed client with conditional requests and move detection"
```

---

### Task 7: Directory search

**Files:**
- Create: `Sources/PotterwatchCore/DirectorySearch.swift`
- Create: `Tests/PotterwatchCoreTests/Fixtures/itunes-search.json`
- Create: `Tests/PotterwatchCoreTests/Fixtures/itunes-lookup.json`
- Test: `Tests/PotterwatchCoreTests/DirectorySearchTests.swift`

**Interfaces:**
- Consumes: `HTTPTransport`, `HTTPResponse`, `ScriptedTransport`, `FeedFetchError` (Task 6).
- Produces:
  - `struct DirectoryShow: Codable, Equatable { directoryId: Int; title: String; author: String?; feedUrl: String; artworkUrl: String?; genre: String?; episodeCount: Int?; lastReleaseAt: Date? }`
  - `struct DirectorySearch { init(transport: any HTTPTransport) }` with:
    - `func search(_ words: String, limit: Int = 10) async throws -> [DirectoryShow]` (shows without a public feed are left out)
    - `func lookup(id: Int) async throws -> DirectoryShow?`
    - `static func directoryId(fromAppleLink link: String) -> Int?`

Apple's public directory needs no key. Search: `https://itunes.apple.com/search?term=<words>&media=podcast&entity=podcast&limit=<n>`. Lookup: `https://itunes.apple.com/lookup?id=<id>&entity=podcast`.

- [ ] **Step 1: Write the fixtures**

`Tests/PotterwatchCoreTests/Fixtures/itunes-search.json`:

```json
{
  "resultCount": 2,
  "results": [
    {
      "wrapperType": "track",
      "kind": "podcast",
      "collectionId": 1234567890,
      "collectionName": "Model Talk",
      "artistName": "Example Media",
      "feedUrl": "https://example.com/feed.xml",
      "artworkUrl600": "https://example.com/cover600.jpg",
      "primaryGenreName": "Technology",
      "trackCount": 214,
      "releaseDate": "2026-12-03T10:00:00Z"
    },
    {
      "wrapperType": "track",
      "kind": "podcast",
      "collectionId": 2222222222,
      "collectionName": "Members Only Show",
      "artistName": "Nobody",
      "primaryGenreName": "News",
      "trackCount": 3
    }
  ]
}
```

`Tests/PotterwatchCoreTests/Fixtures/itunes-lookup.json`:

```json
{
  "resultCount": 1,
  "results": [
    {
      "wrapperType": "track",
      "kind": "podcast",
      "collectionId": 1234567890,
      "collectionName": "Model Talk",
      "artistName": "Example Media",
      "feedUrl": "https://example.com/feed.xml",
      "artworkUrl600": "https://example.com/cover600.jpg",
      "primaryGenreName": "Technology",
      "trackCount": 214,
      "releaseDate": "2026-12-03T10:00:00Z"
    }
  ]
}
```

- [ ] **Step 2: Write the failing test**

`Tests/PotterwatchCoreTests/DirectorySearchTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct DirectorySearchTests {
    @Test func searchAsksAppleAndMapsTheAnswer() async throws {
        let body = try fixture("itunes-search.json")
        let directory = DirectorySearch(transport: ScriptedTransport { url, _ in
            #expect(url.hasPrefix("https://itunes.apple.com/search?"))
            #expect(url.contains("term=chip%20design"))
            #expect(url.contains("media=podcast"))
            #expect(url.contains("entity=podcast"))
            #expect(url.contains("limit=5"))
            return HTTPResponse(status: 200, body: body)
        })
        let shows = try await directory.search("chip design", limit: 5)
        #expect(shows == [DirectoryShow(
            directoryId: 1234567890,
            title: "Model Talk",
            author: "Example Media",
            feedUrl: "https://example.com/feed.xml",
            artworkUrl: "https://example.com/cover600.jpg",
            genre: "Technology",
            episodeCount: 214,
            lastReleaseAt: date("2026-12-03T10:00:00Z")
        )])
    }

    @Test func searchLeavesOutShowsWithoutAPublicFeed() async throws {
        let body = try fixture("itunes-search.json")
        let directory = DirectorySearch(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: body)
        })
        let shows = try await directory.search("anything")
        #expect(shows.map(\.title) == ["Model Talk"])
    }

    @Test func lookupFindsOneShowById() async throws {
        let body = try fixture("itunes-lookup.json")
        let directory = DirectorySearch(transport: ScriptedTransport { url, _ in
            #expect(url == "https://itunes.apple.com/lookup?id=1234567890&entity=podcast")
            return HTTPResponse(status: 200, body: body)
        })
        let show = try await directory.lookup(id: 1234567890)
        #expect(show?.feedUrl == "https://example.com/feed.xml")
    }

    @Test func lookupIsNilWhenAppleFindsNothing() async throws {
        let directory = DirectorySearch(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 200, body: Data(#"{"resultCount":0,"results":[]}"#.utf8))
        })
        #expect(try await directory.lookup(id: 1) == nil)
    }

    @Test func aServerErrorThrowsItsStatus() async throws {
        let directory = DirectorySearch(transport: ScriptedTransport { _, _ in
            HTTPResponse(status: 500)
        })
        await #expect(throws: FeedFetchError.http(500)) {
            _ = try await directory.search("x")
        }
    }

    @Test func readsTheIdOutOfAnApplePodcastsLink() {
        #expect(DirectorySearch.directoryId(
            fromAppleLink: "https://podcasts.apple.com/us/podcast/model-talk/id1234567890") == 1234567890)
        #expect(DirectorySearch.directoryId(
            fromAppleLink: "https://podcasts.apple.com/cn/podcast/id987654321?i=1000") == 987654321)
        #expect(DirectorySearch.directoryId(fromAppleLink: "https://example.com/feed.xml") == nil)
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter DirectorySearchTests 2>&1 | tail -20`
Expected: compile error `cannot find 'DirectorySearch' in scope`.

- [ ] **Step 4: Write `Sources/PotterwatchCore/DirectorySearch.swift`**

```swift
import Foundation

/// One show as Apple's public podcast directory describes it.
public struct DirectoryShow: Codable, Equatable, Sendable {
    public var directoryId: Int
    public var title: String
    public var author: String?
    public var feedUrl: String
    public var artworkUrl: String?
    public var genre: String?
    public var episodeCount: Int?
    public var lastReleaseAt: Date?

    public init(
        directoryId: Int,
        title: String,
        author: String? = nil,
        feedUrl: String,
        artworkUrl: String? = nil,
        genre: String? = nil,
        episodeCount: Int? = nil,
        lastReleaseAt: Date? = nil
    ) {
        self.directoryId = directoryId
        self.title = title
        self.author = author
        self.feedUrl = feedUrl
        self.artworkUrl = artworkUrl
        self.genre = genre
        self.episodeCount = episodeCount
        self.lastReleaseAt = lastReleaseAt
    }
}

private struct ITunesAnswer: Decodable {
    struct Item: Decodable {
        let collectionId: Int?
        let collectionName: String?
        let artistName: String?
        let feedUrl: String?
        let artworkUrl600: String?
        let primaryGenreName: String?
        let trackCount: Int?
        let releaseDate: Date?
    }

    let results: [Item]
}

public struct DirectorySearch: Sendable {
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    /// Shows without a public feed (member-only shows) are left out.
    public func search(_ words: String, limit: Int = 10) async throws -> [DirectoryShow] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: words),
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "entity", value: "podcast"),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        return try await ask(components.string!)
    }

    public func lookup(id: Int) async throws -> DirectoryShow? {
        try await ask("https://itunes.apple.com/lookup?id=\(id)&entity=podcast").first
    }

    /// `https://podcasts.apple.com/us/podcast/some-name/id1234567890` gives `1234567890`.
    public static func directoryId(fromAppleLink link: String) -> Int? {
        guard link.contains("podcasts.apple.com"),
              let regex = try? Regex(#"/id(\d+)"#),
              let match = link.firstMatch(of: regex),
              let digits = match.output[1].substring
        else { return nil }
        return Int(digits)
    }

    private func ask(_ url: String) async throws -> [DirectoryShow] {
        let response = try await transport.get(url, headers: [:])
        guard (200..<300).contains(response.status) else {
            throw FeedFetchError.http(response.status)
        }
        let answer = try PotterwatchJSON.decoder().decode(ITunesAnswer.self, from: response.body)
        return answer.results.compactMap { item in
            guard let id = item.collectionId, let title = item.collectionName,
                  let feedUrl = item.feedUrl, !feedUrl.isEmpty
            else { return nil }
            return DirectoryShow(
                directoryId: id, title: title, author: item.artistName, feedUrl: feedUrl,
                artworkUrl: item.artworkUrl600, genre: item.primaryGenreName,
                episodeCount: item.trackCount, lastReleaseAt: item.releaseDate)
        }
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter DirectorySearchTests 2>&1 | tail -20`
Expected: `Test run with 6 tests passed`.

- [ ] **Step 6: Run the whole suite and check the iOS build**

Run: `swift test 2>&1 | tail -5`
Expected: `Test run with 67 tests passed` (4 + 9 + 11 + 15 + 15 + 7 + 6).

Run:

```bash
xcodebuild -scheme PotterwatchCore -destination 'generic/platform=iOS Simulator' build 2>&1 | tail -3
```

Expected: `** BUILD SUCCEEDED **`. This proves the package also compiles for the iPhone, including the `#if os(macOS)` guard.

- [ ] **Step 7: Check one real answer by hand (network, not part of the test suite)**

```bash
curl -s "https://itunes.apple.com/search?term=planet+money&media=podcast&entity=podcast&limit=1" \
  | python3 -c 'import json,sys; r=json.load(sys.stdin)["results"][0]; print(sorted(k for k in r if k in ("collectionId","collectionName","artistName","feedUrl","artworkUrl600","primaryGenreName","trackCount","releaseDate")))'
```

Expected: a list that contains all eight field names. If Apple renamed a field, update `ITunesAnswer.Item` and both fixtures to match, and run the suite again.

- [ ] **Step 8: Commit**

```bash
git add Sources/PotterwatchCore/DirectorySearch.swift Tests/PotterwatchCoreTests
git commit -m "feat(core): search Apple's public podcast directory"
```
