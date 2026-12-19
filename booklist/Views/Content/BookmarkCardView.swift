import SwiftUI

/// How the thumbnail image is sized on a card.
enum CardThumbnailStyle {
    /// Crop-to-fill at a fixed height — used in the uniform grid.
    case fill
    /// Scale-to-fit at natural aspect ratio — used in masonry so cards have different heights.
    case fit
}

/// A single bookmark card used in masonry and grid layouts.
struct BookmarkCardView: View {
    let bookmark: Bookmark
    let onOpen: () -> Void
    /// Deletes the given bookmarks — just this card from the hover button, the whole selection from the context menu.
    let onDelete: ([Bookmark]) -> Void
    let onManage: () -> Void
    /// Called when the user wants to open the reader view. nil = reader not available (wishlist items).
    var onRead: (() -> Void)? = nil
    var thumbnailStyle: CardThumbnailStyle = .fill
    /// Whether this card is part of the current selection.
    var isSelected: Bool = false
    /// The full set of selected IDs — used to build the multi-item drag payload.
    var selectedIDs: Set<UUID> = []
    /// Called on tap. First Bool = ⌘ held, second = ⇧ held.
    var onSelect: (Bool, Bool) -> Void = { _, _ in }
    /// The bookmarks to export when "Share" is chosen from the context menu.
    /// If this card is part of a selection, callers pass all selected bookmarks.
    var shareBookmarks: [Bookmark] = []
    /// Show the "not in a folder" dot. Only useful where filed and unfiled items are mixed (the All view).
    var showsUnfiledDot: Bool = false
    /// The folder being viewed, if any: its part of the folder line is shown as its icon.
    var viewedFolderID: UUID? = nil
    /// Offered in the context menu's "Move to Folder" / "Tags" submenus.
    var folders: [Folder] = []
    var tags: [Tag] = []
    /// Masonry: the height the layout gave this card. The image fills what the text leaves, so the
    /// card never changes height when its image arrives (that made the lazy columns re-lay out
    /// over and over, and froze the app while many images loaded).
    var fixedHeight: CGFloat? = nil

    @State private var isHovered         = false
    @State private var thumbnailImage: NSImage?
    /// Width ÷ height of the last loaded image. Kept after the image is released off-screen
    /// so the card keeps its height and the masonry layout doesn't jump.
    @State private var thumbnailAspect: CGFloat?
    @State private var isOnScreen = false

    @AppStorage("showTitleOnCards")   private var showTitleOnCards   = true
    @AppStorage("showDateOnCards")    private var showDateOnCards    = true
    @AppStorage("cardFontDesign")     private var cardFontDesign     = "system"
    @AppStorage("cardFontName")       private var cardFontName       = ""
    @AppStorage("cardTitleSize")      private var cardTitleSize      = 12.0
    @AppStorage("cardNoteSize")       private var cardNoteSize       = 14.0
    @AppStorage("staleDaysThreshold") private var staleDaysThreshold = 90

    private var fontDesign: Font.Design {
        switch cardFontDesign {
        case "rounded":    return .rounded
        case "serif":      return .serif
        case "monospaced": return .monospaced
        default:           return .default
        }
    }

    private func resolvedFont(size: CGFloat) -> Font {
        if !cardFontName.isEmpty {
            return .custom(cardFontName, size: size)
        }
        return .system(size: size, design: fontDesign)
    }

    /// True when a categorised item hasn't been opened within the user-configured threshold.
    private var isStale: Bool {
        guard bookmark.collection != nil else { return false }
        let threshold = Double(staleDaysThreshold) * 86_400
        let reference = bookmark.lastOpenedDate ?? bookmark.dateAdded
        return Date().timeIntervalSince(reference) > threshold
    }

    // Drag payload: all selected IDs when dragging a selected card, just this one otherwise.
    private var dragPayload: BookmarkTransfer {
        isSelected
            ? BookmarkTransfer(ids: Array(selectedIDs))
            : BookmarkTransfer(ids: [bookmark.id])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            thumbnail
                .overlay(alignment: .topLeading) {
                    if bookmark.itemType == .wishlistItem {
                        HStack(spacing: 4) {
                            cornerBadge("cart.fill", color: .accentColor)
                            if bookmark.isFavorite {
                                cornerBadge("heart.fill", color: .pink).help("Favorite")
                            }
                        }
                        .padding(8)
                    } else if bookmark.isUnread {
                        unreadBadge
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if bookmark.itemType == .wishlistItem,
                       let price = bookmark.price, !price.isEmpty {
                        HStack(spacing: 4) {
                            // Price watch: "↓ €12" until the item is opened.
                            if let from = bookmark.priceDropFrom, let drop = PriceWatch.dropLabel(from: from, to: price) {
                                Text(drop)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.green, in: Capsule())
                                    .help("Was \(from) — opening the item clears this")
                            }
                            if bookmark.isPriceWatched {
                                Image(systemName: "eye")
                                    .foregroundStyle(.secondary)
                                    .help("Watching this price")
                            }
                            Text(price)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .padding(8)
                    }
                }
                // Bottom-leading is the one free corner: cart badge is top-left, price bottom-right,
                // status dot top-right, hover actions top-centre.
                .overlay(alignment: .bottomLeading) {
                    if showsSelectionCheck { selectionCheck }
                }
            cardBody
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(height: fixedHeight, alignment: .top)
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        // Base border
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(.separator, lineWidth: 0.5)
        }
        // Selection ring on top of the border
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .shadow(
            color: .black.opacity(isHovered ? 0.14 : 0.06),
            radius: isHovered ? 10 : 4,
            y: isHovered ? 4 : 2
        )
        // Status dot — mutually exclusive states share the same corner position:
        //   Accent = uncategorised (needs to be filed) — only when showsUnfiledDot
        //   Yellow = categorised but not opened in staleDaysThreshold days
        .overlay(alignment: .topTrailing) {
            if bookmark.collection == nil {
                if showsUnfiledDot {
                    statusDot(.accentColor, help: "Not in a folder yet")
                }
            } else if isStale {
                statusDot(.yellow, help: "Not opened in over \(staleDaysThreshold) days")
            }
        }
        .overlay(alignment: .top) {
            if isHovered { hoverOverlay }
        }
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        // Tap selects the card; buttons in the hover overlay consume their own taps.
        .onTapGesture {
            let flags     = NSApp.currentEvent?.modifierFlags ?? []
            let cmdHeld   = flags.contains(.command)
            let shiftHeld = flags.contains(.shift)
            onSelect(cmdHeld, shiftHeld)
        }
        .contextMenu { cardContextMenu }
        .draggable(dragPayload)
    }

    // MARK: - Selection checkmark

    /// Shown on hover and on selected cards, so multi-select works without ⌘/⇧ — like Photos.
    private var showsSelectionCheck: Bool { isHovered || isSelected }

    private var selectionCheck: some View {
        Button {
            onSelect(true, false)   // same as ⌘-click: toggle this card, keep the rest
        } label: {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white, isSelected ? Color.accentColor : .white)
                .background(Circle().fill(.black.opacity(isSelected ? 0 : 0.25)))
                .shadow(color: .black.opacity(0.3), radius: 2)
        }
        .buttonStyle(.plain)
        .padding(8)
        .help(isSelected ? "Deselect" : "Select")
    }

    private func cornerBadge(_ systemImage: String, color: Color) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white)
            .padding(6)
            .background(color, in: Circle())
    }

    /// Top-left of the image (free on links: the cart/heart badges are wishlist-only). A label, not
    /// a dot, so it can't be mistaken for the top-right status dots. Clicking it marks the link read.
    private var unreadBadge: some View {
        Button {
            BookmarkBulkActions.setUnread([bookmark], to: false)
        } label: {
            Text("Unread")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.blue, in: Capsule())
                .shadow(color: .black.opacity(0.2), radius: 1.5)
                .padding(8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Click to mark as read")
        .accessibilityLabel("Unread. Mark as read")
    }

    private func statusDot(_ color: Color, help: String) -> some View {
        Circle()
            .fill(color)
            .frame(width: 9, height: 9)
            .overlay { Circle().stroke(.background, lineWidth: 2) }
            .padding(6)
            .help(help)
    }

    // MARK: - Context menu

    @ViewBuilder
    private var cardContextMenu: some View {
        if let onRead {
            Button(bookmark.itemType == .bookmark ? "Open in Reader" : "Preview") { onRead() }
        }
        Button("Open in Browser") { onOpen() }
        Divider()
        Button("Edit") { onManage() }
        let targets = shareBookmarks.isEmpty ? [bookmark] : shareBookmarks
        FavoriteMenuButton(targets: targets)
        PriceWatchMenuButton(targets: targets)
        ReadStateMenuButton(targets: targets)
        ArchiveMenuButton(targets: targets)
        BookmarkOrganizeMenu(targets: targets, folders: folders, tags: tags)
        let shareTitle = targets.count == 1 ? targets[0].title : "\(targets.count) Items"
        ShareLink(
            item: BookmarksExport(bookmarks: targets, title: shareTitle),
            preview: SharePreview(shareTitle)
        ) {
            Label(targets.count == 1 ? "Share" : "Share \(targets.count) Items",
                  systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(deleteLabel(targets), role: .destructive) {
            onDelete(targets)
        }
    }

    // MARK: - Thumbnail

    @ViewBuilder
    private var thumbnail: some View {
        Group {
            if let image = thumbnailImage {
                switch thumbnailStyle {
                case .fill:
                    FilledImage(image: image).frame(height: 160)
                case .fit where fixedHeight != nil:
                    FilledImage(image: image)
                case .fit:
                    Image(nsImage: image).resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 500)
                        .clipped()
                }
            } else if bookmark.selectedImageURL != nil, fixedHeight != nil {
                Rectangle().fill(.quaternary)
            } else if bookmark.selectedImageURL != nil, let aspect = thumbnailAspect {
                // Image released while off-screen — hold its exact size.
                Rectangle().fill(.quaternary)
                    .aspectRatio(aspect, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: thumbnailStyle == .fill ? 160 : 500)
            } else {
                placeholderImage
            }
        }
        // Hard cap so a wide image can never overflow the card at narrow column widths.
        .frame(maxWidth: .infinity, maxHeight: thumbnailMaxHeight)
        .clipped()
        .onScrollVisibilityChange(threshold: 0.01) { isOnScreen = $0 }
        // nil while off-screen, which releases the decoded image; lazy stacks keep the cards
        // the user has scrolled past, so without this memory would grow with scrolling.
        .task(id: isOnScreen ? bookmark.selectedImageURL : nil) { await loadThumbnail() }
    }

    private var thumbnailMaxHeight: CGFloat {
        if thumbnailStyle == .fill { return 160 }
        return fixedHeight == nil ? 500 : .infinity
    }

    /// Loads the card image downsampled to card size (cached), instead of decoding it at full resolution.
    private func loadThumbnail() async {
        guard isOnScreen,
              let urlString = bookmark.selectedImageURL,
              let url = URL(string: urlString) else {
            thumbnailImage = nil
            return
        }
        let image = await ImageStore.thumbnail(for: url, maxPixelSize: 800)
        guard !Task.isCancelled else { return }
        thumbnailImage = image
        if let image, image.size.height > 0 {
            thumbnailAspect = image.size.width / image.size.height
        }
    }

    private var placeholderImage: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let favURLStr = bookmark.faviconURL,
               let favURL = URL(string: favURLStr) {
                FaviconImage(url: favURL, size: 28) {
                    placeholderIcon
                }
            } else {
                placeholderIcon
            }
        }
        .frame(minHeight: fixedHeight == nil ? 100 : 0, maxHeight: fixedHeight == nil ? 100 : .infinity)
    }

    private var placeholderIcon: some View {
        Image(systemName: "link")
            .font(.title2)
            .foregroundStyle(.tertiary)
    }

    // MARK: - Card body

    private var visibleNote: String? {
        guard let note = bookmark.note, !note.isEmpty else { return nil }
        return note
    }

    /// Where the item lives — its folder path, or the sidebar item that lists it when unfiled —
    /// so a parent folder's view shows what's already in a subfolder and a move is visible.
    /// Inside a folder, that folder (and everything above it) is its icon: "[icon] › Shoes", or
    /// just the icon for items directly in it.
    @ViewBuilder
    private var folderLine: some View {
        if let folder = bookmark.collection {
            let chain = FolderTree.chain(of: folder)
            let fullPath = chain.map(\.name).joined(separator: " › ")
            if let viewed = chain.firstIndex(where: { $0.id == viewedFolderID }) {
                let rest = chain[(viewed + 1)...].map(\.name)
                HStack(spacing: 3) {
                    iconView(chain[viewed].icon.isEmpty ? "folder" : chain[viewed].icon, size: 10,
                             color: Color(nsColor: .tertiaryLabelColor))
                    if !rest.isEmpty { folderText("› " + rest.joined(separator: " › ")) }
                }
                .help(fullPath)
            } else {
                folderText(fullPath).help(fullPath)
            }
        } else {
            folderText(bookmark.itemType == .wishlistItem ? "Wishlist" : "Inbox")
        }
    }

    /// One line (MasonryEstimate counts it); long paths keep both ends readable.
    private func folderText(_ text: String) -> some View {
        Text(text)
            .font(resolvedFont(size: 10))
            .foregroundStyle(.tertiary)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private var cardBody: some View {
        VStack(alignment: .leading, spacing: 5) {
            if showTitleOnCards {
                Text(bookmark.title)
                    .font(resolvedFont(size: cardTitleSize))
                    .fontWeight(.medium)
                    .lineLimit(2)
            }

            if let note = visibleNote {
                if showTitleOnCards {
                    // Height (1 pt + padding + the extra stack spacing) is MasonryEstimate.titleNoteGap.
                    Divider().padding(.vertical, 3)
                }
                Text(RichNote.text(note: note, formatted: bookmark.noteFormatted,
                                   base: resolvedFont(size: cardNoteSize)))
                    .font(resolvedFont(size: cardNoteSize))
                    // Brighter than .secondary — the note is what the user saved the link for.
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(5)
            }

            if showDateOnCards {
                Text(bookmark.dateAdded.formatted(date: .abbreviated, time: .omitted))
                    .font(resolvedFont(size: 10))
                    .foregroundStyle(.tertiary)
            }

            folderLine
        }
        .padding(10)
    }

    // MARK: - Hover overlay

    private struct HoverAction {
        let icon: String
        let label: String
        var color: Color = .primary
        let action: () -> Void
    }

    private var hoverActions: [HoverAction] {
        var actions: [HoverAction] = []
        if let onRead {
            let isBookmark = bookmark.itemType == .bookmark
            actions.append(HoverAction(icon: isBookmark ? "eyeglasses" : "eye",
                                       label: isBookmark ? "Reader view" : "Preview", action: onRead))
        }
        if bookmark.itemType == .wishlistItem {
            let isFavorite = bookmark.isFavorite
            actions.append(HoverAction(icon: isFavorite ? "heart.fill" : "heart",
                                       label: isFavorite ? "Remove from Favorites" : "Add to Favorites",
                                       color: .pink) {
                BookmarkBulkActions.setFavorite([bookmark], to: !isFavorite)
            })
        }
        actions.append(HoverAction(icon: "arrow.up.right.square", label: "Open", action: onOpen))
        actions.append(HoverAction(icon: "slider.horizontal.3", label: "Edit", action: onManage))
        if bookmark.isTrashed {
            actions.append(HoverAction(icon: "arrow.uturn.backward", label: "Restore") {
                BookmarkBulkActions.restoreFromTrash([bookmark])
            })
            actions.append(HoverAction(icon: "trash", label: "Delete Immediately", color: .red) { onDelete([bookmark]) })
        } else {
            let isArchived = bookmark.isArchived
            actions.append(HoverAction(icon: isArchived ? "arrow.uturn.backward" : "archivebox",
                                       label: isArchived ? "Bring back" : "Archive (not deleted)") {
                BookmarkBulkActions.setArchived([bookmark], to: !isArchived)
            })
            actions.append(HoverAction(icon: "trash", label: "Move to Trash", color: .red) { onDelete([bookmark]) })
        }
        return actions
    }

    /// Centred at the top of the card. ViewThatFits picks the largest layout that fits the card's
    /// width, so the bar never spills outside narrow cards (5 columns / small windows).
    private var hoverOverlay: some View {
        let actions = hoverActions
        let firstRow = (actions.count + 1) / 2
        return ViewThatFits(in: .horizontal) {
            hoverBar(inset: 8) { actionRow(actions, size: 32, spacing: 6) }
            hoverBar(inset: 5) { actionRow(actions, size: 26, spacing: 4) }
            hoverBar(inset: 5) {
                VStack(spacing: 4) {
                    actionRow(Array(actions.prefix(firstRow)), size: 26, spacing: 4)
                    actionRow(Array(actions.dropFirst(firstRow)), size: 26, spacing: 4)
                }
            }
        }
    }

    private func hoverBar(inset: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(inset)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(inset)
    }

    private func actionRow(_ actions: [HoverAction], size: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(actions.indices, id: \.self) { index in
                actionButton(actions[index], size: size)
            }
        }
    }

    private func actionButton(_ item: HoverAction, size: CGFloat) -> some View {
        Button(action: item.action) {
            Image(systemName: item.icon)
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(item.color)
                .frame(width: size, height: size)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(item.label)
    }
}

/// An image that fills exactly the space it's offered, cropped — and never asks for more.
/// A `.fill` image laid out directly reports the size it fills to, which is wider than the space
/// when the image is taller than its slot: masonry cards grew sideways and overlapped their
/// neighbour (depending on image shape and card size). Here a clear shape takes the space and the
/// image is drawn over it.
struct FilledImage: View {
    let image: NSImage

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            .clipped()
    }
}

/// A site icon, loaded through `ImageStore.thumbnail`: cached for the session (and a dead link is
/// remembered), so rows and cards scrolling back into view don't download and decode it again —
/// `AsyncImage` did, for every list row on every scroll.
struct FaviconImage<Placeholder: View>: View {
    let url: URL
    var size: CGFloat = 16
    @ViewBuilder let placeholder: Placeholder
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            // Twice the point size, for Retina.
            image = await ImageStore.thumbnail(for: url, maxPixelSize: Int(size * 2))
        }
    }
}
