# Roadmap — booklist

_Created: 2026-12-18 · Last updated: 2026-12-18_

This is the working plan for the next features. When something unexpected comes up (tester bug,
new idea, a feature that grows bigger than planned) come back here, write it down in the right
section, and pick up where we left off.

---

## How we use this document

**Status legend:** ⬜ not started · 🔄 in progress · ✅ done · ⏸ paused · ❌ dropped

**Rules**
1. **One milestone at a time.** Finish → beta → tester feedback → next milestone.
2. **Before starting a feature**, answer its _Open questions_ together. Write the answers into
   the _Decisions_ line of that feature, then implement.
3. **Every step ends green**: `RunAllTests` passes. New behaviour gets new tests.
4. **Interruptions** (bugs, tester requests, new ideas) go to the [Inbox](#inbox--interruptions)
   at the bottom first. Then we decide:
   - Bug that blocks or loses data → fix now, then return to the current step.
   - Everything else → schedule it in a milestone or park it.
5. **Data model changes** (new `@Model` fields) always carry the same checklist:
   - Field is optional or has a default (so existing libraries open without migration code)
   - Added to `SyncSnapshots` (decode with `decodeIfPresent` so older sync files still load)
   - Added to `SyncService` build/restore, `LibraryRecovery`, export/import round-trip
   - New `LibraryFixture_1_x` captured at release time; previous fixtures still open
6. When a milestone ships, tick it off here and add a line to the Key Decisions log in `CLAUDE.md`.

---

## Overview

| Milestone | Theme | Data model change? | Status |
|---|---|---|---|
| **1.4** | Polish: onboarding, shortcut cheat sheet, read/unread, Inbox zero | No | ✅ (in beta 1.5) |
| **1.5** | Calm library: Archive ("Let go") + Rediscover | Yes | 🔄 beta built |
| **1.6** | Find & tidy: Spotlight + duplicate / broken-link cleanup | No | 🔄 Tidy Up done, Spotlight skipped |
| **1.7** | Wishlist price-drop alerts | Yes | ⬜ |
| Parked | Smart folders | — | ⏸ |
| Dropped | Shortcuts / Siri (App Intents) | — | ❌ |

**Why this order:** 1.4 has no data changes, so it's low risk and gives testers something nice
quickly. 1.5 is the headline feature and needs a model change, so it gets its own beta. 1.6
builds on Archive (cleanup actions can archive instead of delete). 1.7 is the riskiest (network,
shops that block bots), so it comes last, when everything else is stable.

---

## Milestone 1.4 — Polish 🔄

### 1.4.1 Read / unread toggle ✅
`Bookmark.isRead` already exists and is synced, but nothing in the UI uses it.
- [x] Mark read/unread from context menu (card + list), the selection bar, and ⇧⌘U
- [x] Calm indicator: blue "Unread" label on the card image (click = mark read), dot in list rows
- [x] Opening an item (browser, reader panel) marks it read
- [x] Unread chip in the tag bar; one-time clean slate at launch (`ReadStateCleanSlate`)
- [x] Tests: 4 unit tests (`BookmarkBulkActionsTests`) + `testReadState` UI test
- Not done on purpose: no hover-bar button (the bar is already full; the label itself is clickable)

**Open questions**
- Should opening an item mark it read automatically? _(recommended: yes)_
- Unread filter in the tag/filter bar, or just the indicator?
- Does the indicator apply to wishlist items too, or only to links?

**Decisions (2026-12-18):** Opening an item marks it read automatically. Clean slate: every
existing item becomes read once on update; only new saves start unread. Add an "Unread" filter
chip (shown only when the view has unread items, like Favorites). Links only, wishlist items
never show read state.

### 1.4.2 Keyboard shortcut cheat sheet (⇧⌘K) ✅
- [x] One list of shortcuts in code (`AppShortcuts`): the real menu items/buttons use the same
      constants the panel shows, so it can't go out of date
- [x] Floating panel (`UtilityWindow`) grouped by Capture · Find & move around · Selected items ·
      View · Writing notes; closes with esc, its close button, or ⇧⌘K again
- [x] In the Help menu ("Keyboard Shortcuts")
- [x] Shows the user's own global capture shortcut and in-window capture key
- [x] Tests: `ShortcutsPanelTests` (formatting, no duplicate keys, follows settings) + `testShortcutsPanel` UI test

**Decisions (2026-12-18):** Floating panel that can be dismissed (Ivan). **⇧⌘K instead of ⌘/**:
"/" needs Shift on Spanish and most European keyboards, so ⌘/ didn't fire there.

### 1.4.3 Inbox zero celebration ✅
- [x] When the user empties the Inbox **by organizing it** (not on launch, not when it was
      already empty), show a short, gentle animation + message in the empty state
- [x] Respect "Reduce Motion" (static version instead)
- [x] Setting to turn it off (Display tab)
- [x] Test: triggers only on the transition from >0 to 0 Inbox items

**Decisions (2026-12-18):** a mix — the calm empty-state message "All caught up 🎉" plus a
~3.5 s confetti burst from both bottom corners (`Confetti.swift`, Canvas + TimelineView, never
takes clicks). Reduce Motion skips the confetti and keeps the message. Toggle: Settings › Display ›
"Confetti when the Inbox is emptied" (on by default). Also fixed: Clear Filters didn't reset the
Unread chip (1.4.1).

### 1.4.4 First-launch welcome ✅
- [x] 3 short steps: (1) save with your global shortcut, (2) save from any app via Share,
      (3) Inbox → organize later. Step 1 has the shortcut recorder right there
- [x] Shown only on a true first launch: an existing library (testers updating) never sees it
- [x] Skippable: one page, "Get Started" (or esc) closes it; Help › Welcome to booklist shows it again
- [x] UI test: fresh launch shows it, second launch doesn't

**Decisions (2026-12-18):** start with a basic sample — 3 Wikipedia links (GTD, Timeboxing,
Pomodoro) in the Inbox whose notes explain the basics, plus an empty "Reading" folder to file
them into (which ends in the Inbox-zero confetti). Import isn't a step, just a line + "Import…"
link at the bottom. One page instead of a step-by-step wizard (less clicking, nothing to get
lost in). First launch = empty library + sync off + never ran before (`welcomeShown` or the
1.2+ backup-prompt key). The backup-folder question waits until the second launch so a new user
gets one thing at a time. The pending flag resets every launch (UI tests share real defaults).

**1.4 release:** shipped together with 1.5 — no separate 1.4 beta (Ivan, 2026-12-18)

---

## Milestone 1.5 — Calm library ✅ (beta pending rehearsal)

### 1.5.1 Archive ("Let go") ✅
Taking an item out of view without the fear of deleting it.
- [x] Model: `archivedDate: Date?` on `Bookmark` (nil = active). Data model checklist done
      (snapshot `decodeIfPresent`, sync build/restore, `LibraryRecovery`; HTML export is a
      sharing format and doesn't carry it — same as read state and favorites)
- [x] Archived items are hidden from Inbox, All, Favorites, Wishlist, folders **and their counts**
      (and from "Share Folder")
- [x] New "Archive" sidebar entry (after All, no count), newest-archived first
- [x] Archive / Bring Back from context menu (card + list), hover actions, selection bar, ⌘E
- [x] Undo works (existing `undoManager`)
- [x] Search: archived items only appear when searching inside Archive (Ivan's choice)
- [x] Tests: archive/bring back, move unarchives, sync + recovery round-trip, fixture 1.3 still
      opens, `testArchive` UI test

**Decisions (2026-12-18):** archived items keep their folder; Bring Back puts them back there.
Moving an archived item (Move to, or dragging it onto Inbox/a folder) also brings it back.
Searches outside the Archive never show archived items. Never auto-deleted. Saving a link that's
in the Archive says so in Save Link, with a "Bring Back" button. Wording: "Archive" / "Bring Back"
(the roadmap's "Let go" is kept for Rediscover's button). `rediscoverKeptDate` was added in the
same change so 1.5 has a single model change.

### 1.5.2 Rediscover ✅
A few forgotten items a day, each with a quick decision.
- [x] Picks **3** links (no wishlist items): not archived, saved ≥ 14 days ago, never opened (or
      not in 90 days), not "kept" in the last 60 days
- [x] Today's picks stay the same all day: chosen once (date-seeded, stable hash) and remembered
      in UserDefaults, so acting on one never pulls in a replacement
- [x] Each item: **Open** · **Keep** (hidden from Rediscover for 60 days) · **Let Go** (archive)
- [x] Model: `rediscoverKeptDate: Date?` (added together with `archivedDate`)
- [x] Gentle "That's all for today 🌱 / Come back tomorrow for three more." No streaks, no counts
- [x] Tests: selection rules, daily stability, done state, Keep/Let go, `testRediscover`

**Decisions (2026-12-18, Ivan):** sidebar entry (between All and Archive, no count) **and** a
one-line strip at the top of the Inbox showing one pick at a time ("Remember this?" + Open/Keep/
Let Go, × hides it until tomorrow). 3 a day, links only. A pick is done once opened, kept or let
go of today. Picks are fetched by ID (the daily choice is the only full-library scan), so big
libraries stay fast. UI tests use their own `uiTest.`-prefixed keys, reset each launch — they
share this Mac's real defaults and would otherwise choose the real library's picks for the day.

**1.5 release:** ✅ fixture `LibraryFixture_1_5` added · ✅ tests green · ✅ beta 1.5 (1) built (check-beta: OK to send) · ⬜ upgrade rehearsal (Ivan, separate macOS user) · ⬜ sent · ⬜ feedback

---

## Milestone 1.6 — Find & tidy 🔄

### 1.6.1 Spotlight search ⏸ skipped (Ivan, 2026-12-18)
- [ ] Index title, URL/domain, note text and tags with Core Spotlight
- [ ] Keep the index in sync on save / edit / delete / archive / sync restore / import
- [ ] Full reindex in the background on launch if the index version changed (off the main actor)
- [ ] Selecting a result opens booklist with that item shown (preview)
- [ ] Settings toggle "Show items in Spotlight" (on by default); turning it off clears the index
- [ ] Tests: indexed-item builder (fields, archived handling), delete removes from index

**Open questions**
- Include archived items in Spotlight? _(recommended: no)_
- Selecting a result: open the in-app preview, or open the link in the browser directly?

**Decisions:** _—_

### 1.6.2 Tidy up: duplicates ✅
Offline, fast, no network.
- [x] Find items whose URLs are the same after normalizing (http/https, `www.`, trailing slash,
      `#fragment`, tracking params like `utm_*`) — `TidyUp.duplicateKey`
- [x] "Tidy Up" sheet (File › Tidy Up…, ⇧⌘T): groups of duplicates, keep one per group
- [x] Merging keeps the best of both: all tags, notes combined, earliest date added
- [x] Tests: URL normalization cases, merge rules, `testTidyUpMergesDuplicates`

**Decisions (2026-12-18, Ivan):** pick per group — the oldest copy is preselected, **Merge** per
group plus **Merge All**. Shop links match by product ID (`ShopImport.productKey`, same as shop
import), so Amazon/AliExpress links with different tracking paths are duplicates. Archived copies
count too; the merged item stays archived only if every copy was. Two different notes are both
kept (formatting dropped — it can't be stitched together). A sheet on the main window rather than
a separate window, so ⌘Z undoes a merge. ⇧⌘T because UI tests can't click the menu bar.

### 1.6.3 Tidy up: broken links ✅
Only when the user asks. Never in the background.
- [x] "Check N Links" button in the Tidy Up sheet, with progress and Stop
- [x] Polite: max 4 requests at once, 12 s timeout, HEAD first and GET as fallback (GET stops
      after the headers, so pages aren't downloaded)
- [x] Only clearly gone links are flagged (404, 410, domain doesn't exist). Blocked/slow sites
      (403, 429, timeouts, shops blocking bots) are **not** flagged, to avoid false alarms
- [x] Per item: Open · Keep · Let Go (archive) · Delete
- [x] Tests: status-code classification, checks through a fake network (`URLProtocol`)

**Decisions (2026-12-18, Ivan):** results are kept only while the app runs (`LinkCheck.shared`,
nothing stored, no model change); closing the sheet doesn't stop a check. Only links are checked
(not wishlist items — shops block bots too often — and not archived items). No automated test
against real sites: results depend on the network.

**1.6 release:** ⬜ tests green · ⬜ beta · ⬜ feedback

---

## Milestone 1.7 — Price-drop alerts ⬜

Goal: notice when a wishlist item gets cheaper, **without being annoying or heavy**.

Guard rails (non-negotiable):
- **Off by default.** Opt-in in Settings, with a plain explanation
- Wishlist items with a price only. Each item checked **at most once a day**
- Only while the app is running, one request at a time, spaced out, low-priority task
- Lightweight `URLSession` + existing price parsing. Only fall back to WebKit if a shop needs it,
  and never with a signed-in shop session
- No system notifications by default. A small "↓ €12" badge on the card that clears when opened
- Price increases are ignored (no bad news)

Steps
- [ ] Model: `priceCheckedDate: Date?`, `priceDropFrom: String?` (data model checklist)
- [ ] Price check service reusing `ShopImport` / `MetadataFetcher` parsing and `PriceFormatter`
- [ ] Scheduler with the guard rails above
- [ ] Card badge + "Price dropped" filter in Wishlist
- [ ] Settings: on/off, and optional notification
- [ ] Measure: CPU/memory while checking 200 wishlist items (see stress-testing method)
- [ ] Tests: drop detection, currency handling, schedule limits, parsing failures don't flag

**Open questions**
- Minimum drop to show the badge (any drop, or e.g. ≥ 5%)?
- Should the saved price update to the new one, or keep the original "price when saved"?
- Optional macOS notification: offer it at all?

**Decisions:** _—_

**1.7 release:** ⬜ fixture `LibraryFixture_1_7` · ⬜ tests green · ⬜ beta · ⬜ feedback

---

## Parked ⏸

### Smart folders
Saved searches that fill themselves, e.g. "Saved this week", "Wishlist under €50",
"Tagged #recipes and not opened". They'd appear in the sidebar like folders but you never put
items in them by hand.

Possible shape: when a search + filters is active, a "Save as Smart Folder" button. The smart
folder just remembers those filters. No rule-builder UI at first.

Revisit after 1.6, once Archive, read/unread and Tidy Up exist, since those add useful filters.

## Dropped ❌
- **Shortcuts / Siri (App Intents)**: not planned (decided 2026-12-18).

---

## Inbox — interruptions

New bugs, tester requests and ideas land here first. Move them to a milestone or park them.

| Date | Item | Source | Decision |
|---|---|---|---|
| 2026-12-18 | List view: rows **without tags** have their Source/Saved/Last Opened columns shifted right (the empty tags cell takes no width). Pre-existing, seen while checking 1.4.1 | Screenshot | ✅ Fixed (empty cell keeps its width) |
| 2026-12-18 | Imported links (browser bookmarks, shop Import All) arrived unread — hundreds of labels after an import | Ivan | ✅ Imports now arrive read |
| 2026-12-18 | UI tests broke with the 1.3 (6) folder counts: rows with subfolders read "Design, 1", counts are separate texts | Full UI run | ✅ `sidebarName` / `isSidebarCount` helpers; 3 tests fixed |
| 2026-12-18 | Inbox strip: after Open, Keep, Let Go the third pick never showed | Ivan | 🔍 Not reproduced: rules (`stripSequence`) and the real strip (`testRediscoverStripShowsEveryPick`, Keep/Let Go/Keep) show all three. Waiting on what the Rediscover page shows in Ivan's library (likely only 2 qualifying links) |
| 2026-12-18 | Deleting needs a confirmation → rethink delete: a Trash that empties itself after 30 days (configurable) | Tester + Ivan | ✅ Trash in the sidebar under Archive (Restore, Delete Immediately, Empty Trash) **and** a "Move N items to the Trash?" dialog on every delete (Move to Trash is the default button; for Delete Immediately, Cancel is). Auto-empty at launch: Settings › General › Trash, 7 / 30 / 90 days / Never, default 30. **Data model change** (`Bookmark.deletedDate`) → the next beta needs a new fixture + upgrade rehearsal |
| 2026-12-18 | Moving an item needs a confirmation | Tester | ✅ Ivan: no dialog — a "Moved 3 items to Clothes · Undo" note for 5 seconds after every move (menus, selection bar, sidebar drops) |
| 2026-12-18 | Rediscover: add 3 wishlist items, and a new batch the same day if wanted | Ivan | ✅ Two sections (3 links + 3 wishlist items), "Show More" any time for a fresh batch of each (never one already shown today) until nothing is left; the Inbox strip shows all picks one by one |
| 2026-12-19 | UI tests: `testRepeatedFolderMoves` (folder drag) passes and fails intermittently at a different step; `testInboxZero` fails because ⌘A stays on the sidebar after clicking a card (it failed before this work too) | Full UI run | 🔍 The drag test also fails with the folders in their old positions, so not the new Trash row; whether it was flaky before is unknown. To look into |
