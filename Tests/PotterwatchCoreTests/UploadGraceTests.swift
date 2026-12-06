import Foundation
import Testing
@testable import PotterwatchCore

/// Right after a write, macOS gives the file Cocoa error 4355 ("Couldn't access your iCloud
/// account. The iCloud servers might be unreachable ...") until the upload ends. On this Mac it
/// cleared after 5.6, 3.6 and 2.6 s (deviations-07.md). Only an error that outlasts the grace
/// is reported; the quota error is reported at once.
@Suite struct UploadGraceTests {
    private let written = date("2026-12-03T12:00:00Z")
    private let serverNotAvailable = CloudUploadProblem.other(
        "Couldn’t access your iCloud account. The iCloud servers might be unreachable or your "
            + "settings might be incorrect.")

    private func after(_ seconds: TimeInterval) -> Date { written.addingTimeInterval(seconds) }

    @Test func theGraceIsThirtySecondsWellAboveTheSlowestMeasuredUpload() {
        #expect(CloudFileStatus.uploadErrorGrace == 30)
        #expect(CloudFileStatus.uploadErrorGrace > 5.6 * 5)
    }

    @Test func anotherErrorRightAfterAWriteIsNotAProblem() {
        for seconds in [0, 0.5, 5.6, 29.9] as [TimeInterval] {
            #expect(CloudFileStatus.settledUploadProblem(
                serverNotAvailable, lastWrittenAt: written, now: after(seconds)) == nil)
        }
    }

    @Test func anotherErrorThatOutlastsTheGraceIsAProblem() {
        #expect(CloudFileStatus.settledUploadProblem(
            serverNotAvailable, lastWrittenAt: written, now: after(30)) == serverNotAvailable)
        #expect(CloudFileStatus.settledUploadProblem(
            serverNotAvailable, lastWrittenAt: written, now: after(3600)) == serverNotAvailable)
    }

    @Test func theQuotaErrorIsAProblemAtOnce() {
        #expect(CloudFileStatus.settledUploadProblem(
            .quotaExceeded, lastWrittenAt: written, now: after(0)) == .quotaExceeded)
    }

    @Test func noErrorIsNoProblem() {
        #expect(CloudFileStatus.settledUploadProblem(
            nil, lastWrittenAt: written, now: after(3600)) == nil)
    }

    @Test func anErrorOnAFileWithNoKnownWriteTimeIsAProblem() {
        #expect(CloudFileStatus.settledUploadProblem(
            serverNotAvailable, lastWrittenAt: nil, now: after(0)) == serverNotAvailable)
    }

    @Test func aWriteTimeInTheFutureCountsAsJustWritten() {
        #expect(CloudFileStatus.settledUploadProblem(
            serverNotAvailable, lastWrittenAt: written, now: after(-10)) == nil)
    }

    @Test func aPlainFileHasNoUploadProblemWhateverTheClock() throws {
        let file = try tempFolder().appendingPathComponent("plain.json")
        try Data("{}".utf8).write(to: file)
        #expect(CloudFileStatus.uploadProblem(at: file, now: Date.distantFuture) == nil)
    }
}
