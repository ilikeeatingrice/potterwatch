import Foundation

/// The wording plan 05 adds: the hidden-count line, storage, and the Settings lines.
extension Formats {
    /// `Hidden by your filters: 210 played episodes and 3 short previews.` Nil when the filters
    /// hide nothing.
    public static func hiddenLine(_ counts: HiddenCounts) -> String? {
        var parts: [String] = []
        if counts.played > 0 {
            parts.append(counts.played == 1 ? "1 played episode" : "\(counts.played) played episodes")
        }
        if counts.previews > 0 {
            parts.append(counts.previews == 1 ? "1 short preview" : "\(counts.previews) short previews")
        }
        guard !parts.isEmpty else { return nil }
        return "Hidden by your filters: " + parts.joined(separator: " and ") + "."
    }

    /// `0 MB`, `142 MB`, `1.2 GB`. Decimal units, as iOS Settings counts storage.
    public static func storage(_ bytes: Int) -> String {
        guard bytes > 0 else { return "0 MB" }
        let megabytes = Double(bytes) / 1_000_000
        if megabytes >= 1000 {
            return String(format: "%.1f GB", megabytes / 1000)
        }
        return "\(max(1, Int(megabytes.rounded()))) MB"
    }

    /// `3 episodes · 142 MB`, or `Nothing saved on the phone`.
    public static func savedLine(count: Int, bytes: Int) -> String {
        guard count > 0 else { return "Nothing saved on the phone" }
        return "\(episodes(count)) · \(storage(bytes))"
    }

    /// `Last background check today at 6:12`, `Last background check Dec 2 at 23:05`.
    public static func backgroundCheckLine(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return "No background check yet" }
        let time = timeOfDay(date, calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) {
            return "Last background check today at \(time)"
        }
        return "Last background check \(shortDate(date, now: now, calendar: calendar)) at \(time)"
    }

    /// The note on an episode row when a save by hand found no room (less than 5 GB would stay
    /// free).
    public static let noSpaceNote = "Not saved: not enough free space"

    private static func timeOfDay(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "H:mm"
        return formatter.string(from: date)
    }
}
