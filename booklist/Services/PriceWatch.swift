import Foundation
import SwiftData

/// Price watch (1.7): notices when a wishlist item gets cheaper. Off by default (Settings).
///
/// Only items the user chose to watch (`Bookmark.priceWatchedDate`), at most `limit` at a time.
/// Guard rails: only while the app runs; one request at a time, `spacing` apart, never the same
/// shop twice within `sameShopGap`; each item every 5 days. A lower price has to be seen twice
/// (the second time the next day) before it counts; increases are ignored. AliExpress isn't
/// checked: its prices only appear after JavaScript runs.
nonisolated enum PriceWatch {
    static let enabledKey = "priceWatchEnabled"
    /// Minimum drop in percent; 0 = any drop.
    static let thresholdKey = "priceWatchThreshold"
    static let defaultThreshold = 5
    /// Most items watched at once: keeps the requests few and the feature calm.
    static let limit = 50
    static let thresholdChoices = [0, 5, 10, 20]

    static let checkEvery: TimeInterval = 5 * 86_400
    static let confirmAfter: TimeInterval = 86_400
    static let spacing: Duration = .seconds(20)
    static let sameShopGap: TimeInterval = 120

    static func threshold(defaults: UserDefaults = .standard) -> Int {
        defaults.object(forKey: thresholdKey) == nil ? defaultThreshold : defaults.integer(forKey: thresholdKey)
    }

    // MARK: - Reading prices

    /// The number in a price, whatever its style: "EUR 12.29", "€517,95", "14,98€", "1.299,00 €",
    /// "$1,299.00", "€1.299". When both separators appear the last one is the decimal point; a
    /// single separator followed by exactly three digits groups thousands, otherwise it's decimal.
    static func value(of text: String) -> Decimal? {
        guard let amount = PriceFormatter.amount(in: text) else { return nil }
        let digitsAndSeparators = amount.filter { $0.isNumber || $0 == "," || $0 == "." }
        let separators = digitsAndSeparators.filter { $0 == "," || $0 == "." }
        var decimalSeparator: Character?
        if let last = separators.last {
            let kinds = Set(separators)
            let digitsAfter = digitsAndSeparators.split(separator: last, omittingEmptySubsequences: false).last?.count ?? 0
            if kinds.count == 2 {
                decimalSeparator = last
            } else if separators.count == 1 && digitsAfter != 3 {
                decimalSeparator = last
            }
        }
        var plain = ""
        for character in digitsAndSeparators {
            if character.isNumber { plain.append(character) }
            else if character == decimalSeparator { plain.append(".") }
        }
        return Decimal(string: plain, locale: Locale(identifier: "en_US_POSIX"))
    }

    // MARK: - Rules

    /// Links that can be checked with a plain request (not AliExpress — see the type comment).
    static func isWatchable(url: String) -> Bool {
        guard let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = parsed.host?.lowercased() else { return false }
        return !host.contains("aliexpress")
    }

    /// When an item is next due: 5 days after its last check, or the next day while a drop
    /// waits to be confirmed. Never checked = due now.
    static func dueDate(checked: Date?, pending: Bool) -> Date {
        guard let checked else { return .distantPast }
        return checked.addingTimeInterval(pending ? confirmAfter : checkEvery)
    }

    enum Outcome: Equatable {
        /// Same, higher, or too small a drop: nothing to show (a waiting drop is forgotten).
        case noDrop
        /// Lower for the first time: check again tomorrow.
        case firstSighting
        /// Lower again: the drop counts.
        case confirmed
        /// Either price couldn't be read as a number.
        case unreadable
    }

    static func evaluate(saved: String, current: String, pendingDrop: Bool, thresholdPercent: Int) -> Outcome {
        guard let old = value(of: saved), let new = value(of: current), old > 0 else { return .unreadable }
        guard new < old else { return .noDrop }
        let percent = (old - new) / old * 100
        guard percent >= Decimal(thresholdPercent) else { return .noDrop }
        return pendingDrop ? .confirmed : .firstSighting
    }

    /// "↓ €12" — how much cheaper, in the item's own price style (symbol taken from the price).
    static func dropLabel(from old: String, to new: String) -> String? {
        guard let before = value(of: old), let after = value(of: new), after < before else { return nil }
        let difference = before - after
        let rounded = NSDecimalNumber(decimal: difference).doubleValue
        let number = rounded >= 10 ? String(format: "%.0f", rounded.rounded())
                                   : String(format: "%.2f", rounded)
        // Stored prices are "symbol + amount" ("€18", "CA$9.99").
        let symbol = String(new.prefix { !$0.isNumber }).trimmingCharacters(in: .whitespaces)
        return "↓ \(symbol)\(number)"
    }
}

// MARK: - Choosing what to watch

@MainActor
extension PriceWatch {
    /// Wishlist items with a price on a page that can be checked.
    static func canWatch(_ bookmark: Bookmark) -> Bool {
        bookmark.itemType == .wishlistItem && bookmark.price != nil && isWatchable(url: bookmark.url)
    }

    /// Watched items first, then the rest; each group keeps its order (the view's sort).
    static func watchedFirst(_ bookmarks: [Bookmark]) -> [Bookmark] {
        let watched = bookmarks.map(\.isPriceWatched)   // each SwiftData property read once
        return zip(bookmarks, watched).filter { $0.1 }.map(\.0) + zip(bookmarks, watched).filter { !$0.1 }.map(\.0)
    }

    /// Watched items still in use (archived and trashed ones aren't checked, so they don't count).
    static func watchedCount(context: ModelContext) -> Int {
        let watched = (try? context.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { $0.priceWatchedDate != nil }))) ?? []
        return watched.filter { !$0.isArchived && !$0.isTrashed }.count
    }

    /// Starts or stops watching. Starting fails (returns false) once `limit` items are watched.
    @discardableResult
    static func setWatched(_ bookmark: Bookmark, to watched: Bool, context: ModelContext, now: Date = Date()) -> Bool {
        guard watched != bookmark.isPriceWatched else { return true }
        if watched {
            guard canWatch(bookmark), watchedCount(context: context) < limit else { return false }
            bookmark.priceWatchedDate = now
            // Something worth watching is something you want: it joins Favorites (and stays there
            // if the watch is stopped later).
            bookmark.isFavorite = true
            // Checked soon after it's chosen, not 5 days after some old check.
            bookmark.priceCheckedDate = nil
        } else {
            stopWatching(bookmark)
        }
        return true
    }

    /// Off the watchlist. Also used when an item is archived or trashed: letting it go ends the
    /// watch, and bringing it back doesn't restart it. A drop already found stays visible until opened.
    static func stopWatching(_ bookmark: Bookmark) {
        bookmark.priceWatchedDate = nil
        bookmark.priceDropPending = nil
    }

    /// Brings libraries from before these rules in line, once per launch (cheap: a fetch of the
    /// watched items only): watched items are favorites; archived or trashed ones aren't watched.
    static func applyRules(context: ModelContext) {
        let watched = (try? context.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { $0.priceWatchedDate != nil }))) ?? []
        guard !watched.isEmpty else { return }
        for bookmark in watched {
            if bookmark.isArchived || bookmark.isTrashed {
                stopWatching(bookmark)
            } else if bookmark.itemType == .wishlistItem && !bookmark.isFavorite {
                bookmark.isFavorite = true
            }
        }
        try? context.save()
    }
}

// MARK: - Applying a reading

@MainActor
extension PriceWatch {
    /// Records one reading of the page's price on `bookmark`.
    static func apply(reading: String?, to bookmark: Bookmark, now: Date = Date(),
                      thresholdPercent: Int, currencySymbol: String) {
        bookmark.priceCheckedDate = now
        guard let reading, let saved = bookmark.price else { return }
        switch evaluate(saved: saved, current: reading, pendingDrop: bookmark.priceDropPending != nil,
                        thresholdPercent: thresholdPercent) {
        case .noDrop:
            bookmark.priceDropPending = nil
        case .firstSighting:
            bookmark.priceDropPending = PriceFormatter.normalized(reading, symbol: currencySymbol)
        case .confirmed:
            // A second drop keeps the original price, so the badge shows the whole saving.
            bookmark.priceDropFrom = bookmark.priceDropFrom ?? saved
            bookmark.price = PriceFormatter.normalized(reading, symbol: currencySymbol)
            bookmark.priceDropPending = nil
        case .unreadable:
            break
        }
    }
}

// MARK: - Checking in the background

/// Runs for the app's lifetime; idles while price watch is off. Works in its own ModelContext
/// so price updates never land in the window's undo stack.
@MainActor
final class PriceWatcher {
    static let shared = PriceWatcher()
    private var task: Task<Void, Never>?

    func start(container: ModelContainer, defaults: UserDefaults = .standard) {
        guard task == nil else { return }
        task = Task(priority: .background) {
            let context = ModelContext(container)
            var queue: [(id: UUID, host: String)] = []
            var lastRequest: [String: Date] = [:]
            while !Task.isCancelled {
                guard defaults.bool(forKey: PriceWatch.enabledKey) else {
                    queue = []
                    try? await Task.sleep(for: .seconds(60))
                    continue
                }
                if queue.isEmpty { queue = Self.dueItems(context: context) }
                guard !queue.isEmpty else {
                    try? await Task.sleep(for: .seconds(15 * 60))
                    continue
                }
                // The first due item whose shop wasn't asked a moment ago.
                let now = Date()
                guard let index = queue.firstIndex(where: {
                    (lastRequest[$0.host] ?? .distantPast) < now.addingTimeInterval(-PriceWatch.sameShopGap)
                }) else {
                    try? await Task.sleep(for: PriceWatch.spacing)
                    continue
                }
                let next = queue.remove(at: index)
                lastRequest[next.host] = now
                let id = next.id
                guard let bookmark = try? context.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { $0.id == id })).first,
                      bookmark.priceCheckedDate.map({ PriceWatch.dueDate(checked: $0, pending: bookmark.priceDropPending != nil) <= now }) ?? true
                else { continue }
                let url = bookmark.url
                let reading = try? await MetadataFetcher.fetch(urlString: url).price
                guard !Task.isCancelled, defaults.bool(forKey: PriceWatch.enabledKey), bookmark.isAlive else { continue }
                PriceWatch.apply(reading: reading, to: bookmark, thresholdPercent: PriceWatch.threshold(defaults: defaults),
                                 currencySymbol: PriceFormatter.symbol(forCurrency: defaults.string(forKey: "preferredCurrency")
                                                                       ?? Locale.current.currency?.identifier ?? "USD"))
                try? context.save()
                #if DEBUG
                if LaunchMode.isUITesting {
                    NSLog("PROFILE pricewatch checked %@ -> %@", next.host, reading ?? "no price")
                }
                #endif
                try? await Task.sleep(for: PriceWatch.spacing)
            }
        }
    }

    /// Watched wishlist items with a price, active, checkable and due — oldest check first.
    static func dueItems(context: ModelContext, now: Date = Date()) -> [(id: UUID, host: String)] {
        let wishlist = (try? context.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { $0.priceWatchedDate != nil }))) ?? []
        return wishlist
            .filter { bookmark in
                bookmark.isPriceWatched && bookmark.itemType == .wishlistItem && bookmark.price != nil && !bookmark.isArchived
                    && !bookmark.isTrashed && PriceWatch.isWatchable(url: bookmark.url)
            }
            .map { (bookmark: $0, due: PriceWatch.dueDate(checked: $0.priceCheckedDate, pending: $0.priceDropPending != nil)) }
            .filter { $0.due <= now }
            .sorted { $0.due < $1.due }
            .map { (id: $0.bookmark.id, host: URL(string: $0.bookmark.url)?.host?.lowercased() ?? "") }
    }
}
