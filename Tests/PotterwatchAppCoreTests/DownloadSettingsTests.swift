import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct DownloadSettingsTests {
    @Test func theDefaultIsWiFiOnly() throws {
        let world = try World()
        #expect(try world.library.downloadSettings() == DownloadSettings(allowCellular: false))
    }

    @Test func theMobileDataSettingIsRemembered() throws {
        let world = try World()
        try world.library.setAllowCellularDownloads(true)
        #expect(try world.library.downloadSettings() == DownloadSettings(allowCellular: true))
        try world.library.setAllowCellularDownloads(false)
        #expect(try world.library.downloadSettings() == DownloadSettings(allowCellular: false))
    }

    @Test func theLastBackgroundCheckIsRecorded() throws {
        let world = try World()
        #expect(try world.library.lastBackgroundCheckAt() == nil)
        try world.library.recordBackgroundCheck(at: date("2026-12-04T06:12:00Z"))
        #expect(try world.library.lastBackgroundCheckAt() == date("2026-12-04T06:12:00Z"))
    }
}
