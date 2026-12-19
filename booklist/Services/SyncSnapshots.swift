import Foundation

// Plain Codable structs used by SyncService for JSON snapshot serialisation.
// Explicit nonisolated encode/init(from:) implementations ensure the Codable
// conformances are usable from any concurrency context, preventing Swift 6
// main-actor-isolation warnings that arise from synthesised conformances when
// the surrounding module contains @MainActor @Model types.

struct SyncData: Codable {
    let version:    Int
    let exportedAt: Date
    let folders:    [FolderSnap]
    let tags:       [TagSnap]
    let bookmarks:  [BookmarkSnap]
    /// 1.8+. Missing in older sync files and backups.
    var smartFolders: [SmartFolderSnap] = []

    static let currentVersion = 1

    private enum CodingKeys: String, CodingKey {
        case version, exportedAt, folders, tags, bookmarks, smartFolders
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version,    forKey: .version)
        try c.encode(exportedAt, forKey: .exportedAt)
        try c.encode(folders,    forKey: .folders)
        try c.encode(tags,       forKey: .tags)
        try c.encode(bookmarks,  forKey: .bookmarks)
        if !smartFolders.isEmpty { try c.encode(smartFolders, forKey: .smartFolders) }
    }
}

extension SyncData {
    nonisolated init(from decoder: any Decoder) throws {
        let c    = try decoder.container(keyedBy: CodingKeys.self)
        version    = try c.decode(Int.self,            forKey: .version)
        exportedAt = try c.decode(Date.self,           forKey: .exportedAt)
        folders    = try c.decode([FolderSnap].self,   forKey: .folders)
        tags       = try c.decode([TagSnap].self,      forKey: .tags)
        bookmarks  = try c.decode([BookmarkSnap].self, forKey: .bookmarks)
        smartFolders = try c.decodeIfPresent([SmartFolderSnap].self, forKey: .smartFolders) ?? []
    }
}

/// A smart folder (1.8): its name and saved filter.
struct SmartFolderSnap: Codable {
    let id:        UUID
    let name:      String
    let sortOrder: Int
    let createdAt: Date
    let filter:    SmartFilter

    private enum CodingKeys: String, CodingKey {
        case id, name, sortOrder, createdAt, filter
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id,        forKey: .id)
        try c.encode(name,      forKey: .name)
        try c.encode(sortOrder, forKey: .sortOrder)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(filter,    forKey: .filter)
    }

    nonisolated init(id: UUID, name: String, sortOrder: Int, createdAt: Date, filter: SmartFilter) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.filter = filter
    }

    nonisolated init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id        = try c.decode(UUID.self,   forKey: .id)
        name      = try c.decode(String.self, forKey: .name)
        sortOrder = try c.decodeIfPresent(Int.self,  forKey: .sortOrder) ?? 0
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        filter    = try c.decodeIfPresent(SmartFilter.self, forKey: .filter) ?? SmartFilter()
    }
}

struct FolderSnap: Codable {
    let id:        UUID
    let name:      String
    let icon:      String
    let color:     String
    let sortOrder: Int
    let parentID:  UUID?

    private enum CodingKeys: String, CodingKey {
        case id, name, icon, color, sortOrder, parentID
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id,        forKey: .id)
        try c.encode(name,      forKey: .name)
        try c.encode(icon,      forKey: .icon)
        try c.encode(color,     forKey: .color)
        try c.encode(sortOrder, forKey: .sortOrder)
        try c.encodeIfPresent(parentID, forKey: .parentID)
    }
}

extension FolderSnap {
    nonisolated init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id        = try c.decode(UUID.self,   forKey: .id)
        name      = try c.decode(String.self, forKey: .name)
        icon      = try c.decode(String.self, forKey: .icon)
        color     = try c.decode(String.self, forKey: .color)
        sortOrder = try c.decode(Int.self,    forKey: .sortOrder)
        parentID  = try c.decodeIfPresent(UUID.self, forKey: .parentID)
    }
}

struct TagSnap: Codable {
    let id:    UUID
    let name:  String
    let color: String

    private enum CodingKeys: String, CodingKey {
        case id, name, color
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id,    forKey: .id)
        try c.encode(name,  forKey: .name)
        try c.encode(color, forKey: .color)
    }
}

extension TagSnap {
    nonisolated init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id    = try c.decode(UUID.self,   forKey: .id)
        name  = try c.decode(String.self, forKey: .name)
        color = try c.decode(String.self, forKey: .color)
    }
}

struct BookmarkSnap: Codable {
    let id:              UUID
    let title:           String
    let url:             String
    let pageDescription: String?
    let note:            String?
    var noteFormatted:   Data? = nil
    let faviconURL:      String?
    let imageURLs:       [String]
    let selectedImageURL: String?
    let itemType:        String
    let price:           String?
    let dateAdded:       Date
    let lastOpenedDate:  Date?
    let isPinned:        Bool
    let isRead:          Bool
    let collectionID:    UUID?
    let tagIDs:          [UUID]
    /// 1.5+. Optional so older sync files and backups still decode.
    var archivedDate:       Date? = nil
    var rediscoverKeptDate: Date? = nil
    /// 1.6+ (Trash).
    var deletedDate:        Date? = nil
    /// 1.7+ (price watch).
    var priceWatchedDate:   Date? = nil
    var priceCheckedDate:   Date? = nil
    var priceDropFrom:      String? = nil
    var priceDropPending:   String? = nil

    private enum CodingKeys: String, CodingKey {
        case id, title, url, pageDescription, note, noteFormatted, faviconURL
        case imageURLs, selectedImageURL, itemType, price
        case dateAdded, lastOpenedDate, isPinned, isRead
        case collectionID, tagIDs
        case archivedDate, rediscoverKeptDate, deletedDate
        case priceWatchedDate, priceCheckedDate, priceDropFrom, priceDropPending
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id,              forKey: .id)
        try c.encode(title,           forKey: .title)
        try c.encode(url,             forKey: .url)
        try c.encodeIfPresent(pageDescription,  forKey: .pageDescription)
        try c.encodeIfPresent(note,             forKey: .note)
        try c.encodeIfPresent(noteFormatted,    forKey: .noteFormatted)
        try c.encodeIfPresent(faviconURL,       forKey: .faviconURL)
        try c.encode(imageURLs,       forKey: .imageURLs)
        try c.encodeIfPresent(selectedImageURL, forKey: .selectedImageURL)
        try c.encode(itemType,        forKey: .itemType)
        try c.encodeIfPresent(price,            forKey: .price)
        try c.encode(dateAdded,       forKey: .dateAdded)
        try c.encodeIfPresent(lastOpenedDate,   forKey: .lastOpenedDate)
        try c.encode(isPinned,        forKey: .isPinned)
        try c.encode(isRead,          forKey: .isRead)
        try c.encodeIfPresent(collectionID,     forKey: .collectionID)
        try c.encode(tagIDs,          forKey: .tagIDs)
        try c.encodeIfPresent(archivedDate,       forKey: .archivedDate)
        try c.encodeIfPresent(rediscoverKeptDate, forKey: .rediscoverKeptDate)
        try c.encodeIfPresent(deletedDate,        forKey: .deletedDate)
        try c.encodeIfPresent(priceWatchedDate,   forKey: .priceWatchedDate)
        try c.encodeIfPresent(priceCheckedDate,   forKey: .priceCheckedDate)
        try c.encodeIfPresent(priceDropFrom,      forKey: .priceDropFrom)
        try c.encodeIfPresent(priceDropPending,   forKey: .priceDropPending)
    }
}

extension BookmarkSnap {
    nonisolated init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id              = try c.decode(UUID.self,     forKey: .id)
        title           = try c.decode(String.self,   forKey: .title)
        url             = try c.decode(String.self,   forKey: .url)
        pageDescription = try c.decodeIfPresent(String.self, forKey: .pageDescription)
        note            = try c.decodeIfPresent(String.self, forKey: .note)
        noteFormatted   = try c.decodeIfPresent(Data.self,   forKey: .noteFormatted)
        faviconURL      = try c.decodeIfPresent(String.self, forKey: .faviconURL)
        imageURLs       = try c.decode([String].self, forKey: .imageURLs)
        selectedImageURL = try c.decodeIfPresent(String.self, forKey: .selectedImageURL)
        itemType        = try c.decode(String.self,   forKey: .itemType)
        price           = try c.decodeIfPresent(String.self, forKey: .price)
        dateAdded       = try c.decode(Date.self,     forKey: .dateAdded)
        lastOpenedDate  = try c.decodeIfPresent(Date.self, forKey: .lastOpenedDate)
        isPinned        = try c.decode(Bool.self,     forKey: .isPinned)
        isRead          = try c.decode(Bool.self,     forKey: .isRead)
        collectionID    = try c.decodeIfPresent(UUID.self, forKey: .collectionID)
        tagIDs          = try c.decode([UUID].self,   forKey: .tagIDs)
        archivedDate       = try c.decodeIfPresent(Date.self, forKey: .archivedDate)
        rediscoverKeptDate = try c.decodeIfPresent(Date.self, forKey: .rediscoverKeptDate)
        deletedDate        = try c.decodeIfPresent(Date.self, forKey: .deletedDate)
        priceWatchedDate   = try c.decodeIfPresent(Date.self,   forKey: .priceWatchedDate)
        priceCheckedDate   = try c.decodeIfPresent(Date.self,   forKey: .priceCheckedDate)
        priceDropFrom      = try c.decodeIfPresent(String.self, forKey: .priceDropFrom)
        priceDropPending   = try c.decodeIfPresent(String.self, forKey: .priceDropPending)
    }
}
