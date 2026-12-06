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
