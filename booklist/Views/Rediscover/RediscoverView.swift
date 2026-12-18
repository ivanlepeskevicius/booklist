import SwiftUI
import SwiftData

/// Sidebar › Rediscover: today's forgotten items — three links and three wishlist items — each
/// with Open · Keep · Let go, and "Show More" for a fresh batch whenever you feel like it.
/// No counts, streaks or "you missed a day" — it's there when you feel like it.
struct RediscoverView: View {
    @Environment(\.modelContext) private var modelContext
    /// Changed by "Show More" — reading it here redraws the view with the new batch.
    @AppStorage(Rediscover.batchKey) private var batch = 0

    var body: some View {
        // The body reads the picks' properties, so opening, keeping or letting one go redraws it.
        let picks = Rediscover.todaysPicks(context: modelContext)
        let pending = picks.filter { !Rediscover.isDone(Rediscover.item($0), today: Date()) }
        let links = pending.filter { $0.itemType == .bookmark }
        let wishlist = pending.filter { $0.itemType == .wishlistItem }
        let ranOut = batch > 0 && picks.isEmpty

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Rediscover")
                        .font(.largeTitle.bold())
                    Text("A few things you saved a while ago. Take a look, keep them, or let them go.")
                        .foregroundStyle(.secondary)
                }

                if ranOut {
                    ContentUnavailableView(
                        "You've seen everything for today 🌱",
                        systemImage: "checkmark.circle",
                        description: Text("Nothing else has been waiting long enough. Come back tomorrow.")
                    )
                    .padding(.top, 40)
                } else if picks.isEmpty {
                    ContentUnavailableView(
                        "Nothing to rediscover yet",
                        systemImage: "sparkles",
                        description: Text("Links and wishlist items you saved more than two weeks ago and haven't opened in a while show up here, three of each a day.")
                    )
                    .padding(.top, 40)
                } else if pending.isEmpty {
                    ContentUnavailableView(
                        "That's all for today 🌱",
                        systemImage: "checkmark.circle",
                        description: Text("Come back tomorrow — or see a few more now.")
                    )
                    .padding(.top, 40)
                } else {
                    section("Links", items: links)
                    section("Wishlist", items: wishlist)
                }

                if !ranOut && !picks.isEmpty {
                    HStack {
                        Spacer()
                        Button("Show More") {
                            withAnimation { Rediscover.showMore(context: modelContext) }
                        }
                        .controlSize(.large)
                        .help("A fresh batch: three more links and three more wishlist items")
                        Spacer()
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
            .animation(.easeOut(duration: 0.25), value: pending.map(\.id))
        }
    }

    @ViewBuilder
    private func section(_ title: String, items: [Bookmark]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(items) { bookmark in
                    RediscoverRow(bookmark: bookmark)
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
        }
    }
}

/// One pick: what it is, when it was saved, why (the note), and the three choices.
struct RediscoverRow: View {
    let bookmark: Bookmark
    /// The Inbox strip's one-line version.
    var compact = false

    @State private var image: NSImage?

    var body: some View {
        HStack(alignment: compact ? .center : .top, spacing: 14) {
            thumbnail
            VStack(alignment: .leading, spacing: compact ? 2 : 6) {
                Text(bookmark.title.isEmpty ? bookmark.url : bookmark.title)
                    .font(compact ? .callout.weight(.semibold) : .headline)
                    .lineLimit(compact ? 1 : 2)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !compact, let note = bookmark.note, !note.isEmpty {
                    Text(note)
                        .font(.callout)
                        .lineLimit(3)
                }
                if !compact { actions.padding(.top, 4) }
            }
            if compact {
                Spacer(minLength: 8)
                actions
            }
        }
        .padding(compact ? 0 : 14)
        .background {
            if !compact { RoundedRectangle(cornerRadius: 10).fill(.background.secondary) }
        }
        .task(id: bookmark.selectedImageURL) {
            guard let string = bookmark.selectedImageURL, let url = URL(string: string) else { image = nil; return }
            image = await ImageStore.thumbnail(for: url, maxPixelSize: 200)
        }
    }

    private var subtitle: String {
        let site = URL(string: bookmark.url)?.host?.replacingOccurrences(of: "www.", with: "") ?? bookmark.url
        let price = bookmark.itemType == .wishlistItem ? bookmark.price.map { "\($0) · " } ?? "" : ""
        return "\(price)\(site) · saved \(bookmark.dateAdded.formatted(.relative(presentation: .named)))"
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button("Open") { BookmarkBulkActions.open([bookmark]) }
                .buttonStyle(.borderedProminent)
                .help("Open in your browser")
            Button("Keep") { Rediscover.keep(bookmark) }
                .help("Keep it — Rediscover won't bring it up again for two months")
            Button("Let Go") { Rediscover.letGo(bookmark) }
                .help("Move it to the Archive — nothing is deleted")
        }
        .controlSize(compact ? .small : .regular)
    }

    private var thumbnail: some View {
        let side: CGFloat = compact ? 32 : 72
        return ZStack {
            RoundedRectangle(cornerRadius: 6).fill(.quaternary)
            if let image {
                FilledImage(image: image)
            } else {
                Image(systemName: "link").foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// The top of the Inbox: one of today's picks at a time (links, then wishlist items). × hides it until tomorrow.
struct RediscoverStrip: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage(Rediscover.stripHiddenDayKey) private var hiddenDay = ""
    /// Read so "Show More" on the Rediscover page also refreshes the strip.
    @AppStorage(Rediscover.batchKey) private var batch = 0

    var body: some View {
        let today = Rediscover.day(of: Date())
        let _ = batch
        if hiddenDay != today,
           let next = Rediscover.todaysPicks(context: modelContext)
               .first(where: { !Rediscover.isDone(Rediscover.item($0), today: Date()) }) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Label("Remember this?", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    RediscoverRow(bookmark: next, compact: true)
                    Button {
                        hiddenDay = today
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .help("Hide until tomorrow (Rediscover is still in the sidebar)")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .id(next.id)
                .transition(.opacity)
                Divider()
            }
            .animation(.easeOut(duration: 0.2), value: next.id)
        }
    }
}
