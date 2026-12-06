import Foundation
import GRDB
import PotterwatchCore

/// Why agent changes are not arriving (design 7.2 and 11). Shows displays the title and the
/// reason in place of the note about the agent.
public enum CloudNotice: Equatable, Sendable {
    case signedOut
    case offForApp
    case full

    public static let title = "Agent changes are not arriving"

    public var reason: String {
        switch self {
        case .signedOut:
            "This iPhone is not signed in to iCloud, or iCloud Drive is off. Shows you add here wait on the phone."
        case .offForApp:
            "iCloud Drive is off for Potterwatch. Turn it on in Settings, under your name, then iCloud."
        case .full:
            "iCloud is full. Free some space in iCloud. The app sends its changes again by itself."
        }
    }
}

/// The state of the iCloud folder in one value: what Shows and Settings display.
public struct CloudReport: Equatable, Sendable {
    public var status: CloudStatus
    public var notice: CloudNotice?
    /// An upload error other than "full", once it outlasted plan 07's 30-second grace.
    public var otherProblem: String?

    public init(status: CloudStatus, notice: CloudNotice? = nil, otherProblem: String? = nil) {
        self.status = status
        self.notice = notice
        self.otherProblem = otherProblem
    }

    /// The iCloud line in Settings.
    public var settingsLine: String {
        if let notice { return notice.reason }
        if status == .notReady { return "Waiting for iCloud to answer." }
        if let otherProblem { return "iCloud has not uploaded some of the app's files: \(otherProblem)" }
        return "On. Agent changes arrive in about a minute."
    }
}

/// Turns `CloudFolder.status` and the upload errors of the phone's own files into one report,
/// and writes stuck files again. iCloud retries a stuck upload only after a fresh write
/// (docs/proof-result.md, "When iCloud is full"), so every check rewrites what is stuck; once
/// space is back, the rewrite is what makes the file upload.
public struct CloudHealth: Sendable {
    private let database: AppDatabase
    private let cloud: any CloudFolder
    private let stateWriter: StateWriter

    public init(database: AppDatabase, cloud: any CloudFolder, stateWriter: StateWriter) {
        self.database = database
        self.cloud = cloud
        self.stateWriter = stateWriter
    }

    public func report() async -> CloudReport {
        let status = await cloud.status
        switch status {
        case .signedOut: return CloudReport(status: status, notice: .signedOut)
        case .offForApp: return CloudReport(status: status, notice: .offForApp)
        case .notReady: return CloudReport(status: status)
        case .available: break
        }
        var report = CloudReport(status: status)
        for id in showIds() {
            switch await cloud.uploadProblem(showId: id) {
            case .quotaExceeded?:
                report.notice = .full
                return report
            case .other(let description)?:
                report.otherProblem = report.otherProblem ?? description
            case nil:
                break
            }
        }
        return report
    }

    /// Writes again the state file and the card of every show whose files iCloud did not
    /// upload. A card that is not in the folder is never made up here. Returns the show ids.
    @discardableResult
    public func rewriteStuckFiles() async -> [String] {
        guard await cloud.status == .available else { return [] }
        let present = Set(((try? await cloud.listCards())?.cards ?? []).map(\.id))
        var rewritten: [String] = []
        for id in showIds() {
            guard await cloud.uploadProblem(showId: id) != nil else { continue }
            if let state = try? stateWriter.state(showId: id) {
                try? await cloud.write(state)
            }
            if present.contains(id), let show = try? await database.writer.read({ db in
                try ShowRecord.fetchOne(db, key: id)
            }) {
                try? await cloud.write(show.card)
            }
            rewritten.append(id)
        }
        return rewritten
    }

    private func showIds() -> [String] {
        (try? database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM show WHERE removedAt IS NULL ORDER BY id")
        }) ?? []
    }
}

/// Debug builds only (`-simulateICloudFull`): the real folder, except that every file reads as
/// stuck because iCloud is full. A phone check uses it instead of filling a real iCloud account.
public struct SimulatedFullCloudFolder: CloudFolder {
    public let base: any CloudFolder

    public init(base: any CloudFolder) {
        self.base = base
    }

    public var status: CloudStatus {
        get async { await base.status }
    }

    public func listCards() async throws -> CardListing { try await base.listCards() }
    public func write(_ card: ShowCard) async throws { try await base.write(card) }
    public func removeCard(id: String) async throws { try await base.removeCard(id: id) }
    public func write(_ state: ShowState) async throws { try await base.write(state) }
    public func loadStates() async throws -> [ShowState] { try await base.loadStates() }
    public func uploadProblem(showId: String) async -> CloudUploadProblem? { .quotaExceeded }
    public func changes() async -> AsyncStream<Void> { await base.changes() }
}
