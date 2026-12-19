import Foundation
import Testing
import SwiftData
@testable import booklist

/// The Amazon shop import reads items with JavaScript in the built-in browser; these tests
/// cover the Swift side: which pages are importable, turning the script's JSON into
/// wishlist items, and matching already-saved products.
@Suite("Shop import")
@MainActor
struct ShopImportTests {

    // MARK: - Page detection

    @Test("Saved for Later pages are recognised on every store", arguments: [
        "https://www.amazon.es/gp/cart/view.html",
        "https://www.amazon.com/gp/cart/view.html?ref_=nav_cart",
        "https://www.amazon.co.uk/cart?ref_=sw_gtc",
        "https://amazon.de/gp/cart/view.html",
    ])
    func savedForLater(_ link: String) {
        #expect(ShopImport.pageKind(of: URL(string: link)) == .amazonSavedForLater)
    }

    @Test("Wishlist pages are recognised", arguments: [
        "https://www.amazon.es/hz/wishlist/ls/1502O6CL44IP5?ref_=wl_share",
        "https://www.amazon.com/hz/wishlist/ls",
        "https://www.amazon.de/hz/wishlist/ls/ABC123/",
    ])
    func lists(_ link: String) {
        #expect(ShopImport.pageKind(of: URL(string: link)) == .amazonList)
    }

    @Test("Other pages offer no import", arguments: [
        "https://www.amazon.es/dp/B08PL3H7DM",
        "https://www.amazon.fr/gp/cart/view.html",
        "https://www.amazon.es/",
        "https://www.example.com/gp/cart/view.html",
        "https://www.amazon.es/ap/signin",
    ])
    func notImportable(_ link: String) {
        #expect(ShopImport.pageKind(of: URL(string: link)) == nil)
    }

    // MARK: - Parsing

    @Test("Items become wishlist items with clean links, full-size photos and amounts")
    func parsesItems() throws {
        let json = """
        {"items": [{"asin":"B0C9QK5QC9","title":"Glass Jug","image":"https://m.media-amazon.com/images/I/41wCc2nVhWL._SS135_.jpg","price":"33,89 €","note":"for the kitchen"},
         {"asin":"B08PL3H7DM","title":"","image":"","price":"","note":""}], "total": null}
        """
        let items = ShopImport.parseAmazonResult(json: json, host: "www.amazon.es").items
        try #require(items.count == 2)

        #expect(items[0].url == "https://www.amazon.es/dp/B0C9QK5QC9")
        #expect(items[0].title == "Glass Jug")
        #expect(items[0].imageURL == "https://m.media-amazon.com/images/I/41wCc2nVhWL.jpg")
        #expect(items[0].price == "33,89")
        #expect(items[0].note == "for the kitchen")
        #expect(items[0].isWishlistItem)

        // Missing fields: the link stands in for the title, nothing else is invented.
        #expect(items[1].title == "https://www.amazon.es/dp/B08PL3H7DM")
        #expect(items[1].imageURL == nil)
        #expect(items[1].price == nil)
        #expect(items[1].note == nil)
    }

    @Test("The same product twice on a page is imported once")
    func dropsRepeats() {
        let json = """
        {"items": [{"asin":"B0C9QK5QC9","title":"A","image":"","price":"","note":""},
         {"asin":"B0C9QK5QC9","title":"A again","image":"","price":"","note":""}], "total": null}
        """
        #expect(ShopImport.parseAmazonResult(json: json, host: "www.amazon.es").items.map(\.title) == ["A"])
    }

    @Test("Amazon's own count comes back with the items")
    func total() {
        let json = #"{"items": [{"asin":"B0C9QK5QC9","title":"A","image":"","price":"","note":""}], "total": 512}"#
        let result = ShopImport.parseAmazonResult(json: json, host: "www.amazon.es")
        #expect(result.items.count == 1)
        #expect(result.total == 512)
    }

    @Test("Unreadable script output gives no items")
    func badJSON() {
        #expect(ShopImport.parseAmazonResult(json: "not json", host: "www.amazon.es").items.isEmpty)
    }

    // MARK: - Duplicates

    @Test("Any link to the same Amazon product has the same key", arguments: [
        "https://www.amazon.es/dp/B0C9QK5QC9",
        "https://www.amazon.es/Yirilan-Litre-Glass-Jug/dp/B0C9QK5QC9/ref=sr_1_3?keywords=jug",
        "https://www.amazon.de/gp/product/B0C9QK5QC9?psc=1",
        "https://amazon.com/gp/aw/d/B0C9QK5QC9",
    ])
    func amazonKey(_ link: String) {
        #expect(ShopImport.productKey(for: link) == "amazon:B0C9QK5QC9")
    }

    @Test("Other links are compared as they are")
    func otherKey() {
        let link = "https://www.example.com/dp/B0C9QK5QC9"
        #expect(ShopImport.productKey(for: link) == link)
    }

    // MARK: - Import all

    @Test("Import All saves every item into the chosen folder as a wishlist item")
    func saveAll() throws {
        let container = try ModelContainer(
            for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let folder = Folder(name: "Kitchen")
        context.insert(folder)

        let json = """
        {"items": [{"asin":"B0C9QK5QC9","title":"Glass Jug","image":"https://m.media-amazon.com/images/I/41wCc2nVhWL._SS135_.jpg","price":"33,89 €","note":"for the kitchen"},
         {"asin":"B08PL3H7DM","title":"Pencil Case","image":"","price":"","note":""}], "total": null}
        """
        let items = ShopImport.parseAmazonResult(json: json, host: "www.amazon.es").items
        ShopImport.saveAll(items, to: folder, in: context, currencySymbol: "€")

        let saved = try context.fetch(FetchDescriptor<Bookmark>()).sorted { $0.title < $1.title }
        try #require(saved.count == 2)
        #expect(saved.allSatisfy { $0.itemType == .wishlistItem && $0.collection === folder })

        let jug = saved[0]
        #expect(jug.url == "https://www.amazon.es/dp/B0C9QK5QC9")
        #expect(jug.price == "€33,89")
        #expect(jug.note == "for the kitchen")
        #expect(jug.selectedImageURL == "https://m.media-amazon.com/images/I/41wCc2nVhWL.jpg")
        #expect(jug.imageURLs == ["https://m.media-amazon.com/images/I/41wCc2nVhWL.jpg"])

        let pencilCase = saved[1]
        #expect(pencilCase.price == nil)
        #expect(pencilCase.selectedImageURL == nil)
        #expect(pencilCase.imageURLs.isEmpty)
    }

    @Test("Imported links arrive read — old saves, not new ones")
    func importedLinksArriveRead() throws {
        let container = try ModelContainer(
            for: Bookmark.self, Folder.self, booklist.Tag.self, SmartFolder.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let link = ImportService.ParsedBookmark(title: "Article", url: "https://example.com/a")

        let saved = ShopImport.saveAll([link], to: nil, in: context, currencySymbol: "€")

        #expect(saved.count == 1)
        #expect(saved.first?.isUnread == false)
    }

    // MARK: - Removing from Amazon

    @Test("Only items already saved in booklist are offered for deletion on Amazon")
    func removalTargets() {
        let json = """
        {"items": [{"asin":"B0C9QK5QC9","title":"Saved","image":"","price":"","note":""},
                   {"asin":"B08PL3H7DM","title":"Not saved","image":"","price":"","note":""},
                   {"asin":"B0CLRN78Q9","title":"Saved via a long link","image":"","price":"","note":""}], "total": null}
        """
        let pageItems = ShopImport.parseAmazonResult(json: json, host: "www.amazon.es").items
        let library: Set<String> = [
            ShopImport.productKey(for: "https://www.amazon.es/dp/B0C9QK5QC9"),
            ShopImport.productKey(for: "https://www.amazon.de/Some-Product/dp/B0CLRN78Q9/ref=sr_1_1"),
            ShopImport.productKey(for: "https://www.example.com/other"),
        ]
        let targets = ShopImport.removalTargets(pageItems: pageItems, libraryKeys: library)
        #expect(targets.ids == ["B0C9QK5QC9", "B0CLRN78Q9"])
        #expect(targets.kept == 1)
    }

    @Test("An empty library offers nothing for deletion")
    func removalTargetsEmptyLibrary() {
        let json = #"{"items": [{"asin":"B0C9QK5QC9","title":"A","image":"","price":"","note":""}], "total": null}"#
        let pageItems = ShopImport.parseAmazonResult(json: json, host: "www.amazon.es").items
        let targets = ShopImport.removalTargets(pageItems: pageItems, libraryKeys: [])
        #expect(targets.ids.isEmpty)
        #expect(targets.kept == 1)
    }

    @Test("The test deletion passes only if that item alone disappeared")
    func testDeletion() {
        let before: Set<String> = ["A", "B", "C"]
        #expect(ShopImport.testDeletionPassed(removed: "A", before: before, after: ["B", "C"]))
        // More items loaded afterwards is fine.
        #expect(ShopImport.testDeletionPassed(removed: "A", before: before, after: ["B", "C", "D"]))
        // The item is still there.
        #expect(!ShopImport.testDeletionPassed(removed: "A", before: before, after: ["A", "B", "C"]))
        // Something else vanished too.
        #expect(!ShopImport.testDeletionPassed(removed: "A", before: before, after: ["C"]))
        // Everything vanished (e.g. the page changed).
        #expect(!ShopImport.testDeletionPassed(removed: "A", before: before, after: []))
    }

    // MARK: - AliExpress

    @Test("AliExpress wishlist pages are recognised on any of its domains", arguments: [
        "https://www.aliexpress.com/p/wish-manage/index.html",
        "https://es.aliexpress.com/p/wish-manage/index.html?spm=a2g0o.home",
        "https://www.aliexpress.com/p/wish-manage/share.html?smbPageCode=wishlist-amp&spreadId=926B",
        "https://www.aliexpress.us/p/wish-manage/index.html",
    ])
    func aliExpressWishlist(_ link: String) {
        #expect(ShopImport.pageKind(of: URL(string: link)) == .aliExpressWishlist)
    }

    @Test("Other AliExpress pages and look-alike hosts offer no import", arguments: [
        "https://www.aliexpress.com/item/1005006123456789.html",
        "https://www.aliexpress.com/p/ug-login-page/login.html",
        "https://www.notaliexpress.com/p/wish-manage/index.html",
    ])
    func aliExpressOther(_ link: String) {
        #expect(ShopImport.pageKind(of: URL(string: link)) == nil)
    }

    @Test("Any link to the same AliExpress item has the same key", arguments: [
        "https://www.aliexpress.com/item/1005006123456789.html",
        "https://es.aliexpress.com/item/1005006123456789.html?spm=a2g0o.productlist&gatewayAdapt=glo2esp",
        "https://de.aliexpress.com/item/1005006123456789.html",
        "https://www.aliexpress.us/item/1005006123456789.html",
    ])
    func aliExpressKey(_ link: String) {
        #expect(ShopImport.productKey(for: link) == "aliexpress:1005006123456789")
    }

    @Test("AliExpress items become wishlist items with clean links and full-size photos")
    func parsesAliExpress() throws {
        let json = """
        {"items": [{"id":"1005006123456789","title":"Desk Lamp","image":"https://ae-pic-a1.aliexpress-media.com/kf/Sabc123.jpg_220x220q75.jpg_.avif","price":"12,34€"},
                   {"id":"1005006123456789","title":"Desk Lamp again","image":"","price":""},
                   {"id":"1005000000000001","title":"","image":"https://ae01.alicdn.com/kf/Hxyz.png","price":""}]}
        """
        let items = ShopImport.parseAliExpressResult(json: json).items
        try #require(items.count == 2)
        #expect(items[0].url == "https://www.aliexpress.com/item/1005006123456789.html")
        #expect(items[0].title == "Desk Lamp")
        #expect(items[0].imageURL == "https://ae-pic-a1.aliexpress-media.com/kf/Sabc123.jpg")
        #expect(items[0].price == "12,34")
        #expect(items[0].isWishlistItem)
        #expect(items[1].title == "https://www.aliexpress.com/item/1005000000000001.html")
        #expect(items[1].imageURL == "https://ae01.alicdn.com/kf/Hxyz.png")
        #expect(items[1].price == nil)
    }

    @Test("Shop window stores: four Amazon storefronts plus AliExpress, each with a start page")
    func stores() {
        #expect(ShopImport.stores.map(\.name) == ["Amazon.es", "Amazon.com", "Amazon.co.uk", "Amazon.de", "AliExpress"])
        #expect(ShopImport.aliExpress.startURL?.absoluteString == "https://www.aliexpress.com/p/wish-manage/index.html")
        #expect(ShopImport.amazonStores[0].startURL?.absoluteString == "https://www.amazon.es/gp/cart/view.html")
    }

    @Test("AliExpress items already in booklist are offered for deletion, by item number")
    func aliExpressRemovalTargets() {
        let json = #"{"items": [{"id":"1005007121669556","title":"Saved","image":"","price":""}, {"id":"1005000000000001","title":"Not saved","image":"","price":""}], "total": 46}"#
        let result = ShopImport.parseAliExpressResult(json: json)
        #expect(result.total == 46)
        let library: Set<String> = [ShopImport.productKey(for: "https://es.aliexpress.com/item/1005007121669556.html?spm=x")]
        let targets = ShopImport.removalTargets(pageItems: result.items, libraryKeys: library)
        #expect(targets.ids == ["1005007121669556"])
        #expect(targets.kept == 1)
    }

    @Test("Shop IDs come out of product keys; other keys give none")
    func shopIDs() {
        #expect(ShopImport.shopID(fromKey: "amazon:B0C9QK5QC9") == "B0C9QK5QC9")
        #expect(ShopImport.shopID(fromKey: "aliexpress:1005007121669556") == "1005007121669556")
        #expect(ShopImport.shopID(fromKey: "https://example.com/item") == nil)
    }
}
