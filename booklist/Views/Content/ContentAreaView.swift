import SwiftUI
import SwiftData

struct ContentAreaView: View {
    let selection: SidebarSelection
    /// Unsorted (sorting happens in `filteredAndSorted`). Owned by ContentView's single library
    /// query (see there) — not queried here.
    let allBookmarks: [Bookmark]
    /// Selects a sidebar item (a smart folder right after it's saved).
    var select: (SidebarSelection) -> Void = { _ in }
    @Query private var allFolders: [Folder]
    @Query(sort: \Tag.name) private var allTags: [Tag]

    @Environment(CaptureRouter.self) private var captureRouter
    @Environment(\.modelContext) private var modelContext

    @State private var showingCapture = false
    @State private var showingImport  = false
    @State private var showingTidyUp  = false
    /// Deletes ask first — see `TrashRequest` and `trashDialog`.
    @State private var trashRequest = TrashRequest()
    @AppStorage(Trash.retentionKey) private var trashRetentionDays = Trash.defaultRetentionDays
    /// First-launch welcome (or Help › Welcome to booklist) — see `Welcome`.
    @AppStorage(Welcome.pendingKey) private var showingWelcome = false
    /// Import… in the welcome: opened once the welcome sheet has closed (one sheet at a time).
    @State private var importAfterWelcome = false

    @State private var searchText          = ""
    @AppStorage("sortOption") private var sortOption = SortOption.recent
    /// The live view mode (also driven by the View menu); per-item choices are kept in viewModeMemoryData.
    @AppStorage("viewMode")   private var viewMode   = ViewMode.masonry
    @AppStorage("viewModeBySelection") private var viewModeMemoryData = Data()
    @State private var managingBookmark: Bookmark?
    @State private var readerBookmark: Bookmark?
    /// Height of this view (the window below its toolbar) — the most a sheet may take.
    @State private var availableHeight: CGFloat = 800
    @State private var selectedBookmarkIDs: Set<UUID> = []
    /// Bumped by ⌘A (`SelectAllItems`).
    @State private var selectAllRequests = 0
    @State private var selectedTagIDs: Set<UUID>      = []
    /// The heart chip in the tag bar: show only favorites within the current view.
    @State private var favoritesOnly = false
    /// The "Unread" chip in the tag bar: show only unread links within the current view.
    @State private var unreadOnly = false
    /// The "Price dropped" chip: only wishlist items whose price watch found a drop.
    @State private var priceDropsOnly = false
    /// The "Watched" chip (Favorites only): just the items on the price watchlist.
    @State private var watchedOnly = false
    /// The Filter menu: wishlist items under a price, not opened lately, one website.
    @State private var priceUnder: Decimal?
    @State private var notOpened: SmartFilter.NotOpened?
    @State private var siteFilter: String?
    @Query(sort: \SmartFolder.sortOrder) private var smartFolders: [SmartFolder]
    @AppStorage(SmartFolders.enabledKey) private var smartFoldersEnabled = true
    @AppStorage(SmartFolders.expandedKey) private var smartFoldersExpanded = false
    @AppStorage("preferredCurrency") private var preferredCurrency = Locale.current.currency?.identifier ?? "USD"
    @State private var showingSaveSmartFolder = false
    @State private var smartFolderName = ""
    /// Bumped when the Inbox is emptied — plays the confetti.
    @State private var confettiTrigger = 0
    @AppStorage("celebrateInboxZero") private var celebrateInboxZero = true
    /// Changes each time the user picks "Random", producing a new stable shuffle order.
    @State private var shuffleNonce        = 0
    /// `searchText` as it was 0.15 s after the last keystroke — what the list is filtered by, so
    /// typing doesn't refilter the whole library on every key.
    @State private var appliedSearch       = ""
    @State private var displayMemo         = DisplayMemo()

    @FocusState private var isSearchFocused: Bool

    @AppStorage("showTitleOnCards")    private var showTitleOnCards = true
    @AppStorage("showDateOnCards")     private var showDateOnCards  = true
    @AppStorage("readerPanelWidth")    private var readerWidth: Double = 460
    @AppStorage("captureShortcutKey")  private var captureShortcutKey = "t"
    @AppStorage("cardSizeScale")       private var cardSizeScale = 1.0

    // MARK: - Derived data

    private var navigationTitle: String {
        switch selection {
        case .inbox:          return "Inbox"
        case .favorites:      return "Favorites"
        case .wishlist:       return "Wishlist"
        case .all:            return "All"
        case .archive:        return "Archive"
        case .rediscover:     return "Rediscover"
        case .trash:          return "Trash"
        case .folder(let id): return allFolders.first { $0.id == id }?.name ?? "Folder"
        case .smartFolder:    return activeSmartFolder?.name ?? "Smart Folder"
        }
    }

    /// The same icon the sidebar shows for the current view, in the same colour.
    @ViewBuilder
    private var titleIcon: some View {
        switch selection {
        case .folder(let id):
            if let folder = allFolders.first(where: { $0.id == id }) {
                FolderIconImage(icon: folder.icon, color: Color(hex: folder.color))
            }
        case .smartFolder:
            Image(systemName: "folder.badge.gearshape").foregroundStyle(.tint)
        default:
            if let item = MainMenuItem.allCases.first(where: { $0.selection == selection }) {
                Image(systemName: item.systemImage).foregroundStyle(.tint)
            }
        }
    }

    private var isFiltering: Bool {
        !searchText.isEmpty || !selectedTagIDs.isEmpty || favoritesOnly || unreadOnly || priceDropsOnly || watchedOnly
            || priceUnder != nil || notOpened != nil || siteFilter != nil
    }

    private var activeSmartFolder: SmartFolder? {
        guard case .smartFolder(let id) = selection else { return nil }
        return smartFolders.first { $0.id == id }
    }

    /// Where the items come from: the sidebar item, or for a smart folder the place it was saved
    /// from (All when that folder no longer exists).
    private var scopeSelection: SidebarSelection {
        guard case .smartFolder = selection else { return selection }
        guard let scope = activeSmartFolder?.filter.scope else { return .all }
        if case .folder(let id) = scope, !allFolders.contains(where: { $0.id == id }) { return .all }
        return scope.selection
    }

    /// What's on screen, as a smart folder would save it.
    private var currentFilter: SmartFilter {
        SmartFilter(scope: SmartFilter.Scope(scopeSelection) ?? .all, search: appliedSearch,
                    tagIDs: selectedTagIDs, favoritesOnly: favoritesOnly, unreadOnly: unreadOnly,
                    priceDropsOnly: priceDropsOnly, watchedOnly: watchedOnly, priceUnder: priceUnder, notOpened: notOpened,
                    host: siteFilter)
    }

    private var currencySymbol: String { PriceFormatter.symbol(forCurrency: preferredCurrency) }

    /// Bookmarks belonging to the current sidebar selection, before search/tag filtering.
    /// Archived items only ever show in Archive (searching included — Ivan's choice), trashed
    /// items only in the Trash.
    private var scopedBookmarks: [Bookmark] {
        if selection == .trash { return allBookmarks.filter(\.isTrashed) }
        if selection == .archive { return allBookmarks.filter { $0.isArchived && !$0.isTrashed } }
        if selection == .rediscover { return [] }   // RediscoverView shows its own picks
        let allBookmarks = self.allBookmarks.filter { !$0.isArchived && !$0.isTrashed }
        switch scopeSelection {
        case .inbox:
            // Only regular bookmarks with no folder
            return allBookmarks.filter { $0.collection == nil && $0.itemType == .bookmark }
        case .favorites:
            // Every favorite, whatever folder it's in.
            return allBookmarks.filter(\.isFavorite)
        case .wishlist:
            // Only unclassified wishlist items — mirrors Inbox behaviour
            return allBookmarks.filter { $0.collection == nil && $0.itemType == .wishlistItem }
        case .all, .archive, .rediscover, .trash, .smartFolder:
            return allBookmarks
        case .folder(let id):
            let ids = subtreeFolderIDs(rootID: id)
            return allBookmarks.filter { bm in
                guard let cid = bm.collection?.id else { return false }
                return ids.contains(cid)
            }
        }
    }

    private func filteredAndSorted(_ scoped: [Bookmark]) -> [Bookmark] {
        var result = scoped

        // Chips, tags, the Filter menu and search — the same rules a smart folder uses.
        let filter = currentFilter
        if filter.hasFilters {
            let now = Date()
            result = result.filter { filter.matches($0, now: now) }
        }

        // 4. Apply sort. Each bookmark's sort key is read once up front: reading a SwiftData
        // property is slow enough that reading it inside the comparator (~20,000 times for
        // 1,000 items) showed up in profiles.
        switch sortOption {
        case .recent:
            // In Archive, "recent" means recently let go of; in the Trash, recently deleted.
            let selection = self.selection
            result = result.map { bookmark in
                let date = switch selection {
                case .archive: bookmark.archivedDate ?? bookmark.dateAdded
                case .trash:   bookmark.deletedDate ?? bookmark.dateAdded
                default:       bookmark.dateAdded
                }
                return (date, bookmark)
            }
                .sorted { $0.0 > $1.0 }.map(\.1)
        case .lastOpened:
            // Most recently opened first; never-opened items sink to the bottom,
            // ordered by date added among themselves.
            result = result.map { (opened: $0.lastOpenedDate, added: $0.dateAdded, bookmark: $0) }
                .sorted { a, b in
                    switch (a.opened, b.opened) {
                    case (let d1?, let d2?): return d1 > d2
                    case (_?, nil):         return true
                    case (nil, _?):         return false
                    case (nil, nil):        return a.added > b.added
                    }
                }
                .map(\.bookmark)
        case .alphabetical:
            result = result.map { ($0.title, $0) }
                .sorted { $0.0.localizedCompare($1.0) == .orderedAscending }
                .map(\.1)
        case .random:
            // Stable hash-based shuffle: same nonce → same order every render.
            // shuffleNonce is bumped each time the user picks "Random".
            result = result.map { bookmark -> (Int, Bookmark) in
                var hasher = Hasher(); hasher.combine(bookmark.id); hasher.combine(shuffleNonce)
                return (hasher.finalize(), bookmark)
            }
            .sorted { $0.0 < $1.0 }
            .map(\.1)
        }

        // Favorites: the price watchlist on top, so watched items aren't scattered among the rest.
        if selection == .favorites {
            result = PriceWatch.watchedFirst(result)
        }

        return result
    }

    // MARK: - Smart folders

    /// "Save as Smart Folder" while filtering; in a smart folder, "Update" once its filters changed.
    @ViewBuilder
    private var smartFolderButton: some View {
        if smartFoldersEnabled {
            if let smart = activeSmartFolder {
                let filter = currentFilter
                if filter != smart.filter {
                    Button {
                        smart.filter = filter
                        try? modelContext.save()
                    } label: {
                        Label("Update Smart Folder", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .help("Save the current filters to \u{201C}\(smart.name)\u{201D}")
                }
            } else if isFiltering, SmartFilter.Scope(selection) != nil {
                Button {
                    smartFolderName = SmartFolders.suggestedName(for: currentFilter, tags: allTags, currencySymbol: currencySymbol)
                    showingSaveSmartFolder = true
                } label: {
                    Label("Save as Smart Folder", systemImage: "folder.badge.gearshape")
                }
                .help("Keep these filters as a smart folder in the sidebar")
            }
        }
    }

    private func saveSmartFolder() {
        let name = smartFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let smart = SmartFolder(name: name.isEmpty ? "Smart Folder" : name, filter: currentFilter,
                                sortOrder: (smartFolders.map(\.sortOrder).max() ?? -1) + 1)
        modelContext.insert(smart)
        try? modelContext.save()
        smartFoldersExpanded = true
        select(.smartFolder(smart.id))
    }

    private func apply(_ filter: SmartFilter) {
        searchText = filter.search
        appliedSearch = filter.search
        selectedTagIDs = filter.tagIDs
        favoritesOnly = filter.favoritesOnly
        unreadOnly = filter.unreadOnly
        priceDropsOnly = filter.priceDropsOnly
        watchedOnly = filter.watchedOnly
        priceUnder = filter.priceUnder
        notOpened = filter.notOpened
        siteFilter = filter.host
    }

    // MARK: - Memo

    /// The filtered, sorted list and the tags in view, kept until something they depend on changes.
    /// The body runs for many reasons (selection, hover state, sheets, every search keystroke);
    /// re-filtering 1,000+ bookmarks each time made the app sluggish on large libraries.
    /// Any change to the library gives `allBookmarks` a new array (the query re-fetches), so a
    /// different array buffer invalidates the memo — edits are never shown stale.
    final class DisplayMemo {
        struct Key: Equatable {
            var library: UnsafeRawPointer?, count: Int
            var folders: UnsafeRawPointer?
            var selection: SidebarSelection, filter: SmartFilter
            var sort: SortOption, nonce: Int
        }
        var key: Key?
        /// The arrays the key's addresses came from, kept alive so a freed buffer's address can't
        /// be reused by a new array with the same count (which would look unchanged).
        var sources: ([Bookmark], [Folder]) = ([], [])
        var bookmarks: [Bookmark] = []
        var tagIDs: Set<UUID> = []
        /// Whether the current view (before filtering) has any favorites — decides the heart chip.
        var hasFavorites = false
        /// Whether the current view (before filtering) has any unread links — decides the Unread chip.
        var hasUnread = false
        /// Whether the current view has any price drops — decides the Price dropped chip.
        var hasPriceDrops = false
        /// Whether the view has items on the price watchlist — decides the Watched chip.
        var hasWatched = false
        /// Whether the view has wishlist items with a price — offers Filter › Price Under.
        var hasPrices = false
        /// The view's websites, most items first — Filter › Website.
        var sites: [String] = []
        /// Items in the current view before search/tag filtering (the sidebar's count for Inbox).
        var scopedCount = 0
        /// Position of each bookmark in `bookmarks`, by ID.
        var positions: [UUID: Int] = [:]
    }

    private func displayed() -> (bookmarks: [Bookmark], tagIDs: Set<UUID>, hasFavorites: Bool, hasUnread: Bool, hasPriceDrops: Bool) {
        let key = DisplayMemo.Key(
            library: allBookmarks.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress) },
            count: allBookmarks.count,
            folders: allFolders.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress) },
            selection: selection, filter: currentFilter, sort: sortOption, nonce: shuffleNonce
        )
        if displayMemo.key != key {
            let scoped = scopedBookmarks
            displayMemo.bookmarks = filteredAndSorted(scoped)
            displayMemo.tagIDs = Set(scoped.flatMap { $0.tags.map(\.id) })
            displayMemo.hasFavorites = scoped.contains(where: \.isFavorite)
            displayMemo.hasUnread = scoped.contains(where: \.isUnread)
            displayMemo.hasPriceDrops = scoped.contains(where: \.hasPriceDrop)
            displayMemo.hasWatched = scoped.contains(where: \.isPriceWatched)
            displayMemo.hasPrices = scoped.contains { $0.itemType == .wishlistItem && $0.price != nil }
            let siteCounts = Dictionary(scoped.compactMap { SmartFilter.host(of: $0.url) }.map { ($0, 1) }, uniquingKeysWith: +)
            displayMemo.sites = siteCounts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(15).map(\.key)
            displayMemo.scopedCount = scoped.count
            displayMemo.positions = Dictionary(displayMemo.bookmarks.enumerated().map { ($1.id, $0) },
                                               uniquingKeysWith: { first, _ in first })
            displayMemo.sources = (allBookmarks, allFolders)
            displayMemo.key = key
        }
        return (displayMemo.bookmarks, displayMemo.tagIDs, displayMemo.hasFavorites, displayMemo.hasUnread,
                displayMemo.hasPriceDrops)
    }

    /// The selected bookmarks in display order. Looked up by position instead of scanning the list:
    /// the body runs on every selection change, and reading `id` on thousands of SwiftData models
    /// made each click or arrow key cost ~70 ms at 5,000 bookmarks.
    private func selectedBookmarks() -> [Bookmark] {
        let bookmarks = displayed().bookmarks
        return selectedBookmarkIDs.compactMap { displayMemo.positions[$0] }.sorted().map { bookmarks[$0] }
    }

    private var sheetMaxHeight: CGFloat { max(300, availableHeight - 40) }

    // MARK: - Body

    var body: some View {
        // Filtering + sorting is computed once per render and shared below,
        // rather than re-running for every place that needs the list.
        let (bookmarks, scopedTagIDs, hasFavorites, hasUnread, hasPriceDrops) = displayed()
        let tags = TagFilterBar.split(allTags, usedIn: scopedTagIDs, selected: selectedTagIDs)
        // Redundant in Favorites itself. Stays while on, so it can always be turned off.
        let showsFavoritesChip = scopeSelection != .favorites && (hasFavorites || favoritesOnly)
        let showsUnreadChip = hasUnread || unreadOnly
        let showsPriceDropChip = hasPriceDrops || priceDropsOnly
        let showsWatchedChip = scopeSelection == .favorites && (displayMemo.hasWatched || watchedOnly)
        let inboxCount = selection == .inbox ? displayMemo.scopedCount : nil
        // The Wishlist view is the wishlist's inbox (unfiled items). Counted apart from the Inbox
        // so switching between the two never looks like one was emptied.
        let wishlistInboxCount = selection == .wishlist ? displayMemo.scopedCount : nil

        HStack(spacing: 0) {
            // Main content area
            VStack(spacing: 0) {
                if selection == .rediscover {
                    RediscoverView()
                } else {
                    if selection == .inbox {
                        RediscoverStrip()
                    }
                    if !allTags.isEmpty || showsFavoritesChip || showsUnreadChip || showsPriceDropChip
                        || displayMemo.scopedCount > 0 || isFiltering {
                        TagFilterBar(used: tags.used, unused: tags.unused, selectedTagIDs: $selectedTagIDs,
                                     favoritesOnly: showsFavoritesChip ? $favoritesOnly : nil,
                                     unreadOnly: showsUnreadChip ? $unreadOnly : nil,
                                     priceDropsOnly: showsPriceDropChip ? $priceDropsOnly : nil,
                                     watchedOnly: showsWatchedChip ? $watchedOnly : nil,
                                     priceUnder: displayMemo.hasPrices || priceUnder != nil ? $priceUnder : nil,
                                     notOpened: $notOpened,
                                     site: $siteFilter,
                                     sites: displayMemo.sites,
                                     currencySymbol: currencySymbol)
                        Divider()
                    }
                    content(for: bookmarks)
                        // safeAreaInset (not overlay) so the last cards can scroll above the bar.
                        .safeAreaInset(edge: .bottom) {
                            let selected = selectedBookmarks()
                            if !selected.isEmpty {
                                selectionBar(selected: selected, all: bookmarks)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .animation(.easeOut(duration: 0.2), value: selectedBookmarkIDs.isEmpty)
                }
            }

            // Inline reader panel — slides in from the right, width is user-adjustable.
            // isAlive guards the render between a delete and the onChange below clearing it.
            if let bookmark = readerBookmark, bookmark.isAlive {
                HStack(spacing: 0) {
                    ReaderDragHandle(width: $readerWidth)
                    Group {
                        // Wishlist items get a read-only detail view; bookmarks get the reader.
                        if bookmark.itemType == .wishlistItem {
                            ItemPreviewView(bookmark: bookmark,
                                            onClose: { readerBookmark = nil },
                                            onEdit: { managingBookmark = bookmark })
                        } else {
                            ReaderView(bookmark: bookmark, onClose: { readerBookmark = nil })
                        }
                    }
                    .frame(width: CGFloat(readerWidth))
                        .id(bookmark.id)
                }
                .transition(.move(edge: .trailing))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: readerBookmark != nil)
        .overlay { ConfettiView(trigger: confettiTrigger) }
        // Above the selection bar when that's showing.
        .overlay(alignment: .bottom) {
            MoveNoteView()
                .padding(.bottom, selectedBookmarkIDs.isEmpty ? 16 : 72)
        }
        .onChange(of: inboxCount) { old, new in
            if celebrateInboxZero, InboxZero.shouldCelebrate(from: old, to: new) { confettiTrigger += 1 }
        }
        .onChange(of: wishlistInboxCount) { old, new in
            if celebrateInboxZero, InboxZero.shouldCelebrate(from: old, to: new) { confettiTrigger += 1 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { availableHeight = $0 }
        .background { keyboardShortcuts() }
        .navigationTitle(navigationTitle)
        .searchable(text: $searchText, prompt: "Search \(navigationTitle)")
        .task(id: searchText) {
            // Clearing applies at once; typing applies after a short pause.
            if !searchText.isEmpty {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
            }
            appliedSearch = searchText
        }
        .searchFocused($isSearchFocused)
        // Lets File › Import Bookmarks… open the import sheet in this window.
        .focusedSceneValue(\.showingImport, $showingImport)
        .focusedSceneValue(\.showingTidyUp, $showingTidyUp)
        .environment(trashRequest)
        .modifier(TrashDialog(request: trashRequest, retentionDays: trashRetentionDays) { confirmed in
            confirmDelete(confirmed)
        })
        .navigationSubtitle(selection == .trash ? trashSubtitle : "")
        .toolbar {
            // The view's sidebar icon just before its title (macOS puts .navigation items ahead of it).
            ToolbarItem(placement: .navigation) {
                titleIcon
                    .font(.title3)
                    .accessibilityHidden(true)
            }
            .sharedBackgroundVisibility(.hidden)   // an icon, not a button: no glass capsule
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("View", selection: $viewMode) {
                    ForEach(ViewMode.allCases, id: \.self) { mode in
                        Label(mode.rawValue, systemImage: mode.iconName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .help("View as Masonry (⌘1) or List (⌘2)")

                viewOptionsMenu

                smartFolderButton

                if selection == .trash && !bookmarks.isEmpty {
                    Button("Empty Trash") {
                        trashRequest.ask(allBookmarks.filter(\.isTrashed))
                    }
                    .help("Delete everything in the Trash for good")
                }

                if !bookmarks.isEmpty {
                    let shareTargets = selectedBookmarkIDs.isEmpty ? bookmarks : selectedBookmarks()
                    let shareTitle: String = {
                        if selectedBookmarkIDs.count == 1, let bm = shareTargets.first {
                            return bm.title
                        } else if selectedBookmarkIDs.count > 1 {
                            return "\(selectedBookmarkIDs.count) Items"
                        }
                        return navigationTitle
                    }()
                    ShareLink(
                        item: BookmarksExport(bookmarks: shareTargets, title: shareTitle),
                        preview: SharePreview(shareTitle)
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .help(selectedBookmarkIDs.isEmpty
                          ? "Share \(navigationTitle)"
                          : "Share \(selectedBookmarkIDs.count) selected item\(selectedBookmarkIDs.count == 1 ? "" : "s")"
                    )
                }

                Button { showingCapture = true } label: {
                    Image(systemName: "plus")
                }
                .captureShortcut(captureShortcutKey)
                .help(captureShortcutKey == "none"
                      ? "Save a new link"
                      : "Save a new link (⌘\(captureShortcutKey.uppercased()))")
            }
        }
        .sheet(item: $managingBookmark) { bookmark in
            ManagePanelView(bookmark: bookmark)
                // macOS sheets fit their content's height with no limit: an item with many photos
                // made Edit taller than the screen and AppKit pushed the window down (a little
                // further each time). Still sized to the content, but never past the window.
                .frame(maxHeight: sheetMaxHeight)
        }
        #if DEBUG
        .task {
            guard ProfileDriver.isEnabled else { return }
            for await note in NotificationCenter.default.notifications(named: ProfileDriver.manageNotification) {
                // Fetched, not looked up in allBookmarks: this task captured the (empty) list of the first frame.
                if let id = note.object as? UUID {
                    managingBookmark = try? modelContext.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { $0.id == id })).first
                }
            }
        }
        .task {
            guard ProfileDriver.isEnabled else { return }
            for await note in NotificationCenter.default.notifications(named: ProfileDriver.selectCardsNotification) {
                if let ids = note.object as? Set<UUID> { selectedBookmarkIDs = ids }
            }
        }
        #endif
        .sheet(isPresented: $showingCapture, onDismiss: {
            captureRouter.pendingURL   = nil
            captureRouter.pendingTitle = nil
        }) {
            CaptureView(
                initialURL:   captureRouter.pendingURL   ?? "",
                initialTitle: captureRouter.pendingTitle ?? ""
            )
            .frame(maxHeight: sheetMaxHeight)   // see the Edit sheet above
        }
        .sheet(isPresented: $showingImport) {
            ImportView()
        }
        .sheet(isPresented: $showingTidyUp) {
            TidyUpView(allBookmarks: allBookmarks)
        }
        .sheet(isPresented: $showingWelcome, onDismiss: {
            if importAfterWelcome {
                importAfterWelcome = false
                showingImport = true
            }
        }) {
            WelcomeView {
                importAfterWelcome = true
                showingWelcome = false
            }
        }
        // ⌘A in the main window (see `SelectAllItems`). The task only counts requests: it keeps
        // the view as it was on the first frame (an empty library), so the selecting happens in
        // onChange, which always sees the current view.
        .task {
            for await _ in NotificationCenter.default.notifications(named: SelectAllItems.notification) {
                selectAllRequests += 1
            }
        }
        .onChange(of: selectAllRequests) {
            guard selection != .rediscover else { return }
            selectedBookmarkIDs = Set(displayed().bookmarks.map(\.id))
        }
        // Clear selection and close reader when navigating to a different sidebar item.
        .onChange(of: selection) {
            selectedBookmarkIDs = []
            selectedTagIDs = []
            favoritesOnly = false
            unreadOnly = false
            priceDropsOnly = false
            watchedOnly = false
            priceUnder = nil
            notOpened = nil
            siteFilter = nil
            searchText = ""
            readerBookmark = nil
            // A smart folder shows its saved filters in the bar, where they can be tweaked.
            if let smart = activeSmartFolder { apply(smart.filter) }
        }
        .alert("Save as Smart Folder", isPresented: $showingSaveSmartFolder) {
            TextField("Name", text: $smartFolderName)
            Button("Save") { saveSmartFolder() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It keeps showing whatever matches these filters — nothing is moved.")
        }
        // Per-item view mode: restore on navigation (items never set keep the current mode),
        // remember whenever it changes — from the toolbar or the View menu.
        .onChange(of: selection, initial: true) {
            if let saved = ViewModeMemory(data: viewModeMemoryData).mode(for: selection) {
                viewMode = saved
            }
        }
        .onChange(of: viewMode) {
            var memory = ViewModeMemory(data: viewModeMemoryData)
            memory.remember(viewMode, for: selection)
            viewModeMemoryData = memory.data
        }
        // When reader is open and the user single-selects a different card, switch to it.
        .onChange(of: selectedBookmarkIDs) { _, newIDs in
            guard readerBookmark != nil,
                  newIDs.count == 1,
                  let id = newIDs.first,
                  let bm = selectedBookmarks().first, bm.id == id else { return }
            readerBookmark = bm
        }
        // Auto-open capture when a URL arrives from the Share Extension / deep link.
        // `initial: true` catches requests made before this view existed (window was closed).
        .onChange(of: captureRouter.pendingURL, initial: true) { _, newURL in
            if newURL != nil { showingCapture = true }
        }
        // Close the reader if its bookmark was deleted by any path (hover trash, context menu,
        // ⌘⌫, sync restore…). Compares persistentModelID, which is safe on deleted models.
        // Watches the query's array (a new one comes with every library change), not a list of
        // every ID: building that on each redraw made SwiftUI track 5,000 reads per click.
        .onChange(of: LibraryVersion(allBookmarks)) {
            if let reader = readerBookmark,
               !reader.isAlive || !allBookmarks.contains(where: { $0.persistentModelID == reader.persistentModelID }) {
                readerBookmark = nil
            }
        }
        // Menu bar / File menu "Save Link…"
        .onChange(of: captureRouter.isCaptureRequested, initial: true) { _, requested in
            guard requested else { return }
            captureRouter.isCaptureRequested = false
            showingCapture = true
        }
    }

    // MARK: - Selection bar

    /// Floating actions for a multi-selection: makes bulk move/tag/delete visible instead of
    /// hidden behind right-click.
    private func selectionBar(selected: [Bookmark], all: [Bookmark]) -> some View {
        HStack(spacing: 14) {
            Text("\(selected.count) selected")
                .font(.callout.weight(.semibold))
                .monospacedDigit()

            Divider().frame(height: 16)

            BookmarkOrganizeMenu(targets: selected, folders: allFolders, tags: allTags, compact: true)
                .fixedSize()

            ReadStateMenuButton(targets: selected, compact: true)

            ArchiveMenuButton(targets: selected, compact: true)

            Button(role: .destructive) {
                trashRequest.ask(selected)
            } label: {
                Label(selection == .trash ? "Delete Immediately" : "Delete", systemImage: "trash")
            }
            .help(selection == .trash ? "Delete for good (⌘⌫)" : "Move to the Trash (⌘⌫)")

            Divider().frame(height: 16)

            if selected.count < all.count {
                Button("Select All") { selectedBookmarkIDs = Set(all.map(\.id)) }
                    .help("Select all (⌘A)")
            }
            Button("Done") { selectedBookmarkIDs = [] }
                .help("Clear selection (Esc)")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(.separator, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .padding(.bottom, 16)
    }

    // MARK: - Trash

    private var trashSubtitle: String {
        trashRetentionDays > 0 ? "Deleted for good after \(trashRetentionDays) days" : "Kept until you empty it"
    }

    /// After the user confirmed: items in the Trash are deleted for good, others go to the Trash.
    /// Either way they leave this view, so the selection and the reader let go of them.
    private func confirmDelete(_ targets: [Bookmark]) {
        let ids = Set(targets.map(\.id))
        selectedBookmarkIDs.subtract(ids)
        if let reader = readerBookmark, ids.contains(reader.id) { readerBookmark = nil }
        if targets.allSatisfy(\.isTrashed) {
            BookmarkBulkActions.delete(targets, from: modelContext)
        } else {
            BookmarkBulkActions.moveToTrash(targets.filter { !$0.isTrashed }, context: modelContext)
        }
    }

    // MARK: - Keyboard shortcuts

    /// Invisible buttons that exist only to carry key equivalents for the main window.
    /// Shortcuts that would clash with typing are disabled while the search field is focused.
    private func keyboardShortcuts() -> some View {
        let selected = selectedBookmarks()
        return Group {
            Button("Search") { isSearchFocused = true }
                .keyboardShortcut(AppShortcuts.search)

            Button("Open Selected") { BookmarkBulkActions.open(selected) }
                .keyboardShortcut(AppShortcuts.openSelected)
                .disabled(selected.isEmpty)

            Button("Delete Selected") { trashRequest.ask(selected) }
            .keyboardShortcut(AppShortcuts.deleteSelected)
            .disabled(selected.isEmpty || isSearchFocused)

            Button("Toggle Read") {
                let links = selected.filter { $0.itemType == .bookmark }
                BookmarkBulkActions.setUnread(links, to: !links.contains(where: \.isUnread))
            }
            .keyboardShortcut(AppShortcuts.toggleRead)
            .disabled(!selected.contains { $0.itemType == .bookmark })

            Button("Archive Selected") {
                if selected.allSatisfy(\.isTrashed) {
                    BookmarkBulkActions.restoreFromTrash(selected)
                } else {
                    BookmarkBulkActions.setArchived(selected, to: !selected.allSatisfy(\.isArchived))
                }
            }
            .keyboardShortcut(AppShortcuts.archive)
            .disabled(selected.isEmpty || isSearchFocused)

            // Esc steps back: close the reader first, then clear the selection.
            Button("Dismiss") {
                if readerBookmark != nil { readerBookmark = nil }
                else { selectedBookmarkIDs = [] }
            }
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(isSearchFocused || (readerBookmark == nil && selectedBookmarkIDs.isEmpty))
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Toolbar

    /// Sort order + card size in one toolbar menu (card size also lives in the View menu).
    private var viewOptionsMenu: some View {
        Menu {
            Section("Sort By") {
                ForEach(SortOption.allCases, id: \.self) { option in
                    Button {
                        sortOption = option
                        // Each tap of "Random" produces a new shuffle order.
                        if option == .random { shuffleNonce += 1 }
                    } label: {
                        if sortOption == option {
                            Label(option.rawValue, systemImage: "checkmark")
                        } else {
                            Text(option.rawValue)
                        }
                    }
                }
            }
            if viewMode == .masonry {
                Section("Card Size") {
                    ForEach(CardSize.allCases, id: \.self) { size in
                        Button {
                            cardSizeScale = size.scale
                        } label: {
                            if CardSize.matching(cardSizeScale) == size {
                                Label(size.label, systemImage: "checkmark")
                            } else {
                                Text(size.label)
                            }
                        }
                    }
                }
            }
        } label: {
            Label("View Options", systemImage: "arrow.up.arrow.down")
        }
        .help("Sort and card size")
    }

    // MARK: - Content area

    @ViewBuilder
    private func content(for bookmarks: [Bookmark]) -> some View {
        if bookmarks.isEmpty {
            emptyState
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch viewMode {
            case .masonry:
                MasonryView(
                    bookmarks: bookmarks,
                    onManage: { managingBookmark = $0 },
                    onRead:   { readerBookmark   = $0 },
                    selectedIDs: $selectedBookmarkIDs,
                    viewedFolderID: { if case .folder(let id) = selection { id } else { nil } }()
                )
            case .list:
                BookmarkListView(
                    bookmarks: bookmarks,
                    onManage: { managingBookmark = $0 },
                    onRead:   { readerBookmark   = $0 },
                    selectedIDs: $selectedBookmarkIDs,
                    onTagTap: { tag in
                        if selectedTagIDs.contains(tag.id) { selectedTagIDs.remove(tag.id) }
                        else { selectedTagIDs.insert(tag.id) }
                    }
                )
            }
        }
    }

    // MARK: - Folder subtree

    private func subtreeFolderIDs(rootID: UUID) -> Set<UUID> {
        FolderTree.subtreeIDs(rootID: rootID, in: allFolders)
    }

    @ViewBuilder
    private var emptyState: some View {
        if isFiltering {
            ContentUnavailableView {
                Label("No results", systemImage: "magnifyingglass")
            } description: {
                Text("Nothing matches your search or filter.")
            } actions: {
                Button("Clear Filters") {
                    searchText = ""
                    selectedTagIDs = []
                    favoritesOnly = false
                    unreadOnly = false
                    priceDropsOnly = false
                    watchedOnly = false
                    priceUnder = nil
                    notOpened = nil
                    siteFilter = nil
                }
            }
        } else if selection == .inbox && !allBookmarks.isEmpty {
            // An empty Inbox in a non-empty library is an achievement, not a blank state.
            ContentUnavailableView(
                "All caught up 🎉",
                systemImage: "checkmark.circle",
                description: Text("Everything in your Inbox has been filed.")
            )
        } else if selection == .wishlist && allBookmarks.contains(where: { $0.itemType == .wishlistItem }) {
            ContentUnavailableView(
                "All caught up 🎉",
                systemImage: "checkmark.circle",
                description: Text("Every wishlist item has been filed.")
            )
        } else if selection == .trash {
            ContentUnavailableView(
                "Trash is empty",
                systemImage: "trash",
                description: Text("Deleted items wait here, so you can restore them. " + Trash.retentionDescription(days: trashRetentionDays))
            )
        } else if selection == .archive {
            ContentUnavailableView(
                "Nothing archived",
                systemImage: "archivebox",
                description: Text("Items you let go of rest here, out of the way. Nothing is deleted.")
            )
        } else if selection == .favorites {
            ContentUnavailableView(
                "No favorites yet",
                systemImage: "heart",
                description: Text("Click the heart on a wishlist item to add it here.")
            )
        } else {
            let isWishlist = selection == .wishlist
            ContentUnavailableView(
                "Nothing here yet",
                systemImage: isWishlist ? "cart" : "bookmark",
                description: Text(isWishlist
                    ? "Save your first wishlist item to get started."
                    : "Save your first link to get started.")
            )
        }
    }
}

// MARK: - Focused values

extension FocusedValues {
    /// The focused window's "import sheet shown" state — published by ContentAreaView,
    /// set by File › Import Bookmarks…
    @Entry var showingImport: Binding<Bool>?
    /// Same, for File › Tidy Up…
    @Entry var showingTidyUp: Binding<Bool>?
}

// MARK: - Capture shortcut helper

private extension View {
    @ViewBuilder
    func captureShortcut(_ key: String) -> some View {
        if key != "none", let char = key.first {
            self.keyboardShortcut(KeyEquivalent(char), modifiers: .command)
        } else {
            self
        }
    }
}

// MARK: - Reader drag handle

/// A thin draggable divider that lets the user resize the reader panel.
/// Width is clamped between 300 and 800 pt; drag left to widen, right to narrow.
private struct ReaderDragHandle: View {
    @Binding var width: Double
    @State private var dragStartWidth: Double?

    var body: some View {
        Color(nsColor: .separatorColor)
            .frame(width: 1)
            .frame(width: 8)        // wider invisible hit area around the 1pt line
            .contentShape(Rectangle()) // required on macOS — Color.clear doesn't receive gestures
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() }
                else      { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if dragStartWidth == nil { dragStartWidth = width }
                        // Dragging left (negative delta) widens the reader; right narrows it.
                        width = max(300, min(800, (dragStartWidth ?? width) - value.translation.width))
                    }
                    .onEnded { _ in dragStartWidth = nil }
            )
    }
}

// MARK: - Delete confirmation

/// "Move 3 items to the Trash?" — or, for items already in the Trash, "Delete … immediately?"
/// (Cancel is the default there: that one can't be restored from the Trash).
private struct TrashDialog: ViewModifier {
    let request: TrashRequest
    let retentionDays: Int
    let onConfirm: ([Bookmark]) -> Void

    func body(content: Content) -> some View {
        let targets = request.pending
        let permanent = !targets.isEmpty && targets.allSatisfy(\.isTrashed)
        let what = targets.count == 1 ? "\u{201C}\(targets[0].title.isEmpty ? targets[0].url : targets[0].title)\u{201D}"
                                      : "\(targets.count) items"
        content.confirmationDialog(
            permanent ? "Delete \(what) immediately?" : "Move \(what) to the Trash?",
            isPresented: Binding(get: { !request.pending.isEmpty },
                                 set: { if !$0 { request.pending = [] } }),
            titleVisibility: .visible
        ) {
            if permanent {
                Button("Delete", role: .destructive) { onConfirm(targets) }
                Button("Cancel", role: .cancel) {}
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Move to Trash", role: .destructive) { onConfirm(targets) }
                    .keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text(permanent ? "You can't restore \(targets.count == 1 ? "it" : "them") from the Trash afterwards."
                           : "You can restore \(targets.count == 1 ? "it" : "them") from the Trash. " + Trash.retentionDescription(days: retentionDays))
        }
    }
}

/// Identifies one result of a @Query: its array buffer and count. Cheap to compare, and changes
/// whenever the query delivers a new array.
struct LibraryVersion: Equatable {
    let address: Int, count: Int
    init<T>(_ array: [T]) {
        address = array.withUnsafeBufferPointer { Int(bitPattern: $0.baseAddress) }
        count = array.count
    }
}

/// ⌘A selects every item in the main window unless text is being edited. Edit › Select All can't
/// do it: it goes to AppKit's first responder, which after clicking a card is still the sidebar
/// list (SwiftUI moves its own focus to the cards, not AppKit's), so ⌘A did nothing. A local key
/// monitor sees the key before the menu does.
enum SelectAllItems {
    static let notification = Notification.Name("booklist.selectAllItems")

    /// Called once at launch.
    static func install() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers == "a",
                  let window = NSApp.keyWindow, window.identifier?.rawValue.hasPrefix("main") == true,
                  !(window.firstResponder is NSText)   // search field, notes: select the text
            else { return event }
            NotificationCenter.default.post(name: notification, object: nil)
            return nil
        }
    }
}
