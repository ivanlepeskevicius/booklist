//
//  booklistTests.swift
//  booklistTests
//
//  Created by Ivan Lepeskevicius on 28/04/2026.
//

// Placeholder — individual test suites are in separate files.

import Testing
import SwiftUI
import SwiftData
@testable import booklist

@Suite("Keyboard shortcuts panel")
struct ShortcutsPanelTests {

    @Test("Shortcuts are written the Mac way: ⌃⌥⇧⌘ order, symbols for special keys")
    func display() {
        #expect(AppShortcuts.display(AppShortcuts.toggleRead) == "⇧⌘U")
        #expect(AppShortcuts.display(AppShortcuts.deleteSelected) == "⌘⌫")
        #expect(AppShortcuts.display(AppShortcuts.saveCapture) == "⌘↩")
        #expect(AppShortcuts.display(AppShortcuts.smallerCards) == "⌘−")
        #expect(AppShortcuts.display(KeyboardShortcut("b", modifiers: [.command, .option, .control])) == "⌃⌥⌘B")
    }

    @Test("No two actions share the same keys")
    func noDuplicateKeys() {
        let sections = AppShortcuts.sections(globalCapture: "⌃⌥⌘B", captureKey: "t")
        // The note editor is a separate context (⌘I/⌘U mean bold/underline only while typing).
        let keys = sections.filter { $0.title != "Writing notes" }.flatMap(\.entries).map(\.keys)
        #expect(Set(keys).count == keys.count, "Duplicate: \(keys)")
    }

    @Test("Capture lines follow the user's settings")
    func captureEntriesFollowSettings() {
        let custom = AppShortcuts.sections(globalCapture: nil, captureKey: "none")[0].entries
        #expect(custom.first?.keys.hasPrefix("Not set") == true)
        #expect(!custom.contains { $0.action == "Save a link" }, "In-window capture turned off but still listed")

        let standard = AppShortcuts.sections(globalCapture: "⌃⌥⌘B", captureKey: "t")[0].entries
        #expect(standard.contains(AppShortcuts.Entry(action: "Save a link", keys: "⌘T")))
    }
}

@Suite("Inbox zero")
struct InboxZeroTests {

    @Test("Celebrates only the step from something left to nothing left, while on the Inbox",
          arguments: [
            (Optional(1), Optional(0), true),
            (Optional(12), Optional(0), true),
            (Optional(0), Optional(0), false),     // already empty
            (nil, Optional(0), false),             // navigated to an empty Inbox / launched into it
            (Optional(3), Optional(1), false),     // still items left
            (Optional(2), nil, false),             // left the Inbox
            (Optional(0), Optional(1), false),     // a new save arrived
          ])
    func rule(previous: Int?, current: Int?, expected: Bool) {
        #expect(InboxZero.shouldCelebrate(from: previous, to: current) == expected)
    }

    @Test("Flakes launch from a bottom corner, rise, then drift down slowly")
    func flakeMotion() throws {
        for size in [CGSize(width: 1000, height: 800), CGSize(width: 700, height: 450)] {
        for flake in Particle.makeBurst(count: 40) {
            let start = try #require(flake.position(at: 0, in: size))
            #expect(start.x == (flake.fromLeft ? 0 : size.width))
            #expect(start.y == size.height)
            #expect(flake.position(at: -0.1, in: size) == nil, "Drawn before its launch")

            let apexTime = flake.apexTime(in: size)
            let apex = try #require(flake.position(at: apexTime, in: size))
            #expect(apex.y < size.height * 0.8, "Didn't rise far enough to be seen")
            #expect(apex.y > 0, "Left the top of the window")

            let later = try #require(flake.position(at: apexTime + 1, in: size))
            #expect(abs((later.y - apex.y) - flake.fallSpeed) < 0.001, "Not drifting at its fall speed")
        }
        }
    }
}

@Suite("First-launch welcome") @MainActor
struct WelcomeTests {

    @Test("Only a brand-new user gets the welcome", arguments: [
        (true,  false, false, true),    // fresh install
        (false, false, false, false),   // a library is already there
        (true,  true,  false, false),   // ran before (emptied their library, or saw the welcome)
        (true,  false, true,  false),   // sync on: the library is about to arrive from the sync file
    ])
    func rule(libraryIsEmpty: Bool, ranBefore: Bool, syncEnabled: Bool, expected: Bool) {
        #expect(Welcome.isFirstLaunch(libraryIsEmpty: libraryIsEmpty, ranBefore: ranBefore,
                                      syncEnabled: syncEnabled) == expected)
    }

    @Test("Starter items: three unread links in the Inbox, an empty folder to file them into")
    func starterItems() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        Welcome.insertStarterItems(into: context)

        let bookmarks = try context.fetch(FetchDescriptor<Bookmark>())
        let folders = try context.fetch(FetchDescriptor<Folder>())
        #expect(bookmarks.count == 3)
        #expect(bookmarks.allSatisfy { $0.collection == nil && $0.isUnread && $0.note != nil })
        #expect(folders.map(\.name) == ["Reading"])
        #expect(folders.first?.bookmarks.isEmpty == true)
        // The "this is a sample" note is the newest, so it's first in the Inbox.
        let newest = bookmarks.max { $0.dateAdded < $1.dateAdded }
        #expect(newest?.note?.contains("sample") == true)
    }
}

@Suite("Rediscover") @MainActor
struct RediscoverTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private func item(added daysAgo: Double, opened: Double? = nil, kept: Double? = nil,
                      isLink: Bool = true, archived: Bool = false) -> Rediscover.Item {
        Rediscover.Item(id: UUID(), isLink: isLink, isArchived: archived,
                        dateAdded: now.addingTimeInterval(-daysAgo * day),
                        lastOpened: opened.map { now.addingTimeInterval(-$0 * day) },
                        kept: kept.map { now.addingTimeInterval(-$0 * day) })
    }

    @Test("Only forgotten items: saved 2+ weeks ago, not opened in 90 days, not kept in 60, not archived")
    func candidates() {
        #expect(Rediscover.isCandidate(item(added: 30), now: now))
        #expect(Rediscover.isCandidate(item(added: 200, opened: 120), now: now))
        #expect(Rediscover.isCandidate(item(added: 200, kept: 70), now: now))
        #expect(!Rediscover.isCandidate(item(added: 5), now: now), "too new")
        #expect(!Rediscover.isCandidate(item(added: 200, opened: 30), now: now), "opened recently")
        #expect(!Rediscover.isCandidate(item(added: 200, kept: 10), now: now), "kept recently")
        #expect(Rediscover.isCandidate(item(added: 200, isLink: false), now: now), "wishlist items too")
        #expect(!Rediscover.isCandidate(item(added: 200, archived: true), now: now), "already let go")
    }

    @Test("Three picks a day, the same all day, different on another day")
    func dailyPicks() {
        let ids = (0..<40).map { _ in UUID() }
        let monday = Rediscover.pick(from: ids, day: "2027-01-04")
        #expect(monday.count == Rediscover.perDay)
        #expect(Rediscover.pick(from: ids.reversed(), day: "2027-01-04") == monday, "order of the library mustn't matter")
        #expect(Rediscover.pick(from: ids, day: "2027-01-05") != monday)
        #expect(Rediscover.pick(from: Array(ids.prefix(2)), day: "2027-01-04").count == 2)
    }

    @Test("A pick is done once opened or kept today, or let go of")
    func done() {
        #expect(!Rediscover.isDone(item(added: 30), today: now))
        #expect(Rediscover.isDone(item(added: 30, opened: 0), today: now))
        #expect(Rediscover.isDone(item(added: 30, kept: 0), today: now))
        #expect(Rediscover.isDone(item(added: 30, archived: true), today: now))
        #expect(!Rediscover.isDone(item(added: 300, opened: 100), today: now))
    }

    @Test("Today's picks are remembered: acting on one doesn't pull in a replacement")
    func picksAreRemembered() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        for index in 0..<6 {
            let bookmark = Bookmark(title: "Old \(index)", url: "https://example.com/\(index)")
            bookmark.dateAdded = now.addingTimeInterval(-30 * day)
            context.insert(bookmark)
        }
        let defaults = try #require(UserDefaults(suiteName: "RediscoverTests-\(UUID().uuidString)"))

        let picks = Rediscover.todaysPicks(context: context, now: now, defaults: defaults)
        #expect(picks.count == 3)
        Rediscover.keep(picks[0], now: now)
        Rediscover.letGo(picks[1])
        #expect(picks[0].rediscoverKeptDate == now)
        #expect(picks[1].isArchived)

        let later = Rediscover.todaysPicks(context: context, now: now.addingTimeInterval(3600), defaults: defaults)
        #expect(later.map(\.id) == picks.map(\.id))
        #expect(later.filter { !Rediscover.isDone(Rediscover.item($0), today: now) }.count == 1)

        // Tomorrow: fresh picks, without the kept or archived ones.
        let tomorrow = Rediscover.todaysPicks(context: context, now: now.addingTimeInterval(day), defaults: defaults)
        #expect(!tomorrow.contains { $0.id == picks[0].id || $0.id == picks[1].id })
    }

    @Test("Three links and three wishlist items; Show More brings new ones until none are left")
    func batches() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        for index in 0..<7 {
            let link = Bookmark(title: "Link \(index)", url: "https://example.com/\(index)")
            link.dateAdded = now.addingTimeInterval(-30 * day)
            context.insert(link)
        }
        for index in 0..<4 {
            let item = Bookmark(title: "Item \(index)", url: "https://shop.example/\(index)", itemType: .wishlistItem)
            item.dateAdded = now.addingTimeInterval(-30 * day)
            context.insert(item)
        }
        let defaults = try #require(UserDefaults(suiteName: "RediscoverBatches-\(UUID().uuidString)"))

        let first = Rediscover.todaysPicks(context: context, now: now, defaults: defaults)
        #expect(first.map(\.itemType) == [.bookmark, .bookmark, .bookmark, .wishlistItem, .wishlistItem, .wishlistItem])

        #expect(Rediscover.showMore(context: context, now: now, defaults: defaults))
        let second = Rediscover.todaysPicks(context: context, now: now, defaults: defaults)
        #expect(second.filter { $0.itemType == .bookmark }.count == 3)
        #expect(second.filter { $0.itemType == .wishlistItem }.count == 1, "only one wishlist item left")
        #expect(Set(first.map(\.id)).isDisjoint(with: second.map(\.id)), "never one already shown today")

        #expect(Rediscover.showMore(context: context, now: now, defaults: defaults))
        #expect(Rediscover.todaysPicks(context: context, now: now, defaults: defaults).count == 1)
        #expect(!Rediscover.showMore(context: context, now: now, defaults: defaults))
        #expect(Rediscover.todaysPicks(context: context, now: now, defaults: defaults).isEmpty)

        // A new day starts over with a fresh first batch.
        #expect(Rediscover.todaysPicks(context: context, now: now.addingTimeInterval(day), defaults: defaults).count == 6)
    }

    @Test("Items in the Trash are never picked")
    func trashedNotPicked() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let trashed = Bookmark(title: "Trashed", url: "https://example.com/t")
        trashed.dateAdded = now.addingTimeInterval(-30 * day)
        trashed.deletedDate = now
        context.insert(trashed)
        let defaults = try #require(UserDefaults(suiteName: "RediscoverTrash-\(UUID().uuidString)"))
        #expect(Rediscover.todaysPicks(context: context, now: now, defaults: defaults).isEmpty)
    }

    @Test("The Inbox strip moves to the next pick after Open, Keep and Let Go, then hides")
    func stripSequence() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        for index in 0..<5 {
            let bookmark = Bookmark(title: "Old \(index)", url: "https://example.com/\(index)")
            bookmark.dateAdded = Date().addingTimeInterval(-30 * day)
            context.insert(bookmark)
        }
        let defaults = try #require(UserDefaults(suiteName: "RediscoverStrip-\(UUID().uuidString)"))
        // What the strip shows: the first of today's picks not done yet.
        func shown() -> Bookmark? {
            Rediscover.todaysPicks(context: context, defaults: defaults)
                .first { !Rediscover.isDone(Rediscover.item($0), today: Date()) }
        }
        let picks = Rediscover.todaysPicks(context: context, defaults: defaults)
        #expect(picks.count == 3)

        #expect(shown()?.id == picks[0].id)
        BookmarkBulkActions.markOpened(picks[0])        // Open, without launching a browser
        #expect(shown()?.id == picks[1].id)
        Rediscover.keep(picks[1])
        #expect(shown()?.id == picks[2].id)
        Rediscover.letGo(picks[2])
        #expect(shown() == nil)
    }
}

@Suite("Tidy Up") @MainActor
struct TidyUpTests {

    @Test("Same link after cleanup: scheme, www, trailing slash, fragment, tracking parameters", arguments: [
        ("https://www.example.com/post/", "http://example.com/post"),
        ("https://example.com/post#comments", "https://example.com/post"),
        ("https://example.com/post?utm_source=x&utm_medium=y", "https://example.com/post"),
        ("https://example.com/watch?v=abc&fbclid=123", "https://EXAMPLE.com/watch?v=abc"),
        ("https://www.amazon.es/Some-Name/dp/B0C9QK5QC9/ref=sr_1_1", "https://amazon.es/dp/B0C9QK5QC9?psc=1"),
    ])
    func sameLink(_ a: String, _ b: String) {
        #expect(TidyUp.duplicateKey(for: a) == TidyUp.duplicateKey(for: b))
    }

    @Test("Different pages stay different", arguments: [
        ("https://example.com/watch?v=abc", "https://example.com/watch?v=xyz"),
        ("https://example.com/Post", "https://example.com/post"),
        ("https://example.com/a", "https://example.org/a"),
        ("https://www.amazon.es/dp/B0C9QK5QC9", "https://www.amazon.es/dp/B0CLRN78Q9"),
    ])
    func differentLinks(_ a: String, _ b: String) {
        #expect(TidyUp.duplicateKey(for: a) != TidyUp.duplicateKey(for: b))
    }

    @Test("Groups only items saved more than once, oldest first")
    func groups() {
        let base = Date(timeIntervalSince1970: 1_000_000)
        let ids = (0..<5).map { _ in UUID() }
        let entries = [
            TidyUp.Entry(id: ids[0], url: "https://example.com/a/", dateAdded: base.addingTimeInterval(30)),
            TidyUp.Entry(id: ids[1], url: "https://example.com/b", dateAdded: base),
            TidyUp.Entry(id: ids[2], url: "http://www.example.com/a", dateAdded: base.addingTimeInterval(10)),
            TidyUp.Entry(id: ids[3], url: "https://example.com/c", dateAdded: base),
            TidyUp.Entry(id: ids[4], url: "https://example.com/a?utm_source=news", dateAdded: base.addingTimeInterval(20)),
        ]
        #expect(TidyUp.duplicateGroups(entries) == [[ids[2], ids[4], ids[0]]])
    }

    @Test("Merging keeps the best of every copy and deletes the others")
    func merge() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let folder = Folder(name: "Reading")
        let tagA = booklist.Tag(name: "a"), tagB = booklist.Tag(name: "b")
        context.insert(folder); context.insert(tagA); context.insert(tagB)
        let old = Date(timeIntervalSince1970: 1_000_000)
        let keep = Bookmark(title: "Keep", url: "https://example.com/a", note: "First note", tags: [tagA])
        keep.dateAdded = old.addingTimeInterval(100)
        keep.archivedDate = Date()
        let other = Bookmark(title: "Other", url: "https://www.example.com/a/", note: "Second note",
                             imageURLs: ["https://example.com/i.jpg"], selectedImageURL: "https://example.com/i.jpg",
                             collection: folder, tags: [tagA, tagB])
        other.dateAdded = old
        other.isRead = true
        other.lastOpenedDate = old.addingTimeInterval(500)
        context.insert(keep); context.insert(other)

        TidyUp.merge(keep: keep, others: [other], context: context)

        let left = try context.fetch(FetchDescriptor<Bookmark>())
        #expect(left.map(\.title) == ["Keep"])
        #expect(Set(keep.tags.map(\.name)) == ["a", "b"])
        #expect(keep.note == "First note\n\nSecond note")
        #expect(keep.dateAdded == old)
        #expect(keep.lastOpenedDate == old.addingTimeInterval(500))
        #expect(keep.collection?.name == "Reading")
        #expect(keep.selectedImageURL == "https://example.com/i.jpg")
        #expect(keep.isRead)
        #expect(!keep.isArchived, "an active copy keeps the merged item active")
    }

    @Test("Only clearly gone links are flagged", arguments: [
        (200, nil, TidyUp.Verdict.fine), (301, nil, .fine), (404, nil, .gone), (410, nil, .gone),
        (403, nil, .unsure), (429, nil, .unsure), (500, nil, .unsure), (503, nil, .unsure),
        (nil, URLError.Code.cannotFindHost, .gone), (nil, .dnsLookupFailed, .gone),
        (nil, .timedOut, .unsure), (nil, .notConnectedToInternet, .unsure), (nil, .secureConnectionFailed, .unsure),
    ] as [(Int?, URLError.Code?, TidyUp.Verdict)])
    func verdicts(status: Int?, error: URLError.Code?, expected: TidyUp.Verdict) {
        #expect(TidyUp.verdict(status: status, error: error) == expected)
    }

    @Test("HEAD first, GET when HEAD isn't clearly fine; every link checked")
    func checkWithFakeNetwork() async {
        FakeSite.reset([
            "https://fine.test/": ["HEAD": 200],
            "https://nohead.test/": ["HEAD": 405, "GET": 200],     // server dislikes HEAD
            "https://gone.test/": ["HEAD": 404, "GET": 404],
            "https://blocked.test/": ["HEAD": 403, "GET": 403],
        ])
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeSite.self]
        let session = URLSession(configuration: configuration)
        let links = ["fine", "nohead", "gone", "blocked"].map { (id: UUID(), url: URL(string: "https://\($0).test/")!) }

        let results = await TidyUp.checkAll(links, session: session, maxConcurrent: 2) { _ in }

        #expect(results.count == 4)
        #expect(results[links[0].id] == .fine)
        #expect(results[links[1].id] == .fine)
        #expect(results[links[2].id] == .gone)
        #expect(results[links[3].id] == .unsure)
        #expect(FakeSite.methods(for: "https://fine.test/") == ["HEAD"], "a fine HEAD needs no GET")
    }
}

/// Answers requests from a table instead of the network.
final class FakeSite: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) private static var table: [String: [String: Int]] = [:]
    nonisolated(unsafe) private static var seen: [String: [String]] = [:]
    private static let lock = NSLock()

    static func reset(_ newTable: [String: [String: Int]]) {
        lock.withLock { table = newTable; seen = [:] }
    }
    static func methods(for url: String) -> [String] { lock.withLock { seen[url] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url?.absoluteString ?? ""
        let method = request.httpMethod ?? "GET"
        let status = Self.lock.withLock {
            Self.seen[url, default: []].append(method)
            return Self.table[url]?[method] ?? 500
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("Price watch") @MainActor
struct PriceWatchTests {

    @Test("Prices in every saved style read as the same numbers", arguments: [
        ("EUR 12.29", "12.29"), ("€517,95", "517.95"), ("14,98€", "14.98"), ("1.299,00 €", "1299.00"),
        ("$1,299.00", "1299.00"), ("€1.299", "1299"), ("$1,299", "1299"), ("€18", "18"), ("£ 12,5", "12.5"),
        ("1 299,99 €", "1299.99"),
    ])
    func readsPrices(_ text: String, _ expected: String) {
        #expect(PriceWatch.value(of: text) == Decimal(string: expected, locale: Locale(identifier: "en_US_POSIX")))
    }

    @Test("Only drops of at least the threshold count, and only the second time")
    func rules() {
        #expect(PriceWatch.evaluate(saved: "€100", current: "€96", pendingDrop: false, thresholdPercent: 5) == .noDrop)
        #expect(PriceWatch.evaluate(saved: "€100", current: "€96", pendingDrop: false, thresholdPercent: 0) == .firstSighting)
        #expect(PriceWatch.evaluate(saved: "€100", current: "€95", pendingDrop: false, thresholdPercent: 5) == .firstSighting)
        #expect(PriceWatch.evaluate(saved: "€100", current: "€90", pendingDrop: true, thresholdPercent: 5) == .confirmed)
        #expect(PriceWatch.evaluate(saved: "€100", current: "€120", pendingDrop: true, thresholdPercent: 5) == .noDrop, "rises are ignored")
        #expect(PriceWatch.evaluate(saved: "EUR 12.29", current: "12,29€", pendingDrop: false, thresholdPercent: 0) == .noDrop,
                "same price in another style isn't a drop")
        #expect(PriceWatch.evaluate(saved: "Free", current: "€10", pendingDrop: false, thresholdPercent: 5) == .unreadable)
    }

    @Test("Every 5 days; the next day while a drop waits to be confirmed")
    func schedule() {
        let checked = Date(timeIntervalSince1970: 1_000_000)
        #expect(PriceWatch.dueDate(checked: nil, pending: false) == .distantPast)
        #expect(PriceWatch.dueDate(checked: checked, pending: false) == checked.addingTimeInterval(5 * 86_400))
        #expect(PriceWatch.dueDate(checked: checked, pending: true) == checked.addingTimeInterval(86_400))
        #expect(PriceWatch.isWatchable(url: "https://www.amazon.es/dp/B0GT9F92N2"))
        #expect(!PriceWatch.isWatchable(url: "https://es.aliexpress.com/item/1005001.html"), "prices need JavaScript")
        #expect(!PriceWatch.isWatchable(url: "file:///tmp/x"))
    }

    @Test("A drop shows after the second lower reading, keeps the original price, and clears when opened")
    func dropLifecycle() {
        let item = Bookmark(title: "Lamp", url: "https://shop.example/lamp", itemType: .wishlistItem, price: "€169.99")
        PriceWatch.apply(reading: "€118.99", to: item, thresholdPercent: 5, currencySymbol: "€")
        #expect(item.priceDropPending == "€118.99" && !item.hasPriceDrop && item.price == "€169.99")

        PriceWatch.apply(reading: "€119,50", to: item, thresholdPercent: 5, currencySymbol: "€")
        #expect(item.hasPriceDrop && item.priceDropFrom == "€169.99" && item.price == "€119,50")
        #expect(item.priceDropPending == nil)
        #expect(PriceWatch.dropLabel(from: "€169.99", to: "€119,50") == "↓ €50")
        #expect(PriceWatch.dropLabel(from: "€10", to: "€8.50") == "↓ €1.50")

        // A further drop keeps the original price for the badge.
        PriceWatch.apply(reading: "€99", to: item, thresholdPercent: 5, currencySymbol: "€")
        PriceWatch.apply(reading: "€99", to: item, thresholdPercent: 5, currencySymbol: "€")
        #expect(item.priceDropFrom == "€169.99" && item.price == "€99")

        // A lower reading that isn't seen again is forgotten.
        PriceWatch.apply(reading: "€50", to: item, thresholdPercent: 5, currencySymbol: "€")
        PriceWatch.apply(reading: "€99", to: item, thresholdPercent: 5, currencySymbol: "€")
        #expect(item.priceDropPending == nil && item.price == "€99")

        // No reading (blocked page, no price found): only the check date moves.
        let before = item.price
        PriceWatch.apply(reading: nil, to: item, now: Date(timeIntervalSince1970: 5), thresholdPercent: 5, currencySymbol: "€")
        #expect(item.price == before && item.priceCheckedDate == Date(timeIntervalSince1970: 5))

        BookmarkBulkActions.markOpened(item)
        #expect(!item.hasPriceDrop)
    }

    @Test("Only watched, active wishlist items with a price that can be checked, oldest check first")
    func dueItems() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let now = Date(timeIntervalSince1970: 10_000_000)
        func item(_ title: String, url: String = "https://shop.example/x", price: String? = "€10",
                  checkedDaysAgo: Double? = nil) -> Bookmark {
            let bookmark = Bookmark(title: title, url: url, itemType: .wishlistItem, price: price)
            bookmark.priceCheckedDate = checkedDaysAgo.map { now.addingTimeInterval(-$0 * 86_400) }
            bookmark.priceWatchedDate = now
            context.insert(bookmark)
            return bookmark
        }
        _ = item("never checked")
        _ = item("checked 6 days ago", checkedDaysAgo: 6)
        _ = item("checked 2 days ago", checkedDaysAgo: 2)
        let waiting = item("drop waiting, checked yesterday", checkedDaysAgo: 1.1)
        waiting.priceDropPending = "€8"
        _ = item("no price", price: nil)
        _ = item("aliexpress", url: "https://aliexpress.com/item/1.html")
        item("archived").archivedDate = now
        item("trashed").deletedDate = now
        context.insert(Bookmark(title: "a link", url: "https://example.com"))
        item("not watched").priceWatchedDate = nil

        let due = PriceWatcher.dueItems(context: context, now: now)
        let titles = try due.map { id in try #require(context.fetch(FetchDescriptor<Bookmark>()).first { $0.id == id.id }?.title) }
        #expect(titles == ["never checked", "checked 6 days ago", "drop waiting, checked yesterday"])
    }

    @Test("Price watch fields survive sync, backups and library recovery")
    func roundTrips() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let item = Bookmark(title: "Lamp", url: "https://shop.example/lamp", itemType: .wishlistItem, price: "€99")
        item.priceWatchedDate = Date(timeIntervalSince1970: 6_000_000)
        item.priceCheckedDate = Date(timeIntervalSince1970: 7_000_000)
        item.priceDropFrom = "€169.99"
        item.priceDropPending = "€90"
        container.mainContext.insert(item)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(SyncData.self, from: encoder.encode(SyncService.buildSnapshot(context: container.mainContext)))
        for restore in [true, false] {
            // Keep the container alive: a context whose container is gone crashes SwiftData.
            let targetContainer = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                                     configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let target = targetContainer.mainContext
            if restore { try SyncService.restore(syncData: snapshot, context: target) }
            else { _ = try LibraryRecovery.merge(snapshot, into: target) }
            let copy = try #require(target.fetch(FetchDescriptor<Bookmark>()).first)
            #expect(copy.priceWatchedDate == item.priceWatchedDate)
            #expect(copy.priceCheckedDate == item.priceCheckedDate)
            #expect(copy.priceDropFrom == "€169.99" && copy.priceDropPending == "€90")
        }
    }

    @Test("At most 50 items are watched; archived and trashed ones don't count")
    func watchLimit() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        func item(_ n: Int) -> Bookmark {
            let bookmark = Bookmark(title: "Item \(n)", url: "https://shop.example/\(n)", itemType: .wishlistItem, price: "€10")
            context.insert(bookmark)
            return bookmark
        }
        let items = (0..<PriceWatch.limit).map(item)
        #expect(items.allSatisfy { PriceWatch.setWatched($0, to: true, context: context) })
        #expect(PriceWatch.watchedCount(context: context) == PriceWatch.limit)

        let extra = item(99)
        #expect(!PriceWatch.setWatched(extra, to: true, context: context) && !extra.isPriceWatched)

        // Stopping one makes room; so does archiving or trashing one.
        PriceWatch.setWatched(items[0], to: false, context: context)
        #expect(PriceWatch.setWatched(extra, to: true, context: context))
        items[1].archivedDate = Date()
        items[2].deletedDate = Date()
        #expect(PriceWatch.watchedCount(context: context) == PriceWatch.limit - 2)
    }

    @Test("Watching an item makes it a favorite; stopping the watch keeps it a favorite")
    func watchingFavorites() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let item = Bookmark(title: "Lamp", url: "https://shop.example/lamp", itemType: .wishlistItem, price: "€40")
        context.insert(item)
        #expect(!item.isFavorite)
        #expect(PriceWatch.setWatched(item, to: true, context: context))
        #expect(item.isFavorite)
        PriceWatch.setWatched(item, to: false, context: context)
        #expect(!item.isPriceWatched && item.isFavorite)
    }

    @Test("Archiving or trashing an item ends its watch; bringing it back doesn't restart it")
    func lettingGoStopsWatching() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let archived = Bookmark(title: "a", url: "https://shop.example/a", itemType: .wishlistItem, price: "€10")
        let trashed = Bookmark(title: "b", url: "https://shop.example/b", itemType: .wishlistItem, price: "€10")
        [archived, trashed].forEach { context.insert($0) }
        for item in [archived, trashed] { PriceWatch.setWatched(item, to: true, context: context) }
        trashed.priceDropPending = "€8"

        BookmarkBulkActions.setArchived([archived], to: true)
        BookmarkBulkActions.moveToTrash([trashed], context: context)
        #expect(!archived.isPriceWatched && !trashed.isPriceWatched && trashed.priceDropPending == nil)

        BookmarkBulkActions.setArchived([archived], to: false)
        BookmarkBulkActions.restoreFromTrash([trashed])
        #expect(!archived.isPriceWatched && !trashed.isPriceWatched)
        #expect(archived.isFavorite && trashed.isFavorite)
    }

    @Test("Libraries from before the rules: watched items become favorites, archived/trashed ones stop")
    func applyRules() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let active = Bookmark(title: "a", url: "https://shop.example/a", itemType: .wishlistItem, price: "€10")
        let archived = Bookmark(title: "b", url: "https://shop.example/b", itemType: .wishlistItem, price: "€10")
        let trashed = Bookmark(title: "c", url: "https://shop.example/c", itemType: .wishlistItem, price: "€10")
        for item in [active, archived, trashed] {
            context.insert(item)
            item.priceWatchedDate = Date()   // set directly, as older versions did, without favoriting
        }
        archived.archivedDate = Date()
        trashed.deletedDate = Date()

        PriceWatch.applyRules(context: context)
        #expect(active.isPriceWatched && active.isFavorite)
        #expect(!archived.isPriceWatched && !trashed.isPriceWatched)
    }

    @Test("Favorites lists watched items first, each group keeping the view's order")
    func watchedFirst() {
        let items = (0..<5).map { Bookmark(title: "\($0)", url: "https://shop.example/\($0)", itemType: .wishlistItem, price: "€10") }
        items[1].priceWatchedDate = Date()
        items[3].priceWatchedDate = Date()
        #expect(PriceWatch.watchedFirst(items).map(\.title) == ["1", "3", "0", "2", "4"])
        #expect(PriceWatch.watchedFirst([]).isEmpty)
    }

    @Test("The Watched filter keeps only watched items, and smart folders remember it")
    func watchedFilter() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let watched = Bookmark(title: "a", url: "https://shop.example/a", itemType: .wishlistItem, price: "€10")
        let other = Bookmark(title: "b", url: "https://shop.example/b", itemType: .wishlistItem, price: "€10")
        [watched, other].forEach { context.insert($0) }
        PriceWatch.setWatched(watched, to: true, context: context)
        other.isFavorite = true

        let filter = SmartFilter(scope: .favorites, watchedOnly: true)
        #expect(filter.matches(watched, now: Date()) && !filter.matches(other, now: Date()))
        #expect(filter.hasFilters)
        #expect(SmartFilter(data: filter.data).watchedOnly)
        // Saved before the Watched filter existed: decodes as off.
        let old = try #require(#"{"scope":"favorites","priceDropsOnly":true}"#.data(using: .utf8))
        #expect(!SmartFilter(data: old).watchedOnly && SmartFilter(data: old).priceDropsOnly)
    }

    @Test("Only wishlist items with a price on a checkable page can be watched")
    func whatCanBeWatched() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let noPrice = Bookmark(title: "a", url: "https://shop.example/a", itemType: .wishlistItem)
        let link = Bookmark(title: "b", url: "https://example.com/b")
        let ali = Bookmark(title: "c", url: "https://es.aliexpress.com/item/1.html", itemType: .wishlistItem, price: "€3")
        [noPrice, link, ali].forEach { context.insert($0) }
        for bookmark in [noPrice, link, ali] {
            #expect(!PriceWatch.setWatched(bookmark, to: true, context: context) && !bookmark.isPriceWatched)
        }
    }

    @Test("Starting a watch checks soon; stopping forgets a waiting drop but keeps a found one")
    func watchAndStop() throws {
        let container = try ModelContainer(for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let item = Bookmark(title: "Lamp", url: "https://shop.example/lamp", itemType: .wishlistItem, price: "€99")
        item.priceCheckedDate = Date()
        context.insert(item)
        PriceWatch.setWatched(item, to: true, context: context)
        #expect(item.isPriceWatched && item.priceCheckedDate == nil)

        item.priceDropFrom = "€120"
        item.priceDropPending = "€90"
        PriceWatch.setWatched(item, to: false, context: context)
        #expect(!item.isPriceWatched && item.priceDropPending == nil && item.hasPriceDrop)
    }
}

@Suite("Smart folders")
@MainActor
struct SmartFolderTests {
    private func container() throws -> ModelContainer {
        try ModelContainer(for: booklistApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test("A filter survives JSON; missing or unknown fields fall back instead of failing")
    func decoding() throws {
        let filter = SmartFilter(scope: .folder(UUID()), search: "lamp", tagIDs: [UUID()], favoritesOnly: true,
                                 unreadOnly: true, priceDropsOnly: true, priceUnder: 50, notOpened: .days30, host: "ikea.com")
        #expect(SmartFilter(data: filter.data) == filter)
        #expect(SmartFilter(data: Data("{}".utf8)) == SmartFilter())
        let future = Data(#"{"search":"x","notOpened":"someday","newThing":1}"#.utf8)
        #expect(SmartFilter(data: future) == SmartFilter(search: "x"))
    }

    @Test("Website ignores www. and the path", arguments: [
        ("https://www.ikea.com/es/es/p/1", Optional("ikea.com")),
        ("https://IKEA.com", Optional("ikea.com")),
        ("https://shop.example.co.uk/a", Optional("shop.example.co.uk")),
        ("not a url", nil),
    ])
    func hosts(url: String, expected: String?) {
        #expect(SmartFilter.host(of: url) == expected)
    }

    @Test("Price under, not opened and website match the right items")
    func matching() throws {
        let container = try container()
        let context = container.mainContext
        let now = Date(timeIntervalSince1970: 10_000_000)
        func item(_ title: String, url: String = "https://www.ikea.com/x", price: String? = nil,
                  openedDaysAgo: Double? = nil) -> Bookmark {
            let b = Bookmark(title: title, url: url, itemType: price == nil ? .bookmark : .wishlistItem, price: price)
            b.lastOpenedDate = openedDaysAgo.map { now.addingTimeInterval(-$0 * 86_400) }
            context.insert(b)
            return b
        }
        let cheap = item("cheap", price: "€19,99")
        let pricey = item("pricey", price: "1.299,00 €")
        let unreadable = item("unreadable", price: "ask")
        let link = item("link", url: "https://example.com/a")
        let recent = item("recent", url: "https://example.com/b", openedDaysAgo: 5)
        let old = item("old", url: "https://example.com/c", openedDaysAgo: 45)

        let under50 = SmartFilter(priceUnder: 50)
        #expect([cheap, pricey, unreadable, link].map { under50.matches($0, now: now) } == [true, false, false, false])

        let never = SmartFilter(notOpened: .never)
        let days30 = SmartFilter(notOpened: .days30)
        #expect([link, recent, old].map { never.matches($0, now: now) } == [true, false, false])
        #expect([link, recent, old].map { days30.matches($0, now: now) } == [true, false, true])

        let ikea = SmartFilter(host: "ikea.com")
        #expect([cheap, link].map { ikea.matches($0, now: now) } == [true, false])

        // Everything together narrows further; search still covers the title.
        let both = SmartFilter(search: "CHE", priceUnder: 50, host: "ikea.com")
        #expect([cheap, pricey].map { both.matches($0, now: now) } == [true, false])
    }

    @Test("A smart folder can be saved from Inbox, Favorites, Wishlist, All and folders only")
    func scopes() {
        let id = UUID()
        for selection: SidebarSelection in [.inbox, .favorites, .wishlist, .all, .folder(id)] {
            #expect(SmartFilter.Scope(selection)?.selection == selection)
        }
        for selection: SidebarSelection in [.archive, .rediscover, .trash, .smartFolder(id)] {
            #expect(SmartFilter.Scope(selection) == nil)
        }
    }

    @Test("Suggested names describe the filter")
    func names() {
        let tag = booklist.Tag(name: "recipes")
        #expect(SmartFolders.suggestedName(for: SmartFilter(search: "lamp"), tags: [tag], currencySymbol: "€") == "lamp")
        #expect(SmartFolders.suggestedName(for: SmartFilter(tagIDs: [tag.id]), tags: [tag], currencySymbol: "€") == "#recipes")
        #expect(SmartFolders.suggestedName(for: SmartFilter(priceUnder: 50), tags: [], currencySymbol: "€") == "Under €50")
        #expect(SmartFolders.suggestedName(for: SmartFilter(), tags: [], currencySymbol: "€") == "Smart Folder")
    }

    @Test("Smart folders survive sync, backups and library recovery; older files without them still load")
    func roundTrips() throws {
        let source = try container()
        let tag = booklist.Tag(name: "recipes")
        source.mainContext.insert(tag)
        let filter = SmartFilter(scope: .wishlist, tagIDs: [tag.id], priceUnder: 50, notOpened: .days90, host: "ikea.com")
        let smart = SmartFolder(name: "Cheap IKEA", filter: filter, sortOrder: 3)
        source.mainContext.insert(smart)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(SyncData.self, from: encoder.encode(SyncService.buildSnapshot(context: source.mainContext)))
        #expect(snapshot.smartFolders.count == 1)

        let restored = try container()
        try SyncService.restore(syncData: snapshot, context: restored.mainContext)
        let copy = try #require(restored.mainContext.fetch(FetchDescriptor<SmartFolder>()).first)
        #expect(copy.id == smart.id && copy.name == "Cheap IKEA" && copy.sortOrder == 3 && copy.filter == filter)

        // Recovery into a library that already has a "recipes" tag: the filter follows that tag.
        let merged = try container()
        let existing = booklist.Tag(name: "Recipes")
        merged.mainContext.insert(existing)
        _ = try LibraryRecovery.merge(snapshot, into: merged.mainContext)
        let mergedCopy = try #require(merged.mainContext.fetch(FetchDescriptor<SmartFolder>()).first)
        #expect(mergedCopy.filter.tagIDs == [existing.id])

        // A sync file from before 1.8 has no smart folders key.
        var old = try JSONSerialization.jsonObject(with: encoder.encode(snapshot)) as? [String: Any] ?? [:]
        old.removeValue(forKey: "smartFolders")
        let oldData = try decoder.decode(SyncData.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(oldData.smartFolders.isEmpty)
    }
}

@Suite("Sidebar main menu order")
struct MainMenuOrderTests {
    @Test("No saved order gives the default order")
    func defaultOrder() {
        #expect(MainMenuItem.ordered(from: "") == MainMenuItem.allCases)
    }

    @Test("A saved order round-trips")
    func roundTrip() {
        let items: [MainMenuItem] = [.trash, .inbox, .all, .wishlist, .favorites, .archive, .rediscover]
        #expect(MainMenuItem.ordered(from: MainMenuItem.storageString(items)) == items)
    }

    @Test("Organize's up/down buttons swap neighbours and stop at either end")
    func shifted() {
        let items = MainMenuItem.allCases
        #expect(MainMenuItem.shifted(items, moving: .favorites, by: -1)?.prefix(2) == [.favorites, .inbox])
        #expect(MainMenuItem.shifted(items, moving: .inbox, by: 1)?.prefix(2) == [.favorites, .inbox])
        #expect(MainMenuItem.shifted(items, moving: .inbox, by: -1) == nil)
        #expect(MainMenuItem.shifted(items, moving: .trash, by: 1) == nil)
    }

    @Test("Unknown and repeated names are dropped; missing items are added at the end")
    func repairsBadData() {
        #expect(MainMenuItem.ordered(from: "wishlist,bogus,wishlist,inbox")
                == [.wishlist, .inbox, .favorites, .all, .rediscover, .archive, .trash])
    }
}

@Suite("Image loading")
struct ImageURLTests {
    @Test("http image links are loaded over https (macOS blocks plain http)")
    func upgradesHTTP() throws {
        let http = try #require(URL(string: "http://www.example.com/a.jpg?x=1"))
        #expect(ImageStore.secure(http).absoluteString == "https://www.example.com/a.jpg?x=1")
        let https = try #require(URL(string: "https://example.com/b.png"))
        #expect(ImageStore.secure(https) == https)
        let file = URL(fileURLWithPath: "/tmp/c.jpg")
        #expect(ImageStore.secure(file) == file)
    }
}
