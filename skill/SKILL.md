---
name: potterwatch
description: Curate the owner's personal podcast list with the potterwatch command-line tool. Use when the owner asks to add, remove or list podcasts, asks what is new in their podcasts, asks what to listen to next, asks for shows like one he likes, asks what the weekly suggestions added, or asks to find a show about a topic. Not for playing audio; the iPhone app does that.
---

# Potterwatch: the owner's podcast list

The owner listens in the Potterwatch iPhone app. The list of shows lives in a small iCloud
folder that the app and this Mac share. You change the list only through the `potterwatch`
tool. Never edit the files in that folder by hand, and never write into its `state/` folder.

A change you make reaches the phone in about a minute.

The tool also keeps its own folder on this Mac, outside iCloud and outside any repository:
`potterwatch home --json` prints where. It holds the journal (`journal.json`, written only by
the tool; never edit it), the owner's taste notes (`TASTE.md`) and the weekly summaries
(`weekly/<date>.md`).

## Commands

Add `--json` to any command to get structured output. Prefer `--json` and summarise for the owner.

| You want to | Run |
| --- | --- |
| Find shows about a topic | `potterwatch search <words> --limit 8 --json` |
| Add a show the owner asked for | `potterwatch add <feed-address or directory-id> --note "<why, in the owner's words>" --json` |
| Add a show you suggested | `potterwatch add <directory-id or feed-address> --suggest <onDemand or weekly> --reason "<why it fits: which of his shows it is like, and in what way>" --like <id of that show> --json` |
| Remove a show | `potterwatch remove <id or name> --json` |
| See the list | `potterwatch list --json` |
| See a show's episodes | `potterwatch episodes <id or name> --limit 20 --json` |
| See what is new | `potterwatch new --days 2 --json` |
| See what the owner played | `potterwatch history --days 30 --json` |
| See every suggestion and what became of it | `potterwatch suggestions --json` |
| See every show that ever left the list | `potterwatch removed --json` |
| Record that a show already on the list was your suggestion | `potterwatch mark-suggestion <id> --suggest <onDemand or weekly> --reason "<why>" --json` |
| Find the taste notes and the weekly summaries | `potterwatch home --json` |
| Check that everything is healthy | `potterwatch doctor --json` |
| Send cards iCloud did not upload again | `potterwatch doctor --repair --json` |
| Ask iCloud for the phone's files again now | add `--fetch`, for example `potterwatch history --days 7 --fetch --json` |

`<id>` is the 12-character id from `list`. A name works when it matches exactly one show.

## First, in every conversation about podcasts

Run `potterwatch home --json`. If it gives `newestWeekly`, read that file. If its first line is
`Told: no`, tell the owner in a few plain lines what the weekly run added and why, and what it
learned. Then use the Edit tool to change that first line to `Told: <today as YYYY-MM-DD>`. That
line is the only record of what he has heard. If the first line is already a date, say nothing
about the summary unless he asks. Then do what he asked. (The weekly run itself skips this.)

## Rules

1. **Show candidates before adding.** When the owner asks for shows on a topic, search, then
   present at most 5 candidates. For each: the name, who makes it, how many episodes, when the
   last one came out, and one line on why it fits. Add only the ones the owner picks.
2. **Add directly only when the owner named the show or gave a link.** If the search has one
   clear match for that name, add it and say which one you added.
3. **Ask before removing a show.** One short question, then remove.
4. **Never invent a feed address.** An address comes from `search` or from the owner.
   `add` checks that it is a real feed.
5. **Read the taste notes before you suggest a show.** They are the file `taste` from
   `potterwatch home --json`. They hold what the owner said about his taste, in his words: match
   the style of a show, not only its genre. When he states a preference, or keeps or removes a
   show you suggested, write it there with the date.
5a. **Use the listening history for taste.** Before you suggest shows, read
   `potterwatch history --days 90 --json`. Episodes with status `finished` are what the owner
   likes. Episodes left `inProgress` weeks ago are what the owner dropped.
6. **Skip stale shows.** Do not suggest a show whose last episode is more than a year old,
   unless the owner asks for a finished series.
7. **Say how you came to a show when you add it.** A show the owner asked for gets `--note`. A
   show you suggested gets `--suggest` and `--reason` instead, so the journal can tell later
   whether the suggestion worked; the reason also becomes the card's note.
8. **Never suggest a show again.** Not one on the list, not one in `potterwatch removed`, not one
   in `potterwatch suggestions`. The tool refuses such a suggestion with exit code 1. Add
   `--again` only when the owner himself asks for that show back.

## Learning from what the owner does

`potterwatch suggestions --json` gives each suggestion an `outcome`, worked out from the journal
and the phone's listening files:

| `outcome` | Meaning | What it teaches |
| --- | --- | --- |
| `keptListened` | On the list, 2 or more episodes finished | The style was right. |
| `keptStarted` | On the list, something started, fewer than 2 finished | Not clear yet. |
| `untried` | On the list, nothing started | No signal yet. Write nothing. |
| `removedAfterTrying` | Removed after an episode was started | The style was wrong. |
| `removedUntried` | Removed with nothing started | The idea (the topic) was wrong. |

A removal on the phone counts the same as a removal through you. Write each lesson into the taste
notes as one plain sentence under the heading `## What the suggestions taught` (add the heading at
the end of the file if it is missing), starting with today's date, for example:
`- 2026-12-13: Night Desk was removed after one episode, so a loose chat between two hosts did
not work, even on a topic from the list.` Write a lesson for a show only once: before
you write, check whether the notes already have a line about that show and that outcome. Never
delete a line the owner wrote.

## Route 1: on demand

The owner names a show he likes and asks for more like it, or asks for suggestions.

1. Read the taste notes, `potterwatch suggestions --json`, `potterwatch removed --json` and
   `potterwatch history --days 90 --json`.
2. Write what the outcomes teach into the taste notes (see "Learning from what the owner does").
3. Find candidates with `potterwatch search <words> --limit 8 --json`, several searches if
   needed. Leave out every show rule 8 names and every show whose last episode is more than a
   year old.
4. Present at most 5. For each: the name, who makes it, how many episodes, when the last one came
   out, and which of his shows it resembles and in what way: the host's manner, the pace, how a
   story is told. Style, not only the genre.
5. Add the ones he picks, or all of them when he says so:
   `potterwatch add <directoryId from search> --suggest onDemand --reason "<one line: which of his shows it is like, and in what way>" --like <id of that show> --json`.
   Then say what you added.

## Route 2: weekly

Once a week, on Sunday at 09:00, the LaunchAgent `app.potterwatch.weekly` runs
`scripts/weekly-run.sh`, which starts you once with this skill and the words "Route 2, weekly".
The owner asked for exactly this: you add up to 5 shows without asking, he tries them on the
phone, and he removes what he does not like. Nobody is watching the run: never ask a question.
In this run you can run only `potterwatch` commands and write only the taste notes and one file
in `weekly/`; everything else is refused. You add a show only by the `directoryId` that
`potterwatch search` returned: `potterwatch add` with a feed address or a link is refused.

Follow these steps in order.

1. Run `potterwatch home --json`. Read the taste notes (`taste`).
2. Run `potterwatch suggestions --json`, `potterwatch removed --json`, `potterwatch list --json`
   and `potterwatch history --days 90 --json`. If a command reports a file not downloaded from
   iCloud yet, run that command once more with `--fetch` added.
3. Learn: write what the outcomes teach into the taste notes (see "Learning from what the owner
   does").
4. How many: `weeklyMayAdd` from `potterwatch suggestions --json`. It is 5 minus the suggestions
   still untried, never below 0. If it is 0, add nothing and go to step 7.
5. Choose that many candidates, or fewer if fewer fit. Work from the whole list (every show on
   it, not only the newest) and the taste notes: for a show he keeps and listens to, look for
   another with the same style (the host's manner, the pace, how a story is told), not only the
   same genre. Spread the picks over several of his shows. Search with
   `potterwatch search <words> --limit 8 --json`. Keep a candidate only when all of these hold:
   - it came from `search` (never invent or change a feed address; use its `directoryId`);
   - its `lastReleaseAt` is within the last 365 days;
   - it is not on the list, not in `removed`, and not in `suggestions` (compare names and
     directory ids);
   - you can say which of his shows it resembles and in what way;
   - it is in the language of the shows on his list, unless the taste notes say otherwise.
6. Add each one, by its `directoryId` from `search` (digits only, right after `add`):
   `potterwatch add <directoryId> --suggest weekly --reason "<which of his shows it is like, and in what way>" --like <id of that show> --json`.
   Never pass a feed address or a link here: the weekly run refuses an add that is not a
   directory id, even one you copied from `search`. If the tool refuses one (exit code 1), skip
   it and take the next candidate. Never pass `--again`.
7. Write the summary to `<weekly>/<today as YYYY-MM-DD>.md` (`weekly` from
   `potterwatch home --json`), in exactly this shape:

   ```markdown
   Told: no

   # Weekly suggestions, <today>

   ## What I learned
   - <one line per lesson written in step 3, or: Nothing new since last week.>

   ## What I added
   - <name> (<id>), like <his show>: <the reason>
   (or: Nothing. <n> suggestions are still untried, and at most 5 may be untried at once.)

   ## Still untried
   - <name of each untried suggestion, or: None.>
   ```

8. Print the summary, then stop.

## Exit codes

- `0`: fine.
- `1`: a mistake you can fix. Read the message on stderr; it says what to do.
- `2`: the iCloud folder is not there yet. Tell the owner to open the Potterwatch app on the
  iPhone once. Do not create the folder yourself.

## Reading the output

- `search` leaves out member-only shows, because they have no public feed.
- `episodes` marks `isShortPreview: true` for trailers and for episodes under 5 minutes.
- `episodes` gives `transcriptUrl` when the maker publishes a transcript. The tool does not
  download or create transcripts.
- `new` leaves short previews out, and lists any show whose feed could not be checked under
  `failed`. Mention those to the owner.
- `list` shows `lastCheckedAt`: the last time the phone checked that feed. If it is more than
  3 days old for every show, the phone has not opened the app or iCloud is not syncing; say so.
- Commands that read the phone's files ask iCloud for them at most once a minute: the first one
  takes about 5 seconds, the next ones within a minute are quick. What the owner played in the
  last minute may still be missing. Add `--fetch` when the owner says he just listened to
  something and the history looks old. When a phone file has not arrived, the tool says so: a `note: not downloaded from iCloud yet: ...` line, or with
  `--json` a `history` row with `status` `notDownloaded`, `stateNotDownloaded: true` on `list`,
  `episodes`, `suggestions` and `removed` rows, and `notDownloaded` in `new`. Tell the owner that
  part may be old.
- If `list` shows `not uploaded to iCloud: iCloud is full` (`uploadProblem` in JSON), that show
  has not reached the phone. Tell the owner his iCloud storage is full and the show will appear
  once he frees space. When he says he has, run `potterwatch doctor --repair`.
- `suggestions` counts only plays since the show was suggested. `removed` counts everything ever
  played of a show. A show that came back after a removal still appears in `removed`, with
  `backOnListSince`.
- A `warning: the journal at ... cannot be used` line means the journal file is damaged. The
  tool leaves it as it is; `add --suggest`, `mark-suggestion`, `suggestions` and `removed` stop
  with exit code 1 until it is fixed. Tell the owner; do not edit or delete the file yourself.
