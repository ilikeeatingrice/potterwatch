import Foundation
import PotterwatchCore
import Testing
@testable import PotterwatchAppCore

private actor CoverTransport: HTTPTransport {
    enum Failure: Error { case offline }
    let response: HTTPResponse
    let fails: Bool
    var requests: [String] = []
    var inFlight = 0
    var peak = 0
    var held: Bool
    var releases: [CheckedContinuation<Void, Never>] = []
    var arrivals: [(Int, CheckedContinuation<Void, Never>)] = []

    init(status: Int = 200, body: Data = Data(), fails: Bool = false, held: Bool = false) {
        response = HTTPResponse(status: status, body: body)
        self.fails = fails
        self.held = held
    }

    func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse {
        #expect(headers.isEmpty)
        requests.append(url)
        inFlight += 1
        peak = max(peak, inFlight)
        let ready = arrivals.filter { requests.count >= $0.0 }
        arrivals.removeAll { requests.count >= $0.0 }
        for (_, continuation) in ready { continuation.resume() }
        if held { await withCheckedContinuation { releases.append($0) } }
        for _ in 0..<20 { await Task.yield() }
        defer { inFlight -= 1 }
        if fails { throw Failure.offline }
        return response
    }

    func waitForRequests(_ count: Int) async {
        if requests.count >= count { return }
        await withCheckedContinuation { arrivals.append((count, $0)) }
    }

    func release() {
        held = false
        let pending = releases
        releases.removeAll()
        for continuation in pending { continuation.resume() }
    }
}

@Suite struct CoversTests {
    @Test func diskDataNeverCallsTheTransportAndCachedDataNeverFetches() async throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = TestClock()
        let store = CoverStore(root: root, now: clock.closure)
        let transport = CoverTransport()
        let covers = Covers(store: store, transport: transport, showCovers: { [] })
        try store.write(Data([1, 2]), for: "cached", keeping: [])
        #expect(await covers.cachedData(for: "missing") == nil)
        #expect(await covers.cachedData(for: "cached") == Data([1, 2]))
        #expect(await covers.data(for: "cached") == Data([1, 2]))
        #expect(await transport.requests.isEmpty)
    }

    @Test func aMissingCoverIsDownloadedShrunkAndSaved() async throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CoverStore(root: root, now: TestClock().closure)
        let transport = CoverTransport(body: try coverPNG())
        let covers = Covers(store: store, transport: transport, showCovers: { [] })
        let data = try #require(await covers.data(for: "new"))
        let size = try coverSize(data)
        #expect(size.width == 600 && size.height == 400)
        #expect(store.read("new") == data)
        #expect(await transport.requests == ["new"])
    }

    @Test(arguments: ["status", "transport", "body"])
    func failuresWriteNothingAndTheNextCallRetries(_ failure: String) async throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CoverStore(root: root, now: TestClock().closure)
        let transport = CoverTransport(
            status: failure == "status" ? 404 : 200,
            body: failure == "body" ? Data("invalid".utf8) : try coverPNG(),
            fails: failure == "transport")
        let covers = Covers(store: store, transport: transport, showCovers: { [] })
        #expect(await covers.data(for: "bad") == nil)
        #expect(!store.has("bad"))
        #expect(await covers.data(for: "bad") == nil)
        #expect(store.totalBytes() == 0)
        #expect(await transport.requests == ["bad", "bad"])
    }

    @Test func concurrentCallsShareOneDownload() async throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CoverStore(root: root, now: TestClock().closure)
        let transport = CoverTransport(body: try coverPNG(), held: true)
        let covers = Covers(store: store, transport: transport, showCovers: { [] })
        async let first = covers.data(for: "same")
        async let second = covers.data(for: "same")
        await transport.waitForRequests(1)
        for _ in 0..<20 { await Task.yield() }
        await transport.release()
        let results = await (first, second)
        #expect(results.0 != nil && results.0 == results.1)
        #expect(await transport.requests == ["same"])
    }

    @Test func prefetchSkipsDiskDeduplicatesAndBoundsConcurrentRequests() async throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CoverStore(root: root, now: TestClock().closure)
        try store.write(Data([1]), for: "cached", keeping: [])
        let transport = CoverTransport(body: try coverPNG(), held: true)
        let covers = Covers(store: store, transport: transport, showCovers: { [] })
        let addresses = (0..<12).map { "cover-\($0)" }
        async let fetch: Void = covers.prefetch(["cached"] + addresses + addresses)
        await transport.waitForRequests(Covers.prefetchWidth)
        #expect(await transport.inFlight == Covers.prefetchWidth)
        await transport.release()
        await fetch
        let requests = await transport.requests
        #expect(requests.count == addresses.count)
        #expect(Set(requests) == Set(addresses))
        #expect(await transport.peak <= Covers.prefetchWidth)
        #expect(addresses.allSatisfy { store.has($0) })
    }

    @Test func downloadedCoversUseTheCurrentShowProtection() async throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let png = try coverPNG()
        let jpeg = try #require(CoverShrinker.jpeg(from: png))
        let clock = TestClock()
        let store = CoverStore(root: root, limitBytes: Int64(jpeg.count), now: clock.closure)
        try store.write(jpeg, for: "show", keeping: [])
        clock.advance(10)
        let covers = Covers(store: store, transport: CoverTransport(body: png), showCovers: { ["show"] })
        #expect(await covers.data(for: "episode") != nil)
        #expect(store.has("show"))
        #expect(!store.has("episode"))
    }
}
