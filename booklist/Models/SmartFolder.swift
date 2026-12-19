import Foundation
import SwiftData

/// A saved search in the sidebar (1.8): it fills itself from its `SmartFilter`, items are never
/// put in it by hand. Deleting one never touches the items it shows.
@Model
final class SmartFolder {
    var id: UUID
    var name: String
    /// JSON of a `SmartFilter` — one blob, so new filters never need a data model change.
    var filterData: Data
    var sortOrder: Int
    var createdAt: Date

    init(name: String, filter: SmartFilter, sortOrder: Int = 0) {
        self.id = UUID()
        self.name = name
        self.filterData = filter.data
        self.sortOrder = sortOrder
        self.createdAt = Date()
    }

    var filter: SmartFilter {
        get { SmartFilter(data: filterData) }
        set { filterData = newValue.data }
    }
}

/// Settings for smart folders.
enum SmartFolders {
    /// Settings › Library: off hides the sidebar section and the Save button (folders are kept).
    nonisolated static let enabledKey = "smartFoldersEnabled"
    /// The sidebar section's disclosure state; collapsed until opened (or a folder is saved).
    nonisolated static let expandedKey = "smartFoldersExpanded"

    /// A name to start from when saving: the search, else the first filter that describes it.
    @MainActor
    static func suggestedName(for filter: SmartFilter, tags: [Tag], currencySymbol: String) -> String {
        if !filter.search.isEmpty { return filter.search }
        if let tag = tags.first(where: { filter.tagIDs.contains($0.id) }) { return "#\(tag.name)" }
        if let host = filter.host { return host }
        if let price = filter.priceUnder { return "Under \(currencySymbol)\(price)" }
        if let notOpened = filter.notOpened { return notOpened.title }
        if filter.unreadOnly { return "Unread" }
        if filter.priceDropsOnly { return "Price dropped" }
        if filter.favoritesOnly { return "Favorites" }
        return "Smart Folder"
    }
}
