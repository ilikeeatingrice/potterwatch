import Foundation

/// Every number and date the screens print, in one place so tests can pin the wording.
/// All functions take the calendar so tests can use UTC; the app passes `.current`.
public enum Formats {
    /// `31:12`, `0:05`, `1:02:03`. Whole seconds, rounded down.
    public static func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// `23:08 left` (the player).
    public static func clockLeft(position: Double, duration: Double) -> String {
        clock(max(0, duration - position)) + " left"
    }

    /// `23 min left` (lists and the mini bar). Never below `1 min left`.
    public static func minutesLeft(position: Double, duration: Double) -> String {
        let minutes = max(1, Int(max(0, duration - position) / 60))
        return "\(minutes) min left"
    }

    /// `52 min`, `1 h 5 min`, `2 h`. Nil when the feed gives no length.
    public static func length(_ seconds: Int?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let minutes = max(1, Int((Double(seconds) / 60).rounded()))
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// `Today`, `Yesterday`, `Nov 26`, or `Nov 26, 2025` for another year. Empty for no date.
    public static func relativeDay(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return "" }
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return shortDate(date, now: now, calendar: calendar)
    }

    /// A day heading in History: `Today`, `Yesterday`, `Tue, Dec 1`, or `Tue, Dec 1, 2025` for
    /// another year (mockup `History.dc.html`).
    public static func historyDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return formatter(sameYear ? "EEE, MMM d" : "EEE, MMM d, yyyy", calendar).string(from: date)
    }

    /// `Nov 26`, or `Nov 26, 2025` when the year differs from `now`.
    public static func shortDate(_ date: Date, now: Date, calendar: Calendar) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return formatter(sameYear ? "MMM d" : "MMM d, yyyy", calendar).string(from: date)
    }

    /// The large day number of a row on the One show screen: `03`.
    public static func dayNumber(_ date: Date?, calendar: Calendar) -> String {
        guard let date else { return "--" }
        return formatter("dd", calendar).string(from: date)
    }

    /// The month under the day number: `DEC`.
    public static func monthLabel(_ date: Date?, calendar: Calendar) -> String {
        guard let date else { return "" }
        return formatter("MMM", calendar).string(from: date).uppercased()
    }

    /// `Model Talk · Nov 26` on the player, upper-cased by the view.
    public static func showAndDate(_ show: String, _ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return show }
        return "\(show) · \(shortDate(date, now: now, calendar: calendar))"
    }

    /// The line at the top of Home: `Feeds checked 7:02`, `Feeds checked Nov 26`.
    public static func checkedLine(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return "Feeds not checked yet" }
        if calendar.isDate(date, inSameDayAs: now) {
            return "Feeds checked " + formatter("H:mm", calendar).string(from: date)
        }
        return "Feeds checked " + shortDate(date, now: now, calendar: calendar)
    }

    /// `1 episode`, `3 episodes`.
    public static func episodes(_ count: Int) -> String {
        count == 1 ? "1 episode" : "\(count) episodes"
    }

    /// `5 shows · 4 new`, or `5 shows` when nothing is new.
    public static func showsLine(shows: Int, new: Int) -> String {
        let first = shows == 1 ? "1 show" : "\(shows) shows"
        return new > 0 ? "\(first) · \(new) new" : first
    }

    /// `1.2×`.
    public static func speed(_ rate: Double) -> String {
        String(format: "%.1f×", rate)
    }

    /// How often a show publishes, from the gaps between its episode dates.
    /// Nil with fewer than three dated episodes.
    public static func cadence(_ dates: [Date]) -> String? {
        let sorted = dates.sorted()
        guard sorted.count >= 3 else { return nil }
        let gaps = zip(sorted.dropFirst(), sorted).map { $0.timeIntervalSince($1) / 86_400 }.sorted()
        let median = gaps[gaps.count / 2]
        switch median {
        case ..<1.5: return "Daily"
        case ..<4.5: return "Several times a week"
        case ..<10: return "Weekly"
        case ..<20: return "Every two weeks"
        case ..<45: return "Monthly"
        default: return "Now and then"
        }
    }

    /// `Weekly · 214 episodes`, or `214 episodes` when the cadence is unknown.
    public static func showLine(cadence: String?, episodeCount: Int) -> String {
        [cadence, episodes(episodeCount)].compactMap { $0 }.joined(separator: " · ")
    }

    private static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }
}
