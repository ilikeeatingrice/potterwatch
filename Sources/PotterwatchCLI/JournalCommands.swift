import Foundation
import PotterwatchCore

extension CLI {
    struct SuggestionRow: Codable, Equatable {
        var id: String
        var title: String
        var route: SuggestionRoute
        var reason: String
        var likeId: String?
        var likeTitle: String?
        var suggestedAt: Date
        var outcome: SuggestionOutcome
        /// Episodes started or finished since `suggestedAt`.
        var started: Int
        var finished: Int
        var lastPlayedAt: Date?
        /// When the card went missing, while it is still missing.
        var removedAt: Date?
        /// `true` when the show's state file is still only in iCloud: the counts may be old.
        var stateNotDownloaded: Bool?
    }

    struct SuggestionsOutput: Codable, Equatable {
        /// Newest suggestion first.
        var suggestions: [SuggestionRow]
        /// Suggestions on the list with nothing started, from both routes.
        var untried: Int
        var maxUntried: Int
        /// `maxUntried - untried`, never below 0.
        var weeklyMayAdd: Int
    }

    struct RemovedRow: Codable, Equatable {
        var id: String
        var title: String
        var feedUrl: String
        var addedBy: AddedBy
        /// The route when the show was a suggestion. Left out otherwise.
        var route: SuggestionRoute?
        /// The most recent time the card went missing.
        var removedAt: Date
        /// When the card came back after that, if it did.
        var backOnListSince: Date?
        var timesRemoved: Int
        /// Everything ever played of the show.
        var started: Int
        var finished: Int
        var lastPlayedAt: Date?
        var stateNotDownloaded: Bool?
    }

    static func counts(_ counts: PlayCounts, _ env: CLIEnvironment) -> String {
        var text = "\(counts.started) started, \(counts.finished) finished"
        if let last = counts.lastPlayedAt {
            text += ", last played \(Format.day(last, in: env.timeZone))"
        }
        return text
    }

    // MARK: suggestions

    static func suggestions(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = try await openFetchedStore(env, arguments)
        let journal = try reconciledJournal(store, env)
        let states = Dictionary(
            try store.loadStates().states.map { ($0.showId, $0) },
            uniquingKeysWith: { first, _ in first })
        let waiting = Set(store.notDownloaded().states)

        var rows: [SuggestionRow] = []
        for entry in journal.shows {
            guard let suggestion = entry.suggestion else { continue }
            let played = PlayCounts.count(states[entry.id], since: suggestion.suggestedAt)
            rows.append(SuggestionRow(
                id: entry.id, title: entry.title, route: suggestion.route,
                reason: suggestion.reason, likeId: suggestion.likeId,
                likeTitle: suggestion.likeId.flatMap { journal.entry(id: $0)?.title },
                suggestedAt: suggestion.suggestedAt,
                outcome: .of(onList: entry.isOnList, started: played.started,
                             finished: played.finished),
                started: played.started, finished: played.finished,
                lastPlayedAt: played.lastPlayedAt, removedAt: entry.removedAt,
                stateNotDownloaded: waiting.contains(entry.id) ? true : nil))
        }
        rows.sort {
            $0.suggestedAt != $1.suggestedAt ? $0.suggestedAt > $1.suggestedAt : $0.title < $1.title
        }
        let untried = rows.filter { $0.outcome == .untried }.count
        let output = SuggestionsOutput(
            suggestions: rows, untried: untried, maxUntried: SuggestionRules.maxUntried,
            weeklyMayAdd: SuggestionRules.weeklyMayAdd(untried: untried))

        let blocks = rows.map { row -> String in
            var head = "  \(row.route.words), added \(Format.day(row.suggestedAt, in: env.timeZone))"
            if let like = row.likeTitle { head += ", like \(like)" }
            var lines = ["\(row.title) (\(row.id))", head, "  reason: \(row.reason)"]
            let played = PlayCounts(
                started: row.started, finished: row.finished, lastPlayedAt: row.lastPlayedAt)
            lines.append("  outcome: \(row.outcome.rawValue); \(counts(played, env))")
            if let removed = row.removedAt {
                lines.append("  removed \(Format.day(removed, in: env.timeZone))")
            }
            return lines.joined(separator: "\n")
        }
        let summary = "untried: \(untried) of at most \(SuggestionRules.maxUntried), so the "
            + "weekly run may add \(output.weeklyMayAdd)."
        let text = (blocks.isEmpty ? ["No suggestions recorded yet."] : blocks)
            .joined(separator: "\n\n") + "\n\n" + summary
        let titles = Dictionary(
            journal.shows.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let note = notDownloadedNote(
            ([], rows.filter { $0.stateNotDownloaded == true }.map(\.id)), titles: titles)
        return try emit(output, text: text, json: arguments.json, stderr: note ?? "")
    }

    // MARK: removed

    static func removed(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = try await openFetchedStore(env, arguments)
        let journal = try reconciledJournal(store, env)
        let states = Dictionary(
            try store.loadStates().states.map { ($0.showId, $0) },
            uniquingKeysWith: { first, _ in first })
        let waiting = Set(store.notDownloaded().states)

        var rows: [RemovedRow] = []
        for entry in journal.shows {
            guard let last = entry.removals.last else { continue }
            let played = PlayCounts.count(states[entry.id])
            rows.append(RemovedRow(
                id: entry.id, title: entry.title, feedUrl: entry.feedUrl, addedBy: entry.addedBy,
                route: entry.suggestion?.route, removedAt: last.removedAt,
                backOnListSince: last.returnedAt, timesRemoved: entry.removals.count,
                started: played.started, finished: played.finished,
                lastPlayedAt: played.lastPlayedAt,
                stateNotDownloaded: waiting.contains(entry.id) ? true : nil))
        }
        rows.sort {
            $0.removedAt != $1.removedAt ? $0.removedAt > $1.removedAt : $0.title < $1.title
        }

        let blocks = rows.map { row -> String in
            var head = "  removed \(Format.day(row.removedAt, in: env.timeZone)), added by "
                + row.addedBy.rawValue
            if let route = row.route { head += ", \(route.words) suggestion" }
            var lines = ["\(row.title) (\(row.id))", head]
            let played = PlayCounts(
                started: row.started, finished: row.finished, lastPlayedAt: row.lastPlayedAt)
            lines.append("  listened before: \(counts(played, env))")
            if let back = row.backOnListSince {
                lines.append("  back on the list since \(Format.day(back, in: env.timeZone))")
            }
            return lines.joined(separator: "\n")
        }
        let text = blocks.isEmpty ? "No show has left the list." : blocks.joined(separator: "\n\n")
        let titles = Dictionary(
            journal.shows.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let note = notDownloadedNote(
            ([], rows.filter { $0.stateNotDownloaded == true }.map(\.id)), titles: titles)
        return try emit(rows, text: text, json: arguments.json, stderr: note ?? "")
    }
}
