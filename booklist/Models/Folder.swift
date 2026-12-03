import Foundation
import SwiftData

/// A user-created container for bookmarks. Folders can be nested infinitely.
/// Note: named Folder (not Collection) to avoid conflict with Swift's Collection protocol.
@Model
final class Folder {
    var id: UUID
    var name: String
    var icon: String    // emoji (e.g. "🎵") or SF Symbol name (e.g. "music.note")
    var color: String   // hex string, e.g. "#FF6B6B"
    var sortOrder: Int

    /// nil = this is a top-level folder.
    var parent: Folder?

    /// Nullify so children's parent becomes nil on deletion.
    /// FolderRowView handles recursive deletion manually to avoid cascade-while-observed crashes.
    @Relationship(deleteRule: .nullify, inverse: \Folder.parent)
    var children: [Folder]

    /// When this folder is deleted, bookmarks move to Inbox (collection becomes nil).
    @Relationship(deleteRule: .nullify, inverse: \Bookmark.collection)
    var bookmarks: [Bookmark]

    /// Returns children sorted by sortOrder, or nil if this folder has no children.
    /// Used by OutlineGroup / recursive FolderRowView to determine leaf vs. parent nodes.
    var childrenIfAny: [Folder]? {
        let sorted = children.sorted { $0.sortOrder < $1.sortOrder }
        return sorted.isEmpty ? nil : sorted
    }

    init(
        name: String,
        icon: String = "folder",
        color: String = "#8B8B8B",
        sortOrder: Int = 0,
        parent: Folder? = nil
    ) {
        self.id = UUID()
        self.name = name
        self.icon = icon
        self.color = color
        self.sortOrder = sortOrder
        self.parent = parent
        self.children = []
        self.bookmarks = []
    }
}

// MARK: - Cycle-safe folder tree traversal

/// Module-internal helpers for traversing the folder hierarchy.
/// All methods carry a `seen` set so corrupt data with circular parent
/// references terminates safely instead of stack-overflowing.
enum FolderTree {

    /// Returns the set of IDs for `rootID` and all its descendants.
    static func subtreeIDs(
        rootID: UUID,
        in folders: [Folder],
        seen: Set<UUID> = []
    ) -> Set<UUID> {
        guard !seen.contains(rootID) else { return [] }
        var result: Set<UUID> = [rootID]
        let nextSeen = seen.union([rootID])
        for folder in folders where folder.parent?.id == rootID {
            result.formUnion(subtreeIDs(rootID: folder.id, in: folders, seen: nextSeen))
        }
        return result
    }

    /// Returns true when `targetID` equals `ancestorID` or is a descendant of it.
    static func contains(
        targetID: UUID,
        in ancestorID: UUID,
        folders: [Folder],
        seen: Set<UUID> = []
    ) -> Bool {
        guard !seen.contains(ancestorID) else { return false }
        if ancestorID == targetID { return true }
        let nextSeen = seen.union([ancestorID])
        return folders
            .filter { $0.parent?.id == ancestorID }
            .contains { contains(targetID: targetID, in: $0.id, folders: folders, seen: nextSeen) }
    }

    /// Whether `folder` can be moved into `target` (nil = top level): not into itself or one of
    /// its own descendants (that would create a cycle), and not where it already is.
    static func canMove(_ folder: Folder, into target: Folder?, folders: [Folder]) -> Bool {
        if folder.parent?.id == target?.id { return false }
        guard let target else { return true }
        return !contains(targetID: target.id, in: folder.id, folders: folders)
    }

    /// Re-parents `folder` under `target` (nil = top level), placing it last among its new
    /// siblings. Returns false (and changes nothing) when the move isn't allowed.
    @discardableResult
    static func move(_ folder: Folder, into target: Folder?, folders: [Folder]) -> Bool {
        guard canMove(folder, into: target, folders: folders) else { return false }
        let lastOrder = folders
            .filter { $0.parent?.id == target?.id && $0.id != folder.id }
            .map(\.sortOrder)
            .max() ?? -1
        folder.parent = target
        folder.sortOrder = lastOrder + 1
        return true
    }

    /// Whether `folder` can be placed right before/after `target`, as its sibling — not next
    /// to itself, and not next to one of its own descendants (that would make it its own ancestor).
    static func canPlace(_ folder: Folder, besides target: Folder, folders: [Folder]) -> Bool {
        target.id != folder.id && !contains(targetID: target.id, in: folder.id, folders: folders)
    }

    /// Places `folder` directly before or after `target`, under `target`'s parent (reordering if
    /// they're already siblings), and renumbers that level's sortOrder. Returns false if not allowed.
    @discardableResult
    static func place(_ folder: Folder, besides target: Folder, after: Bool, folders: [Folder]) -> Bool {
        guard canPlace(folder, besides: target, folders: folders) else { return false }
        let parent = target.parent
        var siblings = folders
            .filter { $0.parent?.id == parent?.id && $0.id != folder.id }
            .sorted { $0.sortOrder < $1.sortOrder }
        guard let index = siblings.firstIndex(where: { $0.id == target.id }) else { return false }
        siblings.insert(folder, at: after ? index + 1 : index)
        folder.parent = parent
        for (order, sibling) in siblings.enumerated() { sibling.sortOrder = order }
        return true
    }

    // MARK: Organize mode (buttons instead of drag & drop)

    /// `folder` and its siblings (same parent), by sortOrder.
    static func siblings(of folder: Folder, folders: [Folder]) -> [Folder] {
        folders.filter { $0.parent?.id == folder.parent?.id }.sorted { $0.sortOrder < $1.sortOrder }
    }

    /// Whether `folder` can move one place up (`offset` -1) or down (+1) among its siblings.
    static func canShift(_ folder: Folder, by offset: Int, folders: [Folder]) -> Bool {
        let level = siblings(of: folder, folders: folders)
        guard let index = level.firstIndex(where: { $0.id == folder.id }) else { return false }
        return level.indices.contains(index + offset)
    }

    /// Moves `folder` one place up (-1) or down (+1) among its siblings, renumbering that level.
    @discardableResult
    static func shift(_ folder: Folder, by offset: Int, folders: [Folder]) -> Bool {
        guard canShift(folder, by: offset, folders: folders) else { return false }
        var level = siblings(of: folder, folders: folders)
        guard let index = level.firstIndex(where: { $0.id == folder.id }) else { return false }
        level.swapAt(index, index + offset)
        for (order, sibling) in level.enumerated() { sibling.sortOrder = order }
        return true
    }

    /// Makes a nested `folder` top-level, right after the top-level folder it was inside — so it
    /// stays near where it was instead of jumping to the end of the list.
    @discardableResult
    static func moveToTopLevel(_ folder: Folder, folders: [Folder]) -> Bool {
        guard folder.parent != nil else { return false }
        var root = folder
        var seen: Set<UUID> = [folder.id]
        while let parent = root.parent, !seen.contains(parent.id) {
            seen.insert(parent.id)
            root = parent
        }
        return place(folder, besides: root, after: true, folders: folders)
    }

    /// All folders in tree order with their nesting depth (0 = top level) — the organize list.
    static func outline(_ folders: [Folder]) -> [(folder: Folder, depth: Int)] {
        flattened(folders).map { entry in
            var depth = 0
            var current = entry.folder
            var seen: Set<UUID> = [current.id]
            while let parent = current.parent, !seen.contains(parent.id) {
                seen.insert(parent.id)
                depth += 1
                current = parent
            }
            return (entry.folder, depth)
        }
    }

    /// The folder and its parents, top level first: Clothes, Shoes.
    static func chain(of folder: Folder) -> [Folder] {
        var chain = [folder]
        var seen: Set<UUID> = [folder.id]
        var current = folder
        while let parent = current.parent, !seen.contains(parent.id) {
            seen.insert(parent.id)
            chain.append(parent)
            current = parent
        }
        return chain.reversed()
    }

    /// "Clothes › Shoes" — the folder with its parents (same format as `flattened`).
    static func path(of folder: Folder) -> String {
        chain(of: folder).map(\.name).joined(separator: " › ")
    }

    /// All folders in depth-first tree order (siblings by sortOrder), each with a
    /// "Parent › Child" path label — for folder picker menus.
    static func flattened(_ folders: [Folder]) -> [(folder: Folder, path: String)] {
        var result: [(folder: Folder, path: String)] = []
        // Grouped once: `parent` is a relationship read, and filtering every folder at every level
        // made this folders² reads — ~95 ms per library change with 80 folders while the edit panel
        // (which lists folders) is open.
        let childrenByParent = Dictionary(grouping: folders) { $0.parent?.id }
        func walk(parentID: UUID?, prefix: String, seen: Set<UUID>) {
            let siblings = (childrenByParent[parentID] ?? [])
                .filter { !seen.contains($0.id) }
                .sorted { $0.sortOrder < $1.sortOrder }
            for folder in siblings {
                let path = prefix.isEmpty ? folder.name : "\(prefix) › \(folder.name)"
                result.append((folder, path))
                walk(parentID: folder.id, prefix: path, seen: seen.union([folder.id]))
            }
        }
        walk(parentID: nil, prefix: "", seen: [])
        return result
    }
}
