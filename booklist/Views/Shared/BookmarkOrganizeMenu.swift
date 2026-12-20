import SwiftUI
import SwiftData

/// "Move to Folder" and "Tags" submenus for one or more bookmarks.
/// Shared by the card and list context menus so both view modes offer the same bulk actions.
struct BookmarkOrganizeMenu: View {
    let targets: [Bookmark]
    let folders: [Folder]
    let tags: [Tag]
    /// Short "Move to" / "Tags" labels with icons, for the selection bar (the count is shown next to it).
    var compact = false

    var body: some View {
        Menu {
            folderButton("Inbox (no folder)", folder: nil)
            if !folders.isEmpty { Divider() }
            ForEach(FolderTree.flattened(folders), id: \.folder.id) { entry in
                folderButton(entry.path, folder: entry.folder)
            }
        } label: {
            if compact {
                Label("Move to", systemImage: "folder")
            } else {
                Text(targets.count == 1 ? "Move to Folder" : "Move \(targets.count) Items to Folder")
            }
        }

        if !tags.isEmpty {
            Menu {
                // Checked = every target has the tag. Choosing an unchecked tag adds it to all
                // targets; choosing a checked one removes it from all.
                ForEach(tags) { tag in
                    Toggle("#\(tag.name)", isOn: Binding(
                        get: { BookmarkBulkActions.allHave(tag, targets) },
                        set: { BookmarkBulkActions.setTag(tag, on: targets, to: $0) }
                    ))
                }
            } label: {
                if compact {
                    Label("Tags", systemImage: "tag")
                } else {
                    Text("Tags")
                }
            }
        }
    }

    private func folderButton(_ title: String, folder: Folder?) -> some View {
        let isCurrent = targets.allSatisfy { $0.collection?.id == folder?.id }
        return Button {
            MoveNote.shared.move(targets, to: folder)
        } label: {
            if isCurrent {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}

/// "Add to Favorites" / "Remove from Favorites" for the wishlist items among `targets`.
/// Removes only when every one is already a favorite, so a mixed selection is added first.
struct FavoriteMenuButton: View {
    let targets: [Bookmark]

    var body: some View {
        let items = targets.filter { $0.itemType == .wishlistItem }
        if !items.isEmpty {
            let allFavorite = items.allSatisfy(\.isFavorite)
            let count = items.count == 1 ? "" : " \(items.count) Items"
            Button {
                BookmarkBulkActions.setFavorite(items, to: !allFavorite)
            } label: {
                Label(allFavorite ? "Remove\(count) from Favorites" : "Add\(count) to Favorites",
                      systemImage: allFavorite ? "heart.slash" : "heart")
            }
        }
    }
}

/// "Watch Price" / "Stop Watching Price" for the watchable wishlist items among `targets`.
/// Shown for every wishlist item so it's easy to find: if price watch is off (Settings ›
/// Wishlist), choosing it turns it on; a single item that can't be watched shows it greyed out
/// with the reason. Stops only when every one is watched. At most `PriceWatch.limit` items:
/// past that, a note asks to stop watching one first.
struct PriceWatchMenuButton: View {
    let targets: [Bookmark]

    @Environment(\.modelContext) private var modelContext
    @AppStorage(PriceWatch.enabledKey) private var priceWatchEnabled = false

    var body: some View {
        let wishlist = targets.filter { $0.itemType == .wishlistItem }
        let items = wishlist.filter(PriceWatch.canWatch)
        if !items.isEmpty {
            let allWatched = items.allSatisfy(\.isPriceWatched)
            let count = items.count == 1 ? "" : " for \(items.count) Items"
            Button {
                if !allWatched && !priceWatchEnabled {
                    priceWatchEnabled = true
                    MoveNote.shared.show("Price watch is on — prices are checked every 5 days while booklist is open",
                                         icon: "eye")
                }
                Self.toggle(items, allWatched: allWatched, context: modelContext)
            } label: {
                Label(allWatched ? "Stop Watching Price\(count)" : "Watch Price\(count)",
                      systemImage: allWatched ? "eye.slash" : "eye")
            }
            .help("Checked every 5 days while booklist is open; up to \(PriceWatch.limit) items")
        } else if wishlist.count == 1, let item = wishlist.first {
            Button {} label: {
                Label(item.price == nil ? "Watch Price (Add a Price First)" : "Watch Price (Shop Not Supported)",
                      systemImage: "eye")
            }
            .disabled(true)
        }
    }

    static func toggle(_ items: [Bookmark], allWatched: Bool, context: ModelContext) {
        if allWatched {
            items.forEach { PriceWatch.setWatched($0, to: false, context: context) }
            return
        }
        let refused = items.filter { !PriceWatch.setWatched($0, to: true, context: context) }
        if !refused.isEmpty {
            MoveNote.shared.show("You're watching \(PriceWatch.limit) items — stop watching one first",
                                 icon: "eye")
        }
    }
}

/// "Mark as Read" / "Mark as Unread" for the links among `targets` (wishlist items have no read
/// state). Marks read when any is unread, so a mixed selection is cleared first.
struct ReadStateMenuButton: View {
    let targets: [Bookmark]
    var compact = false

    var body: some View {
        let links = targets.filter { $0.itemType == .bookmark }
        if !links.isEmpty {
            let anyUnread = links.contains(where: \.isUnread)
            let count = links.count == 1 || compact ? "" : " \(links.count) Items"
            Button {
                BookmarkBulkActions.setUnread(links, to: !anyUnread)
            } label: {
                Label(anyUnread ? "Mark\(count) as Read" : "Mark\(count) as Unread",
                      systemImage: anyUnread ? "circle" : "circle.fill")
            }
            .help(anyUnread ? "Mark as read (⇧⌘U)" : "Mark as unread (⇧⌘U)")
        }
    }
}

/// "Archive" — or "Bring Back" when every target is already archived. Archived items leave every
/// view and count except the Archive; nothing is deleted, and they keep their folder.
/// In the Trash it's "Restore" instead.
struct ArchiveMenuButton: View {
    let targets: [Bookmark]
    var compact = false

    var body: some View {
        if !targets.isEmpty && targets.allSatisfy(\.isTrashed) {
            let count = targets.count == 1 || compact ? "" : " \(targets.count) Items"
            Button {
                BookmarkBulkActions.restoreFromTrash(targets)
            } label: {
                Label("Restore\(count)", systemImage: "arrow.uturn.backward")
            }
            .help("Put back where it was")
        } else {
            archiveButton
        }
    }

    @ViewBuilder
    private var archiveButton: some View {
        let allArchived = !targets.isEmpty && targets.allSatisfy(\.isArchived)
        let count = targets.count == 1 || compact ? "" : " \(targets.count) Items"
        Button {
            BookmarkBulkActions.setArchived(targets, to: !allArchived)
        } label: {
            Label(allArchived ? "Bring Back\(count)" : "Archive\(count)",
                  systemImage: allArchived ? "arrow.uturn.backward" : "archivebox")
        }
        .help(allArchived ? "Bring back from the Archive (⌘E)"
                          : "Archive: out of the way, not deleted (⌘E)")
    }
}

/// Actions on one or more bookmarks, shared by menus and keyboard shortcuts.
enum BookmarkBulkActions {
    /// Deletes for good (Trash › Delete Immediately / Empty Trash). Saves immediately so SwiftData
    /// registers the change with the undo manager — ⌘Z restores the items.
    static func delete(_ bookmarks: [Bookmark], from context: ModelContext) {
        bookmarks.forEach { context.delete($0) }
        try? context.save()
    }

    /// Delete as the user sees it: into the Trash, which empties itself (`Trash`). Saved at once
    /// so ⌘Z brings the items back.
    static func moveToTrash(_ bookmarks: [Bookmark], context: ModelContext, now: Date = Date()) {
        for bookmark in bookmarks where !bookmark.isTrashed {
            bookmark.deletedDate = now
            PriceWatch.stopWatching(bookmark)
        }
        try? context.save()
    }

    static func restoreFromTrash(_ bookmarks: [Bookmark]) {
        for bookmark in bookmarks where bookmark.isTrashed { bookmark.deletedDate = nil }
    }

    static func open(_ bookmarks: [Bookmark]) {
        for bookmark in bookmarks {
            guard let url = URL(string: bookmark.url) else { continue }
            markOpened(bookmark)
            NSWorkspace.shared.open(url)
        }
    }

    static func markOpened(_ bookmark: Bookmark) {
        bookmark.lastOpenedDate = Date()
        bookmark.isRead = true
        // A price-drop badge is news until the item is opened.
        bookmark.priceDropFrom = nil
    }

    /// Wishlist items are skipped — only links have a read state.
    static func setUnread(_ bookmarks: [Bookmark], to unread: Bool) {
        for bookmark in bookmarks where bookmark.itemType == .bookmark && bookmark.isUnread != unread {
            bookmark.isUnread = unread
        }
    }

    /// Relationships are changed from the folder side in one batch per folder. Setting
    /// `collection` on each bookmark updates the folder's inverse array every time — quadratic:
    /// moving 5,000 items took ~9 s that way, ~0.4 s like this.
    /// Moving also unarchives and restores from the Trash: filing an item somewhere means you want it back.
    static func move(_ bookmarks: [Bookmark], to folder: Folder?) {
        setArchived(bookmarks, to: false)
        restoreFromTrash(bookmarks)
        let moving = bookmarks.filter { $0.collection?.id != folder?.id }
        guard !moving.isEmpty else { return }
        let ids = Set(moving.map(\.id))
        var sources: [UUID: Folder] = [:]
        for case let source? in moving.map(\.collection) { sources[source.id] = source }
        for source in sources.values {
            source.bookmarks.removeAll { ids.contains($0.id) }
        }
        folder?.bookmarks.append(contentsOf: moving)
    }

    /// Archive ("Let go") or bring back. Items keep their folder, so unarchiving puts them back.
    static func setArchived(_ bookmarks: [Bookmark], to archived: Bool, now: Date = Date()) {
        for bookmark in bookmarks where bookmark.isArchived != archived {
            bookmark.archivedDate = archived ? now : nil
            if archived { PriceWatch.stopWatching(bookmark) }
        }
    }

    /// Bookmarks (not wishlist items) are skipped — only wishlist items can be favorites.
    static func setFavorite(_ bookmarks: [Bookmark], to favorite: Bool) {
        for bookmark in bookmarks where bookmark.itemType == .wishlistItem && bookmark.isFavorite != favorite {
            bookmark.isFavorite = favorite
        }
    }

    static func allHave(_ tag: Tag, _ bookmarks: [Bookmark]) -> Bool {
        !bookmarks.isEmpty && bookmarks.allSatisfy { bm in bm.tags.contains { $0.id == tag.id } }
    }

    /// Batched from the tag side for the same reason as `move` (~9 s → ~0.05 s for 5,000 items).
    static func setTag(_ tag: Tag, on bookmarks: [Bookmark], to enabled: Bool) {
        if enabled {
            let tagged = Set(tag.bookmarks.map(\.id))
            let missing = bookmarks.filter { !tagged.contains($0.id) }
            if !missing.isEmpty { tag.bookmarks.append(contentsOf: missing) }
        } else {
            let ids = Set(bookmarks.map(\.id))
            tag.bookmarks.removeAll { ids.contains($0.id) }
        }
    }
}

/// "Delete" / "Delete 3 Items" — or "Delete Immediately" for items already in the Trash.
func deleteLabel(_ targets: [Bookmark]) -> String {
    let many = targets.count == 1 ? "" : " \(targets.count) Items"
    return !targets.isEmpty && targets.allSatisfy(\.isTrashed) ? "Delete\(many) Immediately" : "Delete\(many)"
}
