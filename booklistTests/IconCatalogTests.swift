import Testing
import AppKit
@testable import booklist

/// Runs against the real bundled IconCatalog.json (tests are hosted in the app).
@Suite("IconCatalog")
struct IconCatalogTests {
    let catalog = IconCatalog.shared

    @Test("The bundled catalogue loads the trimmed Tabler set, the extras and the emoji")
    func loads() {
        let symbols = Set(catalog.symbolSections.flatMap(\.items))
        let emojiCount = catalog.emojiSections.flatMap(\.items).count
        #expect(symbols.count > 4000)
        #expect(emojiCount > 1500)
        // Trimmed: outline icons only, no crossed-out "-off" variants, no brand logos.
        #expect(!symbols.contains { $0.hasSuffix("-off") || $0.hasPrefix("brand-") || $0.hasSuffix(".fill") })
        // Themed sections first, then Tabler's categories with everyday subjects first.
        #expect(catalog.symbolSections.prefix(5).map(\.title) ==
                ["Music", "Clothes & Accessories", "Home", "Wishlist", "E-commerce"])
        #expect(catalog.extraSymbols.count > 100)
        #expect(catalog.extraSymbols.isSubset(of: symbols))
    }

    @Test("Ivan's gaps are filled: instruments, music notation, garments", arguments: [
        "guitar", "violin", "saxophone", "trumpet", "drum", "clef-treble", "music-note-quarter",
        "pants", "dress", "underwear", "high-heel", "hoodie", "scarf",
    ])
    func gapsFilled(_ name: String) {
        #expect(catalog.containsSymbol(name))
    }

    @Test("No section lists the same icon twice (duplicate grid IDs break SwiftUI)")
    func noDuplicatesWithinSections() {
        for section in catalog.symbolSections {
            let dupes = Dictionary(grouping: section.items, by: { $0 }).filter { $0.value.count > 1 }.keys
            #expect(dupes.isEmpty, "\(section.title) repeats: \(dupes.sorted())")
        }
        for section in catalog.emojiSections {
            let dupes = Dictionary(grouping: section.items, by: \.emoji).filter { $0.value.count > 1 }.keys
            #expect(dupes.isEmpty, "\(section.title) repeats: \(dupes.sorted())")
        }
    }

    @Test("Every suggested symbol exists in the catalogue")
    func suggestedSymbolsExist() {
        let missing = IconPickerView.suggestedSymbols.filter { !catalog.containsSymbol($0) }
        #expect(missing.isEmpty, "Missing: \(missing)")
    }

    @Test("Every symbol in the catalogue is in the app's asset catalog (no blank cells in the picker)")
    func symbolsRender() {
        let all = Set(catalog.symbolSections.flatMap(\.items))
        let blank = all.filter {
            FolderIcon.image(FolderIcon.stored($0, isExtra: catalog.extraSymbols.contains($0))) == nil
        }
        #expect(blank.isEmpty, "\(blank.count) missing, e.g. \(blank.sorted().prefix(10))")
    }

    @Test("Folder icons: picker symbols are stored with a prefix; SF Symbols and emoji as before")
    func folderIconStorage() {
        #expect(FolderIcon.stored("shirt", isExtra: false) == "tabler:shirt")
        #expect(FolderIcon.stored("violin", isExtra: true) == "extra:violin")
        #expect(FolderIcon.symbolName("tabler:shirt") == "shirt")
        #expect(FolderIcon.symbolName("extra:violin") == "violin")
        #expect(FolderIcon.symbolName("folder") == nil)       // an SF Symbol from before
        #expect(FolderIcon.symbolName("🎸") == nil)
        #expect(FolderIcon.image("tabler:shirt") != nil)
        #expect(FolderIcon.image("extra:violin") != nil)
        #expect(FolderIcon.image("tabler:violin") == nil)     // each lives in its own asset folder
        #expect(FolderIcon.image("tabler:no-such-icon") == nil) // drawn as a plain folder
    }

    @Test("Symbol names are unique across Tabler and the extras")
    func extrasDontShadowTabler() {
        for name in catalog.extraSymbols {
            #expect(NSImage(named: "Tabler/\(name)") == nil, "\(name) is in both")
        }
    }

    @Test("Search matches symbol names")
    func searchByName() {
        #expect(catalog.searchSymbols("folder").contains("folder"))
    }

    @Test("Search matches Tabler's tags (couch → sofa, clothes → shirt)")
    func searchByKeyword() {
        #expect(catalog.searchSymbols("couch").contains("sofa"))
        #expect(catalog.searchSymbols("clothes").contains("shirt"))
    }

    @Test("Search results have no duplicates even though symbols sit in several categories")
    func searchNoDuplicates() {
        let results = catalog.searchSymbols("arrow")
        #expect(results.count == Set(results).count)
    }

    @Test("Emoji with capitals in their name are searchable (flags, Christmas tree)")
    func emojiSearchIgnoresCase() {
        #expect(catalog.searchEmoji("christmas").map(\.emoji).contains("🎄"))
        #expect(catalog.searchEmoji("spain").map(\.emoji).contains("🇪🇸"))
        #expect(catalog.searchEmoji("santa").map(\.emoji).contains("🎅"))
    }

    @Test("Matches inside unrelated words are dropped when better matches exist")
    func insideWordHitsOnlyAsLastResort() {
        let results = catalog.searchSymbols("art")
        #expect(results.contains("palette"))
        #expect(!results.contains("heart"))                 // "art" inside "heart"
        #expect(!results.contains("chart-bar"))
    }

    @Test("Emoji are searchable by name")
    func emojiSearch() {
        let results = catalog.searchEmoji("dog").map(\.emoji)
        #expect(results.contains("🐶"))
        #expect(catalog.searchEmoji("pizza").map(\.emoji).contains("🍕"))
    }

    @Test("Skin-tone variants are skipped to keep the grid manageable")
    func noSkinTones() {
        #expect(!catalog.emojiSections.flatMap(\.items).contains { $0.name.contains("skin tone") })
    }

    @Test("Empty search returns nothing (the full catalogue is shown instead)")
    func emptySearch() {
        #expect(catalog.searchSymbols("   ").isEmpty)
        #expect(catalog.searchEmoji("").isEmpty)
    }

    // MARK: - Search by meaning (tester: "clock" missed the alarm clock, "instrument" the piano)

    private func top(_ query: String, _ count: Int) -> [String] {
        Array(catalog.searchSymbols(query).prefix(count))
    }

    @Test("\"clock\" finds the alarm clock and the clock first, not clockwise arrows")
    func clockFindsAlarm() {
        let results = top("clock", 12)
        #expect(results.contains("alarm"))
        #expect(results.contains("clock"))
        #expect(!results.contains { $0.contains("clockwise") })
    }

    @Test("\"instrument\" / \"instruments\" find the instruments")
    func instrumentFindsPiano() {
        for query in ["instrument", "instruments", "instrumentos"] {
            let results = top(query, 12)
            for instrument in ["guitar", "piano", "violin", "saxophone", "trumpet", "drum"] {
                #expect(results.contains(instrument), "\(query): \(results)")
            }
        }
    }

    @Test("Everyday words find the obvious icons", arguments: [
        ("money", "cash"), ("travel", "plane"), ("shopping", "shopping-cart"), ("work", "briefcase"),
        ("food", "tools-kitchen-2"), ("animal", "dog"), ("health", "pills"), ("school", "school"),
        ("sport", "barbell"), ("idea", "bulb"),
    ])
    func everydayWords(_ query: String, _ expected: String) {
        let results = top(query, 15)
        #expect(results.contains(expected), "\(query): \(results)")
    }

    @Test("Spanish words work, with or without accents", arguments: [
        ("reloj", "alarm"), ("música", "piano"), ("musica", "piano"), ("dinero", "cash"),
        ("viaje", "plane"), ("casa", "home"), ("libro", "book"), ("comida", "tools-kitchen-2"),
    ])
    func spanishWords(_ query: String, _ expected: String) {
        #expect(top(query, 15).contains(expected), "\(query)")
    }

    @Test("Meaning and tags reach symbols no list covers")
    func meaningLongTail() {
        #expect(catalog.searchSymbols("piano").first == "piano")
        #expect(top("animal", 60).contains("butterfly"))
        #expect(top("sneakers", 5).contains("sneaker"))
        #expect(top("fiddle", 5).contains("violin"))           // an extra's own keywords
    }

    /// The tester's real folder names (tester: "for most of my folders there's no icon").
    /// Each must show the expected icon among the first results (no icon set has a skirt,
    /// so skirts get the dresses).
    @Test("Folder names from the tester find a fitting icon first", arguments: [
        ("Laundry", "wash"), ("Cleaning Supplies", "vacuum-cleaner"), ("Solar", "solar-panel"),
        ("Tops", "shirt"), ("Dresses", "dress"), ("Skirts", "dress"),
        ("Pants", "pants"), ("Sweatpants", "jogger-pants"), ("Underwear", "underwear"),
        ("Plugins & VSTs", "piano"), ("Rugs and Carpets", "rug"), ("Lighting", "lamp"),
        ("Home and Interior Design", "sofa"), ("Future Home", "home"), ("Coats", "jacket"),
        ("Clothes", "shirt"), ("Shoes", "shoe"), ("Socks", "sock"), ("Books", "book"), ("Tools", "hammer"), ("DIY", "hammer"),
    ])
    func testerFolderNames(_ folder: String, _ expected: String) {
        #expect(top(folder, 5).contains(expected), "\(folder): \(top(folder, 5))")
    }

    @Test("A word that is also a concept's icon shows that icon first (sun → sun, not clouds)")
    func ownIconFirst() {
        #expect(catalog.searchSymbols("sun").first == "sun")
        #expect(catalog.searchSymbols("clock").first == "clock")
    }

    @Test("Joining words in folder names don't match everything (\"and\", \"&\")")
    func stopWordsIgnored() {
        // "and" used to match every symbol with "and" in its name (1,025 results).
        let both = catalog.searchSymbols("Rugs and Carpets").count
        #expect(both <= catalog.searchSymbols("rugs").count + catalog.searchSymbols("carpets").count)
        #expect(!top("Plugins & VSTs", 10).contains { $0.hasPrefix("brand") })
    }

    @Test("Multi-word folder names find emoji by their words (Cleaning Supplies, Rugs and Carpets)")
    func emojiMultiWord() {
        #expect(catalog.searchEmoji("Fancy Dresses").map(\.emoji).contains("👗"))
        #expect(catalog.searchEmoji("Jeans and Pants").map(\.emoji).contains("👖"))
    }

    @Test("Half-typed words still find icons (\"clo\" → clock, \"pian\" → piano)")
    func partialWords() {
        #expect(top("clo", 30).contains("clock"))
        #expect(top("pian", 5).contains("piano"))
    }

    @Test("Every icon word in the everyday-words list matches a real symbol")
    func conceptIconsExist() {
        let names = catalog.symbolSections.flatMap(\.items)
        let parts = Set(names.flatMap { name in name.split(separator: "-").prefix(2).map(String.init) })
        let fullNames = Set(names)
        for concept in IconSearch.concepts {
            for icon in concept.icons {
                // A word is a name's first or second part; a dashed value is a whole symbol name.
                #expect(icon.contains("-") ? fullNames.contains(icon) : parts.contains(icon), "No symbol named \(icon)…")
            }
        }
    }

    @Test("Emoji are found by meaning too (instrument → 🎸)")
    func emojiByMeaning() {
        #expect(catalog.searchEmoji("instrument").map(\.emoji).contains("🎸"))
        #expect(catalog.searchEmoji("🍕").map(\.emoji) == ["🍕"])
    }

    @Test("A search is fast enough to run on every keystroke")
    func searchSpeed() {
        _ = catalog.searchSymbols("warmup")   // first use builds the index
        let start = Date()
        for query in ["c", "cl", "clo", "cloc", "clock", "instrument", "money", "travel", "animal", "x"] {
            _ = catalog.searchSymbols(query)
            _ = catalog.searchEmoji(query)
        }
        #expect(Date().timeIntervalSince(start) < 1.0)
    }
}
