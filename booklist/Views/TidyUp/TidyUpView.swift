import SwiftUI
import SwiftData

/// File › Tidy Up…: duplicates and broken links, one tab each. Nothing changes without a click,
/// and every change can be undone (⌘Z) — merges and deletes save at once.
struct TidyUpView: View {
    /// Every bookmark, archived ones included (ContentView's library query).
    let allBookmarks: [Bookmark]

    @Environment(\.dismiss) private var dismiss
    @State private var tab = Tab.duplicates

    enum Tab: String, CaseIterable {
        case duplicates = "Duplicates"
        case brokenLinks = "Broken Links"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Tidy Up")
                    .font(.title2.bold())
                Spacer()
                Picker("Show", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            .padding(20)
            Divider()

            switch tab {
            case .duplicates:  DuplicatesTab(allBookmarks: allBookmarks)
            case .brokenLinks: BrokenLinksTab(allBookmarks: allBookmarks)
            }

            Divider()
            HStack {
                Text("Changes can be undone with ⌘Z.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 640, height: 560)
    }
}

// MARK: - Duplicates

private struct DuplicatesTab: View {
    let allBookmarks: [Bookmark]

    @Environment(\.modelContext) private var modelContext
    /// The copy to keep, per group (keyed by the group's oldest item). Unset = the oldest.
    @State private var keepChoice: [UUID: UUID] = [:]

    var body: some View {
        let groups = duplicateGroups
        if groups.isEmpty {
            ContentUnavailableView(
                "No duplicates found 🎉",
                systemImage: "checkmark.circle",
                description: Text("Every link in your library is saved only once.")
            )
            .frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text(groups.count == 1 ? "1 link is saved more than once." : "\(groups.count) links are saved more than once.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Merge All") { groups.forEach(merge) }
                        .help("Merge every group, keeping the selected copy of each")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(groups, id: \.[0].id) { group in
                            groupView(group)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
            }
        }
    }

    private var duplicateGroups: [[Bookmark]] {
        let byID = Dictionary(allBookmarks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Items in the Trash are on their way out already.
        let entries = allBookmarks.filter { !$0.isTrashed }.map { TidyUp.Entry(id: $0.id, url: $0.url, dateAdded: $0.dateAdded) }
        return TidyUp.duplicateGroups(entries).map { $0.compactMap { byID[$0] } }.filter { $0.count > 1 }
    }

    private func keptID(in group: [Bookmark]) -> UUID {
        keepChoice[group[0].id] ?? group[0].id
    }

    private func merge(_ group: [Bookmark]) {
        let keepID = keptID(in: group)
        guard let keep = group.first(where: { $0.id == keepID }) else { return }
        TidyUp.merge(keep: keep, others: group.filter { $0.id != keepID }, context: modelContext)
        keepChoice[group[0].id] = nil
    }

    private func groupView(_ group: [Bookmark]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(group) { bookmark in
                let isKept = keptID(in: group) == bookmark.id
                Button {
                    keepChoice[group[0].id] = bookmark.id
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: isKept ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(isKept ? Color.accentColor : .secondary)
                        DuplicateCopyRow(bookmark: bookmark)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Keep \(bookmark.title.isEmpty ? bookmark.url : bookmark.title), saved \(bookmark.dateAdded.formatted(date: .abbreviated, time: .omitted))")
                .accessibilityAddTraits(isKept ? .isSelected : [])
            }
            HStack {
                Text("The others' tags and notes are added to the one you keep.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Merge") { merge(group) }
                    .help("Keep the selected copy and fold the others into it")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.background.secondary))
    }
}

/// One saved copy: what it is, where it lives, when it was saved, its note.
private struct DuplicateCopyRow: View {
    let bookmark: Bookmark

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(bookmark.title.isEmpty ? bookmark.url : bookmark.title)
                .fontWeight(.medium)
                .lineLimit(1)
            Text(details)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if let note = bookmark.note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .lineLimit(2)
            }
        }
    }

    private var details: String {
        let place = bookmark.collection.map { FolderTree.path(of: $0) }
            ?? (bookmark.itemType == .wishlistItem ? "Wishlist" : "Inbox")
        var parts = [place, "saved \(bookmark.dateAdded.formatted(date: .abbreviated, time: .omitted))"]
        if bookmark.isArchived { parts.append("archived") }
        if !bookmark.tags.isEmpty { parts.append(bookmark.tags.map(\.name).sorted().joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Broken links

/// The link check's progress and results, kept while the app runs (closing the sheet doesn't
/// stop a check or forget its results; nothing is stored).
@MainActor @Observable
final class LinkCheck {
    static let shared = LinkCheck()

    var total = 0
    var checked = 0
    var isRunning = false
    var hasResults = false
    var goneIDs: [UUID] = []
    var unsureCount = 0
    /// "Keep" — hidden from the results; the link stays as it is.
    var keptIDs: Set<UUID> = []

    @ObservationIgnored private var task: Task<Void, Never>?

    func start(_ links: [(id: UUID, url: URL)]) {
        task?.cancel()
        total = links.count
        checked = 0
        isRunning = true
        task = Task {
            let session = TidyUp.makeSession()
            let results = await TidyUp.checkAll(links, session: session) { count in
                await MainActor.run { LinkCheck.shared.checked = count }
            }
            session.invalidateAndCancel()
            guard !Task.isCancelled else { return }
            goneIDs = links.map(\.id).filter { results[$0] == .gone }
            unsureCount = results.values.filter { $0 == .unsure }.count
            keptIDs = []
            hasResults = true
            isRunning = false
            task = nil
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isRunning = false
    }
}

private struct BrokenLinksTab: View {
    let allBookmarks: [Bookmark]

    @Environment(\.modelContext) private var modelContext
    @State private var check = LinkCheck.shared
    @State private var pendingDelete: Bookmark?
    @AppStorage(Trash.retentionKey) private var trashRetentionDays = Trash.defaultRetentionDays

    var body: some View {
        if check.isRunning {
            VStack(spacing: 12) {
                ProgressView(value: Double(check.checked), total: Double(max(check.total, 1)))
                    .frame(width: 320)
                Text("Checked \(check.checked) of \(check.total)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("Stop") { check.stop() }
            }
            .frame(maxHeight: .infinity)
        } else if check.hasResults {
            results
        } else {
            VStack(spacing: 14) {
                ContentUnavailableView(
                    "Find links that no longer work",
                    systemImage: "link.badge.plus",
                    description: Text("booklist asks each site whether the page is still there, four at a time. Only pages that are clearly gone are listed — sites that are slow or block the check are left alone.")
                )
                .fixedSize(horizontal: false, vertical: true)
                Button("Check \(checkableLinks.count) Links") { check.start(checkableLinks) }
                    .buttonStyle(.borderedProminent)
                    .disabled(checkableLinks.isEmpty)
            }
            .frame(maxHeight: .infinity)
        }
    }

    /// Links (not wishlist items or archived ones) — read on the main actor before checking.
    private var checkableLinks: [(id: UUID, url: URL)] {
        allBookmarks.compactMap { bookmark in
            guard bookmark.itemType == .bookmark, !bookmark.isArchived, !bookmark.isTrashed,
                  let url = URL(string: bookmark.url), let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { return nil }
            return (bookmark.id, url)
        }
    }

    /// Still in the library, not archived or kept since the check.
    private var goneBookmarks: [Bookmark] {
        let byID = Dictionary(allBookmarks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return check.goneIDs
            .filter { !check.keptIDs.contains($0) }
            .compactMap { byID[$0] }
            .filter { !$0.isArchived && !$0.isTrashed }
    }

    private var results: some View {
        let gone = goneBookmarks
        return VStack(spacing: 0) {
            Color.clear.frame(height: 0)
                .confirmationDialog(
                    "Move \u{201C}\(pendingDelete?.title ?? "")\u{201D} to the Trash?",
                    isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                    titleVisibility: .visible,
                    presenting: pendingDelete
                ) { bookmark in
                    Button("Move to Trash", role: .destructive) {
                        BookmarkBulkActions.moveToTrash([bookmark], context: modelContext)
                    }
                    .keyboardShortcut(.defaultAction)
                    Button("Cancel", role: .cancel) {}
                } message: { _ in
                    Text("You can restore it from the Trash. " + Trash.retentionDescription(days: trashRetentionDays))
                }
            HStack {
                Text(summary(goneCount: gone.count))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Check Again") { check.start(checkableLinks) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            if gone.isEmpty {
                ContentUnavailableView("No broken links 🎉", systemImage: "checkmark.circle")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(gone) { bookmark in
                            BrokenLinkRow(bookmark: bookmark) {
                                check.keptIDs.insert(bookmark.id)
                            } delete: {
                                pendingDelete = bookmark
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
            }
        }
    }

    private func summary(goneCount: Int) -> String {
        let gone = goneCount == 1 ? "1 link looks gone." : "\(goneCount) links look gone."
        guard check.unsureCount > 0 else { return gone }
        let unsure = check.unsureCount == 1 ? "1 site" : "\(check.unsureCount) sites"
        return gone + " \(unsure) didn't answer clearly and were left alone."
    }
}

private struct BrokenLinkRow: View {
    let bookmark: Bookmark
    let keep: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(bookmark.title.isEmpty ? bookmark.url : bookmark.title)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(bookmark.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button("Open") { BookmarkBulkActions.open([bookmark]) }
                .help("See for yourself in your browser")
            Button("Keep", action: keep)
                .help("It's fine — hide it from this list")
            Button("Let Go") { BookmarkBulkActions.setArchived([bookmark], to: true) }
                .help("Move it to the Archive — nothing is deleted")
            Button("Delete", role: .destructive, action: delete)
        }
        .controlSize(.small)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(.background.secondary))
    }
}
