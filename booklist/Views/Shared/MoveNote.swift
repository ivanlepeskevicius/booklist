import SwiftUI
import SwiftData

/// After a move, a short "Moved 3 items to Clothes · Undo" note at the bottom of the window —
/// so a move is noticed (items moved inside a folder's view don't disappear) without asking
/// for confirmation every time. Every bookmark move goes through `move(_:to:)`.
/// Shared (one main window) rather than an environment value: sidebar List rows on macOS don't
/// reliably receive environment values.
@MainActor @Observable
final class MoveNote {
    static let shared = MoveNote()

    struct Note: Identifiable {
        let id = UUID()
        var icon = "folder"
        let message: String
        /// nil = a plain message (e.g. the price-watch limit), no Undo button.
        let undo: (() -> Void)?
    }

    var current: Note?

    /// A short message in the same place, without Undo.
    func show(_ message: String, icon: String) {
        current = Note(icon: icon, message: message, undo: nil)
    }

    /// Moves (like `BookmarkBulkActions.move`: also unarchives and restores from the Trash) and
    /// shows the note. Nothing is shown when nothing changed.
    func move(_ bookmarks: [Bookmark], to folder: Folder?) {
        let before = bookmarks.map { (bookmark: $0, folder: $0.collection, archived: $0.archivedDate, deleted: $0.deletedDate) }
        let changed = before.filter { $0.folder?.id != folder?.id || $0.archived != nil || $0.deleted != nil }
        BookmarkBulkActions.move(bookmarks, to: folder)
        guard !changed.isEmpty else { return }
        current = Note(message: Self.message(count: changed.count, title: changed[0].bookmark.title,
                                             destination: Self.destinationName(folder, for: bookmarks))) {
            // Put each item back where it was, as it was — unless it was deleted in the meantime.
            let alive = changed.filter(\.bookmark.isAlive)
            let byFolder = Dictionary(grouping: alive) { $0.folder?.id }
            for group in byFolder.values {
                let previous = group[0].folder.flatMap { $0.isDeleted || $0.modelContext == nil ? nil : $0 }
                BookmarkBulkActions.move(group.map(\.bookmark), to: previous)
            }
            for entry in alive {
                entry.bookmark.archivedDate = entry.archived
                entry.bookmark.deletedDate = entry.deleted
            }
        }
    }

    nonisolated static func message(count: Int, title: String, destination: String) -> String {
        let what = count == 1 ? "\u{201C}\(title)\u{201D}" : "\(count) items"
        return "Moved \(what) to \(destination)"
    }

    /// Unfiled links live in the Inbox, unfiled wishlist items in the Wishlist.
    private static func destinationName(_ folder: Folder?, for bookmarks: [Bookmark]) -> String {
        if let folder { return folder.name }
        return bookmarks.allSatisfy { $0.itemType == .wishlistItem } ? "Wishlist" : "Inbox"
    }
}

/// The note itself: message + Undo, hides itself after a few seconds.
struct MoveNoteView: View {
    @State private var notes = MoveNote.shared

    var body: some View {
        ZStack {
            if let note = notes.current {
                HStack(spacing: 12) {
                    Image(systemName: note.icon)
                        .foregroundStyle(.secondary)
                    Text(note.message)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let undo = note.undo {
                        Button("Undo") {
                            undo()
                            notes.current = nil
                        }
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                    }
                }
                .font(.callout)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(.separator, lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
                .frame(maxWidth: 520)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: note.id) {
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled, notes.current?.id == note.id else { return }
                    notes.current = nil
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: notes.current?.id)
    }
}
