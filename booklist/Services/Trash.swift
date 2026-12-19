import Foundation
import SwiftData

/// Deleted items wait in the Trash (`Bookmark.deletedDate`) and are removed for good once they've
/// been there longer than the user's setting (Settings › Library). Checked at launch.
enum Trash {
    nonisolated static let retentionKey = "trashRetentionDays"
    /// 0 = never empty automatically.
    nonisolated static let defaultRetentionDays = 30
    nonisolated static let retentionChoices = [7, 30, 90, 0]

    nonisolated static func retentionDays(defaults: UserDefaults = .standard) -> Int {
        defaults.object(forKey: retentionKey) == nil ? defaultRetentionDays : defaults.integer(forKey: retentionKey)
    }

    /// True once an item deleted at `deletedDate` has been in the Trash longer than `days`.
    nonisolated static func isExpired(deletedDate: Date, days: Int, now: Date) -> Bool {
        days > 0 && deletedDate <= now.addingTimeInterval(-Double(days) * 86_400)
    }

    /// "Deleted for good after 30 days" — for dialogs and the Trash view.
    nonisolated static func retentionDescription(days: Int) -> String {
        days > 0 ? "They're deleted for good after \(days) days in the Trash."
                 : "They stay in the Trash until you empty it."
    }

    /// Deletes for good everything that has been in the Trash longer than the setting.
    /// Returns how many items were removed.
    @discardableResult
    static func emptyExpired(context: ModelContext, days: Int = retentionDays(), now: Date = Date()) -> Int {
        guard days > 0 else { return 0 }
        let trashed = (try? context.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { $0.deletedDate != nil }))) ?? []
        let expired = trashed.filter { bookmark in
            bookmark.deletedDate.map { isExpired(deletedDate: $0, days: days, now: now) } ?? false
        }
        guard !expired.isEmpty else { return 0 }
        expired.forEach { context.delete($0) }
        try? context.save()
        return expired.count
    }
}

/// Every delete in the content area asks first: views put the items here, and ContentAreaView
/// shows the confirmation. A shared object (not a closure in the environment) so the cards
/// reading it aren't redrawn whenever the content area is.
@MainActor @Observable
final class TrashRequest {
    var pending: [Bookmark] = []

    func ask(_ bookmarks: [Bookmark]) {
        guard !bookmarks.isEmpty else { return }
        pending = bookmarks
    }
}
