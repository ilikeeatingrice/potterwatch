# Potterwatch plans

The design is in `docs/superpowers/specs/2026-12-03-potterwatch-design.md`. Each plan below builds
one working piece. Update the Status column when a plan starts or ends.

| # | Plan | Builds | Needs the owner | Depends on | Status |
| --- | --- | --- | --- | --- | --- |
| 01 | `2026-12-03-01-icloud-proof.md` | A throwaway app that proves iCloud delivers a file both ways within 2 minutes | Yes: Xcode sign-in, the phone in hand | nothing | done, PASS (`docs/proof-result.md`) |
| 02 | `2026-12-03-02-core-package.md` | `PotterwatchCore`: file formats, card store, feed parser, rules, directory search | No | nothing | done |
| 03 | `2026-12-03-03-cli-and-skill.md` | The `potterwatch` tool and the Claude Code skill | No | 02 | done |
| 04 | `2026-12-03-04-app-play.md` | App: shows, episodes, play, resume, plays next, lock screen | Yes: test on the phone | 01 passed, 02 | built, phone checklist passed (`docs/phone-check-04.md`) |
| 05 | `2026-12-03-05-app-downloads.md` | App: downloads, background checks, filters, settings, add and remove on the phone, badge, iCloud notice | Yes: test on the phone | 04 | built and installed; phone checklist pending (`docs/phone-check-05.md`) |
| 06 | `2026-12-03-06-app-motion-icon.md` | App: motion, haptics, text size, icon, final install | Yes: test on the phone | 05 | built and installed (1.0, build 6); owner's check pending (a phone checklist) |
| 07 | `2026-12-03-07-tool-fetch-and-cloud-status.md` | The tool fetches from iCloud before it reads, reports cards iCloud did not upload, retries the first write | No | 03, proof result | done |
| 08 | `2026-12-04-08-recommendations.md` | Recommendations: the journal, `add --suggest`, `suggestions`, `removed`, the two skill routes, the taste notes out of the repository, the weekly LaunchAgent | No | 07 | done |
| 09 | no plan document (design 7.6, 7.7) | App: downloads on demand: a download button on every episode row, nothing downloads by itself, build 6's downloads stay saved; added: the mini bar no longer covers the end of Shows (version 1.1, builds 7 and 8) | Yes: install and checks on the phone | 06 | done; 1.1 (8) installed and checked on the phone |
| 10 | no plan document (design 7.1, 7.8; mockups `HomeMany`, `HomeManyOpen`, `History`) | App: Continue listening forgets an episode after 60 days, Home shows the large panel and 3 rows with "Show all", a History sheet opened from the Home header; added: a button no longer stays shrunk after a scroll that starts on it (version 1.2, build 9); added task: "Clear all" and "Clear" for New, the icon number counts only what arrived since the app was last open (mockup `NewClear`; version 1.3, build 10) | Yes: the owner approved the mockups, install and checks on the phone | 09 | built; 1.2 (9) and 1.3 (10) checked on the phone |
| 11 | no plan document (design 10.5) | App: the new app icon, white with graphite round glasses in the centre and a sharp lightning flash above them, rendered from `docs/icon/icon-1024.svg` as the owner approved it (version 1.4, build 11) | Yes: the owner approved the drawing; install on the phone | 10 | built; 1.4 (11) checked on the phone |
| 12 | no plan document (design 7.9) | App: covers kept on the phone: each cover shrunk once to a 600 px JPEG in the app's Caches folder (50 MB limit, show covers kept longest), read from memory, then the phone, then the network; the show covers fetched in the background after each feed check. Nothing on screen changes (version 1.5, build 12) | Yes: install and one check on the phone | 11 | built; 482 package tests, 33 UI tests (32 pass, the tour skipped) |

## Design points the written plans do not cover yet

These belong to the app and must be picked up by plans 04 to 06:

- Cautious removal: downloads are deleted 24 hours after a card goes missing (design 5.3).
- Conflicting iCloud versions of a file: keep the newest, discard the others (design 5).
- Phone-side adds while iCloud is unavailable are written as cards when iCloud returns (design 11).
- All of design sections 6.1, 7 and 10.

## How the plans are run

Each plan runs in its own session, started by the planning session with the plan as its brief.
Plans 02 and 03 run one after the other in one session, because 03 uses the names 02 defines.

Session briefs, deviation logs, phone checklists and the iCloud proof result were working notes and are not part of this public copy.
