import Foundation
import SwiftData

/// Rediscover (1.5.2): three forgotten links and three forgotten wishlist items a day, each with
/// Open · Keep · Let go.
///
/// Today's picks are chosen once per day and remembered (UserDefaults, this Mac only), so acting
/// on one doesn't pull a replacement in — three really means three. "Show More" brings a fresh
/// batch on request, never one already shown today. A pick is done once it has been opened, kept
/// or let go of today.
nonisolated enum Rediscover {
    /// Per kind: this many links and this many wishlist items.
    static let perDay = 3
    /// Only links saved at least this long ago…
    static let minimumAge: TimeInterval = 14 * 86_400
    /// …and not opened in this long (or never).
    static let openedLongAgo: TimeInterval = 90 * 86_400
    /// "Keep" hides an item from Rediscover for this long.
    static let keptFor: TimeInterval = 60 * 86_400

    // UI tests share this Mac's real defaults: their own keys keep a test run (with its sample
    // library) from choosing the real library's picks for the day.
    private static let keyPrefix = LaunchMode.isUITesting ? "uiTest." : ""
    static let dayKey = keyPrefix + "rediscoverDay"
    /// The batch on screen: links first, then wishlist items.
    static let idsKey = keyPrefix + "rediscoverIDs"
    /// Every item shown today, so "Show More" never repeats one.
    static let shownKey = keyPrefix + "rediscoverShownIDs"
    /// 0 = the day's first batch; each "Show More" adds one (it seeds the next shuffle).
    static let batchKey = keyPrefix + "rediscoverBatch"
    /// The Inbox strip's ×: hidden for the rest of that day.
    static let stripHiddenDayKey = keyPrefix + "rediscoverStripHiddenDay"

    /// Each UI-test launch has a new sample library, so it starts without picks.
    static func resetForUITests(defaults: UserDefaults = .standard) {
        guard LaunchMode.isUITesting else { return }
        [dayKey, idsKey, shownKey, batchKey, stripHiddenDayKey].forEach(defaults.removeObject(forKey:))
    }

    /// The facts the rules need, read once from each bookmark.
    struct Item {
        let id: UUID
        let isLink: Bool
        let isArchived: Bool
        let dateAdded: Date
        let lastOpened: Date?
        let kept: Date?
    }

    /// Links and wishlist items alike (they're picked separately, `perDay` of each).
    static func isCandidate(_ item: Item, now: Date) -> Bool {
        guard !item.isArchived,
              item.dateAdded <= now.addingTimeInterval(-minimumAge) else { return false }
        if let opened = item.lastOpened, opened > now.addingTimeInterval(-openedLongAgo) { return false }
        if let kept = item.kept, kept > now.addingTimeInterval(-keptFor) { return false }
        return true
    }

    /// Done for today: opened or kept today, or let go of (archived).
    static func isDone(_ item: Item, today: Date, calendar: Calendar = .current) -> Bool {
        if item.isArchived { return true }
        if let opened = item.lastOpened, calendar.isDate(opened, inSameDayAs: today) { return true }
        if let kept = item.kept, calendar.isDate(kept, inSameDayAs: today) { return true }
        return false
    }

    /// The day's picks from the candidates: a shuffle seeded by the date, so the same library
    /// gives the same picks all day (and different ones tomorrow).
    static func pick(from candidates: [UUID], day: String) -> [UUID] {
        candidates
            .map { (stableHash("\(day)|\($0.uuidString)"), $0) }
            .sorted { $0.0 < $1.0 }
            .prefix(perDay)
            .map(\.1)
    }

    /// `perDay` links followed by `perDay` wishlist items, from candidates not shown yet today.
    /// `batch` 0 is the day's first; "Show More" asks for the next number.
    static func pickBatch(from candidates: [Item], excluding shown: Set<UUID>, day: String, batch: Int) -> [UUID] {
        let seed = batch == 0 ? day : "\(day)#\(batch)"
        let fresh = candidates.filter { !shown.contains($0.id) }
        return pick(from: fresh.filter(\.isLink).map(\.id), day: seed)
            + pick(from: fresh.filter { !$0.isLink }.map(\.id), day: seed)
    }

    static func day(of date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// FNV-1a. Swift's `Hasher` is seeded differently on every launch, so it can't keep the picks
    /// stable across a restart.
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

@MainActor
extension Rediscover {
    static func item(_ bookmark: Bookmark) -> Item {
        // A trashed item counts as let go of: never picked, and done if it was a pick.
        Item(id: bookmark.id, isLink: bookmark.itemType == .bookmark, isArchived: bookmark.isArchived || bookmark.isTrashed,
             dateAdded: bookmark.dateAdded, lastOpened: bookmark.lastOpenedDate,
             kept: bookmark.rediscoverKeptDate)
    }

    /// The batch on screen in order (links, then wishlist items), done ones included — the views
    /// decide how to show them. The first call of a day scans the library to choose and remember
    /// them; after that only the picks are fetched, by ID — reading every bookmark on each redraw
    /// is slow on big libraries.
    static func todaysPicks(context: ModelContext, now: Date = Date(),
                            defaults: UserDefaults = .standard) -> [Bookmark] {
        let today = day(of: now)
        if defaults.string(forKey: dayKey) != today {
            defaults.set(today, forKey: dayKey)
            defaults.set(0, forKey: batchKey)
            defaults.set([String](), forKey: shownKey)
            chooseBatch(context: context, now: now, defaults: defaults)
        }
        return fetchPicks(context: context, defaults: defaults)
    }

    /// "Show More": a fresh batch of items not shown yet today. Returns false when there was
    /// nothing left to show (the batch on screen is then empty).
    @discardableResult
    static func showMore(context: ModelContext, now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        _ = todaysPicks(context: context, now: now, defaults: defaults)   // a new day starts at batch 0
        defaults.set(defaults.integer(forKey: batchKey) + 1, forKey: batchKey)
        return chooseBatch(context: context, now: now, defaults: defaults)
    }

    @discardableResult
    private static func chooseBatch(context: ModelContext, now: Date, defaults: UserDefaults) -> Bool {
        let library = (try? context.fetch(FetchDescriptor<Bookmark>())) ?? []
        let candidates = library.map(item).filter { isCandidate($0, now: now) }
        let shown = Set((defaults.stringArray(forKey: shownKey) ?? []).compactMap(UUID.init(uuidString:)))
        let batch = pickBatch(from: candidates, excluding: shown, day: day(of: now),
                              batch: defaults.integer(forKey: batchKey))
        defaults.set(batch.map(\.uuidString), forKey: idsKey)
        defaults.set((Array(shown) + batch).map(\.uuidString), forKey: shownKey)
        return !batch.isEmpty
    }

    private static func fetchPicks(context: ModelContext, defaults: UserDefaults) -> [Bookmark] {
        let ids = (defaults.stringArray(forKey: idsKey) ?? []).compactMap(UUID.init(uuidString:))
        guard !ids.isEmpty else { return [] }
        let found = (try? context.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        return ids.compactMap { id in found.first { $0.id == id } }
    }

    static func keep(_ bookmark: Bookmark, now: Date = Date()) {
        bookmark.rediscoverKeptDate = now
    }

    static func letGo(_ bookmark: Bookmark) {
        BookmarkBulkActions.setArchived([bookmark], to: true)
    }
}
