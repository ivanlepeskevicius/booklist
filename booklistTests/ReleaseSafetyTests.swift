import Foundation
import Security
import SQLite3
import SwiftData
import SwiftUI
import Testing
@testable import booklist

private typealias Tag = booklist.Tag

/// Guards against updates that lose the user's library (beta 1.2 (3) did: removing the App Group
/// moved SwiftData's store). Every beta must keep the store where it was, keep entitlements that
/// work with the free signing account, and still open libraries written by earlier releases.
@Suite("Release safety: updates keep the library")
@MainActor
struct ReleaseSafetyTests {

    // MARK: - Where the library lives

    @Test("The library stays in the app's own container, never an App Group container")
    func storeLocation() {
        let path = booklistApp.storeConfiguration(inMemory: false).url.path
        #expect(!path.contains("/Group Containers/"), "Store moved to \(path)")
        #expect(path.hasSuffix("/Library/Application Support/default.store"), "Store moved to \(path)")
    }

    // MARK: - Entitlements

    private func entitlement(_ key: String) -> CFTypeRef? {
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        return SecTaskCopyValueForEntitlement(task, key as CFString, nil)
    }

    @Test("No capabilities that need a provisioning profile (they stop betas launching on testers' Macs)",
          arguments: [
            "com.apple.security.application-groups",
            "com.apple.developer.icloud-container-identifiers",
            "com.apple.developer.ubiquity-kvstore-identifier",
            "com.apple.developer.aps-environment",
            "com.apple.developer.associated-domains",
          ])
    func noProfileOnlyEntitlements(_ key: String) {
        #expect(entitlement(key) == nil, "\(key) needs a provisioning profile — free-account betas won't launch on other Macs")
    }

    @Test("Still sandboxed — the container (and so the library) belongs to the sandboxed app")
    func sandboxed() {
        #expect((entitlement("com.apple.security.app-sandbox") as? Bool) == true)
    }

    // MARK: - Libraries from earlier releases

    @Test("A library written by 1.2 opens with every bookmark, folder, tag and field intact")
    func opensLibraryFrom1_2() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fixture-1.2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storeURL = folder.appendingPathComponent("default.store")
        #expect(!LibraryFixture_1_2.storeData.isEmpty)
        try LibraryFixture_1_2.storeData.write(to: storeURL)

        let container = try ModelContainer(for: booklistApp.schema, configurations: ModelConfiguration(url: storeURL))
        let context = ModelContext(container)
        let bookmarks = try context.fetch(FetchDescriptor<Bookmark>())
        #expect(bookmarks.count == 40)
        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<Tag>()) == 2)

        let byTitle = Dictionary(uniqueKeysWithValues: bookmarks.map { ($0.title, $0) })
        let wish = try #require(byTitle["Fixture 5"])
        #expect(wish.itemType == .wishlistItem && wish.price == "€5.99")
        #expect(wish.tags.map(\.name) == ["want-to-buy"])
        let nested = try #require(byTitle["Fixture 2"])
        #expect(nested.collection?.name == "UI Components" && nested.collection?.parent?.name == "Design")
        #expect(nested.tags.map(\.name) == ["tool"])
        #expect(byTitle["Fixture 3"]?.note == "Note line 1\nNote line 2 for 3")
        #expect(byTitle["Fixture 7"]?.isPinned == true)
        #expect(byTitle["Fixture 6"]?.lastOpenedDate != nil)
        #expect(byTitle["Fixture 1"]?.collection?.name == "Design")

        // And it can still be written to after opening.
        context.insert(Bookmark(title: "Added after update", url: "https://new.example"))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Bookmark>()) == 41)
    }

    @Test("Every note, title, URL, price and description from 1.2 is byte-for-byte the same after the update, and opening it in the editor adds nothing")
    func textFrom1_2Unchanged() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fixture-1.2-text-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storeURL = folder.appendingPathComponent("default.store")
        try LibraryFixture_1_2.storeData.write(to: storeURL)

        // Read the 1.2 values straight from a copy of the file (the store SwiftData opens stays untouched).
        let rawURL = folder.appendingPathComponent("raw.sqlite")
        try LibraryFixture_1_2.storeData.write(to: rawURL)
        var raw: [String: [String?]] = [:]
        var db: OpaquePointer?
        try #require(sqlite3_open_v2(rawURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        var statement: OpaquePointer?
        try #require(sqlite3_prepare_v2(db, "SELECT ZTITLE, ZURL, ZNOTE, ZPRICE, ZPAGEDESCRIPTION FROM ZBOOKMARK", -1, &statement, nil) == SQLITE_OK)
        while sqlite3_step(statement) == SQLITE_ROW {
            let columns = (0..<5).map { index in sqlite3_column_text(statement, Int32(index)).map { String(cString: $0) } }
            raw[columns[0] ?? ""] = columns
        }
        sqlite3_finalize(statement)
        sqlite3_close(db)
        #expect(raw.count == 40)
        #expect(raw.values.filter { $0[2] != nil }.count > 0, "the fixture must contain notes for this test to mean anything")

        let container = try ModelContainer(for: booklistApp.schema, configurations: ModelConfiguration(url: storeURL))
        let bookmarks = try ModelContext(container).fetch(FetchDescriptor<Bookmark>())
        #expect(bookmarks.count == raw.count)
        for bookmark in bookmarks {
            let old = try #require(raw[bookmark.title], "\(bookmark.title) wasn't in the 1.2 library")
            #expect(bookmark.url == old[1])
            #expect(bookmark.note == old[2], "note of \(bookmark.title) changed")
            #expect(bookmark.price == old[3])
            #expect(bookmark.pageDescription == old[4])
            #expect(bookmark.noteFormatted == nil)
            // What the card shows and what the editor loads is the same text, with no formatting to save.
            let shown = RichNote.text(note: bookmark.note, formatted: bookmark.noteFormatted, base: .body)
            #expect(String(shown.characters) == (bookmark.note ?? ""))
            #expect(RichNote.data(for: shown) == nil)
        }
    }

    @Test("A library written by 1.3 opens with every bookmark, folder, tag, field and formatted note intact")
    func opensLibraryFrom1_3() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fixture-1.3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storeURL = folder.appendingPathComponent("default.store")
        #expect(!LibraryFixture_1_3.storeData.isEmpty)
        try LibraryFixture_1_3.storeData.write(to: storeURL)

        let container = try ModelContainer(for: booklistApp.schema, configurations: ModelConfiguration(url: storeURL))
        let context = ModelContext(container)
        let bookmarks = try context.fetch(FetchDescriptor<Bookmark>())
        #expect(bookmarks.count == 40)
        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<Tag>()) == 2)

        let byTitle = Dictionary(uniqueKeysWithValues: bookmarks.map { ($0.title, $0) })
        let wish = try #require(byTitle["Fixture 5"])
        #expect(wish.itemType == .wishlistItem && wish.price == "€5.99")
        #expect(wish.tags.map(\.name) == ["want-to-buy"])
        #expect(wish.imageURLs.count == 2 && wish.selectedImageURL == "https://fixture.example/5/a.jpg")
        let nested = try #require(byTitle["Fixture 2"])
        #expect(nested.collection?.name == "UI Components" && nested.collection?.parent?.name == "Design")
        #expect(nested.tags.map(\.name) == ["tool"])
        #expect(byTitle["Fixture 3"]?.note == "Note line 1\nNote line 2 for 3")
        #expect(byTitle["Fixture 7"]?.isPinned == true)
        #expect(byTitle["Fixture 6"]?.lastOpenedDate != nil)
        #expect(byTitle["Fixture 1"]?.collection?.name == "Design")
        #expect(byTitle["Fixture 4"]?.collection?.name == "Reading")

        // Formatted notes: 10 of them, and the formatting still decodes and matches the text.
        #expect(bookmarks.filter { $0.noteFormatted != nil }.count == 10)
        let formatted = try #require(byTitle["Fixture 8"])
        #expect(formatted.note == "Bold, link and red for 8")
        let shown = RichNote.text(note: formatted.note, formatted: formatted.noteFormatted, base: .body)
        let bold = try #require(shown.runs.first { String(shown[$0.range].characters) == "Bold" })
        #expect(RichNote.style(of: bold.font).bold)
        #expect(shown.runs.contains { $0.link == URL(string: "https://apple.com") })
        #expect(shown.runs.contains { $0.foregroundColor == .red })

        // And it can still be written to after opening.
        context.insert(Bookmark(title: "Added after update", url: "https://new.example"))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Bookmark>()) == 41)
    }

    @Test("A library written by 1.5 opens with archive and Rediscover dates intact")
    func opensLibraryFrom1_5() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fixture-1.5-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storeURL = folder.appendingPathComponent("default.store")
        #expect(!LibraryFixture_1_5.storeData.isEmpty)
        try LibraryFixture_1_5.storeData.write(to: storeURL)

        let container = try ModelContainer(for: booklistApp.schema, configurations: ModelConfiguration(url: storeURL))
        let context = ModelContext(container)
        let bookmarks = try context.fetch(FetchDescriptor<Bookmark>())
        #expect(bookmarks.count == 40)
        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<Tag>()) == 2)

        let byTitle = Dictionary(uniqueKeysWithValues: bookmarks.map { ($0.title, $0) })
        let base = Date(timeIntervalSince1970: 1_790_000_000)
        let wish = try #require(byTitle["Fixture 5"])
        #expect(wish.itemType == .wishlistItem && wish.price == "€5.99")
        #expect(wish.tags.map(\.name) == ["want-to-buy"])
        let nested = try #require(byTitle["Fixture 2"])
        #expect(nested.collection?.name == "UI Components" && nested.collection?.parent?.name == "Design")
        #expect(byTitle["Fixture 3"]?.note == "Note line 1\nNote line 2 for 3")
        #expect(byTitle["Fixture 7"]?.isPinned == true)
        #expect(byTitle["Fixture 6"]?.lastOpenedDate != nil)
        #expect(bookmarks.filter { $0.noteFormatted != nil }.count == 5)

        // 1.5 fields: archived items keep their folder; "kept" dates survive.
        #expect(bookmarks.filter(\.isArchived).map(\.title).sorted() == ["Fixture 18", "Fixture 27", "Fixture 36", "Fixture 9"])
        let archived = try #require(byTitle["Fixture 9"])
        #expect(archived.archivedDate == base.addingTimeInterval(9 * 86_400 + 7200))
        #expect(archived.collection?.name == "Reading")
        #expect(bookmarks.filter { $0.rediscoverKeptDate != nil }.count == 4)
        #expect(byTitle["Fixture 11"]?.rediscoverKeptDate == base.addingTimeInterval(11 * 86_400 + 10800))

        context.insert(Bookmark(title: "Added after update", url: "https://new.example"))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Bookmark>()) == 41)
    }

    @Test("A library written by 1.7 opens with Trash and price watch fields intact")
    func opensLibraryFrom1_7() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fixture-1.7-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storeURL = folder.appendingPathComponent("default.store")
        #expect(!LibraryFixture_1_7.storeData.isEmpty)
        try LibraryFixture_1_7.storeData.write(to: storeURL)

        let container = try ModelContainer(for: booklistApp.schema, configurations: ModelConfiguration(url: storeURL))
        let context = ModelContext(container)
        let bookmarks = try context.fetch(FetchDescriptor<Bookmark>())
        #expect(bookmarks.count == 40)
        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<Tag>()) == 2)

        let byTitle = Dictionary(uniqueKeysWithValues: bookmarks.map { ($0.title, $0) })
        let base = Date(timeIntervalSince1970: 1_790_000_000)
        func day(_ n: Int, plus seconds: Double) -> Date { base.addingTimeInterval(Double(n) * 86_400 + seconds) }
        let wish = try #require(byTitle["Fixture 5"])
        #expect(wish.itemType == .wishlistItem && wish.price == "€5.99" && wish.tags.map(\.name) == ["want-to-buy"])
        #expect(wish.selectedImageURL == "https://fixture.example/5/a.jpg")
        let nested = try #require(byTitle["Fixture 2"])
        #expect(nested.collection?.name == "UI Components" && nested.collection?.parent?.name == "Design")
        #expect(byTitle["Fixture 3"]?.note == "Note line 1\nNote line 2 for 3")
        #expect(byTitle["Fixture 7"]?.isPinned == true)
        #expect(byTitle["Fixture 6"]?.lastOpenedDate == day(6, plus: 3600))
        #expect(bookmarks.filter { $0.noteFormatted != nil }.count == 5)
        let formatted = try #require(byTitle["Fixture 8"])
        let shown = RichNote.text(note: formatted.note, formatted: formatted.noteFormatted, base: .body)
        let bold = try #require(shown.runs.first { String(shown[$0.range].characters) == "Bold" })
        #expect(RichNote.style(of: bold.font).bold)
        #expect(bookmarks.filter(\.isArchived).count == 4 && byTitle["Fixture 9"]?.archivedDate == day(9, plus: 7200))
        #expect(byTitle["Fixture 11"]?.rediscoverKeptDate == day(11, plus: 10800))

        // 1.6 Trash and 1.7 price watch.
        #expect(bookmarks.filter(\.isTrashed).map(\.title).sorted() == ["Fixture 13", "Fixture 17", "Fixture 26"])
        #expect(byTitle["Fixture 13"]?.deletedDate == day(13, plus: 14400))
        #expect(bookmarks.filter(\.isPriceWatched).map(\.title).sorted() == ["Fixture 10", "Fixture 15", "Fixture 20", "Fixture 5"])
        #expect(byTitle["Fixture 5"]?.priceWatchedDate == day(5, plus: 18000))
        #expect(byTitle["Fixture 5"]?.priceCheckedDate == day(5, plus: 21600))
        #expect(byTitle["Fixture 20"]?.priceCheckedDate == nil)
        #expect(byTitle["Fixture 10"]?.priceDropFrom == "€14.99" && byTitle["Fixture 10"]?.hasPriceDrop == true)
        #expect(byTitle["Fixture 15"]?.priceDropPending == "€12.50")

        context.insert(Bookmark(title: "Added after update", url: "https://new.example"))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Bookmark>()) == 41)
    }

    @Test("A library written by 1.8 opens with its smart folders and their filters intact")
    func opensLibraryFrom1_8() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fixture-1.8-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storeURL = folder.appendingPathComponent("default.store")
        #expect(!LibraryFixture_1_8.storeData.isEmpty)
        try LibraryFixture_1_8.storeData.write(to: storeURL)

        let container = try ModelContainer(for: booklistApp.schema, configurations: ModelConfiguration(url: storeURL))
        let context = ModelContext(container)
        let bookmarks = try context.fetch(FetchDescriptor<Bookmark>())
        #expect(bookmarks.count == 40)
        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<Tag>()) == 2)
        #expect(bookmarks.filter(\.isTrashed).count == 3 && bookmarks.filter(\.isPriceWatched).count == 4)
        #expect(bookmarks.filter(\.isArchived).count == 4)

        // 1.8: smart folders, in order, with every filter field.
        let smart = try context.fetch(FetchDescriptor<SmartFolder>(sortBy: [SortDescriptor(\.sortOrder)]))
        #expect(smart.map(\.name) == ["Cheap wishes", "Unopened design"])
        let wishTag = try #require(UUID(uuidString: "7A000000-0000-0000-0000-000000000002"))
        let designID = try #require(UUID(uuidString: "D0000000-0000-0000-0000-000000000001"))
        #expect(smart[0].filter == SmartFilter(scope: .wishlist, tagIDs: [wishTag], priceUnder: 20))
        #expect(smart[1].filter == SmartFilter(scope: .folder(designID), search: "fixture", notOpened: .days30, host: "fixture.example"))
        #expect(smart[0].createdAt == Date(timeIntervalSince1970: 1_790_000_000 + 50 * 86_400))
        // The saved filter still finds the same items: wishlist, unfiled, tagged, under 20.
        let now = Date()
        let cheap = bookmarks.filter { $0.collection == nil && $0.itemType == .wishlistItem && !$0.isArchived && !$0.isTrashed
            && smart[0].filter.matches($0, now: now) }
        #expect(cheap.map(\.title).sorted() == ["Fixture 15", "Fixture 5"])

        context.insert(SmartFolder(name: "Added after update", filter: SmartFilter(search: "x")))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<SmartFolder>()) == 3)
    }
}
