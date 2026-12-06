import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchCLI

/// A pretend iCloud for `ICloudAccess`: a file named in `arrivesAfter` is downloaded once the
/// fake sleep has run that many times; any other `.json` file in the list is never downloaded.
private final class Clockwork: @unchecked Sendable {
    private let lock = NSLock()
    private let arrivesAfter: [String: Int]
    private var _sleeps: [Duration] = []
    private var _events: [String] = []

    init(arrivesAfter: [String: Int]) { self.arrivesAfter = arrivesAfter }

    var sleeps: [Duration] { lock.withLock { _sleeps } }
    var events: [String] { lock.withLock { _events } }

    func sleep(_ duration: Duration) { lock.withLock { _sleeps.append(duration) } }
    func note(_ event: String) { lock.withLock { _events.append(event) } }

    var status: CloudStatusReader {
        CloudStatusReader(
            isDownloaded: { [self] url in
                lock.withLock {
                    guard let after = arrivesAfter[url.lastPathComponent] else { return false }
                    return _sleeps.count >= after
                }
            },
            uploadProblem: { _ in nil })
    }

    /// `marker` defaults to a path in a new temporary folder that does not exist yet.
    /// The clock says noon UTC on 3 Dec 2026.
    func access(marker: URL? = nil) throws -> ICloudAccess {
        ICloudAccess(
            status: status,
            runMonitor: { [self] in note("monitor") },
            request: { [self] url in note("request \(url.lastPathComponent)") },
            sleep: { [self] duration in sleep(duration) },
            marker: try marker ?? tempFolder().appendingPathComponent("cache/last-fetch"),
            now: { date("2026-12-03T12:00:00Z") })
    }
}

@Suite struct CloudAccessTests {
    @Test func theMonitorCommandIsTheOneTheProofRecommends() {
        #expect(ICloudAccess.monitorArguments == ["monitor", "-t", "5", "iCloud.app.potterwatch.player"])
    }

    @Test func potterwatchDirMeansAPlainFolderWithNothingToFetch() {
        #expect(CLIEnvironment.cloudAccess(environment: ["POTTERWATCH_DIR": "/tmp/x"]) is LocalFolderAccess)
        #expect(CLIEnvironment.cloudAccess(environment: ["POTTERWATCH_DIR": ""]) is ICloudAccess)
        #expect(CLIEnvironment.cloudAccess(environment: [:]) is ICloudAccess)
    }

    @Test func waitingStopsAsSoonAsEveryFileHasArrived() async {
        let clockwork = Clockwork(arrivesAfter: ["a.json": 2])
        let file = URL(fileURLWithPath: "/nowhere/state/a.json")
        let left = await ICloudAccess.requestAndWait(
            [file], status: clockwork.status,
            request: { clockwork.note("request \($0.lastPathComponent)") },
            sleep: { clockwork.sleep($0) })
        #expect(left.isEmpty)
        #expect(clockwork.events == ["request a.json"])
        #expect(clockwork.sleeps == [.milliseconds(100), .milliseconds(100)])
    }

    @Test func waitingGivesUpAfterTheDownloadWait() async {
        let clockwork = Clockwork(arrivesAfter: ["a.json": 1])
        let arrives = URL(fileURLWithPath: "/nowhere/state/a.json")
        let never = URL(fileURLWithPath: "/nowhere/state/b.json")
        let left = await ICloudAccess.requestAndWait(
            [arrives, never], status: clockwork.status,
            request: { clockwork.note("request \($0.lastPathComponent)") },
            sleep: { clockwork.sleep($0) })
        #expect(left == [never])
        #expect(clockwork.events == ["request a.json", "request b.json"])
        #expect(clockwork.sleeps.count == 30)
        #expect(clockwork.sleeps.reduce(Duration.zero, +) == ICloudAccess.downloadWait)
    }

    @Test func nothingToWaitForMeansNoWait() async {
        let clockwork = Clockwork(arrivesAfter: [:])
        let left = await ICloudAccess.requestAndWait(
            [], status: clockwork.status, request: { _ in }, sleep: { clockwork.sleep($0) })
        #expect(left.isEmpty)
        #expect(clockwork.sleeps.isEmpty)
    }

    @Test func fetchAsksForPlaceholdersThenRunsTheMonitorThenWaits() async throws {
        let root = try tempFolder()
        let folder = PotterwatchFolder(root: root)
        let writer = CardStore(folder: folder)
        try writer.write(ShowState(showId: "aaaaaaaaaaaa", sort: .newestFirst))
        try writer.write(ShowState(showId: "bbbbbbbbbbbb", sort: .newestFirst))
        // aaaaaaaaaaaa is a placeholder until the first fake sleep; bbbbbbbbbbbb is already here.
        let clockwork = Clockwork(arrivesAfter: ["aaaaaaaaaaaa.json": 1, "bbbbbbbbbbbb.json": 0])

        try await clockwork.access().fetch(folder, force: false)

        #expect(clockwork.events == [
            "request aaaaaaaaaaaa.json", "monitor", "request aaaaaaaaaaaa.json",
        ])
        #expect(clockwork.sleeps == [.milliseconds(100)])
    }

    /// A marker file whose modification time is `iso`.
    private func marker(touchedAt iso: String) throws -> URL {
        let url = try tempFolder().appendingPathComponent("last-fetch")
        try Data().write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date(iso)], ofItemAtPath: url.path)
        return url
    }

    private func modified(_ url: URL) throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }

    @Test func aFreshMarkerSkipsTheMonitorButNotThePlaceholderWait() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        try CardStore(folder: folder).write(ShowState(showId: "aaaaaaaaaaaa", sort: .newestFirst))
        let clockwork = Clockwork(arrivesAfter: ["aaaaaaaaaaaa.json": 1])
        let marker = try marker(touchedAt: "2026-12-03T11:59:30Z")

        try await clockwork.access(marker: marker).fetch(folder, force: false)

        #expect(!clockwork.events.contains("monitor"))
        #expect(clockwork.events == ["request aaaaaaaaaaaa.json", "request aaaaaaaaaaaa.json"])
        #expect(clockwork.sleeps == [.milliseconds(100)])
        #expect(try modified(marker) == date("2026-12-03T11:59:30Z"))
    }

    @Test func anOldMarkerRunsTheMonitorAndIsUpdated() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        let clockwork = Clockwork(arrivesAfter: [:])
        let marker = try marker(touchedAt: "2026-12-03T11:59:00Z")

        try await clockwork.access(marker: marker).fetch(folder, force: false)

        #expect(clockwork.events == ["monitor"])
        #expect(try modified(marker) == date("2026-12-03T12:00:00Z"))
    }

    @Test func aMissingMarkerRunsTheMonitorAndIsCreated() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        let clockwork = Clockwork(arrivesAfter: [:])
        let marker = try tempFolder().appendingPathComponent("app.potterwatch.cli/last-fetch")

        try await clockwork.access(marker: marker).fetch(folder, force: false)

        #expect(clockwork.events == ["monitor"])
        #expect(try modified(marker) == date("2026-12-03T12:00:00Z"))
    }

    @Test func forceRunsTheMonitorInsideTheWindow() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        let clockwork = Clockwork(arrivesAfter: [:])
        let marker = try marker(touchedAt: "2026-12-03T11:59:50Z")

        try await clockwork.access(marker: marker).fetch(folder, force: true)

        #expect(clockwork.events == ["monitor"])
        #expect(try modified(marker) == date("2026-12-03T12:00:00Z"))
    }

    @Test func anUnwritableMarkerMeansTheMonitorRunsEveryTime() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        // The marker's folder would have to be inside a plain file, so it can never be created.
        let blocker = try tempFolder().appendingPathComponent("not-a-folder")
        try Data("x".utf8).write(to: blocker)
        let clockwork = Clockwork(arrivesAfter: [:])
        let access = try clockwork.access(marker: blocker.appendingPathComponent("last-fetch"))

        await access.fetch(folder, force: false)
        await access.fetch(folder, force: false)

        #expect(clockwork.events == ["monitor", "monitor"])
    }

    @Test func theRealMarkerIsInTheUsersCaches() {
        #expect(ICloudAccess.defaultMarker.path.hasSuffix(
            "/Library/Caches/app.potterwatch.cli/last-fetch"))
        #expect(!ICloudAccess.defaultMarker.path.contains("Mobile Documents"))
    }

    @Test func thePlainFolderFetchDoesNothing() async throws {
        let folder = PotterwatchFolder(root: try tempFolder())
        await LocalFolderAccess().fetch(folder, force: true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.root.path).isEmpty)
    }
}
