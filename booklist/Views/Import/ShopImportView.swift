import SwiftUI
import SwiftData
import WebKit

/// A small browser for importing saved shop items. The user signs in here (the login is
/// remembered by WebKit's default website data store) and opens a list; when the page is
/// importable, the footer offers to read its items — or to delete from the shop the ones
/// already saved in booklist (after a confirmation and a one-item test deletion).
struct ShopImportView: View {
    /// The items read, and how many the shop says the list has (nil when it doesn't say).
    let onImport: ([ImportService.ParsedBookmark], Int?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query private var library: [Bookmark]
    @AppStorage("shopImportStore") private var storeHost = ShopImport.stores[0].host

    @State private var page: WebPage = {
        let page = WebPage()
        // WebKit's default user agent has no "Safari" part; Amazon then serves a reduced page.
        page.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        return page
    }()
    @State private var isReading = false
    @State private var progress: ShopImport.Progress?
    @State private var message: String?

    private struct RemovalPlan {
        let kind: ShopImport.PageKind
        let ids: [String]
        let titles: [String: String]
        let kept: Int
    }
    @State private var removalPlan: RemovalPlan?
    @State private var isRemoving = false
    @State private var removedCount = 0
    @State private var removalTotal = 0
    @State private var stopRequested = false
    @State private var removalShop = ""

    private var isBusy: Bool { isReading || isRemoving }

    private var store: ShopImport.Store {
        ShopImport.stores.first { $0.host == storeHost } ?? ShopImport.stores[0]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            WebView(page)
                .webViewBackForwardNavigationGestures(.enabled)
            Divider()
            footer
        }
        .frame(width: 1000, height: 720)
        .onAppear { open(store.startURL) }
        .interactiveDismissDisabled(isRemoving)
        .alert("Delete items from the shop?", isPresented: Binding(
            get: { removalPlan != nil },
            set: { if !$0 { removalPlan = nil } }
        ), presenting: removalPlan) { plan in
            Button("Cancel", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button("Delete \(plan.ids.count) from \(plan.kind.shopName)", role: .destructive) { removeFromShop(plan) }
        } message: { plan in
            Text(removalMessage(for: plan))
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                if let previous = page.backForwardList.backList.last { page.load(previous) }
            } label: {
                Label("Back", systemImage: "chevron.backward")
            }
            .labelStyle(.iconOnly)
            .disabled(page.backForwardList.backList.isEmpty)

            Picker("Store", selection: $storeHost) {
                ForEach(ShopImport.stores) { Text($0.name).tag($0.host) }
            }
            .labelsHidden()
            .fixedSize()
            .onChange(of: storeHost) { open(store.startURL) }

            if store.isAliExpress {
                Button("Wishlist") { open(store.wishlistURL) }
            } else {
                Button("Saved for Later") { open(store.savedForLaterURL) }
                Button("Lists") { open(store.listsURL) }
            }

            if page.isLoading {
                ProgressView().controlSize(.small)
            }

            Spacer()

            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .disabled(isRemoving)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Footer

    private var footer: some View {
        let kind = ShopImport.pageKind(of: page.url)
        return HStack(spacing: 12) {
            Text(message ?? hint(for: kind))
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            Spacer()
            if isBusy {
                ProgressView().controlSize(.small)
            }
            if isRemoving {
                Button("Stop") { stopRequested = true }
                    .disabled(stopRequested)
            } else if let kind {
                Button("Remove from \(kind.shopName)…") { scanForRemoval(kind) }
                    .disabled(isBusy || page.isLoading)
                Button(kind.importLabel) { importItems(kind) }
                    .buttonStyle(.borderedProminent)
                    .disabled(isBusy || page.isLoading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func hint(for kind: ShopImport.PageKind?) -> String {
        if isRemoving {
            return stopRequested
                ? "Stopping after the current item…"
                : "Removing from \(removalShop)… \(removedCount) of \(removalTotal). Keep this window open."
        }
        if isReading {
            guard let progress else { return "Reading items… booklist scrolls the page to load all of them." }
            let count = progress.total.map { "\(progress.loaded) of \($0)" } ?? "\(progress.loaded)"
            return "Loading items… \(count) so far. Keep this window open."
        }
        return switch kind {
        case .amazonSavedForLater: "Your Saved for Later items will be imported as wishlist items."
        case .amazonList:          "Open the list you want, then import it."
        case .aliExpressWishlist:  "Import All items, or open one of your lists and import just that."
        case nil where store.isAliExpress:
            "Sign in to AliExpress here with your email (Google or Apple sign-in may not work here) — booklist remembers it."
        case nil:                  "Sign in to Amazon here if asked — booklist remembers it. Then open Saved for Later or a list."
        }
    }

    // MARK: - Actions

    private func open(_ url: URL?) {
        guard let url else { return }
        message = nil
        page.load(URLRequest(url: url))
    }

    /// Runs the page script (loading every item first) while showing its progress.
    private func readItems(_ kind: ShopImport.PageKind) async throws -> (items: [ImportService.ParsedBookmark], total: Int?) {
        progress = nil
        // The page script awaits between scrolls, so progress can be read while it runs.
        let progressTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if let json = try? await page.callJavaScript(ShopImport.progressScript) as? String,
                   let data = json.data(using: .utf8) {
                    progress = try? JSONDecoder().decode(ShopImport.Progress.self, from: data)
                }
            }
        }
        defer { progressTask.cancel() }
        if kind == .aliExpressWishlist {
            let result = try await page.callJavaScript(ShopImport.aliExpressScript)
            return ShopImport.parseAliExpressResult(json: result as? String ?? "")
        }
        let result = try await page.callJavaScript(ShopImport.amazonScript, arguments: ["kind": kind.rawValue])
        return ShopImport.parseAmazonResult(json: result as? String ?? "", host: page.url?.host ?? store.host)
    }

    private func importItems(_ kind: ShopImport.PageKind) {
        isReading = true
        message = nil
        Task {
            defer { isReading = false }
            do {
                let parsed = try await readItems(kind)
                if parsed.items.isEmpty {
                    message = "No items found on this page. If the list is long, scroll down once and try again."
                } else {
                    onImport(parsed.items, parsed.total)
                    dismiss()
                }
            } catch {
                message = "Couldn't read this page: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Removing from the shop

    /// Reads the whole list, then asks for confirmation to delete the items booklist has.
    private func scanForRemoval(_ kind: ShopImport.PageKind) {
        isReading = true
        message = nil
        Task {
            defer { isReading = false }
            do {
                let parsed = try await readItems(kind)
                // Not items in the Trash: they're about to go, so the shop copy is the one to keep.
                let keys = Set(library.filter { !$0.isTrashed }.map { ShopImport.productKey(for: $0.url) })
                let targets = ShopImport.removalTargets(pageItems: parsed.items, libraryKeys: keys)
                if targets.ids.isEmpty {
                    message = parsed.items.isEmpty
                        ? "No items found on this page."
                        : "None of the \(parsed.items.count) items here are saved in booklist yet, so nothing was removed. Import them first."
                    return
                }
                var titles: [String: String] = [:]
                for item in parsed.items {
                    if let id = ShopImport.shopID(fromKey: ShopImport.productKey(for: item.url)) {
                        titles[id] = item.title
                    }
                }
                removalPlan = RemovalPlan(kind: kind, ids: targets.ids, titles: titles, kept: targets.kept)
            } catch {
                message = "Couldn't read this page: \(error.localizedDescription)"
            }
        }
    }

    private func removalMessage(for plan: RemovalPlan) -> String {
        let place = switch plan.kind {
        case .amazonSavedForLater: "Saved for Later"
        case .amazonList:          "this list"
        case .aliExpressWishlist:  "your wishlist (and any of your lists they're in)"
        }
        let storeName = ShopImport.stores.first { $0.host == page.url?.host }?.name ?? store.name
        var text = "\(plan.ids.count) items will be deleted from \(place) on \(storeName). They're all saved in booklist. This can't be undone on \(plan.kind.shopName)."
        if plan.kept > 0 {
            text += "\n\n\(plan.kept) items not in booklist will be kept."
        }
        text += "\n\nbooklist deletes one item first and checks the result before doing the rest."
        return text
    }

    private func pageIDs(_ kind: ShopImport.PageKind) async throws -> [String] {
        let json = try await page.callJavaScript(kind.cleanup.pageIDs, arguments: ["kind": kind.rawValue]) as? String
        return (try? JSONDecoder().decode([String].self, from: Data((json ?? "[]").utf8))) ?? []
    }

    /// Deletes the planned items one at a time (about one a second, so the shop doesn't block
    /// it). The first deletion is a test: if that item doesn't disappear, or anything else
    /// changes, it stops before touching the rest.
    private func removeFromShop(_ plan: RemovalPlan) {
        isRemoving = true
        stopRequested = false
        removedCount = 0
        removalTotal = plan.ids.count
        removalShop = plan.kind.shopName
        let shop = plan.kind.shopName
        let scripts = plan.kind.cleanup
        message = nil
        let kind = plan.kind.rawValue

        Task {
            defer { isRemoving = false }
            var remaining = Set(plan.ids)
            var notRemoved: [String] = []
            var isFirst = true
            var roundsWithoutNewItems = 0
            do {
                while !remaining.isEmpty && !stopRequested {
                    let onPage = try await pageIDs(plan.kind)
                    guard let next = onPage.first(where: remaining.contains) else {
                        // None loaded yet: scroll so the shop loads more; give up after ~16 s of nothing new.
                        _ = try await page.callJavaScript(scripts.loadMore, arguments: ["kind": kind])
                        try await Task.sleep(for: .seconds(2))
                        let now = try await pageIDs(plan.kind)
                        roundsWithoutNewItems = Set(now).isSubset(of: Set(onPage)) ? roundsWithoutNewItems + 1 : 0
                        if roundsWithoutNewItems >= 8 { break }
                        continue
                    }
                    roundsWithoutNewItems = 0

                    let status = try await page.callJavaScript(
                        scripts.deleteItem, arguments: ["kind": kind, "id": next]
                    ) as? String
                    remaining.remove(next)

                    if isFirst {
                        isFirst = false
                        let after = Set(try await pageIDs(plan.kind))
                        guard status == "removed",
                              ShopImport.testDeletionPassed(removed: next, before: Set(onPage), after: after)
                        else {
                            message = status == "removed"
                                ? "Stopped after the test deletion: other items changed on the page too. Nothing else was deleted — please check this list on \(shop)."
                                : "Stopped: booklist couldn't delete the test item (\(shop)'s page may have changed). Nothing else was deleted."
                            return
                        }
                    }

                    if status == "removed" {
                        removedCount += 1
                    } else {
                        notRemoved.append(next)
                    }
                    try await Task.sleep(for: .seconds(1))
                }
                notRemoved += remaining.sorted()
                message = removalSummary(shop: shop, removed: removedCount, notRemoved: notRemoved, titles: plan.titles)
            } catch {
                message = "Stopped: \(error.localizedDescription). \(removedCount) items were deleted from \(shop) before that."
            }
        }
    }

    private func removalSummary(shop: String, removed: Int, notRemoved: [String], titles: [String: String]) -> String {
        var text = "Deleted \(removed) items from \(shop)."
        if stopRequested { text = "Stopped. " + text }
        if !notRemoved.isEmpty {
            let names = notRemoved.prefix(3).map { titles[$0].map { "“\($0.prefix(40))”" } ?? $0 }
            let more = notRemoved.count > 3 ? " and \(notRemoved.count - 3) more" : ""
            text += " Still on \(shop): \(names.joined(separator: ", "))\(more)."
        }
        return text
    }
}
