import SwiftUI

/// Read-only detail panel for wishlist items, shown where bookmarks show the reader: photo gallery,
/// title (opens the product page), price, tags, description and the full note.
struct ItemPreviewView: View {
    let bookmark: Bookmark
    let onClose: () -> Void
    let onEdit: () -> Void

    @AppStorage("cardFontName") private var cardFontName = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let photos = Self.photos(selected: bookmark.selectedImageURL, candidates: bookmark.imageURLs)
                    if !photos.isEmpty {
                        PhotoCarousel(urls: photos).id(bookmark.id)
                    }
                    titleButton
                    if let price = bookmark.price, !price.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(price)
                                .font(.title2.weight(.semibold))
                            if let from = bookmark.priceDropFrom {
                                Text("was \(from)")
                                    .strikethrough()
                                    .foregroundStyle(.secondary)
                                if let drop = PriceWatch.dropLabel(from: from, to: price) {
                                    Text(drop).foregroundStyle(.green).fontWeight(.semibold)
                                }
                            }
                            Spacer()
                            PriceWatchMenuButton(targets: [bookmark])
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    if !bookmark.tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(bookmark.tags.sorted { $0.name < $1.name }) { tag in
                                Text("#\(tag.name)")
                                    .font(.caption)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Color(hex: tag.color).opacity(0.12), in: Capsule())
                                    .foregroundStyle(Color(hex: tag.color))
                            }
                        }
                    }
                    if let description = bookmark.pageDescription, !description.isEmpty {
                        Text(description)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    noteSection
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        }
        .background(.background)
    }

    /// The chosen photo first, then the page's other photos, without duplicates.
    static func photos(selected: String?, candidates: [String]) -> [URL] {
        var seen = Set<String>()
        return ([selected].compactMap { $0 } + candidates)
            .filter { seen.insert($0).inserted }
            .compactMap(URL.init(string:))
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close preview")

            Spacer()

            if let site = WishlistSites.site(of: bookmark.url) {
                Text(site)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: onEdit) {
                Image(systemName: "slider.horizontal.3")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Edit")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Sections

    private var titleButton: some View {
        Button { BookmarkBulkActions.open([bookmark]) } label: {
            Text("\(bookmark.title) \(Text(Image(systemName: "arrow.up.right")).font(.callout))")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help("Open in browser")
    }

    @ViewBuilder
    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Note", systemImage: "note.text")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let note = bookmark.note, !note.isEmpty {
                // The whole note, no line limit — this panel is where it gets read in full.
                Text(RichNote.text(note: note, formatted: bookmark.noteFormatted, base: noteFont))
                    .font(noteFont)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Button("Add a note…", action: onEdit)
                    .buttonStyle(.link)
                    .font(.callout)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private var noteFont: Font {
        cardFontName.isEmpty ? .system(size: 15) : .custom(cardFontName, size: 15)
    }
}

/// One photo at a time with previous/next arrows and a thumbnail strip.
private struct PhotoCarousel: View {
    let urls: [URL]

    @State private var index = 0
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5))
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                } else if failed {
                    Label("Photo unavailable", systemImage: "photo")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    ProgressView().controlSize(.small)
                }
                if urls.count > 1 { arrows }
            }
            .frame(height: 280)
            .overlay(alignment: .bottom) {
                if urls.count > 1 {
                    Text("\(index + 1) / \(urls.count)")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .task(id: index) {
                image = nil
                failed = false
                // Downsampled (never full resolution) — see ImageStore.
                image = await ImageStore.thumbnail(for: urls[index], maxPixelSize: 1200)
                failed = image == nil
            }

            if urls.count > 1 {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 6) {
                            ForEach(urls.indices, id: \.self) { i in
                                Thumbnail(url: urls[i], isCurrent: i == index)
                                    .onTapGesture { index = i }
                                    .id(i)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .frame(height: 52)
                    .onChange(of: index) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
                }
            }
        }
    }

    private var arrows: some View {
        HStack {
            arrowButton("chevron.left", help: "Previous photo") { index = (index - 1 + urls.count) % urls.count }
            Spacer()
            arrowButton("chevron.right", help: "Next photo") { index = (index + 1) % urls.count }
        }
        .padding(8)
    }

    private func arrowButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(.regularMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct Thumbnail: View {
    let url: URL
    let isCurrent: Bool

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5)
            .strokeBorder(isCurrent ? Color.accentColor : .clear, lineWidth: 2))
        .opacity(isCurrent ? 1 : 0.7)
        .contentShape(Rectangle())
        .task { image = await ImageStore.thumbnail(for: url, maxPixelSize: 120) }
    }
}
