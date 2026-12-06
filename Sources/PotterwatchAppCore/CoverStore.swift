import CryptoKit
import Foundation

/// Shrunk covers on disk, one JPEG per cover address, in a flat folder (on the phone:
/// Library/Caches/Covers). Limit `limitBytes` in all; over it, covers looked at longest ago go
/// first, and show covers of shows on the list go only after every other cover.
public struct CoverStore: Sendable {
    public static let limitBytes: Int64 = 50_000_000
    public let root: URL
    private let byteLimit: Int64
    private let now: @Sendable () -> Date

    public init(root: URL, limitBytes: Int64 = CoverStore.limitBytes,
                now: @escaping @Sendable () -> Date) {
        self.root = root
        byteLimit = max(0, limitBytes)
        self.now = now
    }

    /// 16 hex characters of the SHA-256 of the address, then ".jpg". No folders.
    public static func file(for address: String) -> String {
        let digest = SHA256.hash(data: Data(address.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined().prefix(16)
        return "\(hex).jpg"
    }

    public func url(for address: String) -> URL {
        root.appendingPathComponent(Self.file(for: address), isDirectory: false)
    }

    public func has(_ address: String) -> Bool {
        (try? url(for: address).resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }

    /// The file's bytes, or nil. Marks the cover looked at using the injected clock.
    public func read(_ address: String) -> Data? {
        let target = url(for: address)
        guard let data = try? Data(contentsOf: target) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: target.path)
        return data
    }

    /// Writes atomically, creating the folder if needed, marks it looked at, then trims.
    public func write(_ data: Data, for address: String, keeping showCovers: Set<String>) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let target = url(for: address)
        try data.write(to: target, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: target.path)
        trim(keeping: showCovers)
    }

    /// Deletes the oldest covers until under the limit, keeping show covers until last.
    public func trim(keeping showCovers: Set<String>) {
        let protected = Set(showCovers.map(Self.file(for:)))
        let files = files().sorted { first, second in
            let firstIsShow = protected.contains(first.url.lastPathComponent)
            let secondIsShow = protected.contains(second.url.lastPathComponent)
            if firstIsShow != secondIsShow { return !firstIsShow }
            if first.lookedAt != second.lookedAt { return first.lookedAt < second.lookedAt }
            return first.url.lastPathComponent < second.url.lastPathComponent
        }
        var total = files.reduce(Int64(0)) { $0 + $1.bytes }
        for file in files {
            guard total > byteLimit else { break }
            do {
                try FileManager.default.removeItem(at: file.url)
                total -= file.bytes
            } catch {
                // A file that could not be removed still counts toward the limit.
                continue
            }
        }
    }

    public func totalBytes() -> Int64 {
        files().reduce(0) { $0 + $1.bytes }
    }

    private struct File {
        let url: URL
        let bytes: Int64
        let lookedAt: Date
    }

    private func files() -> [File] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: Array(keys)) else { return [] }
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, let size = values.fileSize else { return nil }
            return File(url: url, bytes: Int64(size), lookedAt: values.contentModificationDate ?? .distantPast)
        }
    }
}
