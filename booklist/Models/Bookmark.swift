import Foundation
import SwiftData

/// Whether a saved item is a regular bookmark or a wishlist/shopping item.
enum ItemType: String, Codable {
    case bookmark
    case wishlistItem
}

@Model
final class Bookmark {
    var id: UUID
    var title: String
    var url: String

    /// Auto-fetched meta description from the page (site-provided summary).
    var pageDescription: String?

    /// User's personal note explaining why they saved this.
    var note: String?

    /// The note with its formatting (bold, links…), encoded by `RichNote`. Only used while its
    /// text still matches `note` — anything that sets `note` alone falls back to plain text.
    var noteFormatted: Data?

    var faviconURL: String?

    /// All candidate image URLs fetched from the page (OG image, etc.).
    var imageURLs: [String]

    /// The image the user chose to represent this bookmark.
    var selectedImageURL: String?

    var itemType: ItemType
    var price: String?      // only used for .wishlistItem

    var dateAdded: Date
    /// Set to the current date each time the user opens this link in a browser.
    /// nil means the link has never been opened after saving.
    var lastOpenedDate: Date?

    /// Sort proxy — returns lastOpenedDate or .distantPast so TableColumn can use a key path comparator.
    var lastOpenedDateForSorting: Date { lastOpenedDate ?? .distantPast }

    /// Sort proxy for the Tags column — first tag name alphabetically, empty string for untagged items.
    var tagSortKey: String { tags.min { $0.name < $1.name }?.name ?? "" }

    /// False once the bookmark has been deleted. Views holding on to a bookmark (e.g. the
    /// reader panel) must check this — reading a deleted model's properties can crash.
    var isAlive: Bool { !isDeleted && modelContext != nil }
    var isPinned: Bool
    var isRead: Bool

    /// Only wishlist items can be favorites. Stored in `isPinned` — a field the model had from the
    /// start but no screen used — so favorites needed no data model change. Turning an item into
    /// a bookmark hides the flag; it comes back if the item becomes a wishlist item again.
    var isFavorite: Bool {
        get { isPinned && itemType == .wishlistItem }
        set { isPinned = newValue }
    }

    /// The folder this bookmark belongs to. nil = lives in Inbox.
    var collection: Folder?

    var tags: [Tag]

    init(
        title: String,
        url: String,
        pageDescription: String? = nil,
        note: String? = nil,
        faviconURL: String? = nil,
        imageURLs: [String] = [],
        selectedImageURL: String? = nil,
        itemType: ItemType = .bookmark,
        price: String? = nil,
        collection: Folder? = nil,
        tags: [Tag] = []
    ) {
        self.id = UUID()
        self.title = title
        self.url = url
        self.pageDescription = pageDescription
        self.note = note
        self.faviconURL = faviconURL
        self.imageURLs = imageURLs
        self.selectedImageURL = selectedImageURL
        self.itemType = itemType
        self.price = price
        self.collection = collection
        self.tags = tags
        self.dateAdded = Date()
        self.isPinned = false
        self.isRead = false
    }
}

/// Learns from the library which sites the user saves wishlist items from (no separate list
/// to store or sync): the most recent item saved from a site decides the default for the next.
nonisolated enum WishlistSites {
    /// The host without a leading "www." / "m." — exact otherwise, so the Apple Store
    /// (www.apple.com) and Apple's docs (developer.apple.com) stay separate.
    static func site(of urlString: String) -> String? {
        guard var host = URL(string: urlString)?.host?.lowercased(), !host.isEmpty else { return nil }
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) {
            host = String(host.dropFirst(prefix.count))
        }
        return host
    }

    /// True when the newest saved item from the same site is a wishlist item. Saving a blog
    /// post from a shop as a bookmark therefore switches that site's default back off.
    static func lastChoiceWasWishlist(
        for urlString: String,
        savedItems: [(url: String, isWishlist: Bool, dateAdded: Date)]
    ) -> Bool {
        guard let site = site(of: urlString) else { return false }
        return savedItems
            .filter { self.site(of: $0.url) == site }
            .max { $0.dateAdded < $1.dateAdded }?
            .isWishlist ?? false
    }
}
