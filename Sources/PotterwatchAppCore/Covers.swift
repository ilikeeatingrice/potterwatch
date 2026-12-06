import Foundation
import PotterwatchCore

/// Disk first, then the network. A cover is fetched once per address at a time; a failed fetch
/// writes nothing and is tried again on the next call.
public actor Covers {
    /// How many covers the background fetch downloads at once.
    public static let prefetchWidth = 3
    private let store: CoverStore
    private let transport: any HTTPTransport
    private let showCovers: @Sendable () -> Set<String>
    private var downloads: [String: Task<Data?, Never>] = [:]

    public init(store: CoverStore, transport: any HTTPTransport,
                showCovers: @escaping @Sendable () -> Set<String>) {
        self.store = store
        self.transport = transport
        self.showCovers = showCovers
    }

    /// The shrunk JPEG from disk only, or nil. Never touches the network.
    public func cachedData(for address: String) -> Data? {
        store.read(address)
    }

    /// Disk, else download, shrink and save. Concurrent calls share one download per address.
    public func data(for address: String) async -> Data? {
        if let data = store.read(address) { return data }
        if let download = downloads[address] { return await download.value }
        let download = Task { await fetch(address) }
        downloads[address] = download
        return await download.value
    }

    private func fetch(_ address: String) async -> Data? {
        defer { downloads[address] = nil }
        do {
            let response = try await transport.get(address, headers: [:])
            guard (200...299).contains(response.status),
                  let data = CoverShrinker.jpeg(from: response.body) else { return nil }
            try store.write(data, for: address, keeping: showCovers())
            return data
        } catch {
            return nil
        }
    }

    /// Fetches missing addresses once, at most `prefetchWidth` at a time, and waits for all.
    public func prefetch(_ addresses: [String]) async {
        var seen: Set<String> = []
        var pending = addresses.filter { seen.insert($0).inserted && !store.has($0) }.makeIterator()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.prefetchWidth {
                guard let address = pending.next() else { break }
                group.addTask { _ = await self.data(for: address) }
            }
            while await group.next() != nil {
                if let address = pending.next() {
                    group.addTask { _ = await self.data(for: address) }
                }
            }
        }
    }
}
