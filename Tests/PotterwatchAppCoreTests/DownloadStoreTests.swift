import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadStoreTests {
    private func episode(_ guid: String, audioUrl: String = "https://example.com/a.mp3",
                         type: String? = "audio/mpeg") -> EpisodeRecord {
        var record = EpisodeRecord(
            showId: showA, guid: guid, title: guid, audioUrl: audioUrl,
            firstSeenAt: date("2026-12-01T00:00:00Z"))
        record.audioType = type
        return record
    }

    @Test func aFileNameIsStableSafeAndPerShow() {
        let name = DownloadStore.file(for: episode("https://example.com/ep/1?x=/y"))
        #expect(name == DownloadStore.file(for: episode("https://example.com/ep/1?x=/y")))
        #expect(name.hasPrefix("\(showA)/"))
        #expect(name.hasSuffix(".mp3"))
        #expect(name.split(separator: "/").count == 2)
        #expect(name != DownloadStore.file(for: episode("ep-2")))
    }

    @Test func theExtensionFollowsTheAudioTypeThenTheAddress() {
        #expect(DownloadStore.file(for: episode("a", type: "audio/x-m4a")).hasSuffix(".m4a"))
        #expect(DownloadStore.file(for: episode("a", audioUrl: "https://x.com/a.M4A?t=1", type: nil)).hasSuffix(".m4a"))
        #expect(DownloadStore.file(for: episode("a", audioUrl: "https://x.com/play?id=1", type: nil)).hasSuffix(".mp3"))
    }

    @Test func movingAFileIntoPlaceReplacesAnOldOneAndIsLeftOutOfBackups() throws {
        let world = try World()
        let store = world.downloadStore
        let name = DownloadStore.file(for: episode("ep-1"))
        #expect(try store.moveIntoPlace(world.temporaryAudio(bytes: 10), as: name) == 10)
        #expect(try store.moveIntoPlace(world.temporaryAudio(bytes: 2500), as: name) == 2500)
        #expect(store.size(name) == 2500)
        let values = try store.root.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func onlyADownloadedEpisodeWithItsFileIsPlayable() throws {
        let world = try World()
        let store = world.downloadStore
        var record = episode("ep-1")
        let name = DownloadStore.file(for: record)
        #expect(store.playableFile(for: record) == nil)
        record.downloadState = .downloaded
        record.downloadFile = name
        #expect(store.playableFile(for: record) == nil)
        _ = try store.moveIntoPlace(world.temporaryAudio(), as: name)
        #expect(store.playableFile(for: record) == store.url(for: name))
        record.downloadState = .queued
        #expect(store.playableFile(for: record) == nil)
    }

    @Test func totalBytesCountsEveryFileAndDeleteRemovesOne() throws {
        let world = try World()
        let store = world.downloadStore
        #expect(store.totalBytes() == 0)
        _ = try store.moveIntoPlace(world.temporaryAudio(bytes: 300), as: "\(showA)/one.mp3")
        _ = try store.moveIntoPlace(world.temporaryAudio(bytes: 200), as: "\(showB)/two.mp3")
        #expect(store.totalBytes() == 500)
        #expect(Set(store.allFiles()) == ["\(showA)/one.mp3", "\(showB)/two.mp3"])
        store.delete("\(showA)/one.mp3")
        #expect(store.totalBytes() == 200)
        #expect(!store.exists("\(showA)/one.mp3"))
    }

    @Test func aRequestTravelsInTheTaskDescription() {
        let request = DownloadRequest(
            key: EpisodeKey(showId: showA, guid: "ep/1"), url: "https://example.com/a.mp3",
            file: "\(showA)/abc.mp3", allowsCellular: false)
        #expect(DownloadRequest(taskDescription: request.taskDescription) == request)
        #expect(DownloadRequest(taskDescription: "not json") == nil)
    }
}
