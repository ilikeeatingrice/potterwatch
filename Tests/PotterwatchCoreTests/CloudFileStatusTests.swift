import FileProvider
import Foundation
import Testing
@testable import PotterwatchCore

@Suite struct CloudFileStatusTests {
    @Test func theSpelledOutDomainAndCodeMatchTheFileProviderFramework() {
        #expect(CloudFileStatus.fileProviderErrorDomain == NSFileProviderErrorDomain)
        #expect(CloudFileStatus.fileProviderQuotaCode
            == NSFileProviderError.Code.insufficientQuota.rawValue)
    }

    @Test func fileProviderQuotaErrorIsICloudFull() {
        let error = NSError(domain: "NSFileProviderErrorDomain", code: -1003, userInfo: [
            NSLocalizedDescriptionKey: "You don't have enough quota to upload this item.",
        ])
        #expect(CloudFileStatus.uploadProblem(from: error) == .quotaExceeded)
    }

    @Test func cocoaQuotaErrorIsICloudFull() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSUbiquitousFileNotUploadedDueToQuotaError)
        #expect(CloudFileStatus.uploadProblem(from: error) == .quotaExceeded)
    }

    @Test func aQuotaErrorUnderAnotherErrorIsICloudFull() {
        let quota = NSError(domain: "NSFileProviderErrorDomain", code: -1003)
        let outer = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                            userInfo: [NSUnderlyingErrorKey: quota])
        #expect(CloudFileStatus.uploadProblem(from: outer) == .quotaExceeded)
    }

    @Test func anyOtherErrorKeepsItsDescription() {
        let error = NSError(domain: "NSFileProviderErrorDomain", code: -1004, userInfo: [
            NSLocalizedDescriptionKey: "The server is unreachable.",
        ])
        #expect(CloudFileStatus.uploadProblem(from: error) == .other("The server is unreachable."))
    }

    @Test func onlyAPlaceholderCountsAsNotDownloaded() {
        #expect(!CloudFileStatus.isDownloaded(isUbiquitous: true, status: .notDownloaded, isDataless: false))
        #expect(!CloudFileStatus.isDownloaded(isUbiquitous: true, status: .current, isDataless: true))
        #expect(!CloudFileStatus.isDownloaded(isUbiquitous: nil, status: nil, isDataless: true))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: true, status: .current, isDataless: false))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: true, status: .downloaded, isDataless: false))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: true, status: nil, isDataless: false))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: nil, status: nil, isDataless: false))
        #expect(CloudFileStatus.isDownloaded(isUbiquitous: false, status: .notDownloaded, isDataless: false))
    }

    @Test func aPlainFileIsDownloadedWithNoUploadProblem() throws {
        let file = try tempFolder().appendingPathComponent("plain.json")
        try Data("{}".utf8).write(to: file)
        #expect(CloudFileStatus.isDownloaded(at: file))
        #expect(CloudFileStatus.uploadProblem(at: file) == nil)
        #expect(!CloudFileStatus.isDataless(file))
        try CloudFileStatus.requestDownload(at: file)
    }

    @Test func aMissingFileIsNotAPlaceholder() throws {
        let file = try tempFolder().appendingPathComponent("missing.json")
        #expect(CloudFileStatus.isDownloaded(at: file))
        #expect(CloudFileStatus.uploadProblem(at: file) == nil)
        try CloudFileStatus.requestDownload(at: file)
    }
}
