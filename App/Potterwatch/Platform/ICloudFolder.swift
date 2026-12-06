import Foundation
import PotterwatchAppCore
import PotterwatchCore

/// `CloudFolder` over the app's real iCloud container. An `NSMetadataQuery` watches the folder;
/// files from the Mac can arrive as placeholders, so a card is read only once it is downloaded.
@MainActor
final class ICloudFolder: CloudFolder {
    nonisolated static let containerId = "iCloud.app.potterwatch.player"

    private var root: URL?
    private var lookedUp = false
    private var query: NSMetadataQuery?
    private var gathered = false
    private var listener: AsyncStream<Void>.Continuation?

    /// Finds the container off the main thread (Apple says the lookup can block), makes
    /// `shows/` and `state/`, and starts watching. Safe to call more than once.
    func start() async {
        guard !lookedUp else { return }
        lookedUp = true
        let base = await Task.detached {
            FileManager.default.url(forUbiquityContainerIdentifier: ICloudFolder.containerId)
        }.value
        guard let base else { return }
        let documents = base.appendingPathComponent("Documents", isDirectory: true)
        await Task.detached {
            let folder = PotterwatchFolder(root: documents)
            try? FileManager.default.createDirectory(at: folder.shows, withIntermediateDirectories: true)
            try? FileManager.default.createDirectory(at: folder.state, withIntermediateDirectories: true)
        }.value
        root = documents
        startQuery()
    }

    var status: CloudStatus {
        if FileManager.default.ubiquityIdentityToken == nil { return .signedOut }
        if lookedUp && root == nil { return .offForApp }
        return root != nil && gathered ? .available : .notReady
    }

    func listCards() async throws -> CardListing {
        guard let root else { throw FolderUnavailable() }
        let found = items(in: "shows")
        let ready = found.filter(\.isDownloaded).map(\.url)
        let cards = await Task.detached {
            ready.compactMap { url -> ShowCard? in
                ICloudFolder.keepNewestVersion(of: url)
                let id = url.deletingPathExtension().lastPathComponent
                return CardStore(folder: PotterwatchFolder(root: root)).card(id: id)
            }
        }.value
        let unreadable = Set(found.map(\.id)).subtracting(cards.map(\.id))
        return CardListing(cards: cards, unreadableIds: unreadable, isComplete: gathered)
    }

    func write(_ card: ShowCard) async throws {
        let store = try currentStore()
        try await Task.detached { try store.write(card) }.value
    }

    func removeCard(id: String) async throws {
        let store = try currentStore()
        _ = try await Task.detached { try store.removeCard(id: id) }.value
    }

    func write(_ state: ShowState) async throws {
        let store = try currentStore()
        try await Task.detached { try store.write(state) }.value
    }

    func loadStates() async throws -> [ShowState] {
        let store = try currentStore()
        let ready = items(in: "state").filter(\.isDownloaded).map(\.id)
        return await Task.detached { ready.compactMap { store.state(id: $0) } }.value
    }

    /// The card's upload problem, else the state file's (`CloudFileStatus`, plan 07).
    func uploadProblem(showId: String) async -> CloudUploadProblem? {
        guard let root, ShowID.isValid(showId) else { return nil }
        let folder = PotterwatchFolder(root: root)
        let card = folder.shows.appendingPathComponent("\(showId).json")
        let state = folder.state.appendingPathComponent("\(showId).json")
        return await Task.detached {
            CloudFileStatus.uploadProblem(at: card) ?? CloudFileStatus.uploadProblem(at: state)
        }.value
    }

    func changes() async -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: Void.self, bufferingPolicy: .bufferingNewest(1))
        listener = continuation
        return stream
    }

    // MARK: Query

    private struct Item {
        let id: String
        let url: URL
        let isDownloaded: Bool
    }

    private func startQuery() {
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K LIKE '*.json'", NSMetadataItemFSNameKey)
        let center = NotificationCenter.default
        center.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) {
            [weak self] _ in Task { @MainActor in self?.folderChanged(finishedGathering: true) }
        }
        center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) {
            [weak self] _ in Task { @MainActor in self?.folderChanged(finishedGathering: false) }
        }
        center.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) {
            [weak self] _ in Task { @MainActor in self?.folderChanged(finishedGathering: false) }
        }
        query.start()
        self.query = query
    }

    private func folderChanged(finishedGathering: Bool) {
        if finishedGathering { gathered = true }
        listener?.yield()
    }

    /// The `.json` files the query sees in `shows/` or `state/`. Asks iCloud to download every
    /// one that is still a placeholder.
    private func items(in folder: String) -> [Item] {
        guard let query else { return [] }
        query.disableUpdates()
        defer { query.enableUpdates() }
        var found: [Item] = []
        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL,
                  url.deletingLastPathComponent().lastPathComponent == folder
            else { continue }
            let id = url.deletingPathExtension().lastPathComponent
            guard ShowID.isValid(id) else { continue }
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            let downloaded = status == NSMetadataUbiquitousItemDownloadingStatusCurrent
            if !downloaded {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            }
            found.append(Item(id: id, url: url, isDownloaded: downloaded))
        }
        return found
    }

    private func currentStore() throws -> CardStore {
        guard let root else { throw FolderUnavailable() }
        return CardStore(folder: PotterwatchFolder(root: root))
    }

    // MARK: Off the main thread

    // Writes go through `CardStore`, which retries "Resource deadlock avoided" (plan 07).

    /// When iCloud holds conflicting versions of a card, keeps the newest and drops the others.
    nonisolated private static func keepNewestVersion(of url: URL) {
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url),
              !conflicts.isEmpty,
              let current = NSFileVersion.currentVersionOfItem(at: url)
        else { return }
        let newest = (conflicts + [current]).max {
            ($0.modificationDate ?? .distantPast) < ($1.modificationDate ?? .distantPast)
        }
        if let newest, newest != current {
            _ = try? newest.replaceItem(at: url, options: [])
        }
        for version in conflicts { version.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }
}
