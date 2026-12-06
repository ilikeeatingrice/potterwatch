import Foundation
import PotterwatchCore

extension CLI {
    /// `env.now()` without the fraction, as `add` stores `addedAt`.
    static func wholeSecond(_ env: CLIEnvironment) -> Date {
        Date(timeIntervalSince1970: env.now().timeIntervalSince1970.rounded(.down))
    }

    /// Loads the journal, brings it up to date with the cards in the folder, saves it if that
    /// changed anything, and returns it. No home is a `UserError`; a damaged journal throws
    /// `JournalDamaged`, which `CLI.run` turns into exit code 1. Neither writes anything.
    static func reconciledJournal(_ store: CardStore, _ env: CLIEnvironment) throws -> Journal {
        guard let home = env.home else {
            throw UserError("This command needs the journal, and no journal folder is set.")
        }
        let journalStore = JournalStore(home: home)
        var journal = try journalStore.load()
        let loaded = try store.loadCards()
        let waiting = store.notDownloaded().cards
        let present = Set(loaded.cards.map(\.id))
            .union(loaded.problems.map { String($0.file.dropLast(".json".count)) })
            .union(waiting)
        if journal.reconcile(
            cards: loaded.cards, presentIds: present, listingIsComplete: waiting.isEmpty,
            now: wholeSecond(env)
        ) {
            try journalStore.save(journal)
        }
        return journal
    }

    /// Runs after `add`, `remove`, `list`, `episodes`, `new`, `history` and `doctor`. Returns a
    /// `warning:` line when the journal could not be updated, otherwise nil. Does nothing when
    /// there is no home or no folder, so those commands behave exactly as before.
    static func reconcileAfterCommand(_ env: CLIEnvironment) -> String? {
        guard env.home != nil else { return nil }
        let store = CardStore(folder: env.folder, status: env.cloud.status)
        guard store.isAvailable else { return nil }
        do {
            _ = try reconciledJournal(store, env)
            return nil
        } catch let damaged as JournalDamaged {
            return "warning: " + damaged.message
        } catch {
            return "warning: the journal could not be updated (\(error.localizedDescription))."
        }
    }
}
