import Foundation

public enum DurationParser {
    /// Accepts `3260`, `3260.7`, `54:20`, `1:02:03`. Nil for anything else.
    public static func seconds(from raw: String) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 3 else { return nil }
        var total = 0.0
        for part in parts {
            guard let number = Double(part), number >= 0 else { return nil }
            total = total * 60 + number
        }
        return Int(total)
    }
}
