import Foundation
import PotterwatchCore
@testable import PotterwatchAppCore

/// A folder whose listing and status the test sets by hand. Writes go nowhere.
struct ScriptedCloudFolder: CloudFolder {
    var listing: CardListing
    var currentStatus: CloudStatus = .available

    var status: CloudStatus { currentStatus }
    func listCards() async throws -> CardListing { listing }
    func write(_ card: ShowCard) async throws {}
    func removeCard(id: String) async throws {}
    func write(_ state: ShowState) async throws {}
    func loadStates() async throws -> [ShowState] { [] }
    func uploadProblem(showId: String) async -> CloudUploadProblem? { nil }
    func changes() async -> AsyncStream<Void> { AsyncStream { _ in } }
}

extension World {
    var cloud: DirectoryCloudFolder { DirectoryCloudFolder(root: cloudRoot) }
    var stateWriter: StateWriter { StateWriter(database: database, cloud: cloud, now: clock.closure) }
}
