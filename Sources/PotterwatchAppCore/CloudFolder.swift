import Foundation
import PotterwatchCore

public enum CloudStatus: Equatable, Sendable {
    /// The folder is there and listed.
    case available
    /// No iCloud account, or iCloud Drive is off.
    case signedOut
    /// Plan 05: signed in, but iCloud Drive is off for this app (no container).
    case offForApp
    /// iCloud has not answered yet.
    case notReady
}

/// The cards the folder holds right now.
public struct CardListing: Equatable, Sendable {
    public var cards: [ShowCard]
    /// Card files that exist but could not be read: damaged, of an unknown version, or not
    /// downloaded yet. Their shows count as present.
    public var unreadableIds: Set<String>
    /// True only when iCloud has finished listing the folder. A card missing from an
    /// incomplete listing proves nothing.
    public var isComplete: Bool

    public init(cards: [ShowCard], unreadableIds: Set<String> = [], isComplete: Bool) {
        self.cards = cards
        self.unreadableIds = unreadableIds
        self.isComplete = isComplete
    }
}

/// The iCloud folder as the app sees it. `ICloudFolder` (app) talks to the real container;
/// `DirectoryCloudFolder` (here) uses a plain directory for tests and the simulator.
public protocol CloudFolder: Sendable {
    var status: CloudStatus { get async }
    func listCards() async throws -> CardListing
    func write(_ card: ShowCard) async throws
    func removeCard(id: String) async throws
    func write(_ state: ShowState) async throws
    func loadStates() async throws -> [ShowState]
    func uploadProblem(showId: String) async -> CloudUploadProblem?
    /// Yields each time the folder changes. One listener at a time.
    func changes() async -> AsyncStream<Void>
}

/// `CloudFolder` over a plain directory, through `CardStore`.
public struct DirectoryCloudFolder: CloudFolder {
    public let store: CardStore

    /// `status` tells the store which files are placeholders and which did not upload. A plain
    /// directory has neither; tests pass a fake reader.
    public init(root: URL, status: CloudStatusReader = .live) {
        store = CardStore(folder: PotterwatchFolder(root: root), status: status)
    }

    public var status: CloudStatus {
        store.isAvailable ? .available : .notReady
    }

    public func listCards() async throws -> CardListing {
        let (cards, problems) = try store.loadCards()
        let damaged = problems.compactMap { problem -> String? in
            let id = String(problem.file.dropLast(".json".count))
            return ShowID.isValid(id) ? id : nil
        }
        let placeholders = store.notDownloaded().cards.filter(ShowID.isValid)
        return CardListing(
            cards: cards, unreadableIds: Set(damaged + placeholders), isComplete: true)
    }

    public func write(_ card: ShowCard) async throws {
        try store.write(card)
    }

    public func removeCard(id: String) async throws {
        _ = try store.removeCard(id: id)
    }

    public func write(_ state: ShowState) async throws {
        try store.write(state)
    }

    public func loadStates() async throws -> [ShowState] {
        try store.loadStates().states
    }

    /// The card's upload problem, else the state file's.
    public func uploadProblem(showId: String) async -> CloudUploadProblem? {
        guard ShowID.isValid(showId) else { return nil }
        let name = "\(showId).json"
        return store.status.uploadProblem(store.folder.shows.appendingPathComponent(name))
            ?? store.status.uploadProblem(store.folder.state.appendingPathComponent(name))
    }

    /// A plain directory sends no change events. The app re-reads it when it comes to the
    /// front and on pull-down.
    public func changes() async -> AsyncStream<Void> {
        AsyncStream { _ in }
    }
}
