import CryptoKit
import Foundation

/// One audio file to fetch. It travels with the system's download task as its description, so
/// a download that finishes while the app is not running still knows where it belongs.
public struct DownloadRequest: Codable, Equatable, Sendable {
    public var key: EpisodeKey
    public var url: String
    /// Where the file goes, relative to the downloads folder.
    public var file: String
    public var allowsCellular: Bool

    public init(key: EpisodeKey, url: String, file: String, allowsCellular: Bool) {
        self.key = key
        self.url = url
        self.file = file
        self.allowsCellular = allowsCellular
    }

    public var taskDescription: String {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    public init?(taskDescription: String) {
        guard let request = try? JSONDecoder().decode(Self.self, from: Data(taskDescription.utf8))
        else { return nil }
        self = request
    }
}

public enum DownloadEvent: Equatable, Sendable {
    /// The first bytes arrived.
    case started(EpisodeKey)
    /// The file is in place under the downloads folder.
    case finished(EpisodeKey, file: String, bytes: Int)
    case failed(EpisodeKey, String)
}

/// Fetches audio files. The app's `BackgroundDownloads` uses a background `URLSession`; tests
/// use a fake.
public protocol Downloader: Sendable {
    func start(episode request: DownloadRequest) async
    func cancel(episode key: EpisodeKey) async
    /// The downloads the system is running or holding right now.
    func running() async -> Set<EpisodeKey>
    /// Yields every event. One listener at a time.
    func events() async -> AsyncStream<DownloadEvent>
}

/// The folder that holds downloaded audio, under Application Support on the phone, left out of
/// backups (design 7.6). File names are relative to it, so the database survives the app
/// container moving on an update.
public struct DownloadStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// `<show-id>/<16 hex characters of the SHA-256 of the guid>.<extension>`.
    public static func file(for episode: EpisodeRecord) -> String {
        let digest = SHA256.hash(data: Data(episode.guid.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined().prefix(16)
        return "\(episode.showId)/\(hex).\(fileExtension(for: episode))"
    }

    /// From the audio type first, then the address, else `mp3`.
    static func fileExtension(for episode: EpisodeRecord) -> String {
        switch episode.audioType?.lowercased() {
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/x-m4a", "audio/m4a", "audio/mp4", "audio/aac": return "m4a"
        case "audio/wav", "audio/x-wav": return "wav"
        default: break
        }
        let fromAddress = URL(string: episode.audioUrl)?.pathExtension.lowercased() ?? ""
        let known = ["mp3", "m4a", "mp4", "aac", "wav"]
        return known.contains(fromAddress) ? fromAddress : "mp3"
    }

    public func url(for file: String) -> URL {
        root.appendingPathComponent(file, isDirectory: false)
    }

    /// Creates the folder and leaves it out of iCloud and computer backups.
    public func prepare() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = root
        try folder.setResourceValues(values)
    }

    /// Moves a finished download into place, replacing an older copy. Returns its size.
    @discardableResult
    public func moveIntoPlace(_ temporary: URL, as file: String) throws -> Int {
        try prepare()
        let target = url(for: file)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.moveItem(at: temporary, to: target)
        return size(file) ?? 0
    }

    public func delete(_ file: String) {
        try? FileManager.default.removeItem(at: url(for: file))
    }

    public func exists(_ file: String) -> Bool {
        FileManager.default.fileExists(atPath: url(for: file).path)
    }

    public func size(_ file: String) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url(for: file).path))?[.size] as? Int
    }

    /// The file to play instead of the stream, when the episode is downloaded and the file is there.
    public func playableFile(for episode: EpisodeRecord) -> URL? {
        guard episode.downloadState == .downloaded, let file = episode.downloadFile, exists(file)
        else { return nil }
        return url(for: file)
    }

    /// Every file under the folder, relative to it.
    public func allFiles() -> [String] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey])
        else { return [] }
        let base = root.resolvingSymlinksInPath().path + "/"
        var files: [String] = []
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            else { continue }
            files.append(String(url.resolvingSymlinksInPath().path.dropFirst(base.count)))
        }
        return files.sorted()
    }

    /// Bytes used by every file under the folder (the Settings read-out).
    public func totalBytes() -> Int {
        allFiles().compactMap(size).reduce(0, +)
    }
}
