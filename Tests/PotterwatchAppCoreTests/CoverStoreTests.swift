import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct CoverStoreTests {
    @Test func aFileNameIsStableFlatAndHasSixteenHexCharacters() {
        let address = "https://example.com/a?x=/b"
        let name = CoverStore.file(for: address)
        #expect(name == CoverStore.file(for: address))
        #expect(name != CoverStore.file(for: "https://example.com/b"))
        #expect(name.count == 20)
        #expect(name.hasSuffix(".jpg"))
        #expect(name.prefix(16).allSatisfy { "0123456789abcdef".contains($0) })
        #expect(!name.contains("/"))
        #expect(CoverStore.file(for: "abc") == "ba7816bf8f01cfea.jpg")
    }

    @Test func writingCreatesTheFolderAndReadingReturnsTheBytes() throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = TestClock()
        let store = CoverStore(root: root.appendingPathComponent("Covers"), now: clock.closure)
        #expect(store.read("missing") == nil)
        #expect(!store.has("a"))
        #expect(store.totalBytes() == 0)
        try store.write(Data([1, 2, 3]), for: "a", keeping: [])
        #expect(store.has("a"))
        #expect(store.read("a") == Data([1, 2, 3]))
        #expect(store.url(for: "a") == store.root.appendingPathComponent(CoverStore.file(for: "a")))
        #expect(store.totalBytes() == 3)
        let attributes = try FileManager.default.attributesOfItem(atPath: store.url(for: "a").path)
        #expect(attributes[.modificationDate] as? Date == clock.now)
    }

    @Test func writingTheSameAddressReplacesOneFile() throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = TestClock()
        let store = CoverStore(root: root, now: clock.closure)
        try store.write(Data([1]), for: "a", keeping: [])
        clock.advance(10)
        try store.write(Data([2, 3]), for: "a", keeping: [])
        #expect(store.read("a") == Data([2, 3]))
        #expect(store.totalBytes() == 2)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == 1)
    }

    @Test func readingMakesTheOtherCoverTheOldest() throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = TestClock()
        let store = CoverStore(root: root, now: clock.closure)
        try store.write(Data(repeating: 1, count: 3), for: "a", keeping: [])
        clock.advance(10)
        try store.write(Data(repeating: 2, count: 3), for: "b", keeping: [])
        clock.advance(10)
        #expect(store.read("a") != nil)
        let attributes = try FileManager.default.attributesOfItem(atPath: store.url(for: "a").path)
        #expect(attributes[.modificationDate] as? Date == clock.now)
        CoverStore(root: root, limitBytes: 3, now: clock.closure).trim(keeping: [])
        #expect(store.has("a"))
        #expect(!store.has("b"))
    }

    @Test func trimmingAtTheLimitKeepsEverythingAndWritingOverItDeletesTheOldest() throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = TestClock()
        let store = CoverStore(root: root, limitBytes: 6, now: clock.closure)
        try store.write(Data(repeating: 1, count: 3), for: "a", keeping: [])
        store.trim(keeping: [])
        #expect(store.has("a"))
        clock.advance(10)
        try store.write(Data(repeating: 2, count: 3), for: "b", keeping: [])
        store.trim(keeping: [])
        #expect(store.has("a") && store.has("b"))
        clock.advance(10)
        try store.write(Data(repeating: 3, count: 3), for: "c", keeping: [])
        #expect(!store.has("a"))
        #expect(store.has("b") && store.has("c"))
        #expect(store.totalBytes() == 6)
    }

    @Test(arguments: [Int64(3), Int64(6)])
    func episodeCoversGoBeforeShowCoversThenTheOldestShowGoes(_ limit: Int64) throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = TestClock()
        let store = CoverStore(root: root, now: clock.closure)
        try store.write(Data(repeating: 1, count: 3), for: "show-a", keeping: [])
        clock.advance(10)
        try store.write(Data(repeating: 2, count: 3), for: "show-b", keeping: [])
        clock.advance(10)
        try store.write(Data(repeating: 3, count: 3), for: "episode", keeping: [])
        let shows: Set<String> = ["show-a", "show-b"]
        CoverStore(root: root, limitBytes: limit, now: clock.closure).trim(keeping: shows)
        #expect(!store.has("episode"))
        #expect(store.has("show-a") == (limit == 6))
        #expect(store.has("show-b"))
        #expect(store.totalBytes() == limit)
    }
}
