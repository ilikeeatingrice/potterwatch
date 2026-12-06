import Foundation
import Testing

/// Loads `Fixtures/<name>`, for example `fixture("card.json")`.
func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    return try Data(contentsOf: url.appendingPathComponent(name))
}

/// A new empty folder that the caller may fill. Each call returns a different one.
func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("potterwatch-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// `date("2026-12-03T10:00:00Z")`
func date(_ iso: String) -> Date {
    ISO8601DateFormatter().date(from: iso)!
}
