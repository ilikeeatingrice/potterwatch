import Foundation
import PotterwatchCore

extension CLI {
    struct EpisodeRow: Codable, Equatable {
        var guid: String
        var title: String
        var publishedAt: Date?
        var durationSec: Int?
        var isShortPreview: Bool
        var positionSec: Int
        var finished: Bool
        /// The preferred `<podcast:transcript>` link, when the maker publishes one.
        var transcriptUrl: String?
        /// `true` when the show's state file is still only in iCloud: `positionSec` and
        /// `finished` may be old. Left out when the file is here.
        var stateNotDownloaded: Bool?
    }

    struct NewRow: Codable, Equatable {
        var showId: String
        var showTitle: String
        var guid: String
        var title: String
        var publishedAt: Date
        var durationSec: Int?
    }

    struct FailedRow: Codable, Equatable {
        var showId: String
        var showTitle: String
        var error: String
    }

    struct NewOutput: Codable, Equatable {
        var episodes: [NewRow]
        var failed: [FailedRow]
        /// Ids of shows whose card or state file is still only in iCloud. A show whose card is
        /// missing was not checked; a show whose state file is missing used the default preview
        /// filter. Left out when every file is here.
        var notDownloaded: [String]?
    }

    /// One played episode. A show whose state file is still only in iCloud gets one row with
    /// `status` `"notDownloaded"`, empty `guid` and `title`, and `positionSec` 0.
    struct HistoryRow: Codable, Equatable {
        var showId: String
        var showTitle: String
        var guid: String
        var title: String
        var status: String
        var positionSec: Int
        var durationSec: Int?
        var lastPlayedAt: Date?
        var finishedAt: Date?

        /// The moment this row was last touched, for sorting and for the `--days` window.
        var touchedAt: Date {
            max(lastPlayedAt ?? .distantPast, finishedAt ?? .distantPast)
        }
    }

    struct DoctorOutput: Codable, Equatable {
        var folder: String
        var available: Bool
        var shows: Int
        var states: Int
        var problems: [String]
        /// Files still only in iCloud, such as "state/3f9a1c0b7e2d.json". Left out when none.
        var notDownloaded: [String]?
        /// Cards that iCloud did not upload from this Mac. Left out when none.
        var notUploaded: [NotUploadedRow]?
        /// With `--repair`: ids of the cards written again. Left out without `--repair`.
        var rewritten: [String]?
    }

    struct NotUploadedRow: Codable, Equatable {
        var id: String
        var title: String
        /// `quotaExceeded` or `other`.
        var kind: String
        /// "iCloud is full", or the system's reason.
        var message: String
    }

    /// Newest first; equal or missing dates keep feed order, undated last.
    static func newestFirst(_ episodes: [FeedEpisode]) -> [FeedEpisode] {
        episodes.enumerated().sorted { left, right in
            let leftDate = left.element.publishedAt ?? .distantPast
            let rightDate = right.element.publishedAt ?? .distantPast
            if leftDate != rightDate { return leftDate > rightDate }
            return left.offset < right.offset
        }.map(\.element)
    }

    static func describe(_ error: Error) -> String {
        if let fetchError = error as? FeedFetchError {
            switch fetchError {
            case .http(let status): return "The server answered with status \(status)."
            case .badUrl: return "The feed address is not valid."
            }
        }
        if let feedError = error as? FeedError {
            switch feedError {
            case .notAFeed: return "The address no longer answers with a feed."
            case .malformed(let reason): return "The feed is broken: \(reason)"
            }
        }
        return error.localizedDescription
    }

    // MARK: episodes

    static func episodes(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        guard arguments.positionals.count == 1, let query = arguments.positionals.first else {
            throw UserError("episodes needs one show: an id or a name that matches one show.")
        }
        let limit = try arguments.int("--limit", default: 20)
        let store = try await openFetchedStore(env, arguments)
        let card = try resolveShow(query, in: try store.loadCards().cards)
        let stateWaiting = store.notDownloaded().states.contains(card.id)

        let result = try await FeedClient(transport: env.transport).fetch(feedUrl: card.feedUrl)
        guard case .fetched(let show, _, _) = result else {
            throw UserError("The feed at \(card.feedUrl) returned nothing.")
        }
        let progress = Dictionary(
            (store.state(id: card.id)?.episodes ?? []).map { ($0.guid, $0) },
            uniquingKeysWith: { first, _ in first })

        let rows = newestFirst(show.episodes).prefix(limit).map { episode in
            EpisodeRow(
                guid: episode.guid,
                title: episode.title,
                publishedAt: episode.publishedAt,
                durationSec: episode.durationSec,
                isShortPreview: PreviewRule.isShortPreview(
                    episodeType: episode.episodeType, durationSec: episode.durationSec),
                positionSec: progress[episode.guid]?.positionSec ?? 0,
                finished: progress[episode.guid]?.finishedAt != nil,
                transcriptUrl: episode.preferredTranscript?.url,
                stateNotDownloaded: stateWaiting ? true : nil)
        }

        var lines = [card.title]
        for row in rows {
            var line = "\(Format.day(row.publishedAt, in: env.timeZone))  \(Format.length(row.durationSec))  \(row.title)"
            if row.isShortPreview { line += "  [short preview]" }
            if row.finished {
                line += "  [finished]"
            } else if row.positionSec > 0 {
                line += "  [at \(row.positionSec / 60) min]"
            }
            if row.transcriptUrl != nil { line += "  [transcript]" }
            lines.append(line)
        }
        let note = stateWaiting
            ? notDownloadedNote(([], [card.id]), titles: [card.id: card.title]) : nil
        return try emit(
            Array(rows), text: lines.joined(separator: "\n"), json: arguments.json,
            stderr: note ?? "")
    }

    // MARK: new

    static func new(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let days = try arguments.int("--days", default: 2)
        let store = try await openFetchedStore(env, arguments)
        let cards = try store.loadCards().cards
        let waiting = store.notDownloaded()
        let cutoff = env.now().addingTimeInterval(-Double(days) * 86_400)
        let client = FeedClient(transport: env.transport)

        let outcomes = await withTaskGroup(
            of: (ShowCard, Result<FeedShow, Error>).self
        ) { group -> [(ShowCard, Result<FeedShow, Error>)] in
            for card in cards {
                group.addTask {
                    do {
                        let result = try await client.fetch(feedUrl: card.feedUrl)
                        if case .fetched(let show, _, _) = result { return (card, .success(show)) }
                        return (card, .success(FeedShow(title: card.title)))
                    } catch {
                        return (card, .failure(error))
                    }
                }
            }
            var all: [(ShowCard, Result<FeedShow, Error>)] = []
            for await outcome in group { all.append(outcome) }
            return all
        }

        var rows: [NewRow] = []
        var failed: [FailedRow] = []
        for (card, outcome) in outcomes {
            switch outcome {
            case .failure(let error):
                failed.append(FailedRow(
                    showId: card.id, showTitle: card.title, error: describe(error)))
            case .success(let show):
                let hidePreviews = store.state(id: card.id)?.hidePreviews ?? true
                for episode in show.episodes {
                    guard let publishedAt = episode.publishedAt, publishedAt >= cutoff else { continue }
                    let isPreview = PreviewRule.isShortPreview(
                        episodeType: episode.episodeType, durationSec: episode.durationSec)
                    if hidePreviews && isPreview { continue }
                    rows.append(NewRow(
                        showId: card.id, showTitle: card.title, guid: episode.guid,
                        title: episode.title, publishedAt: publishedAt,
                        durationSec: episode.durationSec))
                }
            }
        }
        rows.sort { left, right in
            if left.publishedAt != right.publishedAt { return left.publishedAt > right.publishedAt }
            return left.showTitle < right.showTitle
        }
        failed.sort { $0.showTitle < $1.showTitle }

        let text = rows.isEmpty
            ? "No new episodes in the last \(days) days."
            : rows.map {
                "\(Format.day($0.publishedAt, in: env.timeZone))  \($0.showTitle) — \($0.title) (\(Format.length($0.durationSec)))"
            }.joined(separator: "\n")
        let warnings = failed.map {
            "warning: \($0.showTitle) could not be checked: \($0.error)"
        }
        let titles = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let note = notDownloadedNote(waiting, titles: titles)
        let waitingIds = Array(Set(waiting.cards + waiting.states)).sorted()
        let everyFeedFailed = !cards.isEmpty && failed.count == cards.count
        return try emit(
            NewOutput(episodes: rows, failed: failed,
                      notDownloaded: waitingIds.isEmpty ? nil : waitingIds),
            text: text, json: arguments.json,
            exitCode: everyFeedFailed ? 1 : 0, stderr: lines(warnings + [note]))
    }

    // MARK: history

    static func history(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = try await openFetchedStore(env, arguments)
        let cards = try store.loadCards().cards
        let titleById = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var states = try store.loadStates().states
        var waiting = store.notDownloaded().states

        if let query = arguments.options["--show"] {
            let card = try resolveShow(query, in: cards)
            states = states.filter { $0.showId == card.id }
            waiting = waiting.filter { $0 == card.id }
        }
        var rows = states.flatMap { state in
            state.episodes.map { episode in
                HistoryRow(
                    showId: state.showId,
                    showTitle: titleById[state.showId] ?? "removed show \(state.showId)",
                    guid: episode.guid,
                    title: episode.title,
                    status: episode.finishedAt != nil ? "finished" : "inProgress",
                    positionSec: episode.positionSec,
                    durationSec: episode.durationSec,
                    lastPlayedAt: episode.lastPlayedAt,
                    finishedAt: episode.finishedAt)
            }
        }
        if arguments.options["--days"] != nil {
            let days = try arguments.int("--days", default: 30)
            let cutoff = env.now().addingTimeInterval(-Double(days) * 86_400)
            rows = rows.filter { $0.touchedAt >= cutoff }
        }
        rows.sort { $0.touchedAt > $1.touchedAt }

        let text = rows.isEmpty
            ? "Nothing has been played yet."
            : rows.map { row -> String in
                let status = row.status == "finished"
                    ? "finished"
                    : "in progress, \(row.positionSec / 60) of \((row.durationSec ?? 0) / 60) min"
                let touched = row.touchedAt == .distantPast ? nil : row.touchedAt
                return "\(Format.day(touched, in: env.timeZone))  \(status)  \(row.showTitle) — \(row.title)"
            }.joined(separator: "\n")
        let notices = waiting.map { id in
            HistoryRow(
                showId: id, showTitle: titleById[id] ?? "removed show \(id)", guid: "", title: "",
                status: "notDownloaded", positionSec: 0, durationSec: nil,
                lastPlayedAt: nil, finishedAt: nil)
        }
        let note = notDownloadedNote(([], waiting), titles: titleById)
        return try emit(rows + notices, text: text, json: arguments.json, stderr: note ?? "")
    }

    // MARK: doctor

    static func doctor(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = CardStore(folder: env.folder, status: env.cloud.status)
        var output = DoctorOutput(
            folder: env.folder.root.path, available: store.isAvailable,
            shows: 0, states: 0, problems: [])
        var exitCode: Int32 = 0

        if store.isAvailable {
            await env.cloud.fetch(env.folder, force: arguments.fetch)
            let cards = try store.loadCards()
            let states = try store.loadStates()
            output.shows = cards.cards.count
            output.states = states.states.count
            output.problems = cards.problems.map { "shows/\($0.message)" }
                + states.problems.map { "state/\($0.message)" }

            let titles = Dictionary(
                cards.cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            let waiting = store.notDownloaded()
            let waitingFiles = waiting.cards.map { "shows/\($0).json" }
                + waiting.states.map { "state/\($0).json" }
            output.notDownloaded = waitingFiles.isEmpty ? nil : waitingFiles

            let stuck = store.cardUploadProblems().sorted { $0.key < $1.key }.map { id, problem in
                NotUploadedRow(
                    id: id, title: titles[id] ?? id,
                    kind: problem == .quotaExceeded ? "quotaExceeded" : "other",
                    message: Format.upload(problem))
            }
            output.notUploaded = stuck.isEmpty ? nil : stuck

            if arguments.repair {
                var rewritten: [String] = []
                for row in stuck {
                    do {
                        if try store.rewriteCard(id: row.id) { rewritten.append(row.id) }
                    } catch {
                        output.problems.append(
                            "shows/\(row.id).json: could not write it again (\(error.localizedDescription))")
                    }
                }
                output.rewritten = rewritten
            }
            exitCode = output.problems.isEmpty ? 0 : 1
        } else {
            output.problems = [
                "The folder does not exist. Open the Potterwatch app on the iPhone once."
            ]
            exitCode = 2
        }

        let problems = output.problems.isEmpty
            ? "problems: none"
            : "problems:\n" + output.problems.map { "  \($0)" }.joined(separator: "\n")
        var text = """
            folder: \(output.folder)
            available: \(output.available ? "yes" : "no")
            shows: \(output.shows)
            state files: \(output.states)
            \(problems)
            """
        if let waiting = output.notDownloaded {
            text += "\nnot downloaded from iCloud yet:\n"
                + waiting.map { "  \($0)" }.joined(separator: "\n")
        }
        if let stuck = output.notUploaded {
            text += "\nnot uploaded to iCloud:\n"
                + stuck.map { "  \($0.title) (\($0.id)): \($0.message)" }.joined(separator: "\n")
            if let rewritten = output.rewritten {
                let names = stuck.filter { rewritten.contains($0.id) }
                    .map { "\($0.title) (\($0.id))" }.joined(separator: ", ")
                text += "\nwrote again: \(names). Run 'potterwatch doctor' in a minute to see "
                    + "whether iCloud took them."
            } else {
                text += "\nFree some iCloud space if it is full, then run "
                    + "'potterwatch doctor --repair' to write these cards again."
            }
        }
        return try emit(output, text: text, json: arguments.json, exitCode: exitCode)
    }
}
