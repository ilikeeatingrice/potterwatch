import Foundation

/// Why iCloud did not upload a file that this device wrote.
public enum CloudUploadProblem: Equatable, Sendable {
    /// The owner's iCloud account has no free space.
    case quotaExceeded
    /// Any other upload error, with the system's description of it.
    case other(String)
}

/// What iCloud says about one file. A file that is not in iCloud at all (a plain folder, as in
/// tests and with `POTTERWATCH_DIR`) counts as downloaded with no upload problem.
public enum CloudFileStatus {
    /// `NSFileProviderErrorDomain` from the FileProvider framework, spelled out here so the core
    /// links only Foundation. A test checks that the two are equal.
    static let fileProviderErrorDomain = "NSFileProviderErrorDomain"
    /// `NSFileProviderError.Code.insufficientQuota`: "You don't have enough quota to upload this item."
    static let fileProviderQuotaCode = -1003

    /// Seconds an upload error other than the quota error must outlast the file's last write
    /// before it counts. Right after a write, macOS gives the file Cocoa error 4355 ("Couldn't
    /// access your iCloud account") until the upload ends; on this Mac that took 2.6 to 5.6 s
    /// (docs/superpowers/plans/deviations-07.md).
    public static let uploadErrorGrace: TimeInterval = 30

    /// The file's upload problem by the clock now. See `uploadProblem(at:now:)`.
    public static func uploadProblem(at url: URL) -> CloudUploadProblem? {
        uploadProblem(at: url, now: Date())
    }

    /// The quota error counts at once. Any other upload error counts only once the file was
    /// last written `uploadErrorGrace` seconds or more before `now`.
    public static func uploadProblem(at url: URL, now: Date) -> CloudUploadProblem? {
        guard let values = try? url.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemUploadingErrorKey, .contentModificationDateKey,
        ]),
            values.isUbiquitousItem == true,
            let error = values.ubiquitousItemUploadingError
        else { return nil }
        return settledUploadProblem(
            uploadProblem(from: error), lastWrittenAt: values.contentModificationDate, now: now)
    }

    public static func isDownloaded(at url: URL) -> Bool {
        let values = try? url.resourceValues(
            forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        return isDownloaded(
            isUbiquitous: values?.isUbiquitousItem,
            status: values?.ubiquitousItemDownloadingStatus,
            isDataless: isDataless(url))
    }

    /// Asks iCloud to bring the file's content to this device. Returns at once; the download
    /// runs in the system. Does nothing for a file that is not in iCloud.
    public static func requestDownload(at url: URL) throws {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey])
        guard values?.isUbiquitousItem == true else { return }
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
    }

    // MARK: Pure parts, tested without iCloud

    /// The quota case covers `NSFileProviderErrorDomain` -1003 and Cocoa's
    /// `NSUbiquitousFileNotUploadedDueToQuotaError`, on the error itself or on any error under it.
    static func uploadProblem(from error: NSError) -> CloudUploadProblem {
        let isQuota = errorChain(error).contains { item in
            (item.domain == fileProviderErrorDomain && item.code == fileProviderQuotaCode)
                || (item.domain == NSCocoaErrorDomain
                    && item.code == NSUbiquitousFileNotUploadedDueToQuotaError)
        }
        return isQuota ? .quotaExceeded : .other(error.localizedDescription)
    }

    /// `problem` unless it may still be the passing error of a file that is uploading: an error
    /// other than the quota error, on a file last written less than `uploadErrorGrace` seconds
    /// before `now`. A write time in the future counts as just written. With no known write
    /// time, the problem counts.
    static func settledUploadProblem(
        _ problem: CloudUploadProblem?, lastWrittenAt: Date?, now: Date
    ) -> CloudUploadProblem? {
        guard let problem else { return nil }
        if problem == .quotaExceeded { return problem }
        guard let lastWrittenAt else { return problem }
        return now.timeIntervalSince(lastWrittenAt) >= uploadErrorGrace ? problem : nil
    }

    /// A dataless file (a placeholder) is never downloaded. Otherwise only an iCloud item whose
    /// status is "not downloaded" counts as missing; an older local copy can still be read.
    static func isDownloaded(
        isUbiquitous: Bool?, status: URLUbiquitousItemDownloadingStatus?, isDataless: Bool
    ) -> Bool {
        if isDataless { return false }
        guard isUbiquitous == true else { return true }
        return status != .notDownloaded
    }

    /// The error and every error under it (`NSUnderlyingErrorKey` and multiple underlying
    /// errors), at most `maxDepth` levels down.
    static func errorChain(_ error: NSError, maxDepth: Int = 4) -> [NSError] {
        guard maxDepth > 0 else { return [error] }
        return [error] + error.underlyingErrors.flatMap {
            errorChain($0 as NSError, maxDepth: maxDepth - 1)
        }
    }

    /// The `dataless` file flag that macOS sets on a placeholder. Reading such a file from a
    /// plain program fails with "Resource deadlock avoided" (see docs/proof-result.md).
    static func isDataless(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_DATALESS) != 0
    }
}
