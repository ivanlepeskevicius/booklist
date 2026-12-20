import Foundation

/// Everything a view can be filtered by: where (Inbox, Wishlist, a folder…), search text, tags and
/// the filter chips. The content area filters with it, and a smart folder (1.8) is just a saved
/// one. Stored as JSON, every field optional when decoding, so filters added later never need a
/// data model change and older smart folders still open.
nonisolated struct SmartFilter: Codable, Hashable {
    enum Scope: Codable, Hashable {
        case inbox, favorites, wishlist, all
        case folder(UUID)
    }

    /// "Not opened" filter.
    enum NotOpened: String, Codable, CaseIterable {
        case never, days30, days90

        var title: String {
            switch self {
            case .never:  "Never opened"
            case .days30: "Not opened in 30 days"
            case .days90: "Not opened in 90 days"
            }
        }

        /// Never-opened items match every choice.
        func matches(lastOpened: Date?, now: Date) -> Bool {
            guard let lastOpened else { return true }
            switch self {
            case .never:  return false
            case .days30: return lastOpened < now.addingTimeInterval(-30 * 86_400)
            case .days90: return lastOpened < now.addingTimeInterval(-90 * 86_400)
            }
        }
    }

    var scope: Scope = .all
    var search = ""
    var tagIDs: Set<UUID> = []
    var favoritesOnly = false
    var unreadOnly = false
    var priceDropsOnly = false
    /// Only items on the price watchlist (the "Watched" chip in Favorites).
    var watchedOnly = false
    /// Wishlist items whose price is below this (links and unreadable prices don't match).
    var priceUnder: Decimal?
    var notOpened: NotOpened?
    /// Links from this site only, without "www." (`SmartFilter.host(of:)`).
    var host: String?

    init(scope: Scope = .all, search: String = "", tagIDs: Set<UUID> = [], favoritesOnly: Bool = false,
         unreadOnly: Bool = false, priceDropsOnly: Bool = false, watchedOnly: Bool = false,
         priceUnder: Decimal? = nil, notOpened: NotOpened? = nil, host: String? = nil) {
        self.scope = scope
        self.search = search
        self.tagIDs = tagIDs
        self.favoritesOnly = favoritesOnly
        self.unreadOnly = unreadOnly
        self.priceDropsOnly = priceDropsOnly
        self.watchedOnly = watchedOnly
        self.priceUnder = priceUnder
        self.notOpened = notOpened
        self.host = host
    }

    private enum CodingKeys: String, CodingKey {
        case scope, search, tagIDs, favoritesOnly, unreadOnly, priceDropsOnly, watchedOnly, priceUnder, notOpened, host
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scope          = (try? c.decodeIfPresent(Scope.self, forKey: .scope)) ?? .all
        search         = try c.decodeIfPresent(String.self, forKey: .search) ?? ""
        tagIDs         = try c.decodeIfPresent(Set<UUID>.self, forKey: .tagIDs) ?? []
        favoritesOnly  = try c.decodeIfPresent(Bool.self, forKey: .favoritesOnly) ?? false
        unreadOnly     = try c.decodeIfPresent(Bool.self, forKey: .unreadOnly) ?? false
        priceDropsOnly = try c.decodeIfPresent(Bool.self, forKey: .priceDropsOnly) ?? false
        watchedOnly    = try c.decodeIfPresent(Bool.self, forKey: .watchedOnly) ?? false
        priceUnder     = try c.decodeIfPresent(Decimal.self, forKey: .priceUnder)
        // An unknown choice from a newer version is dropped rather than failing the whole filter.
        notOpened      = (try? c.decodeIfPresent(NotOpened.self, forKey: .notOpened)) ?? nil
        host           = try c.decodeIfPresent(String.self, forKey: .host)
    }

    /// Whether anything beyond the scope narrows the view.
    var hasFilters: Bool {
        !search.isEmpty || !tagIDs.isEmpty || favoritesOnly || unreadOnly || priceDropsOnly || watchedOnly
            || priceUnder != nil || notOpened != nil || host != nil
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    init(data: Data) {
        self = (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    /// "ikea.com" for "https://www.ikea.com/es/…".
    static func host(of url: String) -> String? {
        guard let host = URL(string: url)?.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

// MARK: - Matching

@MainActor
extension SmartFilter {
    /// Whether `bookmark` passes every filter (the scope is applied by the caller, which knows
    /// the folder tree). Tags match if the item has any selected tag; search looks at title, note,
    /// description, URL and tag names ("#" optional).
    func matches(_ bookmark: Bookmark, now: Date) -> Bool {
        if favoritesOnly && !bookmark.isFavorite { return false }
        if unreadOnly && !bookmark.isUnread { return false }
        if priceDropsOnly && !bookmark.hasPriceDrop { return false }
        if watchedOnly && !bookmark.isPriceWatched { return false }
        if !tagIDs.isEmpty && !bookmark.tags.contains(where: { tagIDs.contains($0.id) }) { return false }
        if let priceUnder {
            guard bookmark.itemType == .wishlistItem, let price = bookmark.price,
                  let value = PriceWatch.value(of: price), value < priceUnder else { return false }
        }
        if let notOpened, !notOpened.matches(lastOpened: bookmark.lastOpenedDate, now: now) { return false }
        if let host, Self.host(of: bookmark.url) != host { return false }
        if !search.isEmpty {
            let q = search.lowercased()
            let tagQuery = q.hasPrefix("#") ? String(q.dropFirst()) : q
            let found = bookmark.title.lowercased().contains(q)
                || (bookmark.note?.lowercased().contains(q) == true)
                || (bookmark.pageDescription?.lowercased().contains(q) == true)
                || bookmark.url.lowercased().contains(q)
                || (!tagQuery.isEmpty && bookmark.tags.contains { $0.name.lowercased().contains(tagQuery) })
            if !found { return false }
        }
        return true
    }
}

// MARK: - Sidebar

nonisolated extension SmartFilter.Scope {
    /// The scope for a sidebar item; nil for views a smart folder can't be saved from.
    init?(_ selection: SidebarSelection) {
        switch selection {
        case .inbox:          self = .inbox
        case .favorites:      self = .favorites
        case .wishlist:       self = .wishlist
        case .all:            self = .all
        case .folder(let id): self = .folder(id)
        case .archive, .rediscover, .trash, .smartFolder: return nil
        }
    }

    var selection: SidebarSelection {
        switch self {
        case .inbox:          .inbox
        case .favorites:      .favorites
        case .wishlist:       .wishlist
        case .all:            .all
        case .folder(let id): .folder(id)
        }
    }
}
