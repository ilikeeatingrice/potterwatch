import Foundation
import PotterwatchCore

extension CLI {
    /// What `--suggest`, `--reason`, `--like` and `--again` asked for.
    struct SuggestionRequest: Equatable {
        var route: SuggestionRoute
        var reason: String
        var like: String?
        var again: Bool
    }

    struct MarkOutput: Codable, Equatable {
        var status: String
        var id: String
        var title: String
        var suggestion: Suggestion
    }

    /// `nil` when the command has no `--suggest`. Throws when the options do not fit together.
    static func suggestionRequest(_ arguments: Arguments) throws -> SuggestionRequest? {
        guard let raw = arguments.options["--suggest"] else {
            if arguments.options["--reason"] != nil || arguments.options["--like"] != nil
                || arguments.again {
                throw UserError("--reason, --like and --again work only together with --suggest.")
            }
            return nil
        }
        guard let route = SuggestionRoute(rawValue: raw) else {
            throw UserError("--suggest is onDemand or weekly, not '\(raw)'.")
        }
        let reason = (arguments.options["--reason"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else {
            throw UserError(
                "--suggest needs --reason \"<why it fits, and which of his shows it is like>\".")
        }
        if arguments.options["--note"] != nil {
            throw UserError("Use --reason with --suggest; the reason becomes the card's note.")
        }
        return SuggestionRequest(
            route: route, reason: reason, like: arguments.options["--like"], again: arguments.again)
    }

    /// A show that was ever removed, or was suggested before, is not suggested again.
    static func refuseRepeat(
        _ journal: Journal, id: String, feedUrl: String, _ env: CLIEnvironment
    ) throws {
        guard let entry = journal.entry(id: id, feedUrl: feedUrl) else { return }
        if let last = entry.removals.last {
            throw UserError(
                "\(entry.title) was removed from the list on "
                    + "\(Format.day(last.removedAt, in: env.timeZone)). A removed show is not "
                    + "suggested again; add --again only if the owner asked for it.")
        }
        if let earlier = entry.suggestion {
            throw UserError(
                "\(entry.title) was already suggested on "
                    + "\(Format.day(earlier.suggestedAt, in: env.timeZone)) "
                    + "(\(earlier.route.words)). A show is suggested once; add --again only if "
                    + "the owner asked for it.")
        }
    }

    /// The weekly run never suggests a show whose newest episode is older than
    /// `SuggestionRules.staleAfterDays`.
    static func refuseStale(_ show: FeedShow, title: String, _ env: CLIEnvironment) throws {
        let cutoff = env.now().addingTimeInterval(-Double(SuggestionRules.staleAfterDays) * 86_400)
        guard let newest = show.episodes.compactMap(\.publishedAt).max() else {
            throw UserError("\(title) has no dated episode. The weekly run does not suggest it.")
        }
        if newest < cutoff {
            throw UserError(
                "\(title)'s newest episode is from \(Format.day(newest, in: env.timeZone)), more "
                    + "than \(SuggestionRules.staleAfterDays) days ago. The weekly run does not "
                    + "suggest it.")
        }
    }

    static func saveJournal(_ journal: Journal, _ env: CLIEnvironment) throws {
        guard let home = env.home else {
            throw UserError("This command needs the journal, and no journal folder is set.")
        }
        try JournalStore(home: home).save(journal)
    }

    // MARK: mark-suggestion

    /// Records that a show already on the list was a suggestion. The card does not change.
    static func markSuggestion(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        guard arguments.positionals.count == 1, let query = arguments.positionals.first else {
            throw UserError(
                "mark-suggestion needs one show: an id or a name that matches one show.")
        }
        guard let request = try suggestionRequest(arguments) else {
            throw UserError(
                "mark-suggestion needs --suggest <onDemand|weekly> and --reason \"<text>\".")
        }
        let store = try openStore(env)
        var journal = try reconciledJournal(store, env)
        let cards = try store.loadCards().cards
        let card = try resolveShow(query, in: cards)
        let likeId = try request.like.map { try resolveShow($0, in: cards).id }
        if let earlier = journal.entry(id: card.id)?.suggestion, !request.again {
            throw UserError(
                "\(card.title) is already recorded as a suggestion (\(earlier.route.words)) from "
                    + "\(Format.day(earlier.suggestedAt, in: env.timeZone)). Add --again to "
                    + "replace it.")
        }
        let suggestion = Suggestion(
            route: request.route, reason: request.reason, likeId: likeId,
            suggestedAt: card.addedAt)
        journal.recordSuggestion(suggestion, for: card, now: wholeSecond(env))
        try saveJournal(journal, env)
        return try emit(
            MarkOutput(status: "marked", id: card.id, title: card.title, suggestion: suggestion),
            text: "Marked: \(card.title) (\(card.id)) as a suggestion (\(request.route.words)).",
            json: arguments.json)
    }
}
