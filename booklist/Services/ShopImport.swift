import Foundation
import SwiftData

/// Imports saved items from shop pages the user opens in the built-in browser
/// (`ShopImportView`) — Amazon and AliExpress. The page is read with JavaScript, so lists
/// that need a login (Amazon's "Save for later", every AliExpress wishlist) work the same
/// as shared ones.
enum ShopImport {

    struct Store: Identifiable, Hashable {
        let host: String
        let name: String
        var id: String { host }

        var isAliExpress: Bool { host.contains("aliexpress") }

        // Amazon
        var savedForLaterURL: URL? { URL(string: "https://\(host)/gp/cart/view.html") }
        var listsURL: URL? { URL(string: "https://\(host)/hz/wishlist/ls") }
        // AliExpress: all saved items ("All items"); lists are reached from there.
        var wishlistURL: URL? { URL(string: "https://\(host)/p/wish-manage/index.html") }

        /// The page the window opens on for this store.
        var startURL: URL? { isAliExpress ? wishlistURL : savedForLaterURL }
    }

    static let amazonStores: [Store] = [
        Store(host: "www.amazon.es",    name: "Amazon.es"),
        Store(host: "www.amazon.com",   name: "Amazon.com"),
        Store(host: "www.amazon.co.uk", name: "Amazon.co.uk"),
        Store(host: "www.amazon.de",    name: "Amazon.de"),
    ]

    static let aliExpress = Store(host: "www.aliexpress.com", name: "AliExpress")

    /// Everything the store picker offers.
    static var stores: [Store] { amazonStores + [aliExpress] }

    enum PageKind: String {
        case amazonSavedForLater = "cart"
        case amazonList = "list"
        case aliExpressWishlist = "aliexpress"

        var isAmazon: Bool { self != .aliExpressWishlist }
        var shopName: String { isAmazon ? "Amazon" : "AliExpress" }

        /// The scripts that delete this page's items (see `CleanupScripts`).
        var cleanup: CleanupScripts { isAmazon ? .amazon : .aliExpress }

        var importLabel: String {
            switch self {
            case .amazonSavedForLater: "Import Saved for Later"
            case .amazonList:          "Import This List"
            case .aliExpressWishlist:  "Import Wishlist"
            }
        }
    }

    /// Which importable page `url` is, or nil when the current page has nothing to import.
    static func pageKind(of url: URL?) -> PageKind? {
        guard let url, let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        if isAliExpressHost(host) {
            return path.contains("/wish-manage/") || path.contains("/wishlist") ? .aliExpressWishlist : nil
        }
        guard amazonStores.contains(where: { $0.host == host || $0.host == "www." + host }) else { return nil }
        if path.hasPrefix("/gp/cart") || path.hasPrefix("/cart") { return .amazonSavedForLater }
        if path.contains("/wishlist/") { return .amazonList }
        return nil
    }

    /// aliexpress.com and its language/country subdomains (es., de., www.…), and aliexpress.us.
    static func isAliExpressHost(_ host: String) -> Bool {
        ["aliexpress.com", "aliexpress.us"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // MARK: - Page script

    /// Async JavaScript function body (run with `WebPage.callJavaScript`, argument `kind`).
    /// Loads every page of the list first (lists: follows Amazon's "more items" URL;
    /// Saved for later: scrolls until Amazon's own count is reached or nothing new loads
    /// for 15 s), then returns `{items, total}` as a JSON string for `parseAmazonResult`.
    /// `window.__booklistProgress` reports `{loaded, total}` meanwhile (see `progressScript`).
    static let amazonScript = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    window.__booklistProgress = null;
    const root = () => kind === 'cart' ? document.querySelector('#sc-saved-cart') : document;
    const itemElements = () => {
        const r = root();
        if (!r) return [];
        if (kind === 'list') return Array.from(r.querySelectorAll('li[data-itemid]'));
        // Saved for later: the outermost elements carrying a product ID.
        return Array.from(r.querySelectorAll('[data-asin]')).filter(el =>
            el.getAttribute('data-asin') &&
            !(el.parentElement && el.parentElement.closest('[data-asin]:not([data-asin=""])')));
    };

    let extra = [];
    let total = null;
    const report = loaded => { window.__booklistProgress = { loaded, total }; };
    if (kind === 'list') {
        // Lists load further pages from the `showMoreUrl` the page carries; fetching them
        // directly (with the page's cookies) doesn't depend on scrolling.
        const nextURL = d => { const i = d.querySelector('input[name="showMoreUrl"], input.showMoreUrl'); return i ? i.value : null; };
        let more = document.querySelector('#endOfListMarker') ? null : nextURL(document);
        for (let i = 0; more && i < 50; i++) {
            const html = await (await fetch(more, { credentials: 'include' })).text();
            const d = new DOMParser().parseFromString(html, 'text/html');
            const found = Array.from(d.querySelectorAll('li[data-itemid]'));
            if (found.length === 0) break;
            extra.push(...found);
            report(itemElements().length + extra.length);
            const next = d.querySelector('#endOfListMarker') ? null : nextURL(d);
            more = next !== more ? next : null;
        }
    } else {
        // The section heading carries Amazon's count: "Saved for later (512 items)",
        // "Guardado para más tarde (1.234 productos)".
        const heading = root() && root().querySelector('h1, h2, h3, [id*="caption"]');
        const count = heading && heading.textContent.match(/\((\d[\d.,\s]*)/);
        total = count ? parseInt(count[1].replace(/\D/g, ''), 10) : null;

        // The next batch loads when the end of the list comes into view, so bring the last
        // item on screen (jumping to the page bottom can skip past that point).
        const started = Date.now();
        let last = -1, lastChange = Date.now();
        while (Date.now() - started < 10 * 60 * 1000) {
            const els = itemElements();
            report(els.length);
            if (total && els.length >= total) break;
            if (els.length !== last) { last = els.length; lastChange = Date.now(); }
            else if (Date.now() - lastChange > 15000) break;
            const lastEl = els[els.length - 1];
            if (lastEl) lastEl.scrollIntoView({ block: 'end' });
            window.scrollBy(0, 300);
            await sleep(800);
        }
    }

    const text = n => n ? (n.getAttribute('title') || n.textContent || '').trim() : '';
    const asinOf = el => {
        const direct = el.getAttribute('data-asin');
        if (direct) return direct;
        const params = (el.getAttribute('data-reposition-action-params') || '').match(/ASIN:([A-Z0-9]{10})/);
        if (params) return params[1];
        const link = el.querySelector('a[href*="/dp/"]');
        const m = link && link.getAttribute('href').match(/\/dp\/([A-Z0-9]{10})/);
        return m ? m[1] : null;
    };

    const items = itemElements().concat(extra).map(el => {
        const img = el.querySelector('img[src*="/images/I/"]');
        const priceEl = el.querySelector('.a-price .a-offscreen, .sc-product-price');
        const dataPrice = parseFloat(el.getAttribute('data-price'));
        const comment = el.querySelector('[id^="itemComment_"]');
        return {
            asin: asinOf(el),
            title: text(el.querySelector('a[id^="itemName_"]'))
                || text(el.querySelector('.a-truncate-full'))
                || text(el.querySelector('.sc-product-title'))
                || (img ? img.alt : ''),
            image: img ? img.src : '',
            price: priceEl ? priceEl.textContent.trim()
                : (isFinite(dataPrice) && dataPrice > 0 ? String(dataPrice) : ''),
            note: comment ? comment.textContent.trim() : ''
        };
    }).filter(item => item.asin);
    return JSON.stringify({ items, total });
    """#

    /// Reads the running script's progress: `{"loaded":…, "total":…}` or nil.
    static let progressScript = "return window.__booklistProgress ? JSON.stringify(window.__booklistProgress) : null"

    struct Progress: Decodable {
        let loaded: Int
        let total: Int?
    }

    // MARK: - Parsing

    private struct AmazonResult: Decodable {
        let items: [AmazonItem]
        let total: Int?
    }

    /// The script's `{items, total}`: the parsed items, and how many items Amazon says the
    /// list has (Saved for later only) so a shortfall can be shown.
    static func parseAmazonResult(json: String, host: String) -> (items: [ImportService.ParsedBookmark], total: Int?) {
        guard let data = json.data(using: .utf8),
              let result = try? JSONDecoder().decode(AmazonResult.self, from: data)
        else { return ([], nil) }
        return (parsedBookmarks(from: result.items, host: host), result.total)
    }

    private struct AmazonItem: Decodable {
        let asin: String
        let title: String
        let image: String
        let price: String
        let note: String
    }

    /// Wishlist items with clean product links (`https://<host>/dp/<ASIN>`), full-size
    /// photos and the price's amount only.
    private static func parsedBookmarks(from items: [AmazonItem], host: String) -> [ImportService.ParsedBookmark] {
        var seen = Set<String>()
        return items.compactMap { item in
            guard seen.insert(item.asin).inserted else { return nil }
            let url = "https://\(host)/dp/\(item.asin)"
            return ImportService.ParsedBookmark(
                title: item.title.isEmpty ? url : item.title,
                url: url,
                note: item.note.isEmpty ? nil : item.note,
                price: PriceFormatter.amount(in: item.price),
                isWishlistItem: true,
                imageURL: item.image.isEmpty ? nil : (AmazonImageRepair.fullSize(item.image) ?? item.image)
            )
        }
    }

    // MARK: - AliExpress

    private struct AliExpressItem: Decodable {
        let id: String
        let title: String
        let image: String
        let price: String
    }

    private struct AliExpressResult: Decodable {
        let items: [AliExpressItem]
        let total: Int?
    }

    /// The AliExpress script's `{items, total}`: wishlist items with clean links
    /// (`https://www.aliexpress.com/item/<id>.html`), full-size photos and the price's amount,
    /// and the "All items (46)" count when the page shows it.
    static func parseAliExpressResult(json: String) -> (items: [ImportService.ParsedBookmark], total: Int?) {
        guard let data = json.data(using: .utf8),
              let result = try? JSONDecoder().decode(AliExpressResult.self, from: data)
        else { return ([], nil) }
        var seen = Set<String>()
        let items: [ImportService.ParsedBookmark] = result.items.compactMap { item in
            guard !item.id.isEmpty, seen.insert(item.id).inserted else { return nil }
            let url = "https://\(aliExpress.host)/item/\(item.id).html"
            return ImportService.ParsedBookmark(
                title: item.title.isEmpty ? url : item.title,
                url: url,
                price: PriceFormatter.amount(in: item.price),
                isWishlistItem: true,
                imageURL: item.image.isEmpty ? nil : fullSizeAliExpressImage(item.image)
            )
        }
        return (items, result.total)
    }

    /// Shared by the AliExpress scripts. Class names are generated (`title--sideTitleText--2R6yObH`),
    /// so elements are matched on their stable prefix. Each wishlist card holds one
    /// `[data-id="operator_<number>"]` menu (Move to another list / Delete from my wishlist).
    /// The real product number (the one in product links) is read from the card's React
    /// data (`productBaseDTO.itemId`); the menu's own number is the fallback — its
    /// `/item/<number>.html` link redirects to the same product.
    private static let aliExpressHelpers = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    const visible = el => !!(el.offsetParent || el.getClientRects().length);
    const cards = () => Array.from(document.querySelectorAll('[data-id^="operator_"]')).map(op => {
        let card = op;
        while (card.parentElement && card.parentElement.querySelectorAll('[data-id^="operator_"]').length === 1) card = card.parentElement;
        return card;
    });
    const idOf = card => {
        for (const el of [card, card.firstElementChild].filter(Boolean)) {
            const key = Object.keys(el).find(k => k.startsWith('__reactFiber'));
            for (let f = key ? el[key] : null, i = 0; f && i < 8; f = f.return, i++) {
                const p = f.memoizedProps || {};
                const v = (p.fields && p.fields.productBaseDTO && p.fields.productBaseDTO.itemId) || p.itemId;
                if (v && /^\d{13,20}$/.test(String(v))) return String(v);
            }
        }
        const op = card.querySelector('[data-id^="operator_"]');
        return op ? op.getAttribute('data-id').replace('operator_', '') : null;
    };
    // "Delete from my wishlist" in the card's menu — never "Move to another list".
    const deleteControl = card => {
        const op = card.querySelector('[data-id^="operator_"]');
        if (!op) return null;
        return Array.from(op.querySelectorAll('[class*="buttonItem"]')).find(b => {
            const t = b.textContent.trim();
            return /delete|eliminar|löschen|supprimer|rimuovi|remove/i.test(t)
                && !/move|mover|verschieben|déplacer|sposta|another|otra|andere/i.test(t);
        }) || null;
    };
    // Items still on the page that offer Delete.
    const liveItems = () => cards().filter(card => deleteControl(card));
    const dialogs = () => Array.from(document.querySelectorAll('[role="dialog"], [class*="modal"], [class*="Modal"], [class*="dialog"]')).filter(visible);
    // A confirm button in a dialog that appeared after the Delete click (not e.g. the cookie banner).
    const confirmButton = before => {
        for (const d of dialogs().filter(d => !before.includes(d))) {
            const b = Array.from(d.querySelectorAll('button, [role="button"], [class*="btn"]')).filter(visible)
                .find(x => /^(ok|confirm|delete|yes|remove|eliminar|aceptar|confirmar|sí|si|löschen|bestätigen|ja)$/i.test(x.textContent.trim()));
            if (b) return b;
        }
        return null;
    };
    """#

    /// Reads every item of the open AliExpress wishlist (All items or one list): scrolls the
    /// infinite list until the "All items (46)" count is reached or nothing new loads for
    /// 15 s, then returns `{items, total}` for `parseAliExpressResult`.
    static let aliExpressScript = aliExpressHelpers + #"""
    window.__booklistProgress = null;
    // The count is only trusted on the first tab ("All items (46)"), not "My lists (1)".
    const header = document.querySelector('.custom-tabs-header');
    const active = header && header.querySelector('[class*="tabItemActive"]');
    const count = active && active === header.firstElementChild && active.textContent.match(/\((\d[\d.,]*)\)/);
    const total = count ? parseInt(count[1].replace(/\D/g, ''), 10) : null;

    const started = Date.now();
    let last = -1, lastChange = Date.now();
    while (Date.now() - started < 10 * 60 * 1000) {
        const loaded = cards();
        window.__booklistProgress = { loaded: loaded.length, total };
        if (total && loaded.length >= total) break;
        if (loaded.length !== last) { last = loaded.length; lastChange = Date.now(); }
        else if (Date.now() - lastChange > 15000) break;
        if (loaded.length) loaded[loaded.length - 1].scrollIntoView({ block: 'end' });
        window.scrollBy(0, 300);
        await sleep(800);
    }

    const items = cards().map(card => {
        const title = card.querySelector('[class*="sideTitleText"]');
        const picture = card.querySelector('[class*="pictureUrl"]');
        const image = picture ? (getComputedStyle(picture).backgroundImage.match(/url\("?([^")]+)"?\)/) || [])[1] : null;
        const price = card.querySelector('[class*="formatPriceInfo"]');
        return {
            id: idOf(card) || '',
            title: title ? title.textContent.trim() : '',
            image: image || '',
            price: price ? price.textContent.replace(/\s+/g, '') : ''
        };
    }).filter(item => item.id);
    return JSON.stringify({ items, total });
    """#

    /// AliExpress serves resized copies by appending to the file name:
    /// `…/kf/Sabc.jpg_220x220q75.jpg_.avif` → `…/kf/Sabc.jpg`.
    static func fullSizeAliExpressImage(_ url: String) -> String {
        url.replacingOccurrences(of: #"(\.(?:jpe?g|png|webp))_[^/]*$"#, with: "$1",
                                 options: [.regularExpression, .caseInsensitive])
    }

    // MARK: - Import all

    /// Saves every item at once into `folder` (nil = Inbox), skipping the per-item review.
    /// The page's photo is kept as the card image; prices get the preferred currency symbol.
    @discardableResult
    static func saveAll(
        _ items: [ImportService.ParsedBookmark],
        to folder: Folder?,
        in context: ModelContext,
        currencySymbol: String
    ) -> [Bookmark] {
        items.map { item in
            let price = item.price.map { PriceFormatter.normalized($0, symbol: currencySymbol) }
            let bookmark = Bookmark(
                title: item.title,
                url: item.url,
                note: item.note,
                imageURLs: item.imageURL.map { [$0] } ?? [],
                selectedImageURL: item.imageURL,
                itemType: item.isWishlistItem ? .wishlistItem : .bookmark,
                price: price?.isEmpty == false ? price : nil,
                collection: folder
            )
            bookmark.isRead = true   // imports arrive read, like the review import
            context.insert(bookmark)
            return bookmark
        }
    }

    // MARK: - Removing from the shop

    /// Items on the page that are safe to delete from the shop: those already saved in
    /// booklist (by product ID). Returns their IDs (ASIN / AliExpress item number), in page
    /// order, and how many are kept.
    static func removalTargets(
        pageItems: [ImportService.ParsedBookmark],
        libraryKeys: Set<String>
    ) -> (ids: [String], kept: Int) {
        let ids = pageItems.compactMap { item -> String? in
            let key = productKey(for: item.url)
            guard let id = shopID(fromKey: key), libraryKeys.contains(key) else { return nil }
            return id
        }
        return (ids, pageItems.count - ids.count)
    }

    /// "amazon:B0C9QK5QC9" → "B0C9QK5QC9"; nil for keys that aren't shop products.
    static func shopID(fromKey key: String) -> String? {
        for prefix in ["amazon:", "aliexpress:"] where key.hasPrefix(prefix) {
            return String(key.dropFirst(prefix.count))
        }
        return nil
    }

    /// The test deletion went as expected: the item is gone and every other item that was
    /// on the page before is still there.
    static func testDeletionPassed(removed id: String, before: Set<String>, after: Set<String>) -> Bool {
        !after.contains(id) && before.subtracting([id]).isSubset(of: after)
    }

    /// The page scripts that delete items, built from a shop's helpers, which define
    /// `liveItems()` (items still deletable), `idOf(item)`, `deleteControl(item)`,
    /// `dialogs()`, `confirmButton(dialogsBefore)` and `sleep`.
    struct CleanupScripts {
        /// IDs of the items currently on the page that can be deleted. Argument `kind`.
        let pageIDs: String
        /// Clicks Delete on one item (confirming a dialog that pops up, if any) and waits up
        /// to 10 s for it to go. Arguments `kind`, `id`. Returns "removed", "notFound" or "stuck".
        let deleteItem: String
        /// Brings the end of the list into view so the shop loads more. Argument `kind`.
        let loadMore: String

        init(helpers: String) {
            pageIDs = helpers + #"""
            return JSON.stringify(liveItems().map(idOf).filter(Boolean));
            """#
            deleteItem = helpers + #"""
            const item = liveItems().find(el => idOf(el) === id);
            const control = item && deleteControl(item);
            if (!control) return 'notFound';
            const before = dialogs();
            control.click();
            let confirmed = false;
            for (let i = 0; i < 40; i++) {
                await sleep(250);
                if (!liveItems().some(el => idOf(el) === id)) return 'removed';
                if (!confirmed) {
                    const button = confirmButton(before);
                    if (button) { button.click(); confirmed = true; }
                }
            }
            return 'stuck';
            """#
            loadMore = helpers + #"""
            const items = liveItems();
            if (items.length) items[items.length - 1].scrollIntoView({ block: 'end' });
            window.scrollBy(0, 300);
            return items.length;
            """#
        }

        static let amazon = CleanupScripts(helpers: amazonCleanupHelpers)
        static let aliExpress = CleanupScripts(helpers: aliExpressHelpers)
    }

    /// Amazon's cleanup helpers: finds items and their Delete control.
    /// Only a control named/marked "delete", or labelled exactly "Delete"/"Eliminar"/"Löschen",
    /// is ever clicked — never "Move to cart", "Compare" or links leaving the page.
    private static let amazonCleanupHelpers = #"""
    const root = () => kind === 'cart' ? document.querySelector('#sc-saved-cart') : document;
    const visible = el => !!(el.offsetParent || el.getClientRects().length);
    const deleteControl = el => {
        const controls = Array.from(el.querySelectorAll('input[type="submit"], input[type="button"], button, a, [data-action]'));
        const marked = controls.find(c => {
            const id = [c.getAttribute('name'), c.getAttribute('data-action'), c.id].join(' ');
            return /delete/i.test(id) && !/undo|move|cart-add|compare/i.test(id);
        });
        const labelled = controls.find(c => /^\s*(delete|delete item|eliminar|eliminar (el )?artículo|löschen|artikel löschen)\s*$/i
            .test(c.value || c.getAttribute('aria-label') || c.textContent || ''));
        const found = marked || labelled;
        if (!found) return null;
        return found.matches('[data-action]') && !found.matches('input, button, a')
            ? (found.querySelector('input, button, a') || found) : found;
    };
    const idOf = el => {
        const direct = el.getAttribute('data-asin');
        if (direct) return direct;
        const params = (el.getAttribute('data-reposition-action-params') || '').match(/ASIN:([A-Z0-9]{10})/);
        if (params) return params[1];
        const link = el.querySelector('a[href*="/dp/"]');
        const m = link && link.getAttribute('href').match(/\/dp\/([A-Z0-9]{10})/);
        return m ? m[1] : null;
    };
    // Amazon deletes without asking.
    const dialogs = () => [];
    const confirmButton = before => null;
    // Items still on the page: visible and still offering Delete (a deleted list item can
    // stay in place as a "Deleted" note).
    const liveItems = () => {
        const r = root();
        if (!r) return [];
        const els = kind === 'list'
            ? Array.from(r.querySelectorAll('li[data-itemid]'))
            : Array.from(r.querySelectorAll('[data-asin]')).filter(el => el.getAttribute('data-asin') &&
                !(el.parentElement && el.parentElement.closest('[data-asin]:not([data-asin=""])')));
        return els.filter(el => visible(el) && deleteControl(el));
    };
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    """#

    // MARK: - Duplicates

    /// What makes two links the same product: Amazon's ASIN (any storefront, any link
    /// style), AliExpress's item number (any language subdomain), otherwise the URL itself.
    static func productKey(for urlString: String) -> String {
        if let url = URL(string: urlString), MetadataFetcher.isAmazonURL(url),
           let range = url.path.range(of: #"/(dp|gp/product|gp/aw/d)/[A-Z0-9]{10}"#, options: .regularExpression) {
            return "amazon:" + url.path[range].suffix(10)
        }
        if let url = URL(string: urlString), let host = url.host?.lowercased(), isAliExpressHost(host),
           let range = url.path.range(of: #"/item/[0-9]+\.html"#, options: .regularExpression) {
            return "aliexpress:" + url.path[range].dropFirst("/item/".count).dropLast(".html".count)
        }
        return urlString
    }
}
