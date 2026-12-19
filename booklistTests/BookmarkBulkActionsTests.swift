import Testing
import SwiftData
import Foundation
@testable import booklist

private typealias Tag = booklist.Tag

@Suite("BookmarkBulkActions")
struct BookmarkBulkActionsTests {

    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Bookmark.self, Folder.self, Tag.self, SmartFolder.self,
            configurations: config
        )
        return ModelContext(container)
    }

    // MARK: - move

    @Test("move assigns every bookmark to the folder")
    func moveToFolder() throws {
        let ctx = try makeContext()
        let folder = Folder(name: "Reading")
        let a = Bookmark(title: "A", url: "https://a.com")
        let b = Bookmark(title: "B", url: "https://b.com")
        [a, b].forEach(ctx.insert)
        ctx.insert(folder)

        BookmarkBulkActions.move([a, b], to: folder)

        #expect(a.collection?.id == folder.id)
        #expect(b.collection?.id == folder.id)
    }

    @Test("move to nil sends bookmarks back to Inbox")
    func moveToInbox() throws {
        let ctx = try makeContext()
        let folder = Folder(name: "Reading")
        ctx.insert(folder)
        let a = Bookmark(title: "A", url: "https://a.com", collection: folder)
        ctx.insert(a)

        BookmarkBulkActions.move([a], to: nil)

        #expect(a.collection == nil)
    }

    // MARK: - delete

    @Test("delete removes the bookmarks and ⌘Z (undo) brings them back")
    @MainActor
    func deleteIsUndoable() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Bookmark.self, Folder.self, Tag.self, SmartFolder.self,
            configurations: config
        )
        let ctx = container.mainContext
        let undoManager = UndoManager()
        ctx.undoManager = undoManager

        let a = Bookmark(title: "A", url: "https://a.com")
        let b = Bookmark(title: "B", url: "https://b.com")
        [a, b].forEach(ctx.insert)
        try ctx.save()
        undoManager.removeAllActions()   // mirror app launch: inserts aren't undoable

        BookmarkBulkActions.delete([a, b], from: ctx)
        #expect(try ctx.fetchCount(FetchDescriptor<Bookmark>()) == 0)

        #expect(undoManager.canUndo)
        undoManager.undo()
        #expect(try ctx.fetchCount(FetchDescriptor<Bookmark>()) == 2)
    }

    @Test("isAlive turns false once a bookmark is deleted (guards the reader panel)")
    @MainActor
    func isAliveAfterDelete() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Bookmark.self, Folder.self, Tag.self, SmartFolder.self,
            configurations: config
        )
        let ctx = container.mainContext
        let bookmark = Bookmark(title: "A", url: "https://a.com")
        ctx.insert(bookmark)
        try ctx.save()
        #expect(bookmark.isAlive)

        BookmarkBulkActions.delete([bookmark], from: ctx)
        #expect(!bookmark.isAlive)
    }

    // MARK: - allHave

    @Test("allHave is true only when every bookmark has the tag")
    func allHave() throws {
        let ctx = try makeContext()
        let tag = Tag(name: "design", color: "#FF0000")
        ctx.insert(tag)
        let tagged = Bookmark(title: "A", url: "https://a.com", tags: [tag])
        let untagged = Bookmark(title: "B", url: "https://b.com")
        [tagged, untagged].forEach(ctx.insert)

        #expect(BookmarkBulkActions.allHave(tag, [tagged]))
        #expect(!BookmarkBulkActions.allHave(tag, [tagged, untagged]))
    }

    @Test("allHave is false for an empty selection")
    func allHaveEmpty() throws {
        let ctx = try makeContext()
        let tag = Tag(name: "design", color: "#FF0000")
        ctx.insert(tag)
        #expect(!BookmarkBulkActions.allHave(tag, []))
    }

    // MARK: - setTag

    @Test("enabling a tag adds it only where missing — no duplicates")
    func enableAddsWithoutDuplicates() throws {
        let ctx = try makeContext()
        let tag = Tag(name: "design", color: "#FF0000")
        ctx.insert(tag)
        let tagged = Bookmark(title: "A", url: "https://a.com", tags: [tag])
        let untagged = Bookmark(title: "B", url: "https://b.com")
        [tagged, untagged].forEach(ctx.insert)

        BookmarkBulkActions.setTag(tag, on: [tagged, untagged], to: true)

        #expect(tagged.tags.filter { $0.id == tag.id }.count == 1)
        #expect(untagged.tags.contains { $0.id == tag.id })
    }

    @Test("disabling a tag removes it from all bookmarks and keeps other tags")
    func disableRemovesOnlyThatTag() throws {
        let ctx = try makeContext()
        let design = Tag(name: "design", color: "#FF0000")
        let later = Tag(name: "later", color: "#00FF00")
        [design, later].forEach(ctx.insert)
        let a = Bookmark(title: "A", url: "https://a.com", tags: [design, later])
        let b = Bookmark(title: "B", url: "https://b.com", tags: [design])
        [a, b].forEach(ctx.insert)

        BookmarkBulkActions.setTag(design, on: [a, b], to: false)

        #expect(!a.tags.contains { $0.id == design.id })
        #expect(!b.tags.contains { $0.id == design.id })
        #expect(a.tags.contains { $0.id == later.id })
    }

    // MARK: - favorites

    @Test("setFavorite marks wishlist items and skips bookmarks")
    func favoriteOnlyWishlistItems() throws {
        let ctx = try makeContext()
        let item = Bookmark(title: "Lamp", url: "https://shop.com/lamp", itemType: .wishlistItem)
        let link = Bookmark(title: "Article", url: "https://news.com/a")
        [item, link].forEach(ctx.insert)

        BookmarkBulkActions.setFavorite([item, link], to: true)

        #expect(item.isFavorite)
        #expect(!link.isFavorite)
        #expect(!link.isPinned)
    }

    @Test("setFavorite(false) removes the favorite")
    func unfavorite() throws {
        let ctx = try makeContext()
        let item = Bookmark(title: "Lamp", url: "https://shop.com/lamp", itemType: .wishlistItem)
        ctx.insert(item)
        BookmarkBulkActions.setFavorite([item], to: true)

        BookmarkBulkActions.setFavorite([item], to: false)

        #expect(!item.isFavorite)
    }

    @Test("A favorite turned into a bookmark stops being a favorite, and is one again as a wishlist item")
    func favoriteFollowsItemType() throws {
        let ctx = try makeContext()
        let item = Bookmark(title: "Lamp", url: "https://shop.com/lamp", itemType: .wishlistItem)
        ctx.insert(item)
        item.isFavorite = true

        item.itemType = .bookmark
        #expect(!item.isFavorite)

        item.itemType = .wishlistItem
        #expect(item.isFavorite)
    }

    @Test("Favorites are stored in isPinned, so sync and backups carry them without a model change")
    func favoriteRoundTripsThroughSnapshot() throws {
        let ctx = try makeContext()
        let item = Bookmark(title: "Lamp", url: "https://shop.com/lamp", itemType: .wishlistItem)
        ctx.insert(item)
        item.isFavorite = true
        try ctx.save()

        let snapshot = try SyncService.buildSnapshot(context: ctx)
        let restoredContext = try makeContext()
        try SyncService.restore(syncData: snapshot, context: restoredContext)
        let restored = try restoredContext.fetch(FetchDescriptor<Bookmark>())

        #expect(restored.count == 1)
        #expect(restored.first?.isFavorite == true)
    }

    // MARK: - Read / unread

    @Test("New links start unread; wishlist items never count as unread")
    func unreadOnlyForLinks() {
        let link = Bookmark(title: "A", url: "https://a.com")
        let item = Bookmark(title: "B", url: "https://b.com", itemType: .wishlistItem)

        #expect(link.isUnread)
        #expect(!item.isUnread)
        // Same flag underneath: turning the product into a link shows its real state.
        item.itemType = .bookmark
        #expect(item.isUnread)
    }

    @Test("setUnread changes links and skips wishlist items")
    func setUnreadSkipsWishlist() throws {
        let ctx = try makeContext()
        let link = Bookmark(title: "A", url: "https://a.com")
        let item = Bookmark(title: "B", url: "https://b.com", itemType: .wishlistItem)
        [link, item].forEach(ctx.insert)

        BookmarkBulkActions.setUnread([link, item], to: false)
        #expect(link.isRead)
        #expect(!item.isRead)

        BookmarkBulkActions.setUnread([link], to: true)
        #expect(link.isUnread)
    }

    @Test("Opening an item marks it read and records when")
    func markOpenedMarksRead() {
        let link = Bookmark(title: "A", url: "https://a.com")
        let before = Date()

        BookmarkBulkActions.markOpened(link)

        #expect(!link.isUnread)
        #expect((link.lastOpenedDate ?? .distantPast) >= before)
    }

    @Test("Clean slate marks every existing item read, once")
    func cleanSlateRunsOnce() throws {
        let ctx = try makeContext()
        let suite = "ReadStateCleanSlateTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = [Bookmark(title: "A", url: "https://a.com"), Bookmark(title: "B", url: "https://b.com")]
        old.forEach(ctx.insert)

        #expect(ReadStateCleanSlate.run(context: ctx, defaults: defaults) == 2)
        let allRead = old.allSatisfy { $0.isRead }
        #expect(allRead)

        // A save after the update stays unread on later launches.
        let new = Bookmark(title: "C", url: "https://c.com")
        ctx.insert(new)
        #expect(ReadStateCleanSlate.run(context: ctx, defaults: defaults) == 0)
        #expect(new.isUnread)
    }

    // MARK: - Archive (1.5)

    @Test("Archiving keeps the folder; bringing back puts the item where it was")
    func archiveKeepsFolder() throws {
        let ctx = try makeContext()
        let folder = Folder(name: "Reading")
        let a = Bookmark(title: "A", url: "https://a.com", collection: folder)
        ctx.insert(folder); ctx.insert(a)
        let when = Date(timeIntervalSince1970: 1_000_000)

        BookmarkBulkActions.setArchived([a], to: true, now: when)
        #expect(a.isArchived)
        #expect(a.archivedDate == when)
        #expect(a.collection?.id == folder.id)

        BookmarkBulkActions.setArchived([a], to: false)
        #expect(!a.isArchived)
        #expect(a.collection?.id == folder.id)
    }

    @Test("Archiving again doesn't move an item's archive date")
    func archiveTwiceKeepsDate() throws {
        let ctx = try makeContext()
        let a = Bookmark(title: "A", url: "https://a.com")
        ctx.insert(a)
        let first = Date(timeIntervalSince1970: 1_000_000)
        BookmarkBulkActions.setArchived([a], to: true, now: first)
        BookmarkBulkActions.setArchived([a], to: true, now: Date())
        #expect(a.archivedDate == first)
    }

    @Test("Moving an archived item somewhere brings it back")
    func moveUnarchives() throws {
        let ctx = try makeContext()
        let folder = Folder(name: "Reading")
        let a = Bookmark(title: "A", url: "https://a.com", collection: folder)
        let b = Bookmark(title: "B", url: "https://b.com")
        ctx.insert(folder); [a, b].forEach(ctx.insert)
        BookmarkBulkActions.setArchived([a, b], to: true)

        // Moved to the folder it was already in still counts — and so does moving to the Inbox.
        BookmarkBulkActions.move([a], to: folder)
        BookmarkBulkActions.move([b], to: nil)
        #expect(!a.isArchived && !b.isArchived)
        #expect(a.collection?.id == folder.id)
    }

    @Test("Archive and Rediscover dates and note formatting survive sync, backups and library recovery") @MainActor
    func archiveRoundTrips() throws {
        let ctx = try makeContext()
        let a = Bookmark(title: "A", url: "https://a.com")
        let b = Bookmark(title: "B", url: "https://b.com")
        [a, b].forEach(ctx.insert)
        let archived = Date(timeIntervalSince1970: 1_000_000)
        let kept = Date(timeIntervalSince1970: 2_000_000)
        a.archivedDate = archived
        a.rediscoverKeptDate = kept
        let formatting = Data("formatted".utf8)
        a.note = "note"
        a.noteFormatted = formatting
        let deleted = Date(timeIntervalSince1970: 3_000_000)
        b.deletedDate = deleted

        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode(SyncService.buildSnapshot(context: ctx))
        // Active items write no archive keys at all — the same JSON a 1.4 file has, so old files decode.
        #expect(String(decoding: data, as: UTF8.self).components(separatedBy: "archivedDate").count == 2)
        let snapshot = try decoder.decode(SyncData.self, from: data)

        let restored = try makeContext()
        try SyncService.restore(syncData: snapshot, context: restored)
        let recovered = try makeContext()
        _ = try LibraryRecovery.merge(snapshot, into: recovered)

        for context in [restored, recovered] {
            let items = try context.fetch(FetchDescriptor<Bookmark>())
            let restoredA = items.first { $0.title == "A" }
            let restoredB = items.first { $0.title == "B" }
            #expect(restoredA?.archivedDate == archived)
            #expect(restoredA?.rediscoverKeptDate == kept)
            // Recovery used to drop note formatting (bold, links…) and keep only the plain text.
            #expect(restoredA?.noteFormatted == formatting)
            #expect(restoredB?.archivedDate == nil)
            #expect(restoredB?.rediscoverKeptDate == nil)
            #expect(restoredB?.deletedDate == deleted, "items in the Trash stay in the Trash")
            #expect(restoredA?.deletedDate == nil)
        }
    }

    // MARK: - Trash

    @Test("Delete moves items to the Trash; Restore and moving bring them back") @MainActor
    func trashAndRestore() throws {
        let ctx = try makeContext()
        let folder = Folder(name: "Reading")
        let a = Bookmark(title: "A", url: "https://a.com")
        let b = Bookmark(title: "B", url: "https://b.com")
        ctx.insert(folder)
        [a, b].forEach(ctx.insert)
        a.collection = folder
        let now = Date(timeIntervalSince1970: 5_000_000)

        BookmarkBulkActions.moveToTrash([a, b], context: ctx, now: now)
        #expect(a.deletedDate == now && b.isTrashed)
        #expect(try ctx.fetchCount(FetchDescriptor<Bookmark>()) == 2, "nothing is deleted yet")
        #expect(a.collection?.id == folder.id, "keeps its folder, so Restore puts it back")

        BookmarkBulkActions.restoreFromTrash([a])
        #expect(!a.isTrashed)
        BookmarkBulkActions.move([b], to: folder)
        #expect(!b.isTrashed, "filing an item somewhere means you want it back")
    }

    @Test("The Trash empties only what has been there longer than the setting")
    func trashExpiry() throws {
        let now = Date(timeIntervalSince1970: 10_000_000)
        let day: TimeInterval = 86_400
        #expect(Trash.isExpired(deletedDate: now.addingTimeInterval(-31 * day), days: 30, now: now))
        #expect(!Trash.isExpired(deletedDate: now.addingTimeInterval(-29 * day), days: 30, now: now))
        #expect(!Trash.isExpired(deletedDate: now.addingTimeInterval(-400 * day), days: 0, now: now), "Never")

        let ctx = try makeContext()
        let old = Bookmark(title: "Old", url: "https://old.com")
        let recent = Bookmark(title: "Recent", url: "https://recent.com")
        let active = Bookmark(title: "Active", url: "https://active.com")
        [old, recent, active].forEach(ctx.insert)
        old.deletedDate = now.addingTimeInterval(-8 * day)
        recent.deletedDate = now.addingTimeInterval(-2 * day)

        #expect(Trash.emptyExpired(context: ctx, days: 0, now: now) == 0)
        #expect(Trash.emptyExpired(context: ctx, days: 7, now: now) == 1)
        let left = try ctx.fetch(FetchDescriptor<Bookmark>()).map(\.title).sorted()
        #expect(left == ["Active", "Recent"])
    }

    @Test("The Trash setting defaults to 30 days")
    func trashDefault() throws {
        let defaults = try #require(UserDefaults(suiteName: "TrashTests-\(UUID().uuidString)"))
        #expect(Trash.retentionDays(defaults: defaults) == 30)
        defaults.set(0, forKey: Trash.retentionKey)
        #expect(Trash.retentionDays(defaults: defaults) == 0)
    }

    // MARK: - Move note

    @Test("A move shows a note, and its Undo puts every item back as it was") @MainActor
    func moveNoteUndo() throws {
        let ctx = try makeContext()
        let reading = Folder(name: "Reading")
        let clothes = Folder(name: "Clothes")
        let a = Bookmark(title: "A", url: "https://a.com")
        let b = Bookmark(title: "B", url: "https://b.com")
        let c = Bookmark(title: "C", url: "https://c.com")
        [reading, clothes].forEach(ctx.insert)
        [a, b, c].forEach(ctx.insert)
        a.collection = reading
        b.archivedDate = Date(timeIntervalSince1970: 1)
        c.collection = clothes   // already there: not counted
        let notes = MoveNote()

        notes.move([a, b, c], to: clothes)
        #expect(notes.current?.message == "Moved 2 items to Clothes")
        #expect([a, b, c].allSatisfy { $0.collection?.id == clothes.id })
        #expect(!b.isArchived)

        let undo = try #require(notes.current?.undo ?? nil)
        undo()
        #expect(a.collection?.id == reading.id)
        #expect(b.collection == nil && b.archivedDate == Date(timeIntervalSince1970: 1))
        #expect(c.collection?.id == clothes.id)

        notes.current = nil
        notes.move([c], to: clothes)
        #expect(notes.current == nil, "nothing changed, nothing to say")
        notes.move([c], to: nil)
        #expect(notes.current?.message == "Moved \u{201C}C\u{201D} to Inbox")
    }
}
