# CLAUDE.md — Project Rules & Working Agreement

## Project Overview

**App name:** booklist (working title)
**Goal:** A native macOS bookmarks and wishlist manager designed to be ADHD-friendly.

**Core problem it solves:**
People with ADHD often end up with dozens of open browser tabs and disorganized bookmarks because they lose track of what they've already saved. This app should be a calm, focused alternative — a single place to capture, organize, and retrieve URLs without feeling overwhelmed.

**Design philosophy:**
- Reduce cognitive load at every step
- Fast capture (saving a link should take seconds, not decisions)
- Easy retrieval (search and tags over deep folder hierarchies)
- Clear visual hierarchy — one thing at a time
- Avoid information overload in the UI

---

## Tech Stack

| Layer        | Technology         | Notes                                      |
|--------------|--------------------|--------------------------------------------|
| Language     | Swift 5.x          | Latest stable                              |
| UI           | SwiftUI            | Declarative, macOS-native                  |
| Persistence  | SwiftData          | Already bootstrapped in the project        |
| Concurrency  | Swift async/await  | Never use Combine                          |
| Platform     | macOS only         | No iOS/iPadOS targets needed               |
| Min target   | macOS 14+          | Required for SwiftData                     |

---

## Architecture

- **Pattern:** MVVM (Model–View–ViewModel)
- Models live in `Models/` and use `@Model` (SwiftData)
- Views live in `Views/` and are broken into small, focused SwiftUI views
- ViewModels (when needed) live in `ViewModels/` and handle business logic
- No God views — if a view body grows complex, extract subviews

---

## Code Style

- **Naming:** PascalCase for types and structs, camelCase for properties and methods
- **State:** Use `@State private var` for local UI state, `@Query` for SwiftData queries
- **Constants:** Use `let` wherever possible
- **Optionals:** Avoid force-unwrapping (`!`). Use `if let`, `guard let`, or `??`
- **Indentation:** 4 spaces
- **Comments:** Only add comments where the logic is not self-evident
- **No Combine:** Use Swift async/await for async work
- **No UIKit:** Keep everything in SwiftUI

---

## File & Folder Conventions

```
booklist/
├── Models/          # SwiftData @Model classes
├── Views/           # SwiftUI views, broken into subfolders by feature
├── ViewModels/      # ViewModels (only when views need non-trivial logic)
├── Services/        # Any shared services (e.g. URL metadata fetching)
└── Resources/       # Assets, colors, etc.
```

Create folders as features are added — don't pre-create empty ones.

---

## Working Agreement

### For Claude:
- Always read the relevant files before suggesting changes
- Limit changes to what was explicitly asked — no unsolicited refactors
- When adding a feature, implement the simplest version that works first
- Prefer editing existing files over creating new ones
- Before any architectural decision, explain the trade-offs briefly
- If something is unclear or ambiguous, ask before building
- Do not add error handling for impossible scenarios
- Do not add abstractions for one-off use cases
- Answer, then verify and correct yourself before finalizing

### For Ivan (the developer):
- Provide requirements as a list before we start each feature
- Share reference screenshots or example apps when available
- Confirm architectural direction before implementation begins
- Ask questions freely — this is your first Swift project
- Ask Codex to review Claude's output

---

## Development Workflow

1. Ivan describes a feature or shares requirements/examples
2. We discuss the approach (data model, UI structure, interactions)
3. Claude implements in small, reviewable steps
4. Build and verify with Xcode tools (`BuildProject`, `XcodeRefreshCodeIssuesInFile`)
5. **Run the full test suite (`RunAllTests`) after every change — no exceptions**
   - All 149 tests must stay green before the session ends
   - If a change breaks a test, fix it before moving on
6. Iterate until the feature feels right
7. Claude to update the documentation with the new requirements and/or descriptions
8. Codex will review Claude's output once it's done

---

## Releasing a beta

A new beta must never lose a tester's library. Beta 1.2 (3) did (the App Group entitlement was
removed, so SwiftData opened a new, empty store) — these steps exist so it can't happen again.

1. **Never change without a rehearsal:** bundle ID, signing team, entitlements/capabilities, or
   the data models (`Bookmark`, `Folder`, `Tag`). No capability that needs a provisioning profile
   (App Groups, iCloud, Push, Associated Domains…) while betas use the free account.
2. Bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` on **all** targets.
3. `RunAllTests` — `ReleaseSafetyTests` must pass: store location, entitlements, and opening the
   library fixtures of earlier releases (`LibraryFixture_*`).
4. Archive (Release) + export (`mac-application`), see the beta-distribution notes.
5. `scripts/check-beta.sh <new booklist.app> <previous booklist.app>` — must say **OK to send**.
6. **Rehearse the upgrade** whenever step 5 reports a change, or the data models changed:
   install the *previous* beta in /Applications, open it and note the bookmark count, quit;
   install the new one, open it — same count, same folders, images present. Backups
   (File › Restore from Backup…) are the safety net while rehearsing.
7. If the data models changed: add a new `LibraryFixture_<version>` (generated from the new
   models) and a test that opens it. Never regenerate an existing fixture.
8. Tester message: install steps + remind them to set up the backup folder (the app asks once).

---

## Current State

_Last updated: 2026-04-28_

Core app is functional. All foundation phases are complete.

### Features implemented
- **Models:** `Bookmark`, `Folder`, `Tag` — all SwiftData `@Model` classes
- **Navigation:** `NavigationSplitView` with Inbox / All / Folder sidebar, `SidebarSelection` enum
- **Views - Sidebar:** `SidebarView`, `FolderRowView` (context menu: rename, delete, share), `FolderFormView`
- **Views — Content:** `ContentAreaView` (toolbar, search, tag filter bar), `BookmarkCardView`, `MasonryView`, `GridView`, `BookmarkListView` (Table), `TagFilterBar`
- **Views — Manage:** `ManagePanelView` (floating edit sheet: tags checkbox picker, folder picker, wishlist toggle)
- **Views — Capture:** `CaptureView` (URL paste + metadata auto-fetch), `ImagePickerGrid`
- **Views — Import:** `ImportView` (Netscape HTML + booklist HTML round-trip import, per-item review form)
- **Views — Reader:** `ReaderView` (WKWebView reader mode via `ReaderService`)
- **Views — Settings:** `AppSettingsView` (General: dock/menu bar/launch-at-login, Display: card toggles, Sync: JSON folder sync)
- **Views — Shared:** `Color+Hex`, `IconPickerView` (SF Symbol + color picker), `ImageUploadZone`, `TagPickerField`, `CaptureRouter`, `BookmarkTransfer`
- **Services:** `MetadataFetcher` (OG/meta tags, Safari UA), `ExportService` (HTML + embedded `__BOOKLIST_DATA__` JSON), `ImportService` (Netscape + booklist round-trip), `SyncService` (JSON snapshot/restore with security-scoped bookmarks), `ReaderService`, `ImageStore`
- **Share Extension:** `booklist share.appex` — macOS Share Sheet target, sends URLs into CaptureView
- **Share Sheet output:** `BookmarksExport: Transferable` — selection-aware `ShareLink` in toolbar, card context menus, list context menu, and sidebar folder context menu
- **Sync:** folder-based JSON sync (free alternative to iCloud), auto-export on quit, auto-import on launch
- **Menu bar + dock:** `NSStatusItem` menu bar icon, dynamic activation policy fix (Cmd+Tab works in accessory mode)
- **Sample data:** `SampleData.swift` — 12 bookmarks, 5 tags, 6 folders (DEBUG only, skipped when sync is enabled)

---

## Key Decisions Log

| Date       | Decision                                                              | Reason                                                        |
|------------|-----------------------------------------------------------------------|---------------------------------------------------------------|
| 2026-04-19 | SwiftData for persistence                                             | Modern, native, already in template                           |
| 2026-04-19 | macOS-only target                                                     | User's stated requirement                                     |
| 2026-04-19 | No Combine — async/await only                                         | Simpler, modern Swift                                         |
| 2026-04-19 | MVVM architecture                                                     | Clean separation for a first project                          |
| 2026-04-28 | Custom folder colors + icons via `IconPickerView` (SF Symbol + color) | O3 requirement; self-contained picker component               |
| 2026-04-28 | Menu bar icon (`NSStatusItem`) + dynamic activation policy            | P4 requirement; fix: app unreachable via Cmd+Tab in accessory mode |
| 2026-04-28 | Reader mode via `WKWebView` in `ReaderService`                        | I6 requirement; simpler than custom parser                    |
| 2026-04-28 | Share Extension target (`booklist share.appex`)                       | C2 requirement; separate app extension for macOS Share Sheet  |
| 2026-04-28 | Export to HTML with embedded `__BOOKLIST_DATA__` JSON                 | P6 + lossless round-trip re-import without a custom format    |
| 2026-04-28 | Folder-based JSON sync (security-scoped bookmark) instead of iCloud   | iCloud/CloudKit requires paid developer account ($99/yr); free alternative |
| 2026-04-28 | `BookmarksExport: Transferable` with eager snapshot of SwiftData models | Required to avoid SwiftData thread-safety issues in `ShareLink` |
| 2026-04-28 | All bookmark filtering done in-memory (no SwiftData predicates)        | Personal-scale data; avoids predicate complexity              |
| 2026-10-19 | Card/picker images loaded via `ImageStore.thumbnail` (ImageIO downsampling + NSCache), not `AsyncImage` | Full-resolution decoding of every card used hundreds of MB |
| 2026-10-19 | Cards release decoded images when scrolled off-screen (`onScrollVisibilityChange`), keeping aspect ratio | Masonry isn't lazy; memory must not scale with library size |
| 2026-10-19 | Saved images capped at 1600px, written via `CGImageDestination` (no `tiffRepresentation`) | Avoids huge uncompressed copies on save |
| 2026-10-19 | `MetadataFetcher` is `nonisolated` + `@concurrent` | Project defaults to MainActor; HTML regex parsing froze the UI during capture |
| 2026-10-19 | Undo (⌘Z) instead of delete confirmations; window `undoManager` bound to `mainContext` in `ContentView` | Confirmations on every delete add friction; app passes its own container so `isUndoEnabled:` modifier isn't available |
| 2026-10-19 | `BookmarkBulkActions` + `BookmarkOrganizeMenu` shared by card and list context menus | Bulk move/tag/delete for Inbox triage; one implementation keeps both view modes identical |
| 2026-10-19 | Wishlist sidebar item stays an "unfiled wishlist inbox" (collection == nil) | Ivan's decision — revisit later |
| 2026-10-19 | "Unfiled" dot only shown in All view, accent colour, with tooltips | Red dot on every Inbox/Wishlist card was redundant and anxiety-inducing |
| 2026-10-19 | File › New Window replaced by File › Save Link… | AppDelegate tracks a single main window; extra windows broke menu-bar show/hide |
| 2026-10-19 | `KeyboardShortcuts` SPM package (sindresorhus) for the global capture hotkey — first third-party dependency | User-recordable shortcut; works in the sandbox without Accessibility permission. Carbon API alternative rejected (more code, presets only) |
| 2026-10-19 | `AppDelegate.bringUpMainWindow` + `openMainWindow` hook (set by MenuBarIcon / menu items) | `openWindow` is view-only; lets the hotkey recreate a window closed in dock mode |
| 2026-10-19 | Single native toolbar: `.searchable` search field, view picker, View Options menu (sort + card size), share, +. Import → File menu (⇧⌘I); gear removed | One bar instead of two; native search; more room for cards. `.searchable` logs a one-time AppKit "layoutSubtreeIfNeeded" WarnOnce at launch — framework-internal, verified by bisecting |
| 2026-10-19 | Card size as named presets (`CardSize`: Small/Medium/Large/Extra Large) in toolbar menu + View menu (⌘= / ⌘−); slider stays in Settings | The slider already snapped to 5 column counts; names are clearer. "=" not "+" because "+" needs Shift |
| 2026-10-19 | Per-item view mode stored as a UserDefaults map (`ViewModeMemory`, keyed by `SidebarSelection.storageKey`) rather than a `Folder` field | No schema/sync change; also covers Inbox/Wishlist/All. Trade-off: local to each Mac |
| 2026-10-19 | `ImageStore` rejects non-2xx responses before decoding and remembers failed remote URLs for the session | A dead image link (404 HTML page) was re-downloaded every time its card scrolled on screen, logging ImageIO decode errors |
| 2026-10-19 | Plain value types used by tests (`SidebarSelection`, `ViewMode`, `CardSize`, `ViewModeMemory`) are `nonisolated` | Target defaults to MainActor; otherwise their Equatable conformances are main-actor-only (Swift 6 error in tests) |
| 2026-10-19 | Capture "Save" bound to ⌘Return (was Return) | Plain Return must insert a newline in the multi-line note field |
| 2026-10-19 | Reader panel guarded by `Bookmark.isAlive` + closes when its bookmark disappears from the query | Deleting the open bookmark via hover/context menu left the reader on a deleted model (crash risk) |
| 2026-10-19 | Prices normalised via `PriceFormatter` to preferred symbol + amount ("€18"); page currency text is dropped | User feedback: "18 EUR" / "18 €" from shop pages ignored the € default. No conversion — a foreign-currency page gets the preferred symbol |
| 2026-10-19 | Folder drag & drop in the sidebar (`FolderTransfer`, UTType exported in Info.plist); "Library" header = make top-level; move rules in `FolderTree.canMove/move` | Feedback: "Move into…" listed bare names, same-named subfolders were indistinguishable. Menu now shows full paths too |
| 2026-10-19 | Discoverable multi-select: hover checkmark on cards, floating selection bar (2+ selected), ⌘A via `onCommand(selectAll:)` | Feedback: multi-select existed (⌘/⇧-click) but testers never found it |
| 2026-10-19 | Notes use `NoteEditor` (TextEditor + placeholder), not `TextField(axis: .vertical)` | On macOS, Return in a TextField commits and selects all instead of inserting a newline |
| 2026-10-19 | Card selection checkmark at the thumbnail's bottom-left; hover actions top-centre via `ViewThatFits` (full → compact → 2×2) | Top-right actions were off-centre and overflowed narrow cards onto the checkmark |
| 2026-10-19 | Icon picker uses the full SF Symbols + emoji catalogue from `Resources/IconCatalog.json`, generated by `scripts/generate_icon_catalog.py` (system CoreGlyphs data + Unicode emoji-test.txt). **Re-run the script after a macOS/Xcode update or a deployment-target change** | Hand-typed lists had ~700 symbols / ~300 emoji and drifted from Apple's names (e.g. `doc` → `document`). Generated data: ~6,900 symbols in Apple's categories with keywords + aliases, ~1,900 emoji searchable by name |
| 2026-10-19 | Icon picker shows one symbol category at a time (category chips, Suggested default) — never the full catalogue in one scroll | macOS caches every drawn SF Symbol (~85 KB each, no purge API): browsing all ~6,900 took the app from 77 MB to ~560 MB. Emoji are cheap (~22 MB for all) and stay in one scroll |
| 2026-10-19 | Sidebar folders: one drag for reorder + nest via `FolderDropDelegate` — top quarter of a row = above, middle = inside, bottom quarter = below (line/outline indicator). `onMove` removed | `onMove` stops receiving drags once rows are draggable. DropDelegate is used because it reports the pointer position; the dragged folder is tracked in `FolderDrag.draggedID` (in-app only). Rows drag via `.itemProvider` applied at row level (after `.tag`, List-native drag), **not** `.onDrag`/`.draggable` on the label — those gesture-based drags stopped starting after one drag (reproduced in `booklistUITests/FolderDragUITests`). The model change is applied ~80 ms after the drop so the source row isn't rebuilt mid-drag |
| 2026-10-20 | Reddit posts: JSON API → oEmbed (`reddit.com/oembed`) → HTML. oEmbed gives title + author; subreddit is taken from the URL; images come from the embed page (`embed.reddit.com/<same path>`, `*.redd.it` `<img>` sources only). Capture keeps a post's own image selected; the generated Reddit card is only auto-selected when there are no images | Reddit now returns 403 for `.json` and a JS bot-check page titled just "Reddit" for HTML; oEmbed and the embed page still answer without a challenge (no selftext) |
| 2026-10-20 | Amazon links (any `amazon.<tld>` storefront, also after short-link redirects) default to wishlist in capture (`PageMetadata.isProductPage`). Price from the buy-box `a-offscreen` span → `displayPrice` JSON → first `a-price`; main photo from `#landingImage`/`#imgBlkFront` `data-old-hires`; `/images/G/` UI graphics skipped | Amazon has no og:image or structured price data, so generic extraction found no price and offered nav sprites as images. Toggle is set before fetching so it applies even if Amazon serves a captcha |
| 2026-10-20 | JSON-LD price search walks the whole tree (ProductGroup.hasVariant, BuyAction.object, @graph…) and accepts AggregateOffer `lowPrice`; the visible-text fallback skips add-on/shipping/instalment elements and any "…/month" rate | Tested 22 real US/EU product pages: Zalando and MediaMarkt prices were nested and missed, Fnac returned a warranty's "0,89 €/mois", PcComponentes returned a recommended product's price |
| 2026-10-20 | Wishlist default extended to any product page: `isProductPage` = Amazon, or a price was found, or the page declares a product (`og:type` containing "product", JSON-LD `Product`/`ProductGroup`) | Ivan's decision. Real-page check: all 16 reachable shop pages flagged; 9 non-shop pages (news, Wikipedia, GitHub, YouTube, recipe, a headphone review) not flagged. Risk: review pages whose JSON-LD embeds a `Product` |
| 2026-10-20 | Sites are "learned": capture's wishlist default for a host (`WishlistSites`, host minus `www.`/`m.`) follows the **newest** item saved from it, decided before fetching; product-page detection can still switch it on. Once the user flips the toggle (`wishlistChosenByUser`), no automatic default overrides it — including a fetch finishing later; otherwise the default is recomputed per URL | Ivan's request — covers shops the page detection misses, while keeping user agency: saving a shop's blog post as a bookmark turns that site's default back off. Derived from the library, not a stored list: syncs/imports for free. Exact host so www.apple.com (store) ≠ developer.apple.com (docs); trade-off: en.zalando.de ≠ www.zalando.de |
| 2026-10-20 | Masonry = lazy columns + batches: one `LazyVStack` per column, cards placed shortest-column-first from **estimated** heights (`MasonryEstimate`: image aspect read from the file header via `ImageStore.aspectRatio(ofLocalImage:)`, text lines from font sizes); columns hold `batchSize` (150) cards and grow when scrolled within 2 screens of the bottom. Arrow keys navigate on the estimated frames | Stress test: the old all-cards-up-front `Layout` reached 1.5 GB within seconds at 3,000 items and grew with library size. Now 159 MB at rest with 3,000 items. Ivan chose the mix (lazy alone = unbounded placement work; batches alone = memory still grows) |
| 2026-10-20 | Bulk move/tag change relationships from the folder/tag side in one batch (`BookmarkBulkActions`) | Per-bookmark assignment updates the inverse array each time — quadratic: 5,000 items took ~9 s each for move and tag, now ~0.4 s / ~0.05 s |
| 2026-10-20 | `StorageCleanup` at launch (skipped with `-uiTesting`): deletes `CFNetworkDownload_*.tmp` leftovers and saved images no bookmark references, both only if older than 24 h | A real install had 705 MB of download temp files left by older builds and 40% of saved images orphaned (deleted bookmarks, unchosen capture candidates). The grace period protects captures/imports in progress |
| 2026-10-20 | Stress tooling: `StressTests` (5,000-item data layer) in the normal suite; `StressUITests` + `StressData` (`-uiTesting -stressItems N`, DEBUG only, images in tmp) opt-in. UI-test timings in List view are an XCUITest artifact (its accessibility snapshot builds every table row) — measure real performance by launching the app directly and using `footprint` | Repeatable heavy-usage checks without touching the user's library |
| 2026-10-22 | Removed the unused App Groups entitlement (`group.lepi.booklist`) from the app and the share extension. **Don't add capabilities that need a provisioning profile** (App Groups, iCloud, Push, Associated Domains…) while betas are signed with the free account | Beta 1.2 (2) was killed on a tester's Mac at launch ("Code Signature Invalid / Taskgated"): `group.`-prefixed app groups need a profile, and free-account profiles only list the developer's own Mac. Nothing used the group — the share extension hands links over via the `booklist://` URL scheme. Without it no profile is embedded and the build runs on other Macs after "Open Anyway" |
| 2026-10-22 | Store pinned to the app container (`ModelConfiguration(groupContainer: .none)`); **File › Recover Library from Earlier Beta…** (`LibraryRecovery`) merges the old App-Group store into the current library; `StorageCleanup` refuses to delete images when the library is empty or most images look orphaned | With an App Group entitlement SwiftData silently stores the library in the group container — every beta ≤ 1.2 (2) did. Removing the entitlement made 1.2 (3) open an empty store (testers "lost" everything), and the launch cleanup then deleted all saved images as orphans. The sandbox only reaches the old folder through an open panel; the store is copied and read from the copy, merged by ID (tags also by name), and missing local images fall back to the page's web image |
| 2026-10-22 | Three layers so an update can't lose the library: (1) `BackupService` — automatic local backups (launch, at most every 20 h, and on quit; newest 7; never of an empty library; one before every sync import) + File › Restore from Backup…; (2) `BackupFolderPrompt` — once per version until set up, asks for a sync folder outside the app (offers to merge a backup already in it); sync export refuses to replace a non-empty snapshot with an empty library; (3) release process — `ReleaseSafetyTests` (store location, entitlements, `LibraryFixture_1_2` opens), `scripts/check-beta.sh`, "Releasing a beta" checklist | Ivan: losing data on a beta update is unacceptable. Local backups cover a moved/empty store; only a folder outside the container survives macOS replacing the container (the tester's case); the checks catch the cause before a build ships — check-beta.sh flags exactly the 1.2 (3) entitlement change |
| 2026-10-23 | Large-library performance, measured on a copy of a tester's 1,027-item library with `ProfileDriver` (DEBUG, `-uiTesting -profileLibrary -profileDriver`): (1) `ManagePanelView` edits a `Draft` (title, URL, note, price, thumbnail), saved 0.6 s after the last change and on close — typing 138 → 2–4 ms per character (274 → 2 ms after scrolling); (2) one library `@Query` in `ContentView`, passed to the sidebar and content area, **without a sort descriptor** (with unsaved changes SwiftData sorts in memory via slow key paths) — `filteredAndSorted` sorts with precomputed keys; (3) `ContentAreaView` memoizes the filtered list (`DisplayMemo`, invalidated by a new query array, selection, search, tags, sort) and filters by `appliedSearch` (0.15 s after typing) — search typing 57–135 → 16 ms per character; (4) `BookmarksExport` stores IDs and builds the export when shared | Tester: app "almost unusable", CPU 100 %, 46 s hang (spindump: main thread in lazy-stack view-list updates). Every bookmark write re-ran the whole window per keystroke. Remaining: each real change (save, tag, move, open link) still re-fetches the library (~140–220 ms on an M2) — replacing `@Query` with a self-maintained list was judged too risky (views reading deleted models) for now |
| 2026-10-23 | Amazon images = the product gallery only: `colorImages.initial` from the image block (`hiRes`, else `large`), in Amazon's order; `#landingImage` only as a fallback. No other `<img>` from Amazon pages | Ivan: the picker showed logos, Prime badges, "From the manufacturer" banners (`/images/S/aplus-media…`, `al-eu…`) and 40–100 px thumbnails. Checked on amazon.es/.com/.de/.co.uk: 7–20 full-size photos each. Seller-uploaded promo graphics that are part of the gallery itself (e.g. an Audible offer) still appear, at the end |
| 2026-10-23 | `AmazonImageRepair` at launch (once per `amazonImageRepairVersion`, after a backup): Amazon bookmarks keep only their product photos, at full size (main photo `_ML2_`/`_SX300_`, gallery thumbnails `_US40_`/`_US100_`/`_SR38,50_`, size suffix dropped), and a junk card image becomes the main photo. Offline, from the saved candidates — no re-fetching of hundreds of Amazon pages. A local image or any other `/images/I/` photo the user picked is kept | Ivan's library: 295 of 349 Amazon items showed the nav sprite or a banner (recovery's fallback used the first web candidate, which was junk). Bump `version` when a new page layout is found; repaired bookmarks only hold full-size URLs, so a rerun leaves them alone |
| 2026-10-23 | Second stress pass (generated 1,000–5,000-item libraries, `ProfileDriver`, `-profileSoak N`): (1) the List view's `Table` rows are plain `BookmarkRow` values copied from the bookmarks — cells read no SwiftData properties; (2) the selected bookmarks are found through `DisplayMemo.positions` instead of filtering the list; (3) masonry placement is memoized (`PlacementMemo`) and share targets worked out once per render; (4) `FolderTree.flattened` groups folders by parent once | List scrolling grew with the library (the table re-registers change tracking for every row's cells each time a row scrolls in): 415 → 57 ms per step at 3,000. Selecting a card: 78 → 10 ms at 5,000. Soak: memory flat (335–393 MB over 5 rounds at 5,000), 0 leaks, idle CPU < 1 %. Still open: each saved change re-fetches the library (~150 ms at 1,000, ~0.7 s at 5,000 on an M2, Debug) |
| 2026-11-13 | Wishlist cards show their note like bookmarks; a divider between title and note when both are shown (`MasonryEstimate.titleNoteGap`, 12 pt incl. divider) | Tester feedback: wishlist notes were only visible in Edit, and the note ran into the title |
| 2026-11-13 | Formatted notes: new optional `Bookmark.noteFormatted: Data` (AttributedString JSON, `RichNote.Attributes` scope: bold/italic font, underline, strikethrough, link); `note` stays the plain text for search, export, list view and the masonry estimate. Formatting is only used while its text equals `note`, otherwise plain text is shown. Fonts are stored as bold/italic only and rebuilt at the display size; `NoteFormattingDefinition` keeps size/colour out of the editor. `NoteEditor` = rich `TextEditor` + format bar (⌘B ⌘I ⌘U ⇧⌘X ⌘K, bullet toggle). Synced/backed up via `BookmarkSnap.noteFormatted` (optional — older snapshots decode) Text colours and highlights from fixed system-colour palettes (`RichNote.textColors` / `highlights`, other colours removed) | Ivan chose a separate field over Markdown-in-`note` to allow underline and colours. Free colours rejected: unreadable in one of light/dark mode. Upgrade guarantee: `ReleaseSafetyTests.textFrom1_2Unchanged` reads every note/title/URL/price/description from the raw 1.2 file and checks they're identical after migration and gain no formatting when opened in the editor. **Data model change → the next beta needs the full rehearsal and a new `LibraryFixture_<version>`.** Import review form and HTML export stay plain text |
| 2026-11-13 | Card defaults: note 14 pt (was 12), title 12 pt (was 14); note colour `.primary.opacity(0.85)` instead of `.secondary` | Ivan: notes are the most important data on a card and didn't stand out. Values a user already set in Settings › Display are kept |
| 2026-11-13 | Tag bar (`TagFilterBar`) is collapsible: collapsed (default, not remembered) = one row of the tags used in the current view, as before; expanded = those tags wrapped (`FlowLayout`), a divider, then every other tag as muted outline chips that don't filter. Bar now shows whenever any tag exists | Tester: unused tags appeared nowhere, so they couldn't remember which tags exist. Unused chips don't filter because they'd always show an empty view |
| 2026-11-13 | `TagPickerField` is a dropdown: clicking the field (or its chevron) lists **every** tag, no typing needed and no 6-item cap; typing filters; selected tags stay listed with a checkmark (click toggles) and the list stays open for the next pick; grows to 220 pt then scrolls; Escape closes the list before the sheet. Used by capture, edit and import review. `testTagDropdownShowsAllTags` covers it | Tester + Ivan: tags were only discoverable by typing — out of sight, out of mind for ADHD users |
| 2026-11-13 | Wishlist items open `ItemPreviewView` in the reader panel (same width, drag handle, Space / hover eye / "Preview" menu, Esc to close, follows the selection): photo carousel (chosen photo first, then the page's other candidates; arrows, counter, thumbnail strip; images via `ImageStore.thumbnail`, 1200 px / 120 px), title opens the page (`BookmarkBulkActions.open`, sets last opened), price, tags (read-only chips), description, full note (no line limit, 15 pt, selectable), Edit button. Bookmarks keep `ReaderView` | Tester: no way to see a wishlist item's details without opening the link or Edit. Ivan: read-only edit view, notes in full |
| 2026-11-13 | Selection bar (Move to / Tags / Delete) shows from **1** selected item (was 2+) | Tester couldn't move a single item from the bar; drag & drop is finicky. Right-click › Move to Folder already worked for one item |
| 2026-11-13 | Edit and Save Link sheets get `.frame(maxHeight:)` = the content area's height − 40 (measured in `ContentAreaView`) | Tester (Dock mode, one display): with the window maximised, opening Edit pushed the window down and closing left it a bit lower each time. macOS sheets fit their content's height by default; an Amazon item's Edit sheet (many photos) grows to fill the window. **Not reproduced**: on Ivan's/the dev Mac the sheet already stops 40 pt above the window bottom and the window never moves (Dock + menu-bar mode, state restoration on/off, title-bar double-click). The cap is a no-op there and only guards smaller screens; window can't be resized from XCUITest, so no regression test. An activation-policy guard was tried and reverted (Dock mode skips that path). Ask the tester for screen size + a screen recording if it persists |
| 2026-11-13 | Icon search by meaning (`IconSearch`, behind `IconCatalog.searchSymbols` / `searchEmoji`): (1) `IconSearch.concepts` — ~40 hand-written everyday concepts, English + Spanish keys, accents ignored (clock/reloj → alarm, clock, timer…; instrument/música → pianokeys, guitars…), matched on a symbol's first name part; (2) the symbol's own words, compound names split (`pianokeys` → piano + keys); (3) Apple's on-device English word embedding (`NLEmbedding`, distance < 1.1) relating the query to name words for the long tail. Ranked: concept → name → half-typed prefix → meaning → `clockwise`-style substrings → badge-only; simpler names before variants. Index built on first search (~0.25 s), ~25 ms per query in Debug, last query cached; thread-safe (locks) | Tester: "clock" didn't find the alarm clock, "instrument" not the piano. Apple's keywords cover 2,917 of 6,896 symbols. Embedding alone was noisy for broad words (travel → gauges), hence the concept list. `IconCatalogTests` checks every concept icon exists — re-run after regenerating the catalogue |
| 2026-11-15 | Sidebar **Organize** mode (button in the New Folder row, also folder context menu › Organize Folders…; Done to leave): every folder listed indented (`FolderTree.outline`), not selectable/draggable; per row `FolderOrganizeRow` buttons ↑/↓ (`FolderTree.shift`, siblings only), Nest in… menu (full paths, `canMove` rules), ⤒ to top level (`moveToTopLevel`: placed right after its top-level ancestor, not at the end). Drag & drop unchanged outside the mode | Tester: drag & drop to reorganize folders is finicky. Controls in a sidebar section header are merged into one text (VoiceOver can't press them), so Organize isn't in the Library header; icon-only menu uses a titled `Label` + `.iconOnly` so VoiceOver reads "Nest X in…" |
| 2026-11-15 | Card images that fill their slot are drawn through `FilledImage` (a clear shape takes exactly the offered space; the `.fill` image is an overlay on it, clipped) | Masonry cards sometimes overlapped their right-hand neighbour: a `.fill` image laid out directly reported the width it filled to, wider than the column when the image was taller than its slot, so the card grew sideways (depended on image shape and card size). Verified with before/after screenshots at all five card sizes; a standalone size test couldn't reproduce the overflow (it only happens inside the card's stack), so there's no automated regression test |
| 2026-12-01 | Favorites (wishlist items only): stored in the existing, previously unused `Bookmark.isPinned` (read as `isFavorite`, true only while `itemType == .wishlistItem`); sidebar **Favorites** under Inbox (all favorites, any folder, no badge); "♥ Favorites" chip first in the tag bar filters any view (shown only when the view has favorites, hidden in Favorites itself, reset on navigation); marked via hover heart, context menu (card + list, multi-select) and an Edit-sheet toggle; favorited cards show a pink heart next to the cart badge. `testFavorites` covers it | Ivan's request. Reusing `isPinned` (already synced, backed up and in the fixtures) avoided a data model change — no new fixture or upgrade rehearsal. Heart instead of star: Ivan's choice. No sidebar badge: Inbox/Wishlist counts are to-dos, favorites aren't |
| 2026-12-03 | Organize › Done returns the sidebar to Inbox when a folder was selected | Tester: the folder open before organizing stayed selected after Done, as if it were part of the result. Inbox rather than no selection: with `nil` the content area falls back to Inbox anyway, but no sidebar row would be highlighted. `testOrganizeLeavesNoStaleSelection` covers it |
| 2026-12-03 | `ColorSwatchPicker` keeps the color panel's exact color (`panelColor`) and hands that back to the `ColorPicker`; the hex is only what's stored. Cleared when the hex changes to something else (swatch tap) | Tester: the color wheel's crosshair moved while dragging the brightness slider. The binding round-tripped through `#RRGGBB` (8-bit sRGB), so the panel recomputed hue/saturation on every move — measured: a few degrees of creep when dark, a jump to the centre at black, and up to −0.29 saturation / −14° hue for vivid colors when the panel's color space is Display P3 (likely why it didn't reproduce on Ivan's Mac). Not covered by an automated test: the crosshair isn't exposed to accessibility |
| 2026-12-03 | Icon catalogue covers every symbol of the Mac it's generated on: `scripts/generate_icon_catalog.py` tags symbols newer than the deployment target (`symbolMinimumOS`) and maps ones only renamed there to their old name (`symbolFallbacks`); `IconCatalog.forSystem` adapts at load (hide, or show under the old name; aliases and keywords follow). `iconView` draws `folder` for a symbol the running macOS lacks (synced from a newer Mac). Search: emoji names normalized like queries; old names match only from the start of a name part; hits inside unrelated words (`art` in `heart`) are dropped when anything better matched | Tester: "for most of my folders there's no icon". The catalogue was complete except that, generated on macOS 27, it had silently lost 113 renamed symbols (`building.columns`, `macwindow`, `number`, all currency banks) — 27 lists them only under new names. Now 7,327 symbols (435 macOS 27-only). 338 emoji with capitals in their name (all flags, Christmas tree, Santa Claus) were unfindable. The tester uses the app in English. Checked against her folder names (Rugs and Carpets, Laundry, Pants, Skirts, Dresses, Underwear, Solar, Cleaning Supplies…): SF Symbols has no icon for many everyday subjects (clothing items, rugs) — emoji do — and search ran on one tab only and cleared on switching. Fix chosen by Ivan: the icon picker keeps the search when switching Symbols ↔ Emoji (`testIconSearchSurvivesTabSwitch`; the icon button is labelled "Choose icon"). Checked against Apple's full list (9,649 names = 7,327 in the catalogue + 889 old names of them + 1,433 script variants): nothing missing. Search fixed for her names: concept entries may be full symbol names (`figure.stand.dress`, `sun.max`, counted as plain when ranking); a concept's own icon leads it ("sun" → `sun.max`, "clock" → `clock`); joining words ("and", "&") are dropped from queries; emoji match multi-word names word by word; new concepts for garments, laundry, cleaning, solar, audio plugins, interior/rugs, lighting. `testerFolderNames` pins her folder names. Truly absent from SF Symbols: pants, skirts, underwear, rugs, solar panels (nearest icons offered; emoji have the garments) |
| 2026-12-03 | Cards show where the item lives as their last line, below the date (same 10 pt tertiary style): the folder path (`FolderTree.path`, "Clothes › Shoes"), or "Inbox" / "Wishlist" when unfiled; one line, middle truncation, full path as tooltip; always shown. Inside a folder view, that folder and its parents are replaced by the viewed folder's icon ("[icon] › Home Gym › Equipment"; just the icon for items directly in it); Inbox/Favorites/Wishlist/All keep the full path (Ivan). `MasonryEstimate.cardHeight(showsFolder:)` counts the line. `testCardShowsFolder` | Tester: after moving everything into "Clothes" and then creating subfolders, the Clothes view didn't show what was already in a subfolder; and a move from a folder to a subfolder wasn't noticeable because the item stays in view. Ivan chose a breadcrumb under the date. Not done yet (same feedback): an "uncategorized" filter |
| 2026-12-18 | **Import › Shop** (Amazon .es/.com/.co.uk/.de): `ShopImportView` is a small built-in browser (WebKit for SwiftUI `WebView` + `WebPage`, Safari user agent, default persistent website data store so the Amazon login is remembered). On Saved for Later (`/gp/cart…`, `/cart`) or a list (`/wishlist/`) the footer offers Import; `ShopImport.amazonScript` reads the items (lists: follows the page's `showMoreUrl` with the page's cookies, all pages; Saved for later: scrolls until the count stops growing) and `parseAmazonItems` makes wishlist items (`/dp/<ASIN>` links, full-size photo, price amount, the list comment as note), which go through the existing preview + review, or **Import All N** on the preview (shop imports only) saves them all into one folder at once (`ShopImport.saveAll`; photos downloaded locally one at a time afterwards). Duplicates are matched by `ShopImport.productKey` (Amazon ASIN across link styles and storefronts, else the URL) — also for browser/Arc imports. Imported prices are now normalised like capture/edit (`PriceFormatter.normalized`) | Ivan: the tester keeps wishlists in Amazon, including Save for later, which can't be shared. The sandboxed app can't use the browser's login, so the user signs in once inside booklist. Plain downloads of list pages are unreliable (Amazon sometimes returns a bot page, and blocks the "more" URL without cookies). Checked on Ivan's shared amazon.es list: 121/121 items. **Saved for later not verified** (needs a signed-in account) — selectors `#sc-saved-cart [data-asin]` are from Amazon's known cart markup. AliExpress is the next step (its pages render with JavaScript only) |
| 2026-12-18 | Shop import, after Ivan's first real run (Saved for later stopped at ~280 items): the script brings the **last loaded item** into view instead of jumping to the page bottom, waits up to 15 s for a slow batch (was ~3 s), has no 60-scroll cap (10 min limit), and stops at Amazon's own count read from the section heading ("(512 items)"). Progress (`window.__booklistProgress`, polled each second) shows "Loading items… 312 of 512"; when fewer items load than Amazon lists, the preview says so. The import folder menu lists New Folder… first. Sidebar folders show their item count (items directly in the folder, as its view shows) as a plain tertiary number — not a badge, since badges mean "to file" | Cause of the shortfall not confirmed (no signed-in account to test with); the likeliest were the scroll cap and the jump past Amazon's load trigger. Ivan had no way to see how many items a folder held |
| 2026-12-18 | **Remove from Amazon…** in the shop window (Saved for later / list pages): reads the whole list, keeps only items already in booklist (`ShopImport.removalTargets`, by ASIN), asks for confirmation (alert, **Cancel is the default button**, says how many are kept), then deletes one item as a test — it must disappear and nothing else may (`testDeletionPassed`), otherwise it stops — then the rest one per second, with progress, Stop, and a summary naming items still on Amazon. Only a control named/marked "delete" or labelled exactly Delete/Eliminar/Löschen inside an item is clicked; Saved for later is limited to `#sc-saved-cart` (the active cart is never touched). Cancel is disabled while removing | Ivan: clean up Amazon after importing, with confirmation before deleting. Checked on a mock page (only Delete clicked; Move to cart, Compare, See more, items without Delete, active cart untouched) and on Ivan's real signed-in list (the rule finds exactly Amazon's "Eliminar" button, `span[data-action=reg-item-delete]` → `input[name=submit.deleteItem]`). **No real deletion was run during development** — first real use is Ivan's. Saved for later's Delete markup is unverified |
| 2026-12-18 | **AliExpress** in the shop window: store picker gains AliExpress (opens `/p/wish-manage/index.html`, "Wishlist" button); `pageKind` recognises wish-manage/wishlist pages on aliexpress.com/.us and subdomains; `productKey` matches items by item number (`aliexpress:<id>`). `aliExpressScript` reads the open tab (All items or a list; infinite scroll like Saved for later, stops at the tab's own count "All items (46)"): title, photo (card background image, size suffix dropped by `fullSizeAliExpressImage`), price. The real item number (1005…) is read from the card's React props; the menu's 3256… number is only a fallback (it redirects to the right product, but there's no formula between the two). **Remove from AliExpress…** works like Amazon's (only items already in booklist, confirmation with Cancel default, one test deletion, one per second, Stop, summary): clicks only the card menu's "Delete from my wishlist" (never "Move to another list"), then a confirm button only in a dialog that appeared after the click, at most once. Cards without a delete option are skipped | Ivan: import + remove for AliExpress. Even shared lists need sign-in, so the reader was written against Ivan's signed-in page (read-only inspection): 46/46 items with item numbers, titles and photos (4 without a price). AliExpress pages never report "finished loading" — don't await `page.load` on them. **Delete was tested only on mock pages** (only Delete clicked, confirm dialog handled, cards without Delete untouched) — first real deletion is Ivan's |
| 2026-10-20 | UI test target `booklistUITests`, opt-in via `touch /tmp/booklist-run-ui-tests`; app launched with `-uiTesting` (in-memory store, sync off, window opened on launch) | UI tests drive the real mouse, so routine runs skip them; `-uiTesting` keeps the user's library and sync file untouched |
| 2026-10-19 | Settings consolidated to 4 tabs: General (incl. currency), Display (cards + list columns), Tags, Sync | Fewer tabs = less hunting |
