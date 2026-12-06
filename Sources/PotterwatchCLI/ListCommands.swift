import Foundation
import PotterwatchCore

extension CLI {
    struct AddOutput: Codable, Equatable {
        var status: String
        var card: ShowCard
        /// With `--suggest`: the suggestion recorded in the journal. Left out otherwise.
        var suggestion: Suggestion?
    }

    struct RemoveOutput: Codable, Equatable {
        var status: String
        var id: String
        var title: String
    }

    struct ListRow: Codable, Equatable {
        var id: String
        var title: String
        var feedUrl: String
        var addedAt: Date
        var addedBy: AddedBy
        var note: String?
        var lastCheckedAt: Date?
        var lastCheckError: String?
        /// `true` when the show's state file is still only in iCloud: `lastCheckedAt` and
        /// `lastCheckError` may be missing or old. Left out when the file is here.
        var stateNotDownloaded: Bool?
        /// Why iCloud did not upload this show's card from this Mac, such as "iCloud is full".
        /// Left out when the card uploaded.
        var uploadProblem: String?
    }

    // MARK: search

    static func search(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let words = arguments.positionals.joined(separator: " ")
        guard !words.isEmpty else {
            throw UserError("search needs words, for example: potterwatch search chip design")
        }
        let limit = try arguments.int("--limit", default: 10)
        let shows = try await DirectorySearch(transport: env.transport).search(words, limit: limit)
        let blocks = shows.map { show -> String in
            let count = show.episodeCount.map { "\($0) episodes" } ?? "episode count unknown"
            return [
                "\(show.title) — \(show.author ?? "unknown author")",
                "  \(show.genre ?? "no genre") · \(count) · last episode \(Format.day(show.lastReleaseAt, in: env.timeZone))",
                "  feed: \(show.feedUrl)",
                "  directory id: \(show.directoryId)",
            ].joined(separator: "\n")
        }
        let text = blocks.isEmpty
            ? "No shows found for '\(words)'."
            : blocks.joined(separator: "\n\n")
        return try emit(shows, text: text, json: arguments.json)
    }

    // MARK: add

    static func add(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        guard arguments.positionals.count == 1, let target = arguments.positionals.first else {
            throw UserError("add needs one feed address, Apple Podcasts link, or directory id.")
        }
        let request = try suggestionRequest(arguments)
        let store = try openStore(env)
        // A suggestion needs the journal before anything else: a damaged one stops here.
        let journal = try request.map { _ in try reconciledJournal(store, env) }

        var directory: DirectoryShow?
        var feedUrl = target
        if let directoryId = Int(target) ?? DirectorySearch.directoryId(fromAppleLink: target) {
            let found = try await DirectorySearch(transport: env.transport).lookup(id: directoryId)
            guard let found else {
                throw UserError("Apple's directory has no public feed for id \(directoryId).")
            }
            directory = found
            feedUrl = found.feedUrl
        }
        guard let directId = ShowID.make(feedUrl: feedUrl) else {
            throw UserError(
                "'\(target)' is not a feed address, an Apple Podcasts link, or a directory id.")
        }

        func alreadyOnList(_ existing: ShowCard) throws -> CLIResult {
            try emit(
                AddOutput(status: "alreadyOnList", card: existing),
                text: "Already on the list: \(existing.title) (\(existing.id)).",
                json: arguments.json)
        }
        // Checked before any network call, so adding a show twice is quick and changes nothing.
        let cards = try store.loadCards().cards
        let likeId = try request?.like.map { try resolveShow($0, in: cards).id }
        if let existing = cards.first(where: {
            $0.id == directId || ShowID.normalize($0.feedUrl) == ShowID.normalize(feedUrl)
        }) {
            return try alreadyOnList(existing)
        }
        if let request, let journal, !request.again {
            try refuseRepeat(journal, id: directId, feedUrl: feedUrl, env)
        }

        let show: FeedShow
        let movedTo: String?
        do {
            let result = try await FeedClient(transport: env.transport).fetch(feedUrl: feedUrl)
            guard case .fetched(let fetched, _, let moved) = result else {
                throw UserError("The feed at \(feedUrl) returned nothing.")
            }
            show = fetched
            movedTo = moved
        } catch FeedError.notAFeed {
            throw UserError("\(feedUrl) is not a podcast feed.")
        } catch FeedError.malformed(let reason) {
            throw UserError("The feed at \(feedUrl) is broken: \(reason)")
        }

        let finalUrl = movedTo ?? feedUrl
        guard let id = ShowID.make(feedUrl: finalUrl) else {
            throw UserError("The feed's new address \(finalUrl) is not valid.")
        }
        // The feed may have moved to an address that is already on the list.
        if let existing = cards.first(where: {
            $0.id == id || ShowID.normalize($0.feedUrl) == ShowID.normalize(finalUrl)
        }) {
            return try alreadyOnList(existing)
        }
        if let request, let journal, !request.again {
            try refuseRepeat(journal, id: id, feedUrl: finalUrl, env)
        }
        if request?.route == .weekly {
            try refuseStale(show, title: show.title.isEmpty ? finalUrl : show.title, env)
        }

        let wholeSecond = Date(
            timeIntervalSince1970: env.now().timeIntervalSince1970.rounded(.down))
        let card = ShowCard(
            id: id,
            feedUrl: finalUrl,
            title: show.title.isEmpty ? (directory?.title ?? finalUrl) : show.title,
            author: show.author ?? directory?.author,
            artworkUrl: show.artworkUrl ?? directory?.artworkUrl,
            directoryId: directory?.directoryId,
            addedAt: wholeSecond,
            addedBy: .agent,
            note: request.map { "Suggestion (\($0.route.words)): \($0.reason)" }
                ?? arguments.options["--note"]
        )
        try store.write(card)
        var suggestion: Suggestion?
        var recorded = ""
        if let request, var updated = journal {
            let made = Suggestion(
                route: request.route, reason: request.reason, likeId: likeId,
                suggestedAt: card.addedAt)
            updated.recordSuggestion(made, for: card, now: wholeSecond)
            try saveJournal(updated, env)
            suggestion = made
            recorded = " Recorded as a suggestion (\(request.route.words))."
        }
        return try emit(
            AddOutput(status: "added", card: card, suggestion: suggestion),
            text: "Added: \(card.title) (\(card.id)), \(show.episodes.count) episodes in the feed."
                + recorded,
            json: arguments.json)
    }

    // MARK: remove

    static func remove(_ arguments: Arguments, _ env: CLIEnvironment) throws -> CLIResult {
        guard arguments.positionals.count == 1, let query = arguments.positionals.first else {
            throw UserError("remove needs one show: an id or a name that matches one show.")
        }
        let store = try openStore(env)
        let card = try resolveShow(query, in: try store.loadCards().cards)
        _ = try store.removeCard(id: card.id)
        return try emit(
            RemoveOutput(status: "removed", id: card.id, title: card.title),
            text: "Removed: \(card.title) (\(card.id)).",
            json: arguments.json)
    }

    // MARK: list

    static func list(_ arguments: Arguments, _ env: CLIEnvironment) async throws -> CLIResult {
        let store = try await openFetchedStore(env, arguments)
        let loaded = try store.loadCards()
        let states = (try? store.loadStates().states) ?? []
        let stateById = Dictionary(states.map { ($0.showId, $0) }, uniquingKeysWith: { first, _ in first })
        let waiting = store.notDownloaded()
        let uploads = store.cardUploadProblems()

        let rows = loaded.cards
            .sorted { $0.addedAt > $1.addedAt }
            .map { card in
                ListRow(
                    id: card.id, title: card.title, feedUrl: card.feedUrl,
                    addedAt: card.addedAt, addedBy: card.addedBy, note: card.note,
                    lastCheckedAt: stateById[card.id]?.lastCheckedAt,
                    lastCheckError: stateById[card.id]?.lastCheckError,
                    stateNotDownloaded: waiting.states.contains(card.id) ? true : nil,
                    uploadProblem: uploads[card.id].map(Format.upload))
            }

        let blocks = rows.map { row -> String in
            var lines = ["\(row.id)  \(row.title)"]
            lines.append("  added \(Format.day(row.addedAt, in: env.timeZone)) by \(row.addedBy.rawValue)")
            if let note = row.note { lines.append("  note: \(note)") }
            if let checked = row.lastCheckedAt {
                lines.append("  last checked by the phone: \(Format.day(checked, in: env.timeZone))")
            }
            if let error = row.lastCheckError { lines.append("  last check failed: \(error)") }
            if let problem = row.uploadProblem { lines.append("  not uploaded to iCloud: \(problem)") }
            return lines.joined(separator: "\n")
        }
        let text = blocks.isEmpty ? "No shows on the list yet." : blocks.joined(separator: "\n\n")
        let titles = Dictionary(loaded.cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let stderr = lines(
            loaded.problems.map { "warning: \($0.message)" }
                + [notDownloadedNote(waiting, titles: titles)])
        return try emit(rows, text: text, json: arguments.json, stderr: stderr)
    }
}
