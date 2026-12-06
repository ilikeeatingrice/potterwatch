import Foundation
import Observation
import PotterwatchAppCore
import PotterwatchCore
import UIKit

/// Everything a screen needs about one show.
struct ShowDetail: Equatable {
    var show: ShowRecord
    var episodes: [EpisodeRecord]
    var episodeCount: Int
    var cadence: String?
    /// What the two filters hide (plan 05, the line under the list).
    var hidden: HiddenCounts
}

/// The composition root. Owns the database and every part, decides when feeds are checked,
/// and keeps the lists the screens show.
@MainActor
@Observable
final class AppModel {
    nonisolated static let checkInterval: TimeInterval = 15 * 60

    let library: Library
    let playback: PlaybackController

    private(set) var continueItems: [EpisodeItem] = []
    private(set) var newItems: [EpisodeItem] = []
    private(set) var shows: [ShowSummary] = []
    private(set) var lastFeedCheckAt: Date?
    /// Goes up by one on every reload. Screens that load their own data use it as a task id.
    private(set) var revision = 0
    /// What Shows and Settings say about iCloud (plan 05).
    private(set) var cloudReport = CloudReport(status: .notReady)
    private(set) var downloadSettings = DownloadSettings()
    /// Filled when Settings opens; it walks the downloads folder.
    private(set) var downloadUsage = DownloadUsage(count: 0, bytes: 0)
    private(set) var lastBackgroundCheckAt: Date?
    /// Task 09: the playing episode as the database has it now. `playback.current` is a copy
    /// taken when playback started, so its download state goes stale; the player's and Home
    /// panel's download buttons read this one instead (`freshest(_:)`). Refreshed in `reload()`.
    private(set) var playingEpisode: EpisodeRecord?
    /// Task 09: whether the phone is on Wi-Fi, for "Waiting for Wi-Fi". Views ask
    /// `downloadStatus(for:)`, never this.
    @ObservationIgnored let network: NetworkWatch

    @ObservationIgnored private let cloud: any CloudFolder
    @ObservationIgnored private let refresher: FeedRefresher
    @ObservationIgnored private let stateWriter: StateWriter
    @ObservationIgnored private let cardSync: CardSync
    @ObservationIgnored private let prepareCloud: @MainActor () async -> Void
    @ObservationIgnored private var nowPlaying: NowPlayingBridge?
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored private var started = false
    @ObservationIgnored private var checking = false
    @ObservationIgnored private let downloader: (any Downloader)?
    @ObservationIgnored private let downloads: Downloads?
    @ObservationIgnored private let health: CloudHealth
    @ObservationIgnored private let cycle: CheckCycle
    @ObservationIgnored private let artworkStore: ArtworkStore
    @ObservationIgnored private let adder: ShowAdder
    @ObservationIgnored private let remover: ShowRemover
    @ObservationIgnored private let badge: BadgeUpdater?
    @ObservationIgnored private var listeningForDownloads = false
    /// Task 10b: the owner has the app in front. The icon number counts what arrived while he
    /// did not (`reload()`), so nothing raises it while this is true.
    @ObservationIgnored private var inFront = false

    init(
        database: AppDatabase,
        cloud: any CloudFolder,
        engine: any AudioEngine,
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date,
        prepareCloud: @escaping @MainActor () async -> Void = {},
        downloader: (any Downloader)? = nil,
        downloadsRoot: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PotterwatchDownloads", isDirectory: true),
        coversRoot: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PotterwatchCovers", isDirectory: true),
        badge: BadgeUpdater? = nil,
        downloadClock: (@Sendable () -> Date)? = nil,
        freeSpace: @escaping @Sendable () -> Int64? = { nil },
        network: NetworkWatch? = nil,
        streamFile: (@Sendable (EpisodeRecord) -> URL?)? = nil
    ) {
        self.network = network ?? NetworkWatch()
        self.now = now
        self.cloud = cloud
        self.prepareCloud = prepareCloud
        self.downloader = downloader
        self.badge = badge
        library = Library(database: database)
        let covers = Covers(
            store: CoverStore(root: coversRoot, now: now), transport: transport,
            showCovers: { (try? Library(database: database).showCoverAddresses()) ?? [] })
        let artworkStore = ArtworkStore(covers: covers)
        self.artworkStore = artworkStore
        ArtworkStore.shared = artworkStore
        let addresses = Array((try? library.showCoverAddresses()) ?? [])
        Task { await artworkStore.preload(addresses) }
        refresher = FeedRefresher(
            database: database, client: FeedClient(transport: transport), cloud: cloud, now: now)
        stateWriter = StateWriter(database: database, cloud: cloud, now: now)
        cardSync = CardSync(
            database: database, cloud: cloud, refresher: refresher, stateWriter: stateWriter,
            now: now)
        let store = DownloadStore(root: downloadsRoot)
        let downloads = downloader.map {
            Downloads(database: database, downloader: $0, store: store, now: downloadClock ?? now,
                      freeBytes: freeSpace)
        }
        self.downloads = downloads
        playback = PlaybackController(
            library: library, engine: engine, stateWriter: stateWriter, now: now,
            // `streamFile`: only the UI test world, whose addresses are not real; it plays a
            // local file for an episode that is not downloaded.
            localFile: { store.playableFile(for: $0) ?? streamFile?($0) })
        health = CloudHealth(database: database, cloud: cloud, stateWriter: stateWriter)
        cycle = CheckCycle(
            database: database, cardSync: cardSync, refresher: refresher, stateWriter: stateWriter,
            downloads: downloads, health: health, now: now)
        adder = ShowAdder(
            database: database, cloud: cloud, transport: transport, stateWriter: stateWriter, now: now)
        remover = ShowRemover(database: database, cloud: cloud, downloads: downloads, now: now)
    }

    /// The model the app runs with. On a phone: the real iCloud folder. In the simulator:
    /// a plain folder in the app's Documents. With `-uiTestWorld`: the UI test's world.
    static func make() -> AppModel {
        if ProcessInfo.processInfo.arguments.contains("-uiTestWorld") {
            return UITestWorld.makeModel()
        }
        let support = URL.applicationSupportDirectory.appendingPathComponent("Potterwatch", isDirectory: true)
        let database = (try? AppDatabase(path: support.appendingPathComponent("potterwatch.sqlite").path))
            ?? (try! AppDatabase.inMemory())
        let downloadsRoot = support.appendingPathComponent("Downloads", isDirectory: true)
        let coversRoot = URL.cachesDirectory.appendingPathComponent("Covers", isDirectory: true)
        let downloader = BackgroundDownloads(store: DownloadStore(root: downloadsRoot))
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let freeSpace = debugFreeSpace() ?? { BackgroundDownloads.freeBytes(at: home) }
        #if targetEnvironment(simulator)
        let root = URL.documentsDirectory.appendingPathComponent("PotterwatchCloud", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: root.appendingPathComponent("shows"), withIntermediateDirectories: true)
        return AppModel(
            database: database, cloud: debugCloud(DirectoryCloudFolder(root: root)),
            engine: AVPlayerEngine(), transport: URLSessionTransport(), now: { Date() },
            downloader: downloader, downloadsRoot: downloadsRoot, coversRoot: coversRoot,
            badge: BadgeUpdater(),
            downloadClock: debugDownloadClock(), freeSpace: freeSpace)
        #else
        let folder = ICloudFolder()
        return AppModel(
            database: database, cloud: debugCloud(folder), engine: AVPlayerEngine(),
            transport: URLSessionTransport(), now: { Date() },
            prepareCloud: { await folder.start() },
            downloader: downloader, downloadsRoot: downloadsRoot, coversRoot: coversRoot,
            badge: BadgeUpdater(),
            downloadClock: debugDownloadClock(), freeSpace: freeSpace)
        #endif
    }

    /// Debug builds, for the phone checklist: `-simulateICloudFull` makes every file read as
    /// stuck because iCloud is full, without filling the owner's iCloud.
    static func debugCloud(_ cloud: any CloudFolder) -> any CloudFolder {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-simulateICloudFull") {
            return SimulatedFullCloudFolder(base: cloud)
        }
        #endif
        return cloud
    }

    /// Debug builds, for the phone checklist: `-cleanupClockOffsetHours 25` moves only the
    /// download rules' clock forward, so the 24-hour rules can be seen at once. Listening
    /// times, feed checks and state files keep the real clock.
    private static func debugDownloadClock() -> (@Sendable () -> Date)? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-cleanupClockOffsetHours"),
           index + 1 < arguments.count, let hours = Double(arguments[index + 1]) {
            let offset = hours * 3600
            return { Date().addingTimeInterval(offset) }
        }
        #endif
        return nil
    }

    /// Debug builds, for the phone checklist: `-simulateFreeSpaceGB 4` makes the download rules
    /// see that much free space, so the floor can be seen without filling the phone.
    static func debugFreeSpace() -> (@Sendable () -> Int64?)? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-simulateFreeSpaceGB"),
           index + 1 < arguments.count, let gigabytes = Double(arguments[index + 1]) {
            let bytes = Int64(gigabytes * 1_000_000_000)
            return { bytes }
        }
        #endif
        return nil
    }

    // MARK: Life cycle

    /// Runs once at launch.
    func start() async {
        guard !started else { return }
        started = true
        let bridge = NowPlayingBridge(playback: playback)
        nowPlaying = bridge
        playback.onSave = { [weak self] in self?.reload() }
        playback.onNowPlayingChange = { [weak bridge] in bridge?.update() }
        playback.startListening()
        listenForDownloads()
        // Launched to the front: the owner opened the app. Launched by iOS for a background
        // refresh: he did not, and the icon number must not clear.
        if UIApplication.shared.applicationState != .background { appBecameActive() }
        reload()
        playback.restoreLast()
        await prepareCloud()
        watchCloud()
        await downloads?.reconcile()
        BackgroundRefresh.schedule()
        await cameToFront()
        await badge?.askOnce()
    }

    /// The owner has the app in front (launch to the front, return from the background): the
    /// icon number counts from now, so it goes to zero. Works before `start()` has finished.
    func appBecameActive() {
        inFront = true
        try? library.noteAppOpen(at: now())
        badge?.show(0)
    }

    /// The app came to the front: read the cards, and check feeds if the last check is older
    /// than 15 minutes (design 6.1).
    func cameToFront() async {
        guard started else { return }
        let last = lastFeedCheckAt ?? .distantPast
        await runCheck(feeds: now().timeIntervalSince(last) > Self.checkInterval)
    }

    /// The owner pulled down on Home or Shows.
    func pullToRefresh() async {
        await runCheck(feeds: true)
    }

    /// iOS ran the background refresh (design 6.1). The app may have been launched for it alone,
    /// so this does not rely on `start()`.
    func backgroundRefresh() async {
        BackgroundRefresh.schedule()
        await prepareCloud()
        listenForDownloads()
        cloudReport = await cycle.runInBackground()
        reload()
        if network.onWiFi || downloadSettings.allowCellular {
            await artworkStore.prefetch(showCoverAddressesInListOrder())
        }
    }

    /// iOS woke the app because background downloads ended. Their events are recorded by the
    /// download listener; this returns once the system has delivered them all.
    func finishBackgroundDownloads() async {
        listenForDownloads()
        await (downloader as? BackgroundDownloads)?.waitForBackgroundEvents()
    }

    /// The app is going to the background: save the position and write changed state files.
    func wentToBackground() async {
        // Episodes a feed check found while he had the app open are not "arrived since he last
        // had it open": count from now.
        inFront = false
        try? library.noteAppOpen(at: now())
        badge?.show(0)
        await playback.saveForBackground()
        await stateWriter.flush(.background)
        BackgroundRefresh.schedule()
    }

    // MARK: Actions

    func play(_ key: EpisodeKey) async {
        Haptics.tap()
        await playback.play(key)
    }

    func togglePlayback() async {
        Haptics.tap()
        await playback.toggle()
    }

    /// Through the player, so the episode it holds changes with the mark (phone check 28).
    /// The player reloads the lists (`onSave`) and writes the state file.
    func markPlayed(_ key: EpisodeKey) async {
        await playback.markPlayed(key)
    }

    func markUnplayed(_ key: EpisodeKey) async {
        await playback.markUnplayed(key)
    }

    /// "Clear" on a New row: the episode leaves New for good; it is not played. Nothing about
    /// "new" goes to iCloud, so no state file is written. No haptic: "Mark as played" has none.
    func clearFromNew(_ key: EpisodeKey) {
        try? library.clearFromNew(key)
        reload()
    }

    /// "Clear all" in the New heading.
    func clearAllNew() {
        try? library.clearAllNew()
        reload()
    }

    func setSort(showId: String, _ sort: PotterwatchCore.SortOrder) async {
        try? library.setSort(showId: showId, sort)
        reload()
        await stateWriter.flush(.pause)
    }

    func detail(showId: String) -> ShowDetail? {
        guard let show = try? library.show(id: showId) else { return nil }
        let all = (try? library.allEpisodes(showId: showId)) ?? []
        let episodes = (try? library.episodes(showId: showId)) ?? []
        let live = all.filter { !$0.goneFromFeed }
        return ShowDetail(
            show: show, episodes: episodes, episodeCount: live.count,
            cadence: Formats.cadence(live.compactMap(\.publishedAt)),
            hidden: (try? library.hiddenCounts(showId: showId)) ?? HiddenCounts(played: 0, previews: 0))
    }

    /// History (design 7.8): the newest `limit` listened episodes grouped by day, and whether
    /// older ones exist. The playing episode stays on the list while it plays.
    func history(limit: Int) -> (days: [HistoryDay], hasMore: Bool) {
        guard let page = try? library.history(limit: limit, playing: playback.current?.id) else {
            return ([], false)
        }
        return (History.days(page.entries, calendar: .app), page.hasMore)
    }

    // MARK: Plan 05 actions

    /// True when this model can download (it has a downloader).
    var canDownload: Bool { downloads != nil }

    /// Task 09: what an episode row's download button shows. Nil: no button (the model cannot
    /// download, or the episode has nothing to fetch and nothing on the phone).
    func downloadStatus(for episode: EpisodeRecord) -> DownloadStatus? {
        guard canDownload else { return nil }
        return episode.downloadStatus(
            onWiFi: network.onWiFi, allowCellular: downloadSettings.allowCellular)
    }

    /// The newest copy of an episode the screens hold: `playingEpisode` for the one playing
    /// (whose `playback.current` copy is stale), else the item's own.
    func freshest(_ item: EpisodeItem) -> EpisodeRecord {
        if let playingEpisode, playingEpisode.key == item.id { return playingEpisode }
        return item.episode
    }

    func setFilters(showId: String, unplayedOnly: Bool, hidePreviews: Bool) async {
        try? library.setFilters(showId: showId, unplayedOnly: unplayedOnly, hidePreviews: hidePreviews)
        reload()
        await stateWriter.flush(.pause)
    }

    func saveToPhone(_ key: EpisodeKey) async {
        await downloads?.save(key)
        reload()
    }

    func removeDownload(_ key: EpisodeKey) async {
        await downloads?.remove(key)
        reload()
    }

    func addShow(_ text: String) async throws -> AddShowResult {
        let result = try await adder.add(text)
        reload()
        return result
    }

    func removeShow(_ showId: String) async {
        await remover.remove(showId: showId)
        reload()
    }

    func setAllowCellularDownloads(_ allow: Bool) async {
        try? library.setAllowCellularDownloads(allow)
        reload()
        await downloads?.restartAll()
        reload()
    }

    /// Settings opened: read the iCloud state and the storage used now.
    func refreshSettings() async {
        cloudReport = await health.report()
        downloadUsage = downloads?.usage() ?? DownloadUsage(count: 0, bytes: 0)
    }

    // MARK: Private

    /// One check through `CheckCycle` (cards, feeds when asked, downloads, iCloud).
    private func runCheck(feeds: Bool) async {
        if feeds {
            guard !checking else { return }
            checking = true
        }
        cloudReport = await cycle.run(checkFeeds: feeds)
        if feeds { checking = false }
        reload()
        if feeds, network.onWiFi || downloadSettings.allowCellular {
            let addresses = showCoverAddressesInListOrder()
            Task { await artworkStore.prefetch(addresses) }
        }
    }

    private func showCoverAddressesInListOrder() -> [String] {
        let addresses = (try? library.showCoverAddresses()) ?? []
        return shows.compactMap(\.show.artworkUrl).filter { addresses.contains($0) }
    }

    private func watchCloud() {
        Task { [weak self] in
            guard let stream = await self?.cloud.changes() else { return }
            for await _ in stream {
                await self?.runCheck(feeds: false)
            }
        }
    }

    /// Records every download event. Started once, at launch or by a background wake-up.
    private func listenForDownloads() {
        guard !listeningForDownloads, let downloader, let downloads else { return }
        listeningForDownloads = true
        Task { [weak self] in
            for await event in await downloader.events() {
                await downloads.handle(event)
                self?.reload()
            }
        }
    }

    func reload() {
        let stamp = now()
        continueItems = (try? library.continueListening(now: stamp)) ?? []
        newItems = (try? library.newEpisodes(now: stamp)) ?? []
        shows = (try? library.shows(now: stamp)) ?? []
        lastFeedCheckAt = (try? library.lastFeedCheckAt()) ?? nil
        downloadSettings = (try? library.downloadSettings()) ?? DownloadSettings()
        lastBackgroundCheckAt = (try? library.lastBackgroundCheckAt()) ?? nil
        playingEpisode = playback.current.flatMap { try? library.item($0.id)?.episode }
        // While he looks at the app the icon shows nothing; a background refresh raises it.
        badge?.show(inFront ? 0 : ((try? library.iconNumber(now: stamp)) ?? 0))
        revision += 1
    }
}
