import SwiftUI
import SwiftData

struct SidebarView: View {
    @Binding var selection: SidebarSelection?
    /// Owned by ContentView's single library query (see there) — not queried here.
    let allBookmarks: [Bookmark]
    @Query(sort: \Folder.sortOrder) private var allFolders: [Folder]
    @Query(sort: \SmartFolder.sortOrder) private var smartFolders: [SmartFolder]
    @AppStorage(SmartFolders.enabledKey) private var smartFoldersEnabled = true
    @AppStorage(SmartFolders.expandedKey) private var smartFoldersExpanded = false
    @State private var smartFolderToRename: SmartFolder?
    @State private var renameText = ""

    @Environment(\.modelContext) private var modelContext

    // Toolbar / new root folder
    @State private var showingAddFolder = false

    // Context menu — Add Subfolder
    @State private var isAddingSubfolder    = false
    @State private var addSubfolderParentID: UUID? = nil

    // Context menu — Rename
    @State private var folderToEdit: Folder? = nil

    // Context menu — Delete
    @State private var folderToDelete: Folder? = nil
    @State private var showingDeleteConfirm = false

    /// Organize mode: every folder listed with move/nest buttons instead of relying on drag & drop.
    @State private var isOrganizing = false

    // Drop target state for the Inbox row
    @State private var isInboxDropTargeted = false
    @State private var libraryDropZone: FolderDropZone?

    // Counts leave archived and trashed items out: letting something go takes it off your plate.
    private var inboxCount: Int {
        allBookmarks.filter { $0.collection == nil && $0.itemType == .bookmark && !$0.isArchived && !$0.isTrashed }.count
    }

    private var wishlistCount: Int {
        allBookmarks.filter { $0.collection == nil && $0.itemType == .wishlistItem && !$0.isArchived && !$0.isTrashed }.count
    }

    private var folderItemCounts: [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for bookmark in allBookmarks where !bookmark.isArchived && !bookmark.isTrashed {
            if let id = bookmark.collection?.id { counts[id, default: 0] += 1 }
        }
        return counts
    }

    private var rootFolders: [Folder] {
        allFolders.filter { $0.parent == nil }
    }

    private func deleteSmartFolder(_ smart: SmartFolder) {
        // Only the saved search goes; the items it showed are untouched.
        if selection == .smartFolder(smart.id) { selection = .inbox }
        modelContext.delete(smart)
        try? modelContext.save()
    }

    var body: some View {
        List(selection: $selection) {
            Label("Inbox", systemImage: "tray")
                .badge(inboxCount)
                .tag(SidebarSelection.inbox)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .dropDestination(for: BookmarkTransfer.self) { items, _ in
                    assignBookmarks(ids: items.flatMap { $0.ids }, to: nil)
                    return true
                } isTargeted: { isInboxDropTargeted = $0 }
                .overlay {
                    if isInboxDropTargeted {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                }

            // No count badge: Inbox and Wishlist count items still to file; favorites aren't a to-do.
            Label("Favorites", systemImage: "heart")
                .tag(SidebarSelection.favorites)

            Label("Wishlist", systemImage: "cart")
                .badge(wishlistCount)
                .tag(SidebarSelection.wishlist)

            Label("All", systemImage: "square.stack")
                .tag(SidebarSelection.all)

            // No count on purpose: Rediscover is an invitation, not a to-do.
            Label("Rediscover", systemImage: "sparkles")
                .tag(SidebarSelection.rediscover)

            // No count: the Archive isn't a to-do either.
            Label("Archive", systemImage: "archivebox")
                .tag(SidebarSelection.archive)

            // No count: what's in the Trash is already dealt with.
            Label("Trash", systemImage: "trash")
                .tag(SidebarSelection.trash)

            if smartFoldersEnabled && !smartFolders.isEmpty {
                // Saved searches; collapsed until opened. No counts: they aren't to-dos.
                Section(isExpanded: $smartFoldersExpanded) {
                    ForEach(smartFolders) { smart in
                        Label(smart.name, systemImage: "folder.badge.gearshape")
                            .tag(SidebarSelection.smartFolder(smart.id))
                            .help("Shows whatever matches its filters — change them and click Update to save")
                    }
                } header: {
                    Text("Smart Folders")
                }
            }

            Section {
                HStack {
                    Button {
                        showingAddFolder = true
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    if !allFolders.isEmpty || isOrganizing {
                        Button(isOrganizing ? "Done" : "Organize") {
                            // Leaving Organize starts fresh from Inbox: testers found the folder they
                            // had open before organizing still highlighted, as if it were part of the result.
                            if isOrganizing, case .folder = selection { selection = .inbox }
                            withAnimation(.easeInOut(duration: 0.15)) { isOrganizing.toggle() }
                        }
                        .buttonStyle(.borderless)
                        .font(.callout.weight(isOrganizing ? .semibold : .regular))
                        .help(isOrganizing ? "Finish organizing folders"
                                           : "Reorder and nest folders with buttons instead of dragging")
                    }
                }
                .selectionDisabled()

                if isOrganizing {
                    // Not selectable or draggable here, so organizing never opens or drops a folder by accident.
                    ForEach(FolderTree.outline(allFolders), id: \.folder.id) { entry in
                        FolderOrganizeRow(folder: entry.folder, depth: entry.depth, allFolders: allFolders)
                            .selectionDisabled()
                    }
                } else {
                    // Reordering and nesting are both handled by FolderRowView's drag & drop.
                    let itemCounts = folderItemCounts
                    ForEach(rootFolders) { folder in
                        FolderRowView(folder: folder, allFolders: allFolders, itemCounts: itemCounts, selection: $selection)
                    }
                }
            } header: {
                // Dropping a folder on the "Library" header makes it top-level (placed last).
                // (Organize lives in the New Folder row: controls in a sidebar section header are
                // merged into one text and can't be reached with VoiceOver.)
                Text("Library")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onDrop(of: [.folderTransfer], delegate: FolderDropDelegate(
                        target: nil, allFolders: allFolders, rowHeight: 0, zone: $libraryDropZone
                    ))
                    .folderDropIndicator(libraryDropZone)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        // Context menus identified by row tag — correctly distinguishes nested folders.
        .contextMenu(forSelectionType: SidebarSelection.self) { selections in
            if selections.count == 1,
               case .folder(let id) = selections.first,
               let folder = allFolders.first(where: { $0.id == id }) {

                Button {
                    addSubfolderParentID = folder.id
                    isAddingSubfolder = true
                } label: {
                    Label("Add Subfolder", systemImage: "folder.badge.plus")
                }

                if folder.parent != nil {
                    Button {
                        FolderTree.move(folder, into: nil, folders: allFolders)
                    } label: {
                        Label("Promote to Library", systemImage: "arrow.up.to.line")
                    }
                }

                // Full paths in sidebar order, so same-named subfolders are distinguishable.
                let moveTargets = FolderTree.flattened(allFolders)
                    .filter { FolderTree.canMove(folder, into: $0.folder, folders: allFolders) }
                if !moveTargets.isEmpty {
                    Menu {
                        ForEach(moveTargets, id: \.folder.id) { target in
                            Button(target.path) {
                                FolderTree.move(folder, into: target.folder, folders: allFolders)
                            }
                        }
                    } label: {
                        Label("Move into…", systemImage: "folder")
                    }
                }

                Divider()

                let folderBookmarks = allBookmarks.filter { $0.collection?.id == folder.id && !$0.isArchived && !$0.isTrashed }
                if !folderBookmarks.isEmpty {
                    ShareLink(
                        item: BookmarksExport(bookmarks: folderBookmarks, title: folder.name),
                        preview: SharePreview(folder.name)
                    ) {
                        Label("Share Folder", systemImage: "square.and.arrow.up")
                    }
                }

                Divider()

                Button {
                    folderToEdit = folder
                } label: {
                    Label("Rename", systemImage: "pencil")
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { isOrganizing = true }
                } label: {
                    Label("Organize Folders…", systemImage: "arrow.up.arrow.down")
                }

                Button(role: .destructive) {
                    folderToDelete = folder
                    showingDeleteConfirm = true
                } label: {
                    Label("Delete Folder", systemImage: "trash")
                }
            }
            if selections.count == 1,
               case .smartFolder(let id) = selections.first,
               let smart = smartFolders.first(where: { $0.id == id }) {
                Button {
                    renameText = smart.name
                    smartFolderToRename = smart
                } label: {
                    Label("Rename…", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    deleteSmartFolder(smart)
                } label: {
                    Label("Delete Smart Folder", systemImage: "trash")
                }
            }
        } primaryAction: { _ in }
        .alert("Rename Smart Folder", isPresented: Binding(
            get: { smartFolderToRename != nil },
            set: { if !$0 { smartFolderToRename = nil } }
        )) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if let smart = smartFolderToRename, !name.isEmpty {
                    smart.name = name
                    try? modelContext.save()
                }
                smartFolderToRename = nil
            }
            Button("Cancel", role: .cancel) { smartFolderToRename = nil }
        }
        // Turning smart folders off (Settings) leaves the one that was open.
        .onChange(of: smartFoldersEnabled) {
            if !smartFoldersEnabled, case .smartFolder = selection { selection = .inbox }
        }
        .sheet(isPresented: $showingAddFolder) {
            FolderFormView(mode: .add(parentID: nil))
        }
        .sheet(isPresented: $isAddingSubfolder) {
            FolderFormView(mode: .add(parentID: addSubfolderParentID))
        }
        .sheet(item: $folderToEdit) { folder in
            FolderFormView(mode: .edit(folder))
        }
        .confirmationDialog(
            "Delete \"\(folderToDelete?.name ?? "")\"?",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let folder = folderToDelete { deleteFolder(folder) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This folder and all its subfolders will be removed. Bookmarks will move to Inbox.")
        }
    }

    // MARK: - Bookmark assignment

    private func assignBookmarks(ids: [UUID], to folderID: UUID?) {
        let targetFolder = folderID.flatMap { id in allFolders.first { $0.id == id } }
        let idSet = Set(ids)
        // Like every move, this also brings items back from the Archive or Trash.
        MoveNote.shared.move(allBookmarks.filter { idSet.contains($0.id) }, to: targetFolder)
    }

    // MARK: - Folder deletion

    private func deleteFolder(_ folder: Folder) {
        if case .folder(let id) = selection, subtreeContains(id: id, parentID: folder.id) {
            selection = .inbox
        }
        deleteSubtree(folderID: folder.id)
    }

    private func deleteSubtree(folderID: UUID, seen: Set<UUID> = []) {
        guard !seen.contains(folderID) else { return }
        let nextSeen = seen.union([folderID])
        let directChildren = allFolders.filter { $0.parent?.id == folderID }
        for child in directChildren { deleteSubtree(folderID: child.id, seen: nextSeen) }
        if let target = allFolders.first(where: { $0.id == folderID }) {
            modelContext.delete(target)
        }
    }

    private func subtreeContains(id: UUID, parentID: UUID) -> Bool {
        FolderTree.contains(targetID: id, in: parentID, folders: allFolders)
    }
}
