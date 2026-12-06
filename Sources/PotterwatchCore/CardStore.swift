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

/// How the store learns a file's iCloud status. The tool's tests replace it with a fake.
public struct CloudStatusReader: Sendable {
    public var isDownloaded: @Sendable (URL) -> Bool
    public var uploadProblem: @Sendable (URL) -> CloudUploadProblem?

    public init(
        isDownloaded: @escaping @Sendable (URL) -> Bool,
        uploadProblem: @escaping @Sendable (URL) -> CloudUploadProblem?
    ) {
        self.isDownloaded = isDownloaded
        self.uploadProblem = uploadProblem
    }

    /// The real answers, from `CloudFileStatus`.
    public static let live = CloudStatusReader(
        isDownloaded: { CloudFileStatus.isDownloaded(at: $0) },
        uploadProblem: { CloudFileStatus.uploadProblem(at: $0) })
}

public struct CardStore: Sendable {
    /// A write that fails with `EDEADLK` ("Resource deadlock avoided") is tried this many times
    /// in all. The iCloud proof saw it on the first write into a new folder.
    public static let writeAttempts = 5
    /// Seconds between two tries of such a write.
    public static let writeRetryPause: TimeInterval = 1.0

    public let folder: PotterwatchFolder
    public let status: CloudStatusReader
    let writeFile: @Sendable (Data, URL) throws -> Void
    let pause: @Sendable (TimeInterval) -> Void

    public init(folder: PotterwatchFolder, status: CloudStatusReader = .live) {
        self.init(
            folder: folder, status: status,
            writeFile: { data, url in try data.write(to: url, options: .atomic) },
            pause: { Thread.sleep(forTimeInterval: $0) })
    }

    /// Tests pass a writer that fails on purpose and a pause that does not sleep.
    init(
        folder: PotterwatchFolder,
        status: CloudStatusReader,
        writeFile: @escaping @Sendable (Data, URL) throws -> Void,
        pause: @escaping @Sendable (TimeInterval) -> Void
    ) {
        self.folder = folder
        self.status = status
        self.writeFile = writeFile
        self.pause = pause
    }

    public var isAvailable: Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: folder.root.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    // MARK: Reading

    /// Placeholders (files iCloud has not downloaded yet) are skipped, never read.
    /// `notDownloaded()` names them.
    public func loadCards() throws -> (cards: [ShowCard], problems: [CardProblem]) {
        let (items, problems) = try load(ShowCard.self, from: folder.shows)
        return (items, problems)
    }

    /// Placeholders are skipped, never read. `notDownloaded()` names them.
    public func loadStates() throws -> (states: [ShowState], problems: [CardProblem]) {
        let (items, problems) = try load(ShowState.self, from: folder.state)
        return (items, problems)
    }

    /// `nil` also when the card is still a placeholder.
    public func card(id: String) -> ShowCard? {
        guard ShowID.isValid(id) else { return nil }
        return readOne(ShowCard.self, at: folder.shows.appendingPathComponent("\(id).json"))
    }

    /// `nil` also when the state file is still a placeholder.
    public func state(id: String) -> ShowState? {
        guard ShowID.isValid(id) else { return nil }
        return readOne(ShowState.self, at: folder.state.appendingPathComponent("\(id).json"))
    }

    /// Show ids whose card or state file is in the folder but not downloaded to this device yet,
    /// sorted. These files are not read.
    public func notDownloaded() -> (cards: [String], states: [String]) {
        func ids(in directory: URL) -> [String] {
            fileNames(in: directory)
                .filter { !status.isDownloaded(directory.appendingPathComponent($0)) }
                .map { String($0.dropLast(".json".count)) }
        }
        return (ids(in: folder.shows), ids(in: folder.state))
    }

    /// Cards that iCloud did not upload from this device, by show id.
    public func cardUploadProblems() -> [String: CloudUploadProblem] {
        var problems: [String: CloudUploadProblem] = [:]
        for name in fileNames(in: folder.shows) {
            if let problem = status.uploadProblem(folder.shows.appendingPathComponent(name)) {
                problems[String(name.dropLast(".json".count))] = problem
            }
        }
        return problems
    }

    /// `.json` files in `directory`, without hidden files, sorted. Empty when it does not exist.
    private func fileNames(in directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
            .sorted()
    }

    private func readOne<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard status.isDownloaded(url), let data = try? Data(contentsOf: url) else { return nil }
        let decoder = PotterwatchJSON.decoder()
        guard let probe = try? decoder.decode(VersionProbe.self, from: data), probe.v == 1
        else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    private func load<T: Decodable>(
        _ type: T.Type, from directory: URL
    ) throws -> ([T], [CardProblem]) {
        guard isAvailable else { throw FolderUnavailable() }
        let decoder = PotterwatchJSON.decoder()
        var items: [T] = []
        var problems: [CardProblem] = []
        for name in fileNames(in: directory) {
            let url = directory.appendingPathComponent(name)
            guard status.isDownloaded(url) else { continue }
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

    /// Writes the card file again with exactly the bytes it has, as a new file. iCloud retries
    /// a stuck upload only after a fresh write (docs/proof-result.md, "When iCloud is full").
    /// Returns false when there is no such card on this device.
    public func rewriteCard(id: String) throws -> Bool {
        guard ShowID.isValid(id) else { throw InvalidShowID(id: id) }
        let url = folder.shows.appendingPathComponent("\(id).json")
        guard status.isDownloaded(url), let data = try? Data(contentsOf: url) else { return false }
        try coordinatedWrite(data, into: folder.shows, name: "\(id).json")
        return true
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
    /// so a reader (or iCloud) never sees half a file. Retries `EDEADLK` only.
    private func coordinatedWrite(_ data: Data, into directory: URL, name: String) throws {
        var attempt = 1
        while true {
            do {
                try coordinatedWriteOnce(data, into: directory, name: name)
                return
            } catch {
                guard attempt < Self.writeAttempts, Self.isResourceDeadlock(error) else {
                    throw error
                }
                attempt += 1
                pause(Self.writeRetryPause)
            }
        }
    }

    private func coordinatedWriteOnce(_ data: Data, into directory: URL, name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url, options: .forReplacing, error: &coordinationError
        ) { target in
            do { try writeFile(data, target) } catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }

    /// True when the error, or an error under it, is POSIX `EDEADLK`.
    static func isResourceDeadlock(_ error: Error) -> Bool {
        CloudFileStatus.errorChain(error as NSError).contains {
            $0.domain == NSPOSIXErrorDomain && $0.code == Int(EDEADLK)
        }
    }
}
