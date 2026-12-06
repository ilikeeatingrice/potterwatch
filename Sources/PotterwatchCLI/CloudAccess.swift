import Foundation
import PotterwatchCore

/// How the tool gets what the phone wrote. Commands that read phone files call `fetch` first,
/// then read through a `CardStore` that uses `status`.
public protocol CloudAccess: Sendable {
    /// Asks iCloud to bring down what the phone wrote and waits a bounded time. When it
    /// returns, nothing it started is still running. `force` is the `--fetch` flag.
    func fetch(_ folder: PotterwatchFolder, force: Bool) async
    /// What the store asks about each file: is it downloaded, did it upload.
    var status: CloudStatusReader { get }
}

/// A plain folder (`POTTERWATCH_DIR`, and the default in tests): nothing to fetch.
public struct LocalFolderAccess: CloudAccess {
    public init() {}
    public func fetch(_ folder: PotterwatchFolder, force: Bool) async {}
    public var status: CloudStatusReader { .live }
}

/// The app's real iCloud Drive folder on this Mac.
public struct ICloudAccess: CloudAccess {
    public static let container = "iCloud.app.potterwatch.player"
    /// `brctl monitor -t` runs its query this many seconds, then stops by itself.
    public static let monitorSeconds = 5
    /// If brctl is still running this long after `monitorSeconds`, the tool stops it.
    static let monitorGrace: Duration = .seconds(1)
    /// After asking for the placeholders that are left, the tool waits at most this long.
    public static let downloadWait: Duration = .seconds(3)
    /// How often the tool checks whether a requested file has arrived.
    static let pollInterval: Duration = .milliseconds(100)
    /// After a monitor run, the next commands skip it for this many seconds, unless `--fetch`.
    public static let freshFor: TimeInterval = 60

    /// `~/Library/Caches/app.potterwatch.cli/last-fetch`: an empty file whose modification time
    /// is the end of the last monitor run. Never inside the iCloud folder.
    public static var defaultMarker: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("app.potterwatch.cli", isDirectory: true)
            .appendingPathComponent("last-fetch")
    }

    /// `brctl monitor -t 5 iCloud.app.potterwatch.player`, as docs/proof-result.md recommends.
    static var monitorArguments: [String] {
        ["monitor", "-t", String(monitorSeconds), container]
    }

    public let status: CloudStatusReader
    let runMonitor: @Sendable () async -> Void
    let request: @Sendable (URL) -> Void
    let sleep: @Sendable (Duration) async -> Void
    let marker: URL
    let now: @Sendable () -> Date

    public init() {
        self.init(
            status: .live,
            runMonitor: { await ICloudAccess.runBrctlMonitor() },
            request: { try? CloudFileStatus.requestDownload(at: $0) },
            sleep: { try? await Task.sleep(for: $0) },
            marker: ICloudAccess.defaultMarker,
            now: { Date() })
    }

    /// Tests pass a monitor that returns at once, a fake status, a sleep that does not sleep,
    /// a marker in a temporary folder and a fixed clock.
    init(
        status: CloudStatusReader,
        runMonitor: @escaping @Sendable () async -> Void,
        request: @escaping @Sendable (URL) -> Void,
        sleep: @escaping @Sendable (Duration) async -> Void,
        marker: URL,
        now: @escaping @Sendable () -> Date
    ) {
        self.status = status
        self.runMonitor = runMonitor
        self.request = request
        self.sleep = sleep
        self.marker = marker
        self.now = now
    }

    /// 1. Ask for every placeholder already known, so they download while brctl runs.
    /// 2. Unless the last monitor run ended less than `freshFor` seconds ago (and `force` is
    ///    false), run `brctl monitor` for at most `monitorSeconds` plus `monitorGrace`; it makes
    ///    the Mac pull phone files it has not heard of yet. Then mark the time.
    /// 3. Ask for the placeholders now in the folder and wait at most `downloadWait` for them.
    ///    This step runs every time, so a command never reads a placeholder.
    /// Longest added time: 5 + 1 + 3 = 9 seconds. Usual: about 5 seconds for the first command,
    /// then only the placeholder wait (usually none) for the next `freshFor` seconds.
    public func fetch(_ folder: PotterwatchFolder, force: Bool) async {
        for file in Self.placeholders(in: folder, status: status) { request(file) }
        if force || !monitorRanRecently() {
            await runMonitor()
            markMonitorRun()
        }
        _ = await Self.requestAndWait(
            Self.placeholders(in: folder, status: status),
            status: status, request: request, sleep: sleep)
    }

    /// True when the marker's modification time is less than `freshFor` seconds before `now`.
    /// A missing or unreadable marker means no.
    func monitorRanRecently() -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: marker.path),
              let last = attributes[.modificationDate] as? Date
        else { return false }
        let age = now().timeIntervalSince(last)
        return age >= 0 && age < Self.freshFor
    }

    /// Creates the marker if needed and sets its modification time to `now`. A marker that
    /// cannot be written is ignored: the tool then runs the monitor every time.
    func markMonitorRun() {
        let manager = FileManager.default
        try? manager.createDirectory(
            at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: marker.path) {
            _ = manager.createFile(atPath: marker.path, contents: Data())
        }
        try? manager.setAttributes([.modificationDate: now()], ofItemAtPath: marker.path)
    }

    /// The `.json` files in `shows/` and `state/` that are not downloaded yet.
    static func placeholders(in folder: PotterwatchFolder, status: CloudStatusReader) -> [URL] {
        [folder.shows, folder.state].flatMap { directory in
            ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
                .filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
                .sorted()
                .map { directory.appendingPathComponent($0) }
                .filter { !status.isDownloaded($0) }
        }
    }

    /// Asks for each file once, then checks every `pollInterval` until all have arrived or
    /// `downloadWait` has passed. Returns the files still not downloaded.
    static func requestAndWait(
        _ files: [URL],
        status: CloudStatusReader,
        request: (URL) -> Void,
        sleep: (Duration) async -> Void
    ) async -> [URL] {
        for file in files { request(file) }
        var waiting = files.filter { !status.isDownloaded($0) }
        let checks = Int(downloadWait / pollInterval)
        var done = 0
        while !waiting.isEmpty && done < checks {
            await sleep(pollInterval)
            done += 1
            waiting = waiting.filter { !status.isDownloaded($0) }
        }
        return waiting
    }

    /// Runs `/usr/bin/brctl monitor -t 5 <container>` and waits for it. brctl exits with status 1
    /// when its timer runs out, which is the normal end, so the status is ignored. If brctl is
    /// missing or fails, the tool goes on without it.
    static func runBrctlMonitor() async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/brctl")
        process.arguments = monitorArguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(monitorSeconds) + monitorGrace
        while process.isRunning && clock.now < deadline {
            try? await Task.sleep(for: pollInterval)
        }
        guard process.isRunning else { return }
        process.terminate()
        let killDeadline = clock.now + .seconds(1)
        while process.isRunning && clock.now < killDeadline {
            try? await Task.sleep(for: pollInterval)
        }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
}

extension CLIEnvironment {
    /// The real iCloud folder gets `ICloudAccess`. A folder from `POTTERWATCH_DIR` is a plain
    /// folder and gets `LocalFolderAccess`. Same rule as `PotterwatchFolder.resolve`.
    public static func cloudAccess(environment: [String: String]) -> any CloudAccess {
        if let override = environment["POTTERWATCH_DIR"], !override.isEmpty {
            return LocalFolderAccess()
        }
        return ICloudAccess()
    }
}
