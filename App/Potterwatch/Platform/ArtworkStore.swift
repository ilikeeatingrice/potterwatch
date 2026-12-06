import Foundation
import PotterwatchAppCore
import UIKit

/// One prepared image per address. Disk storage and downloads belong to Covers.
actor ArtworkStore {
    @MainActor static var shared = ArtworkStore()

    /// NSCache synchronizes reads and writes, including the first-frame lookup.
    private final class Memory: @unchecked Sendable {
        let images = NSCache<NSString, UIImage>()
    }

    private nonisolated let memory = Memory()
    private let covers: Covers?

    init(covers: Covers? = nil) {
        self.covers = covers
    }

    nonisolated func cachedImage(for address: String) -> UIImage? {
        memory.images.object(forKey: address as NSString)
    }

    func image(for address: String) async -> UIImage? {
        if let image = cachedImage(for: address) { return image }
        guard let data = await covers?.data(for: address) else { return nil }
        return await prepare(data, for: address)
    }

    /// Disk only: launch must never fetch covers merely to warm memory.
    func preload(_ addresses: [String]) async {
        for address in addresses where cachedImage(for: address) == nil {
            guard let data = await covers?.cachedData(for: address) else { continue }
            _ = await prepare(data, for: address)
        }
    }

    func prefetch(_ addresses: [String]) async {
        await covers?.prefetch(addresses)
        await preload(addresses)
    }

    // UIImage construction runs on this actor, away from the main actor.
    private func prepare(_ data: Data, for address: String) async -> UIImage? {
        if let image = cachedImage(for: address) { return image }
        guard let image = UIImage(data: data) else { return nil }
        let prepared = await image.byPreparingForDisplay() ?? image
        memory.images.setObject(prepared, forKey: address as NSString)
        return prepared
    }
}
