# Roadmap — booklist

_Created: 2026-12-18 · Last updated: 2026-12-19_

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
| **1.4** | Polish: onboarding, shortcut cheat sheet, read/unread, Inbox zero | No | ✅ (in beta 1.9) |
| **1.5** | Calm library: Archive ("Let go") + Rediscover | Yes | ✅ (in beta 1.9) |
| **1.6** | Find & tidy: Spotlight + duplicate / broken-link cleanup | No | ✅ Tidy Up (in beta 1.9), Spotlight skipped |
| **1.7** | Wishlist price-drop alerts | Yes | ✅ (in beta 1.9) |
| **1.8** | Smart folders (saved searches) | Yes | ✅ (in beta 1.9) |
| Dropped | Shortcuts / Siri (App Intents) | — | ❌ |

**Why this order:** 1.4 has no data changes, so it's low risk and gives testers something nice
quickly. 1.5 is the headline feature and needs a model change, so it gets its own beta. 1.6
builds on Archive (cleanup actions can archive instead of delete). 1.7 is the riskiest (network,
shops that block bots), so it comes last, when everything else is stable.

---

## Milestone 1.4 — Polish ✅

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

**1.5 release:** ✅ fixture `LibraryFixture_1_5` added · ✅ tests green · ✅ beta 1.5 (1) built (check-beta: OK to send) · superseded by 1.7 (1), never sent

---

## Milestone 1.6 — Find & tidy ✅ (Spotlight skipped)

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

**1.6 release:** shipped inside beta 1.7 (1)

---

## Milestone 1.7 — Price-drop alerts ✅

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
- [x] Model: `priceCheckedDate`, `priceDropFrom`, `priceDropPending` (all optional; in `BookmarkSnap`,
  `SyncService`, `LibraryRecovery.merge`)
- [x] Price check: `MetadataFetcher.fetch(...).price` + `PriceWatch.value(of:)` number parser
- [x] Scheduler (`PriceWatcher`): own ModelContext (no undo entries), one request every 20 s, same
  shop at most every 2 min, items due 5 days after their last check (1 day while a drop waits)
- [x] Card/list/preview badge + "Price dropped" chip in the tag filter bar; opening clears it
- [x] Settings › Wishlist: "Watch for price drops" (off) + "Show a drop of" (any/5/10/20%)
- [x] Watchlist of at most 20 items the user picks ("Watch Price", eye icon) — Ivan, 2026-12-19; raised to 50 on 2026-12-20
- [x] Measure (20 watched items, Debug, M2, copy of Ivan's library, real shops): 20 checks in 7 min;
  ~9 s CPU in total (~0.45 s per page, ~2% of one core while checking, nothing in between);
  memory 81–116 MB, no growth (price watch off: 105 MB). 16 of 20 pages gave a price.
  `-uiTesting -profileRealLibrary -profilePriceWatch -priceWatchEnabled YES`
- [x] Tests: `PriceWatchTests` (price formats, rules, schedule, drop lifecycle, due items, round trip)

**Decisions (2026-12-19, Ivan):**
- Minimum drop: a Settings choice — any / 5% / 10% / 20% (default 5%).
- The card shows the **new** price (what you'd pay now) plus "↓ €12" until the item is opened;
  the original price is kept for the badge.
- No macOS notification for now — badge only (can be added later).
- First a read-only feasibility check on Ivan's real wishlist: how many prices can be re-read,
  per shop (AliExpress expected not to work: its prices only appear after JavaScript runs).
- Ship 1.7's model fields in the same beta as the Trash's `deletedDate` (one model change).
- After the feasibility check (Ivan, 2026-12-19): each item checked **every 5 days** (not daily —
  ~940 Amazon items would be ~1,000 requests a day to one shop), and the feature stays **off by
  default**. A drop must be seen twice: a first lower reading schedules a re-check the next day,
  and only a second lower reading shows the badge.

**Feasibility check (2026-12-19, read-only, Ivan's library):** 1,560 wishlist items, 1,130 with a
price; 60% Amazon.es, then Etsy 116, AliExpress 105, Leroy Merlin 85, IKEA 48, ~150 other shops.
Sample of 50 (≤ 5 per shop, plain web request like capture): prices read for Amazon.es 5/5,
Amazon.com 3/3, Govee 5/5, Casa di Lumo 5/5, Autosolar 5/5, Litfad 2/2, Wallapop 3/5, IKEA 2/5,
Leroy Merlin 2/5, Etsy 1/5, **AliExpress 0/5**. Prices really do change (Govee €169.99 → €118.99,
Leroy Merlin €298.43 → €276.75; many went up). Two things to handle:
- Saved prices are written in mixed styles ("EUR 12.29", "€517,95", "14,98€") — comparing needs a
  real number parser (decimal comma vs dot, thousands separators), not the text amounts.
- Amazon's page price can be a different offer/variant than when saved (all 3 checked differed).
  Drops only, plus the threshold, limit the damage; a false drop is still possible.

**1.7 release:** ✅ fixture `LibraryFixture_1_7` · ✅ tests green · ✅ beta 1.7 (1) built (check-beta vs 1.3 (6): OK to send; includes 1.5 + 1.6) · superseded by 1.8 (1), never sent

---

## Milestone 1.8 — Smart folders ✅

Goal: saved searches in the sidebar that fill themselves ("Wishlist under €50", "#recipes not
opened", "Everything from IKEA"). You never put items in them by hand.

**Decisions (2026-12-19, Ivan):**
- Created from what's on screen: filter/search the view as usual, then **Save as Smart Folder**
  and give it a name. It remembers where you were (Inbox, Wishlist, All, Favorites, a folder) plus
  every active filter. Editing = Rename, or **Update from Current Filters**; Delete removes only
  the smart folder, never the items. No rule-builder form.
- New filters, in the filter bar too: **Price under…** (wishlist items, via `PriceWatch.value`),
  **Not opened** (never / in 30 / in 90 days), **Shop / website** (host of the link).
- Stored **in the library**: a new `@Model SmartFolder` → synced, backed up, restored —
  **data model change** (checklist, `LibraryFixture_1_8`, upgrade rehearsal).
- Sidebar: own **Smart Folders** section between the Library rows and the folders,
  **collapsed by default**, hidden until the first one exists. No count badges.
- A Settings switch "Smart folders" (on by default). Off hides the sidebar section and the
  Save button; saved smart folders are kept for when it's turned on again (Ivan, 2026-12-19).

**Defaults (mine, change if wrong):** archived and trashed items never show (as everywhere);
the filters live in one Codable value stored as `Data`, so later filters need no model change;
if a smart folder's folder is deleted it searches All instead.

Steps
- [x] Filter value (`SmartFilter`: scope, search, tags, favorites, unread, price drop, price
  under, not opened, host) + matching logic shared by the content area and smart folders; tests
- [x] New filters in the filter bar: a Filter menu (Price Under €10–500, Not Opened, Website —
  the view's 15 most common sites) and a removable chip per active choice
- [x] `SmartFolder` model (`filterData` JSON) + sync/backup/recovery plumbing; tests
- [x] Sidebar section (collapsed by default), `SidebarSelection.smartFolder(UUID)`, context menu
  (Rename…, Delete Smart Folder). "Update Smart Folder" is a toolbar button inside the smart folder,
  shown once its filters were changed (the context menu can't see the open view's filters)
- [x] "Save as Smart Folder" toolbar button while a search/filter is active (name prefilled)
- [x] Settings › General › Smart Folders switch (on by default)
- [x] UI test `testSmartFolder` (save, reopen, delete); ⬜ fixture + release checks before the beta

**1.8 release:** ✅ fixture `LibraryFixture_1_8` · ✅ tests green · ✅ beta 1.8 (1) built (check-beta vs 1.3 (6): OK to send; includes 1.5–1.7) · ⬜ upgrade rehearsal 1.3 (6) → 1.8 (1) (Ivan) · ⬜ sent · ⬜ feedback

---

## Parked ⏸

_Smart folders moved to Milestone 1.8 (2026-12-19)._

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
| 2026-12-19 | UI tests: `testRepeatedFolderMoves` (folder drag) passes and fails intermittently at a different step; `testInboxZero` fails because ⌘A stays on the sidebar after clicking a card (it failed before this work too) | Full UI run | ✅ `testInboxZero` found a real bug: **⌘A did nothing after clicking a card** (Edit › Select All went to the sidebar list, which AppKit still treated as focused). Fixed with a key monitor (`SelectAllItems`): ⌘A in the main window selects every item in the view unless a text field is being edited (search keeps selecting its text). The drag test passed 4× alone and in a full UI run (29/29) — not reproduced; watch it |
| 2026-12-19 | Opening Settings hung the app; had to force-quit | Ivan | ✅ Likely cause: in menu-bar mode the menu's Settings… opened the window without activating the app (it appeared behind other windows / unfocused). It now activates booklist, opens Settings and brings it to the front; closing it returns to menu-bar mode. Settings itself measured fast (opens in ~0.2 s, every tab ≤ 0.2 s at 5,000 items); system calls (login item status, sync folder, font list) moved out of view bodies. If it happens again: was it a spinning wheel, or a window that never showed up? |
| 2026-12-19 | Settings › General had too many things | Ivan | ✅ Six tabs: General (appearance, Dock / login, shortcuts), Display (cards, reader, list columns), Wishlist (currency, price watch), Library (smart folders, Trash), Tags, Sync |
| 2026-12-19 | Another performance sweep | Ivan | ✅ 1,000 / 5,000 generated items: no leaks, idle main thread asleep, memory ~420–500 MB peak at 5,000. Selecting a card: masonry cards now redraw only when their own inputs change (56 → 48 ms at 5,000; 13 ms at 1,000 — 1.3 (6) measured 41 ms at 5,000 on this macOS). The rest is SwiftUI's observation bookkeeping, grows with library size; not worth a rewrite at real library sizes |
| 2026-12-03 | **"Uncategorized" filter**: show only items that aren't in any folder yet, in views that mix filed and unfiled items (All, Favorites, smart folders) — after moving things into folders, the leftovers were hard to spot | Tester (folder line feedback) | ⬜ To decide: a chip in the filter bar (like Unread), a Filter menu entry (fits smart folders: `SmartFilter` field, no model change), or both |
| 2026-12-19 | Full review: performance + usability | Ivan | ✅ Done now (Ivan's pick): cached favicons, Save Link form usable while the page loads (typed values win) + saved at once, Sync warns/asks when on without a folder. Open from the review: keep web card photos on disk across launches (#5, depends on how many cards use web photos), lighter list rows (#6, ~4 ms each), cache decoded note formatting (#7), quit-time backup/sync off the main thread (#8), one-pass sidebar counts (#9) |
| 2026-12-20 | Sidebar "Main menu" section (collapsible, reordered in Organize); icon next to every view title; watchlist up to 50; watching = favorite; "Watched" chip in Favorites; archive/trash ends a watch | Ivan | ✅ Done |
| 2026-12-20 | Folder icons: more everyday variety than Apple's SF Symbols (Open Symbols) | Ivan | ✅ Picker uses 4,267 Tabler icons (trimmed); existing folders keep their icons; app ~66 MB |
| 2026-12-20 | Folder icons: no pants; music too narrow (instruments, notation); more clothes, everyday and wishlist icons | Ivan (1.9 (4)) | ✅ Themed sections Music / Clothes & Accessories / Home / Wishlist first, with 125 extras from Material, Hugeicons, Phosphor, Lucide, Iconoir |
| 2026-12-20 | Folder menu "Rename" → "Edit"; Watch Price easier to find; Favorites: watched items on top | Ivan | ✅ "Edit…"; Watch Price on every wishlist item (turns price watch on if off, greyed out with a reason if it can't be watched); watched items first in Favorites |
| 2026-12-20 | App menu (booklist ▸ Settings…) won't open while the window works | Ivan | 🔍 Likely the macOS "turned regular while active" quirk in menu-bar mode; guarded against (`becomeRegularApp`). Not reproduced — if it happens again, leave it in that state and ask Claude to inspect it before clicking anything else |
